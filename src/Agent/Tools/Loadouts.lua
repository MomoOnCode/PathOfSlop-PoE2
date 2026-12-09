-- Path of Building agent fork
--
-- Tools: loadouts, used as progression stages (Act 1, Act 3, early maps, endgame).
-- A loadout is a tree, item set, skill set and config set that share one name.
--
-- Progression rule: each stage's tree should contain the previous stage's tree, or the player
-- pays to refund points. A stage where that is intended is marked as a respec stage, recorded as
-- a line in the build notes:   Respec stage: <loadout name> | <reason>
--
local api = ...
local register, adapter, schema, change = api.register, api.adapter, api.schema, api.change

local RESPEC_PREFIX = "Respec stage: "

--- Respec stages recorded in the notes, as name -> reason.
local function readRespecStages()
	local stages = { }
	for line in (adapter.GetNotes() .. "\n"):gmatch("(.-)\r?\n") do
		if line:sub(1, #RESPEC_PREFIX) == RESPEC_PREFIX then
			local name, reason = line:sub(#RESPEC_PREFIX + 1):match("^(.-)%s*|%s*(.*)$")
			if name then
				stages[name] = reason
			end
		end
	end
	return stages
end

--- Rewrites the respec line for one loadout. A nil reason removes it; newName renames it.
local function writeRespecStage(name, reason, newName)
	local kept = { }
	local oldReason
	for line in (adapter.GetNotes() .. "\n"):gmatch("(.-)\r?\n") do
		local lineName = line:sub(1, #RESPEC_PREFIX) == RESPEC_PREFIX and line:sub(#RESPEC_PREFIX + 1):match("^(.-)%s*|")
		if lineName == name then
			oldReason = line:match("|%s*(.*)$")
		else
			kept[#kept + 1] = line
		end
	end
	while kept[#kept] == "" do
		kept[#kept] = nil
	end
	if newName then
		reason = oldReason
		name = newName
	end
	if reason then
		kept[#kept + 1] = RESPEC_PREFIX .. name .. " | " .. reason
	end
	adapter.SetNotes(table.concat(kept, "\n"))
end

--- Checks every stage against the one before it, in loadout order.
local function checkProgression()
	local loadouts = adapter.ListLoadouts()
	local respecStages = readRespecStages()
	local stages = { }
	local problems = 0
	for index, loadout in ipairs(loadouts) do
		local stage = { name = loadout.name, passivePointsUsed = loadout.passivePointsUsed }
		if index > 1 then
			local previous = loadouts[index - 1].name
			local missing = adapter.CompareLoadoutTrees(previous, loadout.name)
			stage.previous = previous
			if respecStages[loadout.name] then
				stage.respecStage = true
				stage.respecReason = respecStages[loadout.name]
				stage.nodesRefunded = #missing
			elseif #missing > 0 then
				stage.missingFromPrevious = missing
				problems = problems + 1
			end
		end
		stages[index] = stage
	end
	return {
		ok = problems == 0,
		summary = problems == 0 and "Every stage's tree contains the previous stage's tree, apart from marked respec stages."
			or (problems .. " stage(s) drop nodes that the previous stage had, which costs respec points. Re-allocate them, or mark the stage with mark_respec_stage."),
		stages = stages,
	}
end

register({
	name = "list_loadouts",
	description = "List the build's loadouts in order, with the active one marked. Loadouts are used as progression stages.",
	inputSchema = schema.input({ }),
	readOnly = true,
	handler = function(args)
		local loadouts = adapter.ListLoadouts()
		local respecStages = readRespecStages()
		for _, loadout in ipairs(loadouts) do
			if respecStages[loadout.name] then
				loadout.respecStage = true
				loadout.respecReason = respecStages[loadout.name]
			end
		end
		return { loadouts = loadouts }
	end,
})

register({
	name = "create_loadout",
	description = "Create a loadout (tree, items, skills and config under one name) and make it active. By default it starts as a copy of the active loadout, which is what a next progression stage needs. Use copy_from to copy another loadout, or empty=true for a blank one.",
	inputSchema = schema.input({
		name = schema.string("Name of the new loadout, e.g. 'Act 3' or 'Early maps'."),
		copy_from = schema.string("Loadout to copy. Default is the active loadout."),
		empty = schema.boolean("Start with an empty tree and empty item, skill and config sets."),
		respec_reason = schema.string("Mark this stage as a planned respec, with the reason. Its tree may then drop nodes from the previous stage."),
	}, { "name" }),
	handler = function(args)
		return change(function()
			local source = not args.empty and (args.copy_from or adapter.GetActiveLoadoutName()) or nil
			adapter.CreateLoadout(args.name, source)
			if type(args.respec_reason) == "string" and args.respec_reason ~= "" then
				writeRespecStage(adapter.GetActiveLoadoutName(), args.respec_reason)
			end
			return { active = adapter.GetActiveLoadoutName(), copiedFrom = source, loadouts = adapter.ListLoadouts() }
		end)
	end,
})

register({
	name = "set_active_loadout",
	description = "Switch the window to another loadout. Edits then apply to that loadout's tree, items, skills and config.",
	inputSchema = schema.input({ name = schema.string("Loadout name.") }, { "name" }),
	handler = function(args)
		return change(function()
			adapter.SetActiveLoadout(args.name)
			return { active = adapter.GetActiveLoadoutName() }
		end)
	end,
})

register({
	name = "rename_loadout",
	description = "Rename a loadout.",
	inputSchema = schema.input({
		name = schema.string("Current name."),
		new_name = schema.string("New name."),
	}, { "name", "new_name" }),
	handler = function(args)
		local newName = adapter.RenameLoadout(args.name, args.new_name)
		writeRespecStage(args.name, nil, newName)
		return { loadouts = adapter.ListLoadouts() }
	end,
})

register({
	name = "delete_loadout",
	description = "Delete a loadout with its tree, item set, skill set and config set. Needs confirm=true.",
	inputSchema = schema.input({
		name = schema.string("Loadout name."),
		confirm = schema.boolean("Must be true."),
	}, { "name", "confirm" }),
	handler = function(args)
		if args.confirm ~= true then
			error("delete_loadout removes the loadout's tree, items, skills and config. Pass confirm=true to do it", 0)
		end
		return change(function()
			local nowActive = adapter.DeleteLoadout(args.name)
			writeRespecStage(args.name, nil)
			return { active = nowActive, loadouts = adapter.ListLoadouts() }
		end)
	end,
})

register({
	name = "mark_respec_stage",
	description = "Mark a loadout as a planned respec stage, so its tree may drop nodes from the previous stage. The reason is recorded in the build notes. Omit reason to remove the mark.",
	inputSchema = schema.input({
		name = schema.string("Loadout name."),
		reason = schema.string("Why the respec happens here, e.g. 'Archon unlocks and the uniques are ready'."),
	}, { "name" }),
	handler = function(args)
		local found = false
		for _, loadout in ipairs(adapter.ListLoadouts()) do
			found = found or loadout.name == args.name
		end
		if not found then
			error("No loadout named '" .. tostring(args.name) .. "'", 0)
		end
		writeRespecStage(args.name, type(args.reason) == "string" and args.reason ~= "" and args.reason or nil)
		return checkProgression()
	end,
})

register({
	name = "check_progression",
	description = "Check the loadouts as leveling stages, in order: each stage's tree should contain the previous stage's tree, otherwise the player pays to refund points. Lists the nodes each stage drops. Stages marked as respec stages are allowed to drop nodes.",
	inputSchema = schema.input({ }),
	readOnly = true,
	handler = function(args)
		return checkProgression()
	end,
})

register({
	name = "get_progression_stages",
	description = "The campaign timeline from Path of Building's data: for each act, the zone levels at which its permanent quest rewards are found and what each gives (spirit, resistances, life, weapon set passive points, choices), plus the elemental resistance penalty setting for each act. Use it to decide what level each leveling stage is, what the character has by then, and which rewards the notes should tell the player not to skip. It does not say when ascendancy trials happen; look that up for the current patch.",
	inputSchema = schema.input({ }),
	readOnly = true,
	handler = function(args)
		return adapter.GetProgressionStages()
	end,
})
