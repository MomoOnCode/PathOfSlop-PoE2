-- Path of Building agent fork
--
-- Tools: reading the build's numbers.
--
local api = ...
local register, adapter, schema = api.register, api.adapter, api.schema

local actorParam = schema.string("Whose stats to read. Default player.", { "player", "minion" })

register({
	name = "get_build_summary",
	description = "Summarise the build open in the Path of Building window: name, class, ascendancy, level, points used, main skill and headline stats.",
	inputSchema = schema.input({ }),
	readOnly = true,
	handler = function(args)
		return adapter.GetBuildSummary()
	end,
})

register({
	name = "get_stats",
	description = "Read calculated stats for the main skill. With no arguments, returns the sidebar stats as shown in the window. Pass stats to read named output values (for example Life, TotalDPS, MainHand.Accuracy), or search to find every output stat whose name contains some text.",
	inputSchema = schema.input({
		stats = schema.list("Exact output stat names to read."),
		search = schema.string("Return every numeric output stat whose name contains this text."),
		actor = actorParam,
	}),
	readOnly = true,
	handler = function(args)
		if type(args.stats) == "table" and #args.stats > 0 then
			local values, missing = adapter.GetOutputValues(args.stats, args.actor)
			return { stats = values, notFound = #missing > 0 and missing or nil }
		elseif type(args.search) == "string" and args.search ~= "" then
			return { stats = adapter.SearchOutput(args.search, args.actor) }
		end
		return { sidebar = adapter.GetSidebarStats(args.actor) }
	end,
})

register({
	name = "get_breakdown",
	description = "Explain one stat the way hovering it in Path of Building does: the calculation steps and the table of modifiers that feed it, with their sources.",
	inputSchema = schema.input({
		stat = schema.string("Output stat name, for example Life, TotalDPS or FireResist. get_calcs lists the names."),
		actor = actorParam,
	}, { "stat" }),
	readOnly = true,
	handler = function(args)
		if type(args.stat) ~= "string" or args.stat == "" then
			error("stat is required", 0)
		end
		local result = adapter.GetBreakdown(args.stat, args.actor)
		if #result.sections == 0 then
			result.note = "Path of Building has no breakdown for this stat with the current main skill."
		end
		return result
	end,
})

register({
	name = "get_calcs",
	description = "Read the Calcs tab: every section and row that applies to the main skill, with displayed values and the output stat names behind them. Use filter to narrow it; the full tab is long.",
	inputSchema = schema.input({
		filter = schema.string("Only rows whose label or section name contains this text."),
	}),
	readOnly = true,
	handler = function(args)
		return { sections = adapter.GetCalcSections(type(args.filter) == "string" and args.filter ~= "" and args.filter or nil) }
	end,
})

register({
	name = "list_unsupported_mods",
	description = "List modifier lines on equipped items and allocated passives that Path of Building shows in red: it could not parse them, so they are not in the numbers.",
	inputSchema = schema.input({ }),
	readOnly = true,
	handler = function(args)
		local mods = adapter.GetUnsupportedMods()
		return { count = #mods, mods = mods }
	end,
})
