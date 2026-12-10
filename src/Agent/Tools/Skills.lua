-- Path of Building agent fork
--
-- Tools: skill groups and gems.
--
local api = ...
local register, adapter, schema, change, object = api.register, api.adapter, api.schema, api.change, api.object

local groupParam = { type = { "integer", "string" }, description = "Skill group: its number from list_skills, or its label or the name of a skill in it. Numbers shift when an item that grants a skill is equipped or removed, so prefer the name after item changes." }

local gemSchema = object({
	type = "object",
	properties = object({
		name = schema.string("Gem name, e.g. Falling Thunder."),
		level = schema.integer("Gem level. Default is the gem's normal maximum."),
		quality = schema.integer("Gem quality. Default 0."),
		enabled = schema.boolean("Default true."),
		count = schema.integer("How many copies of the skill. Default 1."),
	}),
	required = { "name" },
})

register({
	name = "list_skills",
	description = "List the skill groups of the active skill set, with their gems and which one is the main skill.",
	inputSchema = schema.input({ }),
	readOnly = true,
	handler = function(args)
		return { groups = adapter.ListSkillGroups() }
	end,
})

register({
	name = "search_gems",
	description = "Find skill and support gems whose name, type or tags contain every word of the query.",
	inputSchema = schema.input({
		query = schema.string("Words to look for, e.g. 'chaos' or 'slam'."),
		support = schema.boolean("true for support gems only, false for skill gems only."),
		limit = schema.integer("Most results to return. Default 25."),
		offset = schema.integer("Skip this many results, to read the next page when total is larger than what came back."),
	}),
	readOnly = true,
	handler = function(args)
		local gems, total = adapter.SearchGems(args.query, { support = args.support, limit = args.limit, offset = args.offset })
		return { total = total, gems = gems }
	end,
})

register({
	name = "add_skill_group",
	description = "Add a skill group: a skill gem and the support gems linked to it.",
	inputSchema = schema.input({
		gems = schema.list("The gems, skill first then supports.", gemSchema),
		label = schema.string("Optional label for the group."),
		main = schema.boolean("Make this the main skill."),
	}, { "gems" }),
	handler = function(args)
		return change(function()
			return { group = adapter.AddSkillGroup(args.gems, { label = args.label, main = args.main }) }
		end)
	end,
})

register({
	name = "remove_skill_group",
	description = "Remove a skill group. Later groups move up one number.",
	inputSchema = schema.input({ group = groupParam }, { "group" }),
	handler = function(args)
		return change(function()
			adapter.RemoveSkillGroup(args.group)
			return { groups = adapter.ListSkillGroups() }
		end)
	end,
})

register({
	name = "set_gem",
	description = "Add, change or remove one gem in a skill group. Omit gem to add a new gem at the end; give gem to change that gem's name, level, quality, enabled state or count; set remove to delete it.",
	inputSchema = schema.input({
		group = groupParam,
		gem = schema.integer("Gem position in the group. Omit to add a gem."),
		name = schema.string("Gem name. Required when adding; replaces the gem when changing."),
		level = schema.integer("Gem level."),
		quality = schema.integer("Gem quality."),
		enabled = schema.boolean("Whether the gem is enabled."),
		count = schema.integer("How many copies of the skill."),
		remove = schema.boolean("Remove this gem."),
	}, { "group" }),
	handler = function(args)
		return change(function()
			return { group = adapter.SetGem(args.group, args.gem, args) }
		end)
	end,
})

register({
	name = "set_skill_group",
	description = "Change a skill group: its label, whether it is enabled, which weapon set it is used with, and whether it counts toward Full DPS (and how many times). A skill bound to weapon set 1 or 2 is always calculated with that set's weapons and that set's passive points, whichever set is in hand. Full DPS should include only skills that really are used together.",
	inputSchema = schema.input({
		group = groupParam,
		label = schema.string("New label."),
		enabled = schema.boolean("Whether the group is enabled."),
		include_in_full_dps = schema.boolean("Whether the group counts toward Full DPS."),
		weapon_set = schema.string("Weapon set the skill is used with.", { "1", "2", "both" }),
		count = schema.number("How many times the group counts toward Full DPS. Default 1."),
	}, { "group" }),
	handler = function(args)
		return change(function()
			args.includeInFullDPS = args.include_in_full_dps
			args.weaponSet = args.weapon_set
			return { group = adapter.SetSkillGroup(args.group, args) }
		end)
	end,
})

register({
	name = "set_main_skill",
	description = "Choose which skill group the sidebar and calculations are about. The choice is remembered for the active loadout and restored when you switch back to it. To read another skill's numbers without changing the main skill, use get_skill_stats.",
	inputSchema = schema.input({
		group = groupParam,
		active_skill = schema.integer("Which active skill inside the group, when it has more than one. Default keeps the current choice."),
	}, { "group" }),
	handler = function(args)
		return change(function()
			adapter.SetMainSkill(args.group, args.active_skill)
			adapter.RecordStageSkill()
			return { mainSkill = adapter.GetBuildSummary().mainSkill }
		end)
	end,
})

