-- Path of Building agent fork
--
-- Module: Tools
-- The MCP tool registry. Each tool has a JSON schema and a handler that calls the adapter.
-- Tools are defined in the files under Agent/Tools/, one file per area of PoB.
--
local config = ... or { }
local dkjson = require("dkjson")
local adapter = LoadModule("Agent/Adapter")

local Tools = { }

--- An empty Lua table encodes as a JSON array; this marks one as an object.
local function object(tbl)
	return setmetatable(tbl or { }, { __jsontype = "object" })
end
Tools.object = object

--- A handler returns this to finish after PoB has drawn some frames, e.g. after opening a build.
--- fn runs on the main thread and returns the tool result (or another defer).
function Tools.defer(frames, fn)
	return { isDeferred = true, frames = frames, fn = fn }
end

local order = { }
local registry = { }

local function register(tool)
	order[#order + 1] = tool.name
	registry[tool.name] = tool
end

--- Turns any Lua value into something JSON can carry, for run_lua results.
local function describe(value, depth, seen)
	local kind = type(value)
	if kind == "number" then
		if value ~= value or value == math.huge or value == -math.huge then
			return tostring(value)
		end
		return value
	elseif kind == "string" or kind == "boolean" or kind == "nil" then
		return value
	elseif kind ~= "table" then
		return "<" .. kind .. ">"
	elseif seen[value] then
		return "<repeated table>"
	elseif depth <= 0 then
		return "<table>"
	end
	seen[value] = true
	local out, count = object(), 0
	for k, v in pairs(value) do
		count = count + 1
		if count > 200 then
			out["..."] = "more keys not shown"
			break
		end
		out[tostring(k)] = describe(v, depth - 1, seen)
	end
	seen[value] = nil
	return out
end

-- Schema helpers, so tool definitions stay short
local schema = { }
function schema.input(properties, required)
	return object({ type = "object", properties = object(properties), required = required })
end
function schema.string(description, enum)
	return object({ type = "string", description = description, enum = enum })
end
function schema.integer(description)
	return object({ type = "integer", description = description })
end
function schema.number(description)
	return object({ type = "number", description = description })
end
function schema.boolean(description)
	return object({ type = "boolean", description = description })
end
function schema.list(description, items)
	return object({ type = "array", description = description, items = items or object({ type = "string" }) })
end

--- Sidebar stats that differ between two snapshots, as stat -> { before, after }.
local function statChanges(before, after, beforeRaw, afterRaw)
	local changes = object()
	local function rounded(value)
		return type(value) == "number" and math.floor(value * 100 + 0.5) / 100 or 0
	end
	-- The sidebar hides some stats at times (unreserved spirit with nothing reserved, say). A stat
	-- missing from one side is read from the full output instead of being taken as 0.
	local function side(shown, raw, name)
		if shown[name] ~= nil then
			return shown[name]
		end
		return raw and raw[name] or nil
	end
	local names = { }
	for name in pairs(after) do
		names[name] = true
	end
	for name in pairs(before) do
		names[name] = true
	end
	for name in pairs(names) do
		local was, is = rounded(side(before, beforeRaw, name)), rounded(side(after, afterRaw, name))
		if was ~= is then
			changes[name] = { before = was, after = is }
		end
	end
	return changes
end

--- Runs an edit, lets PoB recalculate over the next frames, then adds the sidebar stats that changed
--- (and any warnings PoB shows) to the edit's result.
local function change(edit)
	local hadStats, before, beforeRaw = pcall(adapter.SnapshotStats)
	local result = edit() or { }
	return Tools.defer(2, function()
		adapter.EnsureCalculated()
		local after, afterRaw = adapter.SnapshotStats()
		result.statChanges = statChanges(hadStats and before or { }, after, hadStats and beforeRaw or nil, afterRaw)
		-- The edit's own warnings first, then the ones Path of Building shows
		local warnings = type(result.warnings) == "table" and result.warnings or { }
		for _, warning in ipairs(adapter.GetWarnings()) do
			warnings[#warnings + 1] = warning
		end
		result.warnings = #warnings > 0 and warnings or nil
		return result
	end)
end

local toolFiles = { "Read", "Build", "Tree", "Skills", "Items", "Config", "Loadouts", "Sets", "WhatIf", "Crafting", "Trade", "Compare" }
for _, file in ipairs(toolFiles) do
	LoadModule("Agent/Tools/" .. file, { register = register, adapter = adapter, object = object, schema = schema, defer = Tools.defer, change = change, statChanges = statChanges, config = config })
end

if config.allowLua then
	register({
		name = "run_lua",
		description = "Run Lua code in the Path of Building window and return what it returns. Globals include main and launch; the open build is main.modes.BUILD. Tables are returned to the given depth.",
		inputSchema = object({
			type = "object",
			properties = object({
				code = object({ type = "string", description = "Lua source. Use return to send values back." }),
				depth = object({ type = "integer", description = "How many table levels to return. Default 2." }),
			}),
			required = { "code" },
		}),
		handler = function(args)
			local chunk, err = loadstring(tostring(args.code), "run_lua")
			if not chunk then
				error(err, 0)
			end
			local results = { xpcall(chunk, debug.traceback) }
			if not results[1] then
				error(results[2], 0)
			end
			local out = { }
			for i = 2, table.maxn(results) do
				out[#out + 1] = describe(results[i], tonumber(args.depth) or 2, { })
				if results[i] == nil then
					out[#out] = dkjson.null
				end
			end
			return object({ results = out })
		end,
	})
end

function Tools.List()
	local list = { }
	for _, name in ipairs(order) do
		local tool = registry[name]
		list[#list + 1] = {
			name = tool.name,
			description = tool.description,
			inputSchema = tool.inputSchema,
			annotations = object({ readOnlyHint = tool.readOnly and true or false }),
		}
	end
	return list
end

function Tools.Has(name)
	return registry[name] ~= nil
end

--- Runs a tool. Returns true and its result table, or false and an error message.
function Tools.Call(name, args)
	args = type(args) == "table" and args or { }
	-- An argument the tool does not have would otherwise be dropped without a word
	local properties = registry[name].inputSchema and registry[name].inputSchema.properties
	if type(properties) == "table" then
		for key in pairs(args) do
			if properties[key] == nil then
				local known = { }
				for property in pairs(properties) do
					known[#known + 1] = property
				end
				table.sort(known)
				return false, name .. " has no argument '" .. tostring(key) .. "'. Its arguments are: " .. (#known > 0 and table.concat(known, ", ") or "none")
			end
		end
	end
	local ok, result = pcall(registry[name].handler, args)
	if not ok then
		return false, tostring(result)
	end
	return true, result
end

--- Result text for a tool call.
function Tools.Encode(result)
	return dkjson.encode(result, { indent = true })
end

return Tools
