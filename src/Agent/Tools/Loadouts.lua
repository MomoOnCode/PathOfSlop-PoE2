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
local defer = api.defer

local RESPEC_PREFIX = "Respec stage: "
local LEVEL_PREFIX = "Stage level: "

local function readRespecStages()
	return adapter.ReadStageMarks(RESPEC_PREFIX)
end

local function writeRespecStage(name, reason, newName)
	adapter.WriteStageMark(RESPEC_PREFIX, name, reason, newName)
end

--- Loadouts with the respec mark and the level each is built for.
local function listLoadouts()
	local loadouts = adapter.ListLoadouts()
	local respecStages = readRespecStages()
	local levels = adapter.ReadStageMarks(LEVEL_PREFIX)
	for index, loadout in ipairs(loadouts) do
		loadout.position = index
		loadout.level = tonumber(levels[loadout.name])
		if respecStages[loadout.name] then
			loadout.respecStage = true
			loadout.respecReason = respecStages[loadout.name]
		end
	end
	return loadouts
end

local stageParams = {
	enemy = schema.string("Enemy the stage's numbers are measured against: None, Boss, Pinnacle or Uber."),
	resistance_penalty = { type = { "integer", "string" }, description = "Resistance penalty for the stage, e.g. 0, -20, -60. get_progression_stages lists the settings." },
	choices = { type = "object", description = "Quest rewards that are a choice, as option name -> chosen value, using the names and values that set_campaign_progress lists under choices." },
}

--- Applies the enemy, resistance penalty and quest reward choices given for a stage.
local function applyStage(args)
	if args.enemy ~= nil then
		adapter.SetConfigOption("enemyIsBoss", args.enemy)
	end
	if args.resistance_penalty ~= nil then
		adapter.SetConfigOption("resistancePenalty", tonumber(args.resistance_penalty) or args.resistance_penalty)
	end
	if type(args.choices) == "table" then
		for option, value in pairs(args.choices) do
			adapter.SetConfigOption(option, value)
		end
	end
end

--- Checks every stage against the one before it, in loadout order.
local function checkProgression()
	local loadouts = adapter.ListLoadouts()
	local respecStages = readRespecStages()
	local stages = { }
	local problems = 0
	local overBudget = 0
	for index, loadout in ipairs(loadouts) do
		local stage = { name = loadout.name, level = adapter.GetStageLevel(loadout.name), passivePointsUsed = loadout.passivePointsUsed }
		if stage.level then
			stage.passivePointsAvailable = stage.level - 1 + adapter.QuestPointsAtLevel(stage.level)
			if stage.passivePointsUsed > stage.passivePointsAvailable then
				stage.overBudget = stage.passivePointsUsed - stage.passivePointsAvailable
				overBudget = overBudget + 1
			end
		end
		if index > 1 then
			local previous = loadouts[index - 1].name
			local missing = adapter.CompareLoadoutTrees(previous, loadout.name)
			stage.previous = previous
			if respecStages[loadout.name] then
				stage.respecStage = true
				stage.respecReason = respecStages[loadout.name]
				stage.nodesRefunded = #missing
			else
				local changedKind = adapter.CompareLoadoutNodeKinds(previous, loadout.name)
				if #missing > 0 then
					stage.missingFromPrevious = missing
				end
				if #changedKind > 0 then
					stage.changedKind = changedKind
				end
				if #missing > 0 or #changedKind > 0 then
					problems = problems + 1
				end
			end
		end
		stages[index] = stage
	end
	if overBudget > 0 then
		return {
			ok = false,
			summary = overBudget .. " stage(s) use more passive points than a character of that stage's level has (overBudget)." .. (problems > 0 and (" " .. problems .. " stage(s) also drop or change nodes the previous stage had.") or ""),
			stages = stages,
		}
	end
	return {
		ok = problems == 0,
		summary = problems == 0 and "Every stage's tree contains the previous stage's tree, apart from marked respec stages, and no stage is over its passive points."
			or (problems .. " stage(s) drop nodes that the previous stage had, or hold them as a different kind of point (ordinary against weapon set), which costs respec points. Fix the earlier or later tree, or mark the stage with mark_respec_stage."),
		stages = stages,
	}
end

