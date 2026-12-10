-- Path of Building agent fork
--
-- Tools: items and equipment.
--
local api = ...
local register, adapter, schema, change = api.register, api.adapter, api.schema, api.change

local itemParam = schema.integer("Item id, from list_items.")
local slotParam = schema.string("Equipment slot, e.g. Helmet, Body Armour, Weapon 1, Ring 2, Amulet.")

register({
	name = "list_items",
	description = "List the build's items: what is equipped in each slot, and items in the build that are not equipped.",
	inputSchema = schema.input({ mods = schema.boolean("Include each item's modifier lines. Default false.") }),
	readOnly = true,
	handler = function(args)
		return adapter.ListItems(args.mods)
	end,
})

register({
	name = "get_item",
	description = "Read one item of the build in full: its modifiers and its item text.",
	inputSchema = schema.input({ item = itemParam }, { "item" }),
	readOnly = true,
	handler = function(args)
		return adapter.GetItem(args.item)
	end,
})

register({
	name = "search_uniques",
	description = "Find unique items in Path of Building's database whose name, type or modifier text contains every word of the query.",
	inputSchema = schema.input({
		query = schema.string("Words to look for, e.g. 'Vestige of Darkness' or 'chaos resistance'."),
		type = schema.string("Only this item type, e.g. Helmet, Ring, Quarterstaff."),
		limit = schema.integer("Most results to return. Default 15."),
	}),
	readOnly = true,
	handler = function(args)
		local uniques, total = adapter.SearchUniques(args.query, { type = args.type, limit = args.limit })
		return { total = total, uniques = uniques }
	end,
})

register({
	name = "add_item",
	description = "Add an item to the build and equip it. Every call adds a new item, so calling it twice with the same item leaves two copies in the list (delete_item removes one). Item text is taken as written: a base's implicit (shown by search_bases) is only there if you write its line, and quality is 0 unless the text has a 'Quality: N' line. For a rare, look up real base names with search_bases and real modifier ranges with search_affixes first. Give either item text (as copied from the game, the trade site or Path of Building) or the name of a unique from Path of Building's database.",
	inputSchema = schema.input({
		text = schema.string("Item text. First lines are rarity, name and base type, then the modifier lines."),
		unique = schema.string("Name of a unique item to take from Path of Building's database instead of text."),
		slot = slotParam,
		equip = schema.boolean("Equip the item. Default true. false only adds it to the build's item list."),
	}),
	handler = function(args)
		local text = args.text
		if type(args.unique) == "string" and args.unique ~= "" then
			text = adapter.GetUniqueText(args.unique)
		end
		if type(text) ~= "string" or not text:match("%S") then
			error("Give text or unique", 0)
		end
		return change(function()
			local item = adapter.AddItem(text, { slot = args.slot, equip = args.equip })
			local problems = adapter.ItemTextProblems(item.id)
			return { item = item, warnings = #problems > 0 and problems or nil }
		end)
	end,
})

register({
	name = "equip_item",
	description = "Equip an item that is already in the build, replacing whatever is in the slot.",
	inputSchema = schema.input({ item = itemParam, slot = slotParam }, { "item" }),
	handler = function(args)
		return change(function()
			return { slot = adapter.EquipItem(args.item, args.slot) }
		end)
	end,
})

register({
	name = "unequip_slot",
	description = "Empty an equipment slot. The item stays in the build's item list.",
	inputSchema = schema.input({ slot = slotParam }, { "slot" }),
	handler = function(args)
		return change(function()
			adapter.UnequipSlot(args.slot)
		end)
	end,
})

register({
	name = "delete_item",
	description = "Delete an item from the build entirely, unequipping it from every item set.",
	inputSchema = schema.input({ item = itemParam }, { "item" }),
	handler = function(args)
		return change(function()
			return { deleted = adapter.DeleteItem(args.item) }
		end)
	end,
})

register({
	name = "search_bases",
	description = "Find item base types: the base names a rare or magic item is written on. Filter with type (e.g. Body Armour, Helmet, Quarterstaff, or with its sub-type: 'Body Armour Evasion/Energy Shield') and by level requirement, to find what a character at a given stage can wear. Results are highest level first and show defences, weapon numbers, requirements and implicit. Call with no arguments to list the kinds.",
	inputSchema = schema.input({
		query = schema.string("Words in the base name, kind or implicit."),
		type = schema.string("Kind of item, as listed when called with no arguments."),
		max_level = schema.integer("Highest level requirement, i.e. the character's level at that stage."),
		min_level = schema.integer("Lowest level requirement."),
		limit = schema.integer("Most results to return. Default 25."),
		offset = schema.integer("Skip this many results, to read the next page."),
	}),
	readOnly = true,
	handler = function(args)
		if not args.query and not args.type and not args.max_level and not args.min_level then
			return { types = adapter.ListBaseTypes() }
		end
		local bases, total = adapter.SearchBases(args.query, { type = args.type, maxLevel = args.max_level, minLevel = args.min_level, limit = args.limit, offset = args.offset })
		return { total = total, bases = bases }
	end,
})

register({
	name = "get_weapon_sets",
	description = "Show the two weapon sets: the weapons in each (set 2 uses the slots Weapon 1 Swap and Weapon 2 Swap), the passive points given to each, which set is in hand, and which set each skill group is bound to. A character can carry two sets and the game swaps to the right one for each skill, so a build can use, say, a staff for one skill and a different weapon for another.",
	inputSchema = schema.input({ }),
	readOnly = true,
	handler = function(args)
		return adapter.GetWeaponSets()
	end,
})

register({
	name = "set_active_weapon_set",
	description = "Choose which weapon set is in hand, 1 or 2. This decides the weapons used by skills bound to both sets and which set's passive points count for the sidebar numbers. To build a second set: equip_item into Weapon 1 Swap, bind skills with set_skill_group weapon_set, and give the set its own passives with allocate_node weapon_set.",
	inputSchema = schema.input({ weapon_set = schema.integer("1 or 2.") }, { "weapon_set" }),
	handler = function(args)
		return change(function()
			adapter.SetActiveWeaponSet(args.weapon_set)
			return adapter.GetWeaponSets()
		end)
	end,
})

register({
	name = "add_items",
	description = "Add several items in one call, each as add_item takes it (text or unique, optional slot, equip). Stops at the first that fails and reports what was added.",
	inputSchema = schema.input({
		items = schema.list("The items, in order.", { type = "object" }),
	}, { "items" }),
	handler = function(args)
		return change(function()
			local added, failed, warnings = { }, nil, { }
			for index, entry in ipairs(args.items or { }) do
				local ok, result = pcall(function()
					if type(entry) ~= "table" then
						error("Each item is an object with text or unique", 0)
					end
					local text = entry.text
					if not text and entry.unique then
						text = adapter.GetUniqueText(entry.unique)
					end
					if not text then
						error("Give text or unique", 0)
					end
					return adapter.AddItem(text, { slot = entry.slot, equip = entry.equip })
				end)
				if not ok then
					failed = { index = index, error = tostring(result) }
					break
				end
				added[#added + 1] = { id = result.id, name = result.name, slot = result.slot }
				for _, text in ipairs(adapter.ItemTextProblems(result.id)) do
					warnings[#warnings + 1] = tostring(result.name) .. ": " .. text
				end
			end
			return { added = added, stoppedAt = failed, warnings = #warnings > 0 and warnings or nil }
		end)
	end,
})
