-- Path of Building agent fork
--
-- Tools: comparison builds. These load other builds into PoB's Compare tab, next to the open
-- build, so they can be studied and compared without replacing it.
--
local api = ...
local register, adapter, schema, defer = api.register, api.adapter, api.schema, api.defer

local indexParam = schema.integer("Comparison build number, from list_comparisons. Default is the one shown in the Compare tab.")

--- Turns a share code, XML text, build-site link or saved build name into build XML, then calls
--- finish with it. Links are downloaded by PoB, so the result may arrive some frames later.
local function withBuildXML(source, finish)
	source = source:gsub("^%s+", ""):gsub("%s+$", "")
	if source:match("^<") then
		return finish(source)
	elseif source:match("^https?://") then
		local download = adapter.DownloadBuildLink(source)
		local function waitForDownload()
			if not download.done then
				return defer(2, waitForDownload)
			elseif download.error then
				error("Could not download the build: " .. download.error, 0)
			end
			local xmlText = adapter.DecodeBuildCode(download.code)
			if not xmlText then
				error("The link did not return a Path of Building code", 0)
			end
			return finish(xmlText)
		end
		return defer(2, waitForDownload)
	end
	local xmlText = #source > 100 and adapter.DecodeBuildCode(source)
	return finish(xmlText or adapter.ReadBuildFile(source))
end

register({
	name = "add_comparison",
	description = "Load another build into the Compare tab, next to the open build, without replacing it. source can be a share code, build XML, a build-site link (pobb.in, poe.ninja, maxroll and others) or the name of a saved build. Use this to study builds found online and compare them with the open one.",
	inputSchema = schema.input({
		source = schema.string("Share code, XML text, build-site link, or saved build name."),
		label = schema.string("Name to show for this build in the Compare tab."),
	}, { "source" }),
	handler = function(args)
		if type(args.source) ~= "string" or not args.source:match("%S") then
			error("source is required", 0)
		end
		return withBuildXML(args.source, function(xmlText)
			local index = adapter.AddComparison(xmlText, args.label)
			return { added = adapter.ListComparisons()[index] }
		end)
	end,
})

register({
	name = "list_comparisons",
	description = "List the builds loaded in the Compare tab.",
	inputSchema = schema.input({ }),
	readOnly = true,
	handler = function(args)
		return { comparisons = adapter.ListComparisons() }
	end,
})

register({
	name = "get_comparison",
	description = "Compare the open build with a build in the Compare tab. Choose what to read: stats (sidebar stats side by side), tree (passives the two do not share), items (the compared build's gear) or skills (its skill groups).",
	inputSchema = schema.input({
		index = indexParam,
		show = schema.list("What to return. Default is stats only.", schema.string(nil, { "stats", "tree", "items", "skills", "setup" })),
	}),
	readOnly = true,
	handler = function(args)
		local wanted = { }
		for _, part in ipairs(type(args.show) == "table" and args.show or { "stats" }) do
			wanted[part] = true
		end
		local result = { }
		-- What each side's numbers assume always comes along: a comparison means little without it
		result.setup = adapter.GetComparisonSetup(args.index)
		if not wanted.setup and not wanted.stats then
			result.setup = { notes = result.setup.notes }
		end
		if wanted.stats then
			result.stats = adapter.CompareStats(args.index)
		end
		if wanted.tree then
			result.tree = adapter.CompareTrees(args.index)
		end
		if wanted.items then
			result.items = adapter.GetComparisonItems(args.index)
		end
		if wanted.skills then
			result.skills = adapter.GetComparisonSkills(args.index)
		end
		if next(result) == nil then
			error("show must list one or more of: stats, tree, items, skills", 0)
		end
		return result
	end,
})

register({
	name = "show_comparison",
	description = "Switch the window to the Compare tab, showing one comparison build beside the open build.",
	inputSchema = schema.input({ index = indexParam }),
	handler = function(args)
		adapter.ShowComparison(args.index)
		return { comparisons = adapter.ListComparisons() }
	end,
})

register({
	name = "remove_comparison",
	description = "Remove a build from the Compare tab.",
	inputSchema = schema.input({ index = indexParam }, { "index" }),
	handler = function(args)
		return { removed = adapter.RemoveComparison(args.index), comparisons = adapter.ListComparisons() }
	end,
})
