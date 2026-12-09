-- Path of Building agent fork
--
-- Tools: the passive tree.
--
local api = ...
local register, adapter, schema, change = api.register, api.adapter, api.schema, api.change

local nodeParam = schema.string("Node id (from search_nodes), or the exact name when only one node has it.")
local attributeParam = schema.string("For attribute nodes: which attribute to take.", { "Strength", "Dexterity", "Intelligence" })

register({
	name = "search_nodes",
	description = "Find passive tree nodes whose name or stat text contains every word of the query. Results are nearest-first, with the points needed to reach each one from the current tree.",
	inputSchema = schema.input({
		query = schema.string("Words to look for, e.g. 'chaos damage' or 'Dominion'. Empty lists everything of the given type."),
		type = schema.string("Only this kind of node.", { "normal", "notable", "keystone", "socket", "attribute" }),
		allocated = schema.boolean("true for allocated nodes only, false for unallocated only."),
		limit = schema.integer("Most results to return. Default 25."),
		offset = schema.integer("Skip this many results, to read the next page when total is larger than what came back."),
	}),
	readOnly = true,
	handler = function(args)
		local nodes, total = adapter.SearchNodes(args.query, { type = args.type, allocated = args.allocated, limit = args.limit, offset = args.offset })
		return { total = total, nodes = nodes }
	end,
})

register({
	name = "get_tree",
	description = "List the allocated passive nodes of the active tree, with points used.",
	inputSchema = schema.input({ stats = schema.boolean("Include each node's stat lines. Default false.") }),
	readOnly = true,
	handler = function(args)
		return adapter.GetTree(args.stats)
	end,
})

register({
	name = "allocate_node",
	description = "Allocate a passive node, along with the shortest path to it from the current tree. Returns the nodes added in path order, the stats that changed, and the passive points used and left for the build's level (set_level first when planning a stage).",
	inputSchema = schema.input({
		node = nodeParam,
		attribute = attributeParam,
		attributes = schema.list("Choice for each attribute node on the path, nearest to the current tree first, when they should differ. The last one repeats for any further nodes.", { type = "string", enum = { "Strength", "Dexterity", "Intelligence" } }),
		weapon_set = schema.integer("Allocate as weapon set passive points: 1 or 2. Default 0, normal points."),
		within_loadout = schema.string("Name of a later stage's loadout. The node is then reached by the route that loadout's tree takes, and each node gets the kind (ordinary or weapon set) it has there, so nothing has to be refunded later. Without it the shortest route is used, which may leave the later tree."),
	}, { "node" }),
	handler = function(args)
		return change(function()
			local added, converted
			if args.within_loadout then
				added = adapter.AllocateWithinLoadout(args.node, args.within_loadout, { attribute = args.attribute })
			else
				added, converted = adapter.AllocateNode(args.node, { attribute = args.attribute, attributes = args.attributes, weaponSet = args.weapon_set })
			end
			local result = adapter.GetPointBudget()
			result.allocated = added
			if converted and #converted > 0 then
				result.changedKind = converted
				result.changedKindNote = "The route passed through nodes of another kind, and Path of Building changed them as listed."
			end
			if result.passivePointsLeft < 0 then
				result.overspent = "This spends " .. (-result.passivePointsLeft) .. " more passive point(s) than a level " .. result.level .. " character has. Undo it, or raise the level if the stage is later than that."
			end
			return result
		end)
	end,
})

register({
	name = "deallocate_node",
	description = "Deallocate a passive node. Nodes that only connect to the tree through it are removed too, and are listed in the result. If that would remove more than 3 other nodes, nothing happens and the list is returned; pass confirm=true to go ahead. dry_run=true only lists.",
	inputSchema = schema.input({
		node = nodeParam,
		confirm = schema.boolean("Go ahead even when more than 3 other nodes would be removed with it."),
		dry_run = schema.boolean("Only list what would be removed."),
	}, { "node" }),
	handler = function(args)
		local wouldRemove = adapter.DeallocatePreview(args.node)
		if args.dry_run or (#wouldRemove > 4 and args.confirm ~= true) then
			return {
				done = false,
				wouldRemove = wouldRemove,
				count = #wouldRemove,
				message = args.dry_run and "Nothing was changed." or ("Nothing was changed: this would remove " .. #wouldRemove .. " nodes. Pass confirm=true to do it."),
			}
		end
		return change(function()
			local removed = adapter.DeallocateNode(args.node)
			local result = adapter.GetPointCounts()
			result.removed = removed
			return result
		end)
	end,
})

register({
	name = "set_node_attribute",
	description = "Change which attribute an allocated attribute node gives.",
	inputSchema = schema.input({ node = nodeParam, attribute = attributeParam }, { "node", "attribute" }),
	handler = function(args)
		return change(function()
			return { attribute = adapter.SetNodeAttribute(args.node, args.attribute) }
		end)
	end,
})

register({
	name = "reset_tree",
	description = "Deallocate every passive node in the active tree. Needs confirm=true.",
	inputSchema = schema.input({ confirm = schema.boolean("Must be true.") }, { "confirm" }),
	handler = function(args)
		if args.confirm ~= true then
			error("reset_tree removes every allocated node. Pass confirm=true to do it", 0)
		end
		return change(function()
			adapter.ResetTree()
			return adapter.GetPointCounts()
		end)
	end,
})
