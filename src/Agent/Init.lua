-- Path of Building agent fork
--
-- Module: Agent
-- Lets an MCP client drive the open Path of Building window. Loaded once from main:Init().
--
-- Server.lua (a sub script) accepts HTTP on 127.0.0.1 and hands each request to AgentHandle()
-- below, which runs on the main thread. Sessions and JSON-RPC live here; tools live in Tools.lua.
--
-- The server is off unless enabled, by either of:
--   environment: POB_AGENT=1, POB_AGENT_PORT=7390
--   file:        <user data dir>/agent.cfg with lines "enabled=true" and "port=7390"
-- The environment wins over the file. The file may also set "allow_lua=true", which adds the
-- run_lua tool (arbitrary Lua in this window); it is off by default.
--
local dkjson = require("dkjson")

local HOST = "127.0.0.1"
local DEFAULT_PORT = 7390
local PROTOCOL_VERSIONS = { ["2025-11-25"] = true, ["2025-06-18"] = true, ["2025-03-26"] = true }
local DEFAULT_PROTOCOL_VERSION = "2025-06-18"
local INSTRUCTIONS = "Tools act on the build open in the user's Path of Building (PoE2) window. Edits appear in the window as they are made, and each edit returns the stats it changed. Before designing or changing a build, call get_build_guide once: it explains how to judge a Path of Exile 2 build and how to use these tools. Read game numbers from the tools, not from memory. Before calling a build finished, run check_build."

local Agent = {
	sessions = { },
	pending = { }, -- tool calls waiting for PoB to draw frames, by token
	frame = 0,
}

--- An empty Lua table encodes as a JSON array; this marks one as an object.
local function object(tbl)
	return setmetatable(tbl or { }, { __jsontype = "object" })
end

local function log(message)
	ConPrintf("Agent: %s", tostring(message))
end

-- PoB does not seed the generator, so ids would repeat between runs without this
math.randomseed(os.time() + math.floor(os.clock() * 1000))

--- A random 32 character hex string, for session ids and the stop key.
local function newSessionId()
	local chars = { }
	for i = 1, 32 do
		chars[i] = string.format("%x", math.random(0, 15))
	end
	return table.concat(chars)
end

-- Configuration -----------------------------------------------------------------------

local function isTruthy(value)
	value = tostring(value or ""):lower()
	return value == "1" or value == "true" or value == "on" or value == "yes"
end

local function readConfig()
	local config = { enabled = false, port = DEFAULT_PORT, allowLua = false }
	local file = main.userPath and io.open(main.userPath .. "agent.cfg", "r")
	if file then
		for line in file:lines() do
			local key, value = line:match("^%s*([%w_]+)%s*=%s*(.-)%s*$")
			if key == "enabled" then
				config.enabled = isTruthy(value)
			elseif key == "port" then
				config.port = tonumber(value) or config.port
			elseif key == "allow_lua" then
				config.allowLua = isTruthy(value)
			end
		end
		file:close()
	end
	if os.getenv("POB_AGENT") then
		config.enabled = isTruthy(os.getenv("POB_AGENT"))
	end
	config.port = tonumber(os.getenv("POB_AGENT_PORT")) or config.port
	return config
end

--- Loads the tool modules again from disk, so tool edits apply without restarting PoB.
function Agent:Reload()
	self.tools = LoadModule("Agent/Tools", self.config)
end

-- Server lifecycle --------------------------------------------------------------------

function Agent:Start()
	if self.subId then
		return
	end
	local file = io.open("Agent/Server.lua", "r")
	if not file then
		return log("Agent/Server.lua is missing")
	end
	local script = file:read("*a")
	file:close()
	self.stopKey = newSessionId()
	local id = LaunchSubScript(script, "AgentHandle", "AgentLog", HOST, self.config.port, self.stopKey)
	if not id then
		return log("sub scripts are not available, server not started")
	end
	self.subId = id
	launch:RegisterSubScript(id, function(_, errMsg)
		self.subId = nil
		log("server stopped" .. (errMsg and (": " .. tostring(errMsg)) or ""))
	end)
end

function Agent:Stop()
	if not self.subId then
		return
	end
	-- Ask the server loop to end. AbortSubScript() alone leaves the thread running, which keeps
	-- the process and the port alive after the window closes.
	local client = require("socket").tcp4()
	client:settimeout(2)
	if client:connect(HOST, self.config.port) then
		client:send("POST /mcp HTTP/1.1\r\nX-Agent-Stop: " .. self.stopKey .. "\r\nContent-Length: 0\r\n\r\n")
		client:receive("*l")
	end
	client:close()
	AbortSubScript(self.subId)
	launch.subScripts[self.subId] = nil
	self.subId = nil
end

-- JSON-RPC ----------------------------------------------------------------------------

local function rpcError(id, code, message)
	return object({ jsonrpc = "2.0", id = id == nil and dkjson.null or id, error = object({ code = code, message = message }) })
end

local function rpcResult(id, result)
	return object({ jsonrpc = "2.0", id = id, result = result })
end

