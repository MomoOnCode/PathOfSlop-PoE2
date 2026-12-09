-- Path of Building agent fork
--
-- Tools: the parts of an item beyond its text: runes and soul cores, anoints, jewel sockets on
-- the tree, and the modifiers a base can roll.
--
local api = ...
local register, adapter, schema, change = api.register, api.adapter, api.schema, api.change

local itemParam = schema.integer("Item id, from list_items.")
local statParam = schema.string("Stat to measure. Default CombinedDPS. See list_rank_stats.")

register({
	name = "list_runes",
	description = "List the runes and soul cores that fit an item, with what each gives on that kind of item, plus the item's sockets and what is in them now.",
	inputSchema = schema.input({
		item = itemParam,
		query = schema.string("Only runes whose name or effect contains these words, e.g. 'fire resistance'."),
		limit = schema.integer("How many to return. Default 40."),
	}, { "item" }),
	readOnly = true,
	handler = function(args)
		return adapter.ListRunes(args.item, args.query, args.limit)
	end,
})

register({
	name = "set_runes",
	description = "Put runes or soul cores into an item's sockets, and optionally change how many sockets it has. runes is a list by socket position; use \"None\" to leave a socket empty. Sockets not listed are emptied. An added item starts with no rune sockets: pass sockets to give it some, up to the base's limit (search_bases shows it as sockets). If another loadout uses the same item, this loadout gets its own copy first (copiedBecauseSharedWith), so the other loadouts are not changed.",
	inputSchema = schema.input({
		item = itemParam,
		runes = schema.list("Rune names by socket, from list_runes."),
		sockets = schema.integer("Number of sockets the item has, 0 to 6. Default keeps the current number."),
	}, { "item" }),
	handler = function(args)
		return change(function()
			return adapter.SetRunes(args.item, args.runes, args.sockets)
		end)
	end,
})

register({
	name = "rank_runes",
	description = "Rank the runes that fit one socket of an equipped item by how much each would add to one stat, compared with leaving that socket empty. Nothing changes; use set_runes to commit. The window pauses for a few seconds while it runs.",
	inputSchema = schema.input({
		item = itemParam,
		stat = statParam,
		socket = schema.integer("Which socket to test. Default is the first empty one."),
		limit = schema.integer("How many to return. Default 15."),
	}, { "item" }),
	readOnly = true,
	handler = function(args)
		return adapter.RankRunes(args.item, { stat = args.stat, socket = args.socket, limit = args.limit })
	end,
})

register({
	name = "set_anoint",
	description = "Anoint an item (normally the amulet) so it grants a notable passive without spending points, or remove its anoint by leaving node out. Only notables with an anoint recipe can be used; rank_anoints lists them by value. If another loadout uses the same item, this loadout gets its own copy first.",
	inputSchema = schema.input({
		item = itemParam,
		node = { type = { "string", "integer" }, description = "Notable's exact name or node id. Leave out to remove the anoint." },
		anoint_slot = schema.integer("Which anoint, for items that can hold more than one. Default 1."),
	}, { "item" }),
	handler = function(args)
		return change(function()
			return adapter.SetAnoint(args.item, args.node, args.anoint_slot)
		end)
	end,
})

register({
	name = "rank_anoints",
	description = "Rank the notable passives that could be anointed on an equipped item by how much each would add to one stat, compared with no anoint. Notables already allocated on the tree are skipped. Nothing changes; use set_anoint to commit. The window pauses for a few seconds while it runs.",
	inputSchema = schema.input({
		item = itemParam,
		stat = statParam,
		anoint_slot = schema.integer("Which anoint to test, for items that can hold more than one. Default 1."),
		limit = schema.integer("How many to return. Default 15."),
	}, { "item" }),
	readOnly = true,
	handler = function(args)
		return adapter.RankAnoints(args.item, { stat = args.stat, enchantSlot = args.anoint_slot, limit = args.limit })
	end,
})

register({
	name = "list_jewel_sockets",
	description = "List jewel sockets on the passive tree: the allocated ones with the jewel in each, then the nearest unallocated ones with the points needed to reach them. To socket a jewel, allocate the socket's node (allocate_node with nodeId), add the jewel with add_item, then equip_item into the socket's slot name.",
	inputSchema = schema.input({ limit = schema.integer("How many to return. Default 20.") }),
	readOnly = true,
	handler = function(args)
		return { sockets = adapter.ListJewelSockets(args.limit) }
	end,
})

register({
	name = "search_affixes",
	description = "List the prefixes and suffixes that can roll on an item base, with their value ranges and the item level each tier needs. Use it to write a realistic rare for add_item: pick up to three prefixes and three suffixes, choose values inside the ranges, and keep tiers within the item level a player at that stage could find. By default only the strongest tier of each modifier is shown.",
	inputSchema = schema.input({
		base = { type = { "string", "integer" }, description = "Exact base name, e.g. Sapphire Ring, or the id of an item in the build." },
		query = schema.string("Only modifiers containing these words, e.g. 'maximum life'."),
		type = schema.string("Only prefixes or only suffixes.", { "Prefix", "Suffix" }),
		max_item_level = schema.integer("Only tiers available at or below this item level."),
		all_tiers = schema.boolean("Show every tier instead of the strongest of each."),
		limit = schema.integer("How many to return. Default 60."),
	}, { "base" }),
	readOnly = true,
	handler = function(args)
		return adapter.SearchAffixes(args.base, {
			query = args.query, type = args.type, maxLevel = args.max_item_level,
			bestTierOnly = not args.all_tiers, limit = args.limit,
		})
	end,
})

register({
	name = "export_build_planner",
	description = "Write the build as .build files for the game's own Build Planner, so the player can follow it in game. One file is written per loadout (its tree, skill set and item set) into the game's BuildPlanner folder. Returns the files written.",
	inputSchema = schema.input({
		name = schema.string("Build name, used for the file names. Default is the build's name."),
		author = schema.string("Author name shown in game."),
		description = schema.string("Description shown in game."),
		overwrite = schema.boolean("Replace files that already exist."),
	}),
	handler = function(args)
		return { files = adapter.ExportBuildPlanner(args.name, { author = args.author, description = args.description, overwrite = args.overwrite }) }
	end,
})