register({
	name = "list_loadouts",
	description = "List the build's loadouts in order, with the active one marked. Loadouts are used as progression stages.",
	inputSchema = schema.input({ }),
	readOnly = true,
	handler = function(args)
		return { loadouts = listLoadouts() }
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
		level = schema.integer("Character level this stage is built for. Sets the level, remembers it for this loadout, and sets the campaign's permanent rewards to what a character of that level has collected."),
		position = schema.integer("Where to put it in the stage order (1 is first). Default is the end."),
		enemy = stageParams.enemy,
		resistance_penalty = stageParams.resistance_penalty,
		choices = stageParams.choices,
	}, { "name" }),
	handler = function(args)
		return change(function()
			local previous = adapter.GetActiveLoadoutName()
			if previous and not adapter.GetStageLevel(previous) then
				adapter.RecordStageLevel(previous, nil, true)
			end
			local source = not args.empty and (args.copy_from or previous) or nil
			adapter.CreateLoadout(args.name, source)
			local name = adapter.GetActiveLoadoutName()
			adapter.RecordStageSkill(previous)
			adapter.RecordStageSkill(name)
			if type(args.respec_reason) == "string" and args.respec_reason ~= "" then
				writeRespecStage(name, args.respec_reason)
			end
			if args.position then
				adapter.MoveLoadout(name, args.position)
			end
			local campaign
			if args.level then
				adapter.SetLevel(args.level)
				campaign = adapter.SetCampaignProgress(args.level)
			end
			applyStage(args)
			adapter.RecordStageLevel(name, args.level, true)
			if campaign then
				-- The full reward lists are long; set_campaign_progress shows them when wanted
				campaign.collected, campaign.notYet = #campaign.collected, #campaign.notYet
			end
			return { active = name, copiedFrom = source, level = adapter.GetStageLevel(name), campaign = campaign, assumptions = adapter.GetStageAssumptions(), points = adapter.GetPointBudget(), loadouts = listLoadouts() }
		end)
	end,
})