--- Answers one JSON-RPC message. Returns the response (nil for a notification) and a new session id, if one was made.
function Agent:HandleMessage(message)
	if type(message) ~= "table" or message.jsonrpc ~= "2.0" or type(message.method) ~= "string" then
		return rpcError(type(message) == "table" and message.id or nil, -32600, "Invalid JSON-RPC request")
	end
	local method, id = message.method, message.id
	local params = type(message.params) == "table" and message.params or { }
	if id == nil then
		return nil -- a notification, such as notifications/initialized
	end
	if method == "initialize" then
		local wanted = params.protocolVersion
		local sessionId = newSessionId()
		self.sessions[sessionId] = { client = type(params.clientInfo) == "table" and params.clientInfo.name or "unknown" }
		log("client connected: " .. tostring(self.sessions[sessionId].client))
		return rpcResult(id, object({
			protocolVersion = PROTOCOL_VERSIONS[wanted] and wanted or DEFAULT_PROTOCOL_VERSION,
			capabilities = object({ tools = object({ listChanged = false }) }),
			serverInfo = object({ name = "pob", title = "Path of Building (PoE2)", version = tostring(launch.versionNumber or "dev") }),
			instructions = INSTRUCTIONS,
		})), sessionId
	elseif method == "ping" then
		return rpcResult(id, object())
	elseif method == "tools/list" then
		return rpcResult(id, object({ tools = self.tools.List() }))
	elseif method == "tools/call" then
		if type(params.name) ~= "string" or not self.tools.Has(params.name) then
			return rpcError(id, -32602, "Unknown tool: " .. tostring(params.name))
		end
		return self:FinishToolCall(id, self.tools.Call(params.name, params.arguments))
	end
	return rpcError(id, -32601, "Method not found: " .. method)
end

--- Turns a tool's outcome into a JSON-RPC response, or parks it when the tool asked to wait for frames.
function Agent:FinishToolCall(id, ok, result)
	if not ok then
		return rpcResult(id, object({ content = { object({ type = "text", text = result }) }, isError = true }))
	end
	if type(result) == "table" and result.isDeferred then
		local token = newSessionId()
		-- Frames stop while the window is minimised, so also give up waiting after a second
		self.pending[token] = { id = id, fn = result.fn, frame = self.frame + result.frames, giveUpAt = GetTime() + 1000 }
		return { pendingToken = token }
	end
	return rpcResult(id, object({
		content = { object({ type = "text", text = self.tools.Encode(result) }) },
		structuredContent = result,
		isError = false,
	}))
end

--- Called repeatedly by the server while a tool call is parked. Returns status 0 until it is done.
function Agent:Continue(token)
	local pending = self.pending[token]
	if not pending then
		return 500, dkjson.encode(rpcError(nil, -32603, "Lost track of a pending tool call")), ""
	elseif self.frame < pending.frame and GetTime() < pending.giveUpAt then
		return 0, token, ""
	end
	self.pending[token] = nil
	local response = self:FinishToolCall(pending.id, pcall(pending.fn))
	if response.pendingToken then
		return 0, response.pendingToken, ""
	end
	return 200, dkjson.encode(response), ""
end

--- One HTTP request in; status, body and session id out.
function Agent:Handle(httpMethod, sessionId, body)
	if httpMethod == "CONTINUE" then
		return self:Continue(body)
	end
	if sessionId ~= "" and not self.sessions[sessionId] then
		return 404, dkjson.encode(rpcError(nil, -32001, "Unknown session; initialize again")), ""
	end
	if httpMethod == "DELETE" then
		self.sessions[sessionId] = nil
		return 200, "", ""
	end
	local message, _, decodeErr = dkjson.decode(body)
	if type(message) ~= "table" then
		return 400, dkjson.encode(rpcError(nil, -32700, "Parse error: " .. tostring(decodeErr or "expected a JSON object"))), ""
	end
	if message.method == nil and (message.result ~= nil or message.error ~= nil) then
		return 202, "", "" -- a reply to a request; this server sends none
	end
	local response, newSession = self:HandleMessage(message)
	if not response then
		return 202, "", ""
	elseif response.pendingToken then
		return 0, response.pendingToken, newSession or ""
	end
	return 200, dkjson.encode(response), newSession or ""
end

-- Globals called by the sub script ----------------------------------------------------

--- Blocking call from Server.lua. Must never raise: an error here would show as a PoB error prompt.
function AgentHandle(httpMethod, sessionId, body)
	local ok, status, responseBody, newSession = pcall(Agent.Handle, Agent, tostring(httpMethod), tostring(sessionId or ""), tostring(body or ""))
	if not ok then
		log("internal error: " .. tostring(status))
		return 500, dkjson.encode(rpcError(nil, -32603, "Internal error: " .. tostring(status))), ""
	end
	return status, responseBody, newSession
end

function AgentLog(message)
	log(message)
end

-- Startup -----------------------------------------------------------------------------

Agent.config = readConfig()
Agent:Reload()
main.onFrameFuncs["Agent"] = function()
	Agent.frame = Agent.frame + 1
end
if Agent.config.enabled then
	-- Stop the server thread before PoB exits or restarts, so the port is free for the next start
	local shutdown = main.Shutdown
	main.Shutdown = function(...)
		Agent:Stop()
		return shutdown(...)
	end
	Agent:Start()
end

return Agent