register({
	name = "get_gem",
	description = "Everything Path of Building knows about one gem, as its tooltip shows it: level and attribute requirements, cost, cooldown or reservation, and its stat lines at a given level. Use it before choosing a skill or support, since search_gems only gives a one-line description.",
	inputSchema = schema.input({
		name = schema.string("Gem name, from search_gems."),
		level = schema.integer("Gem level to show. Default is the level PoB would give a new gem."),
		quality = schema.integer("Gem quality. Default 0."),
	}, { "name" }),
	readOnly = true,
	handler = function(args)
		return adapter.GetGem(args.name, args.level, args.quality)
	end,
})

register({
	name = "get_skill_options",
	description = "Show the choices each active skill in a group offers, as the dropdowns under the main skill do: which version of the skill is measured (for skills with several, e.g. the hit and a later explosion), which part, how many stages, how many mines, and which minion. Also shows the group's weapon set. Check this for any skill whose damage looks wrong: the number may be for the wrong part or one stage.",
	inputSchema = schema.input({ group = groupParam }, { "group" }),
	readOnly = true,
	handler = function(args)
		return adapter.GetSkillOptions(args.group)
	end,
})

register({
	name = "set_skill_options",
	description = "Set the choices for one active skill in a group: version, part, stage count, mine count or minion. Give names or positions as get_skill_options lists them. Stages must be what the player can really keep up, not the maximum.",
	inputSchema = schema.input({
		group = groupParam,
		active_skill = schema.integer("Which active skill in the group. Default is the selected one."),
		version = { type = { "string", "integer" }, description = "Which version (stat set) of the skill to measure." },
		part = { type = { "string", "integer" }, description = "Which part of the skill to measure." },
		stages = schema.integer("Number of stages."),
		mine_count = schema.integer("Number of active mines."),
		minion = schema.string("Minion name or id."),
	}, { "group" }),
	handler = function(args)
		return change(function()
			adapter.SetSkillOptions(args.group, {
				activeSkill = args.active_skill, statSet = args.version, part = args.part,
				stages = args.stages, mineCount = args.mine_count, minion = args.minion,
			})
			return adapter.GetSkillOptions(args.group)
		end)
	end,
})

register({
	name = "get_skill_stats",
	description = "The numbers of one skill group (damage per second, damage per use, speed, crit, costs), worked out as if it were the main skill, without changing which skill is the main one. Use it to check a second skill, a skill on the other weapon set, or each skill in turn.",
	inputSchema = schema.input({ group = groupParam }, { "group" }),
	readOnly = true,
	handler = function(args)
		return adapter.GetGroupStats(args.group)
	end,
})

register({
	name = "fit_gem_levels",
	description = "Set every skill gem in the active loadout to the highest gem level a character of the build's level can use (20 at most). Use it after copying a loadout to an earlier stage, or after raising a stage's level. Item-granted skills are left alone.",
	inputSchema = schema.input({ level = schema.integer("Character level to fit to. Default is the build's current level.") }),
	handler = function(args)
		return change(function()
			return adapter.FitGemLevels(args.level)
		end)
	end,
})

register({
	name = "search_everything",
	description = "Find everything in the game data that mentions a word or phrase, in one call: unique items, skill gems and support gems (their whole effect text, including lines Path of Building cannot calculate), passives of the tree and of every ascendancy, modifiers items can roll, runes and soul cores, and configuration options. Use it to find what interacts with a mechanic: search the quantity itself ('Power', 'Glory', 'Presence', 'Cursed', 'per 25 Strength', 'Trigger', 'Remnant'). Every word must be in the same line, or in the thing's name, as a whole word ('Power' does not find 'powerful'; 'Curse' does not find 'Cursed', so try both forms). An ascendancy's name finds all of its passives. Each kind shows its first few matches and its total; ask for one kind with only and a larger limit to see the rest.",
	inputSchema = schema.input({
		query = schema.string("Word or words to look for, e.g. 'Power' or 'Presence double'."),
		only = schema.list("Kinds to search; default all.", schema.string(nil, { "uniques", "skillGems", "supportGems", "passives", "ascendancyPassives", "modifiers", "runes", "configOptions" })),
		limit = schema.integer("Most matches to show for each kind (default 12, at most 80)."),
		exclude = schema.string("Leave out lines containing this phrase, e.g. query 'Power' with exclude 'Power Charge'."),
	}, { "query" }),
	readOnly = true,
	handler = function(args)
		local result, totals, limit = adapter.SearchEverything(args.query, { only = args.only, limit = args.limit, exclude = args.exclude })
		local more = { }
		for kind, total in pairs(totals) do
			if total > limit then
				more[#more + 1] = kind .. " (" .. total .. ")"
			end
		end
		table.sort(more)
		return {
			query = args.query,
			totals = totals,
			matches = result,
			moreThanShown = #more > 0 and ("Only the first " .. limit .. " of each kind are shown. To see the rest of one: only = [kind] with a larger limit, or add a word. Cut short: " .. table.concat(more, ", ")) or nil,
		}
	end,
})
