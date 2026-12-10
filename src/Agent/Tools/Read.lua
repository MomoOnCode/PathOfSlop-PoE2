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

register({
	name = "check_build",
	description = "Look over the open build the way a player does before trusting it. Returns problems (resistances under the cap, unmet attribute requirements, over-reserved spirit or mana, a skill that costs more mana than there is, too many points, PoB's own warnings) and notes (unspent points, empty slots, jewel and rune sockets, chaos resistance), plus the defensive numbers and what the damage numbers assume: the enemy setting, every configuration option that is set, which skills count toward Full DPS, and custom modifiers. Run it before calling a build finished.",
	inputSchema = schema.input({ }),
	readOnly = true,
	handler = function(args)
		return adapter.CheckBuild()
	end,
})

register({
	name = "get_build_guide",
	description = "How to design and judge a Path of Exile 2 build with these tools: the order to work in, how damage and defence are layered, how to keep the numbers honest, how to lay out a leveling guide as loadouts, and what to report. Read it once before designing or changing a build.",
	inputSchema = schema.input({ }),
	readOnly = true,
	handler = function(args)
		return { guide = LoadModule("Agent/Guide") }
	end,
})

register({
	name = "get_interaction_examples",
	description = "Worked examples of builds that run on an interaction instead of a number: a list of general moves (remove a limit, raise a quantity the game expects to be fixed, turn a curse into a source of hits, let something else do the hitting, close the loop), and real builds written out link by link with the game text behind each link and the search that finds it. Read it before designing any build whose main skill has lines Path of Building cannot calculate, or when the player asks for something unusual. With no arguments it returns the moves and the names of the examples; give chain to read one in full.",
	inputSchema = schema.input({
		chain = schema.string("Name, or part of the name, of one example to read in full."),
	}),
	readOnly = true,
	handler = function(args)
		local library = LoadModule("Agent/Chains")
		if type(args.chain) == "string" and args.chain ~= "" then
			local wanted = args.chain:lower()
			for _, chain in ipairs(library.chains) do
				if chain.name:lower():find(wanted, 1, true) then
					return { howToUse = library.howToUse, chain = chain }
				end
			end
			error("No example named '" .. args.chain .. "'. Call with no arguments to list them", 0)
		end
		local names = { }
		for index, chain in ipairs(library.chains) do
			names[index] = { name = chain.name, class = chain.class, idea = chain.idea }
		end
		return { howToUse = library.howToUse, moves = library.moves, examples = names }
	end,
})
