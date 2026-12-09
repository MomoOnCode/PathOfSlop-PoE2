-- Path of Building agent fork
--
-- Tools: what-if questions. These work out numbers for changes without making them, the way the
-- tree heat map, item tooltips and gem sorting do in the window.
--
local api = ...
local register, adapter, schema, statChanges = api.register, api.adapter, api.schema, api.statChanges

local statParam = schema.string("Stat to measure, e.g. CombinedDPS, FullDPS, Life, EnergyShield, TotalEHP, Spirit. Default CombinedDPS. list_rank_stats shows the usual choices; any calc output name also works.")

register({
	name = "preview_change",
	description = "Work out what a change would do to the build's stats WITHOUT making it. Nothing in the window changes. Give any of: passive nodes to add (the path to each is included and counted), nodes to remove (nodes that depend on them go too), an item to try in a slot (pasted item text, or the id of an item already in the build), or a slot to empty. Use it to compare options before committing with allocate_node, add_item or equip_item.",
	inputSchema = schema.input({
		add_nodes = schema.list("Passive node ids or exact names to add.", { type = { "string", "integer" } }),
		remove_nodes = schema.list("Allocated passive node ids or exact names to remove.", { type = { "string", "integer" } }),
		item_text = schema.string("Item text to try, in the game's copy format or PoB's."),
		item_id = schema.integer("Id of an item already in the build to try, from list_items."),
		slot = schema.string("Slot for the item. Default is the item's usual slot."),
		empty_slot = schema.string("Slot to try with nothing in it."),
	}),
	readOnly = true,
	handler = function(args)
		local summary, before, after = adapter.Preview({
			addNodes = args.add_nodes,
			removeNodes = args.remove_nodes,
			itemText = args.item_text,
			itemId = args.item_id,
			slot = args.slot,
			emptySlot = args.empty_slot,
		})
		summary.statChanges = statChanges(before, after)
		return summary
	end,
})

register({
	name = "rank_nodes",
	description = "Rank passive nodes by how much each would add to one stat, like the tree's node power heat map. The ranking and its point costs are only true for the tree as it is now: after any allocation, paths get shorter and values change, so rank again rather than working down an old list. For a skill PoB gives no DPS for (triggered skills, for example), rank by AverageDamage instead. Each unallocated node within max_distance points is costed together with the path to reach it, and results are sorted by gain per point. With allocated=true, ranks the nodes already taken by what removing each (and what depends on it) would lose, least valuable first, to find points worth moving. Takes a few seconds; the window pauses while it runs. For a node more than one point away, gain counts every node on the way (via lists the ones before it, nearest the tree first; the node itself is the last point) and ownGainPercent is the node alone: a large gain with a small ownGainPercent comes from the path, often from an attribute node meeting a requirement. conditional=true marks nodes whose text has a condition (if, while, recently, within, per...) that the calculation may be counting in full: check the build really meets it. Ascendancy nodes are marked pointType ascendancy and cost ascendancy points, not passive points.",
	inputSchema = schema.input({
		stat = statParam,
		max_distance = schema.integer("Furthest node to consider, in points needed to reach it. Default 3, at most 10. Larger is slower."),
		type = schema.string("Only this kind of node.", { "Normal", "Notable", "Keystone", "Attribute", "Socket" }),
		allocated = schema.boolean("Rank allocated nodes by what they are worth instead."),
		brief = schema.boolean("Leave out each node's stat lines, for a much shorter result."),
		lower_is_better = schema.boolean("Rank by how much each node lowers the stat, for stats such as a mana cost where less is better."),
		within_loadout = schema.string("Only nodes that a named loadout's tree has, reached through nodes it has. Use the next stage's name when filling an earlier stage, so nothing picked has to be refunded later."),
		limit = schema.integer("How many to return. Default 15."),
	}),
	readOnly = true,
	handler = function(args)
		return adapter.RankNodes({
			stat = args.stat,
			maxDistance = args.max_distance,
			type = args.type,
			allocated = args.allocated,
			withinLoadout = args.within_loadout,
			brief = args.brief,
			lowerIsBetter = args.lower_is_better,
			limit = args.limit,
		})
	end,
})

register({
	name = "rank_supports",
	description = "Rank the support gems that could go in a skill group by how much each would add to one stat, like sorting the gem list by DPS in the window. Each compatible support is tried as one extra gem in the group, with that group as the main skill. To rank swaps for a support already there, name it in replace. A support that changes how a skill is used rather than its numbers will show no gain, so read descriptions too. usedInGroup marks a support already used by another group. Takes a few seconds; the window pauses while it runs.",
	inputSchema = schema.input({
		group = { type = { "integer", "string" }, description = "Skill group: its number from list_skills, or its label or the name of a skill in it." },
		stat = statParam,
		replace = schema.string("Name of a gem in the group to leave out while testing."),
		lineage = schema.boolean("Include lineage supports. Default true."),
		max_tier = schema.integer("Highest support gem tier to include. Higher tiers unlock later in the campaign, so set this for an early stage. Lineage supports are left out too unless lineage is true."),
		limit = schema.integer("How many to return. Default 15."),
	}, { "group" }),
	readOnly = true,
	handler = function(args)
		return adapter.RankSupports(args.group, {
			stat = args.stat,
			replace = args.replace,
			lineage = args.lineage,
			maxTier = args.max_tier,
			limit = args.limit,
		})
	end,
})

register({
	name = "list_rank_stats",
	description = "List the stats rank_nodes and rank_supports can measure, as PoB offers them in its own sort menus.",
	inputSchema = schema.input({ }),
	readOnly = true,
	handler = function(args)
		return { stats = adapter.ListRankStats() }
	end,
})
