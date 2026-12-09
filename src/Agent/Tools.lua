-- Path of Building agent fork
--
-- Module: Tools
-- The MCP tool registry. Each tool has a JSON schema and a handler that calls the adapter.
--
local dkjson = require("dkjson")
local adapter = LoadModule("Agent/Adapter")

local Tools = { }

--- An empty Lua table encodes as a JSON array; this marks one as an object.
local function object(tbl)
	return setmetatable(tbl or { }, { __jsontype = "object" })
end
Tools.object = object

local order = { }
local registry = { }

local function register(tool)
	order[#order + 1] = tool.name
	registry[tool.name] = tool
end

register({
	name = "get_build_summary",
	description = "Summarise the build open in the Path of Building window: name, class, ascendancy, level, points used, main skill and headline stats.",
	inputSchema = object({ type = "object", properties = object() }),
	readOnly = true,
	handler = function(args)
		return adapter.GetBuildSummary()
	end,
})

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
	local ok, result = pcall(registry[name].handler, type(args) == "table" and args or { })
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
