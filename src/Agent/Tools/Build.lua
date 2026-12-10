-- Path of Building agent fork
--
-- Tools: opening, saving and sharing builds; class, ascendancy and level; the window itself.
--
local api = ...
local register, adapter, schema, defer, change = api.register, api.adapter, api.schema, api.defer, api.change

local forceParam = schema.boolean("Discard unsaved changes in the open build.")

--- Tools that replace the open build call this first.
local function refuseIfUnsaved(args)
	if adapter.IsUnsaved() and not args.force then
		error("The open build has unsaved changes. Save it with save_build, or pass force=true to discard them", 0)
	end
end

--- Waits for PoB to open the build it was just told to open, then reports it.
local function afterOpening(extra)
	return defer(3, function()
		if not adapter.HasBuild() then
			error("Path of Building did not open the build. Check the window for an error message", 0)
		end
		-- A build's first calculation after loading can differ from every later one (seen with an
		-- imported level 97 build), so calculate once more before reporting numbers
		adapter.RequestRecalculation()
		return defer(2, function()
			adapter.EnsureCalculated()
			local summary = adapter.GetBuildSummary()
			for key, value in pairs(extra or { }) do
				summary[key] = value
			end
			return summary
		end)
	end)
end

register({
	name = "new_build",
	description = "Start a new, empty build in the window. Refuses if the open build has unsaved changes, unless force is true.",
	inputSchema = schema.input({ force = forceParam }),
	handler = function(args)
		refuseIfUnsaved(args)
		adapter.OpenNewBuild()
		return afterOpening()
	end,
})

register({
	name = "load_build",
	description = "Open a build in the window. source can be a share code, build XML, a link to a build site (pobb.in, poe.ninja, maxroll and others), or the name of a saved build in the builds folder. Refuses if the open build has unsaved changes, unless force is true.",
	inputSchema = schema.input({
		source = schema.string("Share code, XML text, build-site link, or saved build name."),
		force = forceParam,
	}, { "source" }),
	handler = function(args)
		if type(args.source) ~= "string" or not args.source:match("%S") then
			error("source is required", 0)
		end
		refuseIfUnsaved(args)
		local source = args.source:gsub("^%s+", ""):gsub("%s+$", "")
		if source:match("^<") then
			adapter.OpenBuildXML(source, "Imported build")
			return afterOpening()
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
				adapter.OpenBuildXML(xmlText, "Imported build")
				return afterOpening({ importedFrom = source })
			end
			return defer(2, waitForDownload)
		end
		local xmlText = #source > 100 and adapter.DecodeBuildCode(source)
		if xmlText then
			adapter.OpenBuildXML(xmlText, "Imported build")
			return afterOpening()
		end
		local path = adapter.OpenBuildFile(source)
		return afterOpening({ fileName = path })
	end,
})

register({
	name = "list_saved_builds",
	description = "List saved builds and folders in Path of Building's builds folder.",
	inputSchema = schema.input({ folder = schema.string("Sub-folder to list. Default is the top of the builds folder.") }),
	readOnly = true,
	handler = function(args)
		local builds, folders = adapter.ListBuildFiles(args.folder)
		return { builds = builds, folders = folders }
	end,
})

register({
	name = "save_build",
	description = "Save the open build to the builds folder. Give a name to save a new build or save a copy under another name; omit it to save over the build's own file.",
	inputSchema = schema.input({
		name = schema.string("Build name, optionally with a sub-folder, e.g. 'Monk/Archon leveling'."),
		force = schema.boolean("Overwrite another build that already has this name."),
	}),
	handler = function(args)
		return { savedTo = adapter.SaveBuild(args.name, args.force) }
	end,
})

register({
	name = "export_code",
	description = "Get the share code for the open build, the same code the Import/Export tab generates.",
	inputSchema = schema.input({ }),
	readOnly = true,
	handler = function(args)
		return { code = adapter.EncodeBuildCode() }
	end,
})

