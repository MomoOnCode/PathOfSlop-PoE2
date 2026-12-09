-- Path of Building agent fork
--
-- Sub script: HTTP front end for the agent MCP server.
-- Runs in its own thread and does no PoB work. Each request is passed to the main thread
-- through AgentHandle(), which answers it between frames.
--
-- Main-thread functions available here:
--   AgentHandle(httpMethod, sessionId, body) -> status, body, sessionId   (blocking)
--     Status 0 means the tool is waiting for PoB to draw frames: body is a token, and this
--     script calls AgentHandle("CONTINUE", "", token) until the real answer arrives.
--   AgentLog(message)                                                     (fire and forget)
--
-- The main thread stops this script by sending a request that carries stopKey. AbortSubScript()
-- alone does not end the thread, and a live thread keeps the PoB process and the port alive.
--
local host, port, stopKey = ...

local socket = require("socket")

local MAX_BODY = 8 * 1024 * 1024
local ALLOW = "POST, DELETE"

local reasons = {
	[200] = "OK", [202] = "Accepted", [400] = "Bad Request", [403] = "Forbidden",
	[404] = "Not Found", [405] = "Method Not Allowed", [411] = "Length Required",
	[413] = "Payload Too Large", [500] = "Internal Server Error",
}

local function send(client, status, body, headers)
	body = body or ""
	local out = {
		string.format("HTTP/1.1 %d %s", status, reasons[status] or "OK"),
		"Connection: close",
		"Content-Length: " .. #body,
	}
	if #body > 0 then
		out[#out + 1] = "Content-Type: application/json"
	end
	for name, value in pairs(headers or { }) do
		out[#out + 1] = name .. ": " .. value
	end
	client:send(table.concat(out, "\r\n") .. "\r\n\r\n" .. body)
end

local function sendError(client, status, message, headers)
	local escaped = message:gsub('[\\"]', "\\%0")
	send(client, status, '{"jsonrpc":"2.0","id":null,"error":{"code":-32600,"message":"' .. escaped .. '"}}', headers)
end

-- Requests from a web page carry an Origin header. Only pages served from this machine are allowed.
local function isLocalOrigin(origin)
	if not origin or origin == "" then
		return true
	end
	local originHost = origin:match("^https?://([^/]+)")
	if not originHost then
		return false
	end
	originHost = originHost:gsub(":%d+$", ""):lower()
	return originHost == "localhost" or originHost == "127.0.0.1" or originHost == "[::1]"
end

local function serve(client)
	local requestLine = client:receive("*l")
	if not requestLine then
		return
	end
	local method, path = requestLine:match("^(%u+) (%S+) HTTP/1%.%d$")
	if not method then
		return sendError(client, 400, "Malformed request line")
	end
	local headers = { }
	while true do
		local line = client:receive("*l")
		if not line then
			return
		elseif line == "" then
			break
		end
		local name, value = line:match("^([^:]+):%s*(.-)%s*$")
		if name then
			headers[name:lower()] = value
		end
	end

	if headers["x-agent-stop"] == stopKey then
		send(client, 200)
		return "stop"
	end
	if not isLocalOrigin(headers["origin"]) then
		return sendError(client, 403, "Origin not allowed")
	end
	if path:gsub("%?.*$", "") ~= "/mcp" then
		return sendError(client, 404, "The MCP endpoint is /mcp")
	end
	if method ~= "POST" and method ~= "DELETE" then
		return sendError(client, 405, "Send JSON-RPC requests with POST", { Allow = ALLOW })
	end

	local body = ""
	if method == "POST" then
		local length = tonumber(headers["content-length"])
		if not length then
			return sendError(client, 411, "Content-Length is required")
		elseif length > MAX_BODY then
			return sendError(client, 413, "Request body too large")
		elseif length > 0 then
			body = client:receive(length)
			if not body then
				return
			end
		end
	end

	local status, responseBody, sessionId = AgentHandle(method, headers["mcp-session-id"] or "", body)
	local giveUpAt = socket.gettime() + 60
	while status == 0 and socket.gettime() < giveUpAt do
		socket.sleep(0.02)
		status, responseBody = AgentHandle("CONTINUE", "", responseBody)
	end
	if status == 0 then
		return sendError(client, 500, "Path of Building did not finish the request in time")
	end
	if not status then
		return sendError(client, 500, "Path of Building did not answer")
	end
	local extra
	if sessionId and sessionId ~= "" then
		extra = { ["Mcp-Session-Id"] = sessionId }
	end
	send(client, status, responseBody, extra)
end

local server = assert(socket.tcp4())
-- Without this a second PoB window would silently share the port on Windows
server:setoption("reuseaddr", false)
local ok, err = server:bind(host, port)
if ok then
	ok, err = server:listen(8)
end
if not ok then
	server:close()
	error(string.format("could not listen on %s:%d: %s", host, port, tostring(err)), 0)
end
server:settimeout(1)
AgentLog(string.format("listening on http://%s:%d/mcp", host, port))

while true do
	local client = server:accept()
	if client then
		client:settimeout(5)
		local served, serveErr = pcall(serve, client)
		client:close()
		if served and serveErr == "stop" then
			break
		elseif not served then
			AgentLog("request failed: " .. tostring(serveErr))
		end
	end
end
server:close()
