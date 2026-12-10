-- Agent fork smoke test: calls every MCP tool once through the JSON-RPC handler.
-- Run it after each upstream pull; a failure here usually means a rename to fix in src/Agent/Adapter.lua.

local dkjson = require("dkjson")

describe("TestAgent", function()
	local agent
	local nextId = 0

	--- Sends one JSON-RPC request the way the HTTP server does, drawing frames while a tool waits.
	local function rpc(method, params)
		nextId = nextId + 1
		local status, body = agent:Handle("POST", "", dkjson.encode({ jsonrpc = "2.0", id = nextId, method = method, params = params }))
		local guard = 0
		while status == 0 do
			runCallback("OnFrame")
			status, body = agent:Handle("CONTINUE", "", body)
			guard = guard + 1
			assert(guard < 200, "tool call never finished")
		end
		assert.are.equals(200, status)
		local response = dkjson.decode(body)
		assert.is_nil(response.error, response.error and response.error.message)
		return response.result
	end

	--- Calls a tool and returns its result table; fails the test if the tool reports an error.
	local function call(name, args)
		local result = rpc("tools/call", { name = name, arguments = args or dkjson.decode("{}") })
		assert(not result.isError, name .. ": " .. tostring(result.content[1].text))
		return result.structuredContent
	end

	--- Calls a tool that is expected to refuse, and returns its error text.
	local function callExpectingError(name, args)
		local result = rpc("tools/call", { name = name, arguments = args })
		assert(result.isError, name .. " should have failed")
		return result.content[1].text
	end

	setup(function()
		agent = main.agent
		assert(agent, "the agent module did not load")
		agent.config.allowLua = false
		agent:Reload()
	end)

	before_each(function()
		newBuild()
	end)

	it("answers the MCP handshake and lists its tools", function()
		local init = rpc("initialize", { protocolVersion = "2025-06-18", clientInfo = { name = "spec" } })
		assert.are.equals("pob", init.serverInfo.name)
		local tools = rpc("tools/list").tools
		assert.is_true(#tools >= 40)
		for _, tool in ipairs(tools) do
			assert.are_not.equals("run_lua", tool.name)
			assert.are.equals("object", tool.inputSchema.type)
		end
	end)

	it("builds a character and reads it back", function()
		call("set_class", { class = "Monk" })
		call("set_ascendancy", { ascendancy = "Acolyte of Chayula" })
		local levelled = call("set_level", { level = 40 })
		assert.is_true(levelled.statChanges.Life.after > levelled.statChanges.Life.before)

		local summary = call("get_build_summary")
		assert.are.equals("Monk", summary.className)
		assert.are.equals("Acolyte of Chayula", summary.ascendancyName)
		assert.are.equals(40, summary.level)

		assert.is_true(#call("get_stats").sidebar > 0)
		assert.is_true(call("get_stats", { stats = { "Life" } }).stats.Life > 0)
		assert.is_not_nil(next(call("get_stats", { search = "spirit" }).stats))
		assert.is_true(#call("get_breakdown", { stat = "Life" }).sections > 0)
		assert.is_true(#call("get_calcs", { filter = "resist" }).sections > 0)
	end)

	it("edits the passive tree", function()
		call("set_class", { class = "Monk" })
		local found = call("search_nodes", { query = "chaos damage", type = "notable", limit = 5 })
		assert.is_true(found.total > 0)
		local target = found.nodes[1]

		local allocated = call("allocate_node", { node = target.id, attribute = "Dexterity" })
		assert.are.equals(target.pointsToReach, #allocated.allocated)
		assert.are.equals(target.pointsToReach, call("get_tree", { stats = true }).passivePointsUsed)

		local attributeNodes = call("search_nodes", { type = "attribute", allocated = true, limit = 1 }).nodes
		if attributeNodes[1] then
			assert.are.equals("Intelligence", call("set_node_attribute", { node = attributeNodes[1].id, attribute = "Intelligence" }).attribute)
		end

		call("deallocate_node", { node = target.id })
		call("undo", { area = "tree" })
		call("undo", { area = "tree", redo = true })
		callExpectingError("reset_tree", { confirm = false })
		assert.are.equals(0, call("reset_tree", { confirm = true }).passivePointsUsed)
	end)

	it("edits skills", function()
		assert.is_true(call("search_gems", { query = "falling thunder" }).total >= 1)
		callExpectingError("add_skill_group", { gems = { "No Such Gem" } })
		local added = call("add_skill_group", { gems = { { name = "Falling Thunder", level = 10 } }, main = true })
		local group = added.group.index
		assert.are.equals(10, added.group.gems[1].level)

		local support = call("search_gems", { query = "", support = true, limit = 1 }).gems[1]
		assert.are.equals(2, #call("set_gem", { group = group, name = support.name }).group.gems)
		assert.are.equals(12, call("set_gem", { group = group, gem = 1, level = 12 }).group.gems[1].level)
		assert.are.equals(1, #call("set_gem", { group = group, gem = 2, remove = true }).group.gems)
		assert.are.equals("Slam", call("set_skill_group", { group = group, label = "Slam" }).group.label)
		call("set_main_skill", { group = group })
		assert.is_true(call("list_skills").groups[group].isMainSkill)
		call("remove_skill_group", { group = group })
	end)

	it("edits items and reports unsupported mods", function()
		local added = call("add_item", { text = "Rarity: RARE\nStorm Pole\nGothic Quarterstaff\n+50 to Dexterity\nThis line is nonsense for testing" })
		assert.are.equals("Weapon 1", added.item.slot)
		assert.are.equals(50, added.statChanges.Dex.after - added.statChanges.Dex.before)

		local unsupported = call("list_unsupported_mods")
		assert.are.equals(1, unsupported.count)
		assert.are.equals("This line is nonsense for testing", unsupported.mods[1].line)

		local id = added.item.id
		assert.is_true(#call("get_item", { item = id }).mods >= 2)
		call("unequip_slot", { slot = "Weapon 1" })
		assert.are.equals(1, #call("list_items", { mods = true }).unequipped)
		call("equip_item", { item = id })
		call("delete_item", { item = id })

		local uniques = call("search_uniques", { query = "", type = "Helmet", limit = 1 })
		assert.is_true(uniques.total > 0)
		assert.are.equals("Helmet", call("add_item", { unique = uniques.uniques[1].name }).item.slot)
	end)

	it("edits configuration and notes", function()
		assert.is_true(call("list_config_options").count > 0)
		assert.are.equals(1, call("list_config_options", { filter = "enemy level" }).count)
		assert.are.equals(70, call("set_config_option", { option = "enemyLevel", value = 70 }).value)
		callExpectingError("set_config_option", { option = "noSuchOption", value = 1 })

		local custom = call("set_custom_modifiers", { text = "+100 to maximum Life" })
		assert.is_true(custom.statChanges.Life.after - custom.statChanges.Life.before >= 100)
		assert.are.equals("+100 to maximum Life", call("get_custom_modifiers").groups[1].text)

		call("set_notes", { notes = "first" })
		call("set_notes", { notes = "second", append = true })
		assert.are.equals("first\nsecond", call("get_notes").notes)
		assert.are.equals("config", call("show_tab", { tab = "config" }).showing)
	end)

	it("manages loadouts as progression stages", function()
		call("set_class", { class = "Monk" })
		local node = call("search_nodes", { query = "", type = "notable", limit = 1 }).nodes[1]
		call("allocate_node", { node = node.id })

		assert.are.equals("Act 3", call("create_loadout", { name = "Act 3" }).active)
		assert.is_true(call("check_progression").ok)

		call("create_loadout", { name = "Maps" })
		call("deallocate_node", { node = node.id })
		local check = call("check_progression")
		assert.is_false(check.ok)
		assert.is_true(#check.stages[3].missingFromPrevious > 0)

		assert.is_true(call("mark_respec_stage", { name = "Maps", reason = "Archon unlocks" }).ok)
		call("rename_loadout", { name = "Maps", new_name = "Endgame" })
		local loadouts = call("list_loadouts").loadouts
		assert.are.equals("Endgame", loadouts[3].name)
		assert.is_true(loadouts[3].respecStage)

		assert.are.equals("Default", call("set_active_loadout", { name = "Default" }).active)
		callExpectingError("delete_loadout", { name = "Endgame", confirm = false })
		assert.are.equals(2, #call("delete_loadout", { name = "Endgame", confirm = true }).loadouts)
	end)

	it("manages trees, item sets, skill sets and config sets on their own", function()
		for _, kind in ipairs({ "tree", "items", "skills", "config" }) do
			assert.are.equals("Second", call("create_set", { kind = kind, name = "Second" })[kind].active)
			assert.are.equals("Third", call("create_set", { kind = kind, name = "Third", empty = true })[kind].active)
			assert.are.equals("Default", call("set_active_set", { kind = kind, name = "Default" })[kind].active)
			assert.are.equals("Renamed", call("rename_set", { kind = kind, name = "Third", new_name = "Renamed" })[kind].names[3])
			callExpectingError("create_set", { kind = kind, name = "Second" })
			callExpectingError("delete_set", { kind = kind, name = "Second", confirm = false })
			assert.are.equals(2, #call("delete_set", { kind = kind, name = "Second", confirm = true })[kind].names)
			assert.are.equals("Renamed", call("delete_set", { kind = kind, name = "Default", confirm = true })[kind].active)
		end
		local sets = call("list_sets")
		assert.are.equals(1, #sets.tree.names)
		assert.are.equals(1, #sets.items.names)
	end)

	it("answers what-if questions without changing the build", function()
		call("set_custom_modifiers", { text = "" })
		local before = call("get_tree").pointCounts or call("get_build_summary")
		local ranked = call("rank_nodes", { stat = "Life", max_distance = 2, limit = 5 })
		assert.is_true(ranked.nodesChecked > 0)
		local nearest = call("search_nodes", { query = "", limit = 1 })
		local preview = call("preview_change", { empty_slot = "Helmet" })
		assert.is_table(preview.statChanges)
		callExpectingError("preview_change", { })
		assert.is_true(#call("list_rank_stats").stats > 10)
		assert.are.same(before, call("get_tree").pointCounts or call("get_build_summary"))
	end)

	it("checks the build and returns the guide", function()
		local check = call("check_build")
		assert.is_table(check.problems)
		assert.is_number(check.resistances.fire.cap)
		assert.is_number(check.points.passivePointsAvailable)
		assert.is_truthy(call("get_build_guide").guide:find("check_build", 1, true))
	end)

	it("handles runes, anoints, jewel sockets and affixes", function()
		local ring = call("search_affixes", { base = "Sapphire Ring", query = "resistance" })
		assert.is_true(#ring.modifiers > 0)
		callExpectingError("search_affixes", { base = "No Such Base" })
		assert.is_table(call("list_jewel_sockets").sockets)
		local added = call("add_item", { text = "Rarity: Rare\nTest Plate\nFur Plate\n+50 to maximum Life" }).item
		local socketed = call("set_runes", { item = added.id, sockets = 2 })
		assert.are.equals(2, socketed.sockets)
		local choices = call("list_runes", { item = added.id }).choices
		assert.is_true(#choices > 0)
		assert.are.equals(choices[1].name, call("set_runes", { item = added.id, runes = { choices[1].name } }).runes[1])
		callExpectingError("set_runes", { item = added.id, runes = { "Not A Rune" } })
		assert.is_table(call("rank_runes", { item = added.id, stat = "Life", socket = 2 }).runes)
	end)

	it("looks up item bases and gem details", function()
		assert.is_true(#call("search_bases").types > 5)
		local helmets = call("search_bases", { type = "Helmet", max_level = 30, limit = 5 })
		assert.is_true(helmets.total > 5)
		assert.are.equals(5, #helmets.bases)
		assert.is_true(helmets.bases[1].level <= 30)
		local nextPage = call("search_bases", { type = "Helmet", max_level = 30, limit = 5, offset = 5 })
		assert.are_not.equals(helmets.bases[1].name, nextPage.bases[1].name)
		local gems = call("search_gems", { query = "", support = false, limit = 1 })
		assert.is_true(#call("get_gem", { name = gems.gems[1].name }).text > 2)
		callExpectingError("get_gem", { name = "No Such Gem" })
	end)

	it("returns the campaign timeline", function()
		local timeline = call("get_progression_stages")
		assert.is_true(#timeline.stages >= 3)
		assert.is_true(#timeline.stages[1].rewards > 0)
		assert.is_true(#timeline.resistancePenaltySettings > 3)
	end)

	it("handles weapon sets and skill options", function()
		local sets = call("get_weapon_sets")
		assert.are.equals(1, sets.active)
		assert.are.equals(2, call("set_active_weapon_set", { weapon_set = 2 }).active)
		call("set_active_weapon_set", { weapon_set = 1 })
		callExpectingError("set_active_weapon_set", { weapon_set = 3 })
		call("add_skill_group", { gems = { { name = "Falling Thunder", level = 10 } } })
		local groups = call("list_skills").groups
		if #groups > 0 then
			assert.are.equals("Set 2", call("set_skill_group", { group = 1, weapon_set = "2" }).group.weaponSet)
			call("set_skill_group", { group = 1, weapon_set = "both" })
			local options = call("get_skill_options", { group = 1 }).activeSkills[1]
			assert.is_table(options)
			if options.statSets then
				local last = #options.statSets
				local changed = call("set_skill_options", { group = 1, version = options.statSets[last] })
				assert.are.equals(last, changed.activeSkills[1].statSet)
			end
			callExpectingError("set_skill_options", { group = 1, part = "No Such Part" })
		end
	end)

	it("keeps stage levels, rewards and order", function()
		call("new_build")
		call("set_class", { class = "Monk" })
		call("set_level", { level = 90 })
		local created = call("create_loadout", { name = "Act 1", level = 12 })
		assert.are.equals(12, created.level)
		assert.is_true(created.campaign.notYet > 0)
		assert.is_true(created.points.passivePointsAvailable < 12 + 24)
		assert.are.equals(90, call("set_active_loadout", { name = "Default" }).level)
		assert.are.equals(12, call("set_active_loadout", { name = "Act 1" }).level)
		call("create_loadout", { name = "Act 2", level = 25, respec_reason = "test" })
		call("set_notes", { notes = "A fresh guide" })
		local loadouts = call("list_loadouts").loadouts
		assert.are.equals(25, loadouts[3].level)
		assert.is_true(loadouts[3].respecStage)
		local moved = call("move_loadout", { name = "Act 2", position = 1 }).loadouts
		assert.are.equals("Act 2", moved[1].name)
		assert.are.equals(25, call("set_active_loadout", { name = "Act 2" }).level)
		local everything = call("set_campaign_progress", { level = 100 })
		assert.are.equals(0, #everything.notYet)
		callExpectingError("deallocate_node", { node = "No Such Node", dry_run = true })
	end)

	it("rejects unknown arguments and follows a later tree", function()
		callExpectingError("list_config_options", { search = "resist" })
		call("new_build", { force = true })
		call("set_class", { class = "Monk" })
		call("set_level", { level = 20 })
		local near = call("search_nodes", { query = "", type = "notable", limit = 40 }).nodes
		local target
		for _, node in ipairs(near) do
			if not node.allocated and node.reachable and (node.pointsToReach or 0) >= 3 and (node.pointsToReach or 0) <= 6 then
				target = node
				break
			end
		end
		assert.is_table(target)
		local over = call("create_loadout", { name = "Later", level = 30 })
		assert.is_table(over.assumptions)
		local allocated = call("allocate_node", { node = tostring(target.id) })
		assert.are.equals(target.pointsToReach, #allocated.allocated)
		call("set_active_loadout", { name = "Default" })
		local followed = call("allocate_node", { node = tostring(target.id), within_loadout = "Later" })
		assert.are.equals(target.pointsToReach, #followed.allocated)
		assert.is_true(call("check_progression").ok)
		call("set_level", { level = 2 })
		assert.is_string(call("allocate_node", { node = tostring(call("search_nodes", { query = "", allocated = false, limit = 5 }).nodes[1].id) }).overspent)
	end)

	it("keeps shared items apart and sets a stage in one call", function()
		call("new_build", { force = true })
		call("set_class", { class = "Monk" })
		local item = call("add_item", { text = "Rarity: Rare\nTest Shell\nSilk Robe\n+20 to maximum Energy Shield" }).item
		local stage = call("create_loadout", { name = "Later", level = 40, enemy = "Boss", resistance_penalty = -20 })
		assert.are.equals("Boss", stage.assumptions.enemy)
		local runed = call("set_runes", { item = item.id, sockets = 1 })
		assert.is_table(runed.copiedBecauseSharedWith)
		assert.are_not.equals(item.id, runed.id)
		callExpectingError("list_runes", { item = item.id, socket = 1 })
		callExpectingError("set_runes", { item = runed.id, sockets = 99 })
		assert.is_table(call("check_build").mana)
	end)

	it("copies a tree from a later stage and compares stages", function()
		call("new_build", { force = true })
		call("set_class", { class = "Monk" })
		call("set_level", { level = 40 })
		local targets = { }
		for _, node in ipairs(call("search_nodes", { query = "", type = "notable", limit = 40 }).nodes) do
			if node.reachable and (node.pointsToReach or 0) >= 2 and (node.pointsToReach or 0) <= 6 and #targets < 3 then
				targets[#targets + 1] = tostring(node.id)
			end
		end
		local batch = call("allocate_nodes", { nodes = targets })
		assert.is_true(#batch.done >= 1)
		local laterUsed = batch.passivePointsUsed
		call("create_loadout", { name = "Early", level = 5, position = 1 })
		call("reset_tree", { confirm = true })
		local copied = call("copy_tree_from_loadout", { loadout = "Default", first = { targets[1] } })
		assert.is_true(copied.pointsSpent <= copied.points.passivePointsAvailable)
		assert.is_true(copied.points.passivePointsUsed <= laterUsed)
		assert.is_true(call("check_progression").ok)
		local compared = call("compare_loadouts", { a = "Early", b = "Default" })
		assert.are.equals("Early", compared.active)
		assert.is_table(compared.differences)
		assert.is_table(call("list_config_options", { in_force = true }).options)
		call("add_skill_group", { gems = { { name = "Falling Thunder", level = 5 } } })
		assert.is_table(call("get_skill_options", { group = "Falling Thunder" }).activeSkills)
		assert.is_true(call("get_skill_stats", { group = "Falling Thunder" }).group >= 1)
		local main = call("set_main_skill", { group = "Falling Thunder" })
		assert.are.equals("Falling Thunder", main.mainSkill)
		call("set_active_loadout", { name = "Default" })
		assert.are.equals("Falling Thunder", call("set_active_loadout", { name = "Early" }).mainSkill)
		local bad = call("add_item", { equip = false, text = "Rarity: Rare\nTest Loop\nSapphire Ring\nItem Level: 5\n+30% to Cold Resistance\n+999 to maximum Life\n40% increased Banana Yield\n+20 to Strength\n+20 to Dexterity\n+20 to Intelligence\n+30% to Fire Resistance\n+30% to Lightning Resistance" })
		assert.is_table(bad.warnings)
		assert.is_table(call("set_custom_modifiers", { text = "Bananas are 20% tastier\n+50 to maximum Life", title = "Test" }).warnings)
		assert.is_table(call("set_custom_modifiers", { title = "Test", remove = true }).groups)
		assert.is_table(call("list_config_options", { in_force = true }).options)
		local examples = call("get_interaction_examples")
		assert.is_true(#examples.moves > 0)
		assert.is_table(call("get_interaction_examples", { chain = examples.examples[1].name }).chain.links)
		local everything = call("search_everything", { query = "Power", limit = 5 })
		assert.is_table(everything.matches.uniques)
		assert.is_true((everything.totals.uniques or 0) > 0)
		assert.is_table(call("fit_gem_levels").changed)
		call("add_skill_group", { gems = { { name = "Ice Strike", level = 5 } } })
		assert.is_true(call("set_skill_group", { group = "Falling Thunder", label = "Thunder" }).group.isMainSkill)
		assert.is_table(call("remove_skill_group", { group = "Ice Strike" }))
		local items = call("add_items", { items = { { text = "Rarity: Rare\nTest Shell\nSilk Robe\n+20 to maximum Energy Shield" }, { text = "Rarity: Rare\nTest Band\nRuby Ring\n+20 to maximum Life" } } })
		assert.are.equals(2, #items.added)
	end)

	it("compares the open build with another build", function()
		call("set_class", { class = "Monk" })
		call("set_level", { level = 50 })
		local node = call("search_nodes", { query = "", type = "notable", limit = 1 }).nodes[1]
		call("allocate_node", { node = node.id })
		local other = build:SaveDB("code")
		newBuild()

		assert.are.equals("Monk", call("add_comparison", { source = other, label = "Other" }).added.className)
		assert.are.equals(1, #call("list_comparisons").comparisons)
		local comparison = call("get_comparison", { show = { "stats", "tree", "items", "skills" } })
		assert.is_true(#comparison.stats > 0)
		assert.are.equals(node.name, comparison.tree.onlyInComparedBuild.notablesAndKeystones[1].name)
		assert.is_table(comparison.items.equipped)
		call("show_comparison", { })
		assert.are.equals(0, #call("remove_comparison", { index = 1 }).comparisons)
		callExpectingError("add_comparison", { source = "<NotABuild></NotABuild>" })
	end)

	it("exports and loads builds", function()
		call("set_class", { class = "Monk" })
		call("set_level", { level = 33 })
		-- Compression is stubbed out in headless runs, so the code is empty here; load the XML instead
		assert.is_string(call("export_code").code)

		local reloaded = call("load_build", { source = build:SaveDB("code"), force = true })
		assert.are.equals("Monk", reloaded.className)
		assert.are.equals(33, reloaded.level)

		callExpectingError("load_build", { source = "<NotABuild></NotABuild>", force = true })
		callExpectingError("load_build", { source = "../outside", force = true })
		callExpectingError("save_build", { })
		assert.is_table(call("list_saved_builds").builds)
		assert.are.equals("Unnamed build", call("new_build", { force = true }).name)
	end)
end)