register({
	name = "set_active_loadout",
	description = "Switch the window to another loadout. Edits then apply to that loadout's tree, items, skills and config. The character level is set to the level remembered for that loadout, so the stats returned are for the right level; pass level to change it.",
	inputSchema = schema.input({
		name = schema.string("Loadout name."),
		level = schema.integer("Character level this stage is built for. Remembered for the loadout."),
	}, { "name" }),
	handler = function(args)
		return change(function()
			local previous = adapter.GetActiveLoadoutName()
			if previous and previous ~= args.name and not adapter.GetStageLevel(previous) then
				adapter.RecordStageLevel(previous, nil, true)
			end
			if previous and previous ~= args.name then
				adapter.RecordStageSkill(previous)
			end
			adapter.SetActiveLoadout(args.name)
			local mainSkill = adapter.RestoreStageSkill(args.name)
			local level = args.level or adapter.GetStageLevel(args.name)
			if level then
				adapter.SetLevel(level)
				adapter.RecordStageLevel(args.name, level, true)
			end
			return { active = adapter.GetActiveLoadoutName(), level = level, mainSkill = mainSkill, levelNote = not level and "No level is remembered for this loadout; the build's level was left as it was." or nil, points = adapter.GetPointBudget() }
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
		adapter.WriteStageMark(LEVEL_PREFIX, args.name, nil, newName)
		adapter.RenameStageSkill(args.name, newName)
		return { loadouts = listLoadouts() }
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
			adapter.WriteStageMark(LEVEL_PREFIX, args.name, nil)
			adapter.WriteStageMark("Stage main skill: ", args.name, nil)
			return { active = nowActive, loadouts = listLoadouts() }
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
	description = "The campaign timeline from Path of Building's data: for each act, the zone levels at which its permanent quest rewards are found and what each gives (spirit, resistances, life, passive points, weapon set passive points, choices), plus the elemental resistance penalty setting for each act. Use it to decide what level each leveling stage is, what the character has by then, and which rewards the notes should tell the player not to skip. It does not say when ascendancy trials happen; look that up for the current patch.",
	inputSchema = schema.input({ }),
	readOnly = true,
	handler = function(args)
		return adapter.GetProgressionStages()
	end,
})

register({
	name = "move_loadout",
	description = "Move a loadout to another place in the stage order (1 is first). check_progression walks the stages in this order, so use it to insert a stage between two others.",
	inputSchema = schema.input({
		name = schema.string("Loadout name."),
		position = schema.integer("New position, 1 is first."),
	}, { "name", "position" }),
	handler = function(args)
		adapter.MoveLoadout(args.name, args.position)
		return { loadouts = listLoadouts(), progression = checkProgression() }
	end,
})

register({
	name = "set_campaign_progress",
	description = "Set the campaign's permanent quest rewards (spirit, resistances, life and the like) in the active loadout's config to what a character of a given level has collected: rewards from zones at or below that level are turned on and later ones off. New builds start with every reward on, which overstates an early stage. Rewards that are a choice are listed; set them in the same call with choices, along with the stage's enemy and resistance_penalty. Quest passive points are not config options; check_build and the point budget count them by level.",
	inputSchema = schema.input({
		level = schema.integer("Character level. Default is the build's current level."),
		enemy = stageParams.enemy,
		resistance_penalty = stageParams.resistance_penalty,
		choices = stageParams.choices,
	}),
	handler = function(args)
		return change(function()
			adapter.SetCampaignProgress(args.level)
			applyStage(args)
			local result = adapter.SetCampaignProgress(args.level)
			result.assumptions = adapter.GetStageAssumptions()
			return result
		end)
	end,
})

register({
	name = "compare_loadouts",
	description = "Compare two loadouts of the open build: each one's stats at its own remembered level, side by side, with the difference (b minus a). Use it to show what a stage adds over the one before. The window flips through both loadouts and returns to the one that was active.",
	inputSchema = schema.input({
		a = schema.string("First loadout, usually the earlier stage."),
		b = schema.string("Second loadout."),
	}, { "a", "b" }),
	handler = function(args)
		local original, originalLevel = adapter.GetActiveLoadoutName(), adapter.GetPointBudget().level
		adapter.RecordStageSkill(original)
		local skills = { }
		local function switch(name)
			adapter.SetActiveLoadout(name)
			skills[name] = adapter.RestoreStageSkill(name) or adapter.GetBuildSummary().mainSkill
			local level = adapter.GetStageLevel(name)
			if level then
				adapter.SetLevel(level)
			end
			return level
		end
		local levelA = switch(args.a)
		return defer(2, function()
			adapter.EnsureCalculated()
			local statsA, rawA = adapter.SnapshotStats()
			local levelB = switch(args.b)
			return defer(2, function()
				adapter.EnsureCalculated()
				local statsB, rawB = adapter.SnapshotStats()
				adapter.SetActiveLoadout(original)
				adapter.RestoreStageSkill(original)
				adapter.SetLevel(originalLevel)
				local names, rows = { }, { }
				for name in pairs(statsA) do names[name] = true end
				for name in pairs(statsB) do names[name] = true end
				-- Headline numbers the sidebar may not be showing for this skill
				for _, name in ipairs({ "TotalDPS", "CombinedDPS", "AverageDamage", "FullDPS", "Speed", "Life", "Mana", "EnergyShield", "Armour", "Evasion", "Spirit",
					"PhysicalMaximumHitTaken", "FireMaximumHitTaken", "ColdMaximumHitTaken", "LightningMaximumHitTaken", "ChaosMaximumHitTaken",
					"FireResist", "ColdResist", "LightningResist", "ChaosResist", "ManaCost", "TotalEHP" }) do
					if rawA[name] or rawB[name] then names[name] = true end
				end
				for name in pairs(names) do
					-- A stat one sidebar hides is read from that stage's full output, not taken as 0
					local was = tonumber(statsA[name]) or tonumber(rawA[name]) or 0
					local is = tonumber(statsB[name]) or tonumber(rawB[name]) or 0
					if was ~= is then
						rows[#rows + 1] = { stat = name, a = math.floor(was * 100 + 0.5) / 100, b = math.floor(is * 100 + 0.5) / 100, difference = math.floor((is - was) * 100 + 0.5) / 100 }
					end
				end
				table.sort(rows, function(x, y) return x.stat < y.stat end)
				return defer(2, function()
					return { a = args.a, levelA = levelA, mainSkillA = skills[args.a], b = args.b, levelB = levelB, mainSkillB = skills[args.b], differences = rows, active = adapter.GetActiveLoadoutName() }
				end)
			end)
		end)
	end,
})