register({
	name = "set_class",
	description = "Change the character's class. If the passive tree is not connected to the new class's start, this resets the tree and needs force=true.",
	inputSchema = schema.input({
		class = schema.string("Class name, e.g. Monk."),
		force = schema.boolean("Allow the change even though it resets the passive tree."),
	}, { "class" }),
	handler = function(args)
		return change(function()
			adapter.SetClass(args.class, args.force)
		end)
	end,
})

register({
	name = "set_ascendancy",
	description = "Choose the character's ascendancy. Use None to clear it.",
	inputSchema = schema.input({ ascendancy = schema.string("Ascendancy name, e.g. Acolyte of Chayula.") }, { "ascendancy" }),
	handler = function(args)
		return change(function()
			adapter.SetAscendancy(args.ascendancy)
		end)
	end,
})

register({
	name = "set_level",
	description = "Set the character level (1 to 100). The level belongs to the whole build, not to a loadout: for a staged guide give each loadout its level with create_loadout or set_active_loadout, which remember it and restore it on every switch. campaign_rewards=true also sets the permanent quest rewards to what a character of that level has collected.",
	inputSchema = schema.input({
		level = schema.integer("Character level."),
		campaign_rewards = schema.boolean("Also set the campaign's permanent rewards to match this level, as set_campaign_progress does."),
	}, { "level" }),
	handler = function(args)
		return change(function()
			adapter.SetLevel(args.level)
			adapter.RecordStageLevel(nil, args.level)
			if args.campaign_rewards then
				return { campaign = adapter.SetCampaignProgress(args.level), points = adapter.GetPointBudget() }
			end
			return { points = adapter.GetPointBudget() }
		end)
	end,
})

register({
	name = "show_tab",
	description = "Switch the tab shown in the Path of Building window, so the user can see what is being worked on.",
	inputSchema = schema.input({
		tab = schema.string("Tab to show.", { "tree", "skills", "items", "calcs", "config", "notes", "party", "import", "compare" }),
	}, { "tab" }),
	handler = function(args)
		adapter.ShowTab(args.tab)
		return { showing = adapter.GetShownTab() }
	end,
})

register({
	name = "undo",
	description = "Undo the last edit in one area of the build, like Ctrl+Z on that tab. Set redo to redo instead.",
	inputSchema = schema.input({
		area = schema.string("Which tab's history to step through.", { "tree", "skills", "items", "config" }),
		redo = schema.boolean("Redo instead of undo."),
	}, { "area" }),
	handler = function(args)
		return change(function()
			adapter.Undo(args.area, args.redo)
		end)
	end,
})

register({
	name = "get_notes",
	description = "Read the build's Notes tab.",
	inputSchema = schema.input({ }),
	readOnly = true,
	handler = function(args)
		return { notes = adapter.GetPlainNotes() }
	end,
})

register({
	name = "set_notes",
	description = "Replace the text of the build's Notes tab. Set append to add to the end instead. Lines the loadout tools keep in the notes ('Respec stage:' and 'Stage level:') are carried over to the end of the new text. The notes are the written guide that travels with the build: get_build_guide lists the sections they should have (what the build needs and when, stage-by-stage priorities, ascendancy order and timing, gear priorities, upgrade order, search strings, the move to endgame).",
	inputSchema = schema.input({
		notes = schema.string("The notes text."),
		append = schema.boolean("Add to the end of the existing notes instead of replacing them."),
		format = schema.boolean("Lay the notes out for the Notes tab, which has no word wrap: colour and set apart headings (a line starting with '#', '##' for a smaller heading, or a short line in capitals) and wrap long lines. Default true."),
	}, { "notes" }),
	handler = function(args)
		local text = tostring(args.notes or "")
		if args.append then
			local existing = adapter.GetNotes()
			text = existing .. ((existing ~= "" and not existing:match("\n$")) and "\n" or "") .. text
		end
		if args.format ~= false then
			text = adapter.FormatNotes(text)
		end
		local written, marksKept = adapter.SetNotesKeepingMarks(text)
		return { length = #written, stageLinesKept = marksKept > 0 and marksKept or nil }
	end,
})
