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
		attributes = schema.list("Choice for each attribute node on the path, nearest to the current tree first, when they should differ. The last one repeats for any further nodes. Without attribute or attributes, attribute nodes take the attribute last chosen in this tree (Strength at first); each allocated attribute node says which it got.", { type = "string", enum = { "Strength", "Dexterity", "Intelligence" } }),
		weapon_set = schema.integer("Allocate as weapon set passive points: 1 or 2. Default 0, normal points. Every node on the way becomes a point of that set too, so first allocate the way there as ordinary points and then the nodes that should belong to the set. Each set has as many points as quest passive points collected, and a node of one set cannot be reached through the other set's nodes."),
		within_loadout = schema.string("Name of a later stage's loadout. The node is then reached by the route that loadout's tree takes, and each node gets the kind (ordinary or weapon set) and the attribute choice it has there, so nothing has to be refunded later. Without it the shortest route is used, which may leave the later tree."),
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
				result.warnings = { "OVERSPENT: " .. result.overspent }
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
	description = "Deallocate every node in the active tree, ascendancy nodes included. Needs confirm=true.",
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

register({
	name = "allocate_nodes",
	description = "Allocate several passive nodes in one call, in the order given, each with its path. Stops at the first one that fails and reports what was done. Takes the same options as allocate_node.",
	inputSchema = schema.input({
		nodes = schema.list("Node names or ids, in the order to allocate them.", { type = "string" }),
		attribute = attributeParam,
		weapon_set = schema.integer("Allocate as weapon set passive points: 1 or 2. Default 0, normal points."),
		within_loadout = schema.string("Name of a later stage's loadout whose routes, point kinds and attribute choices to follow."),
		allow_overspend = schema.boolean("Keep going when the tree passes the passive points the level has. Default false: the node that would overspend is not taken and the batch stops there."),
	}, { "nodes" }),
	handler = function(args)
		return change(function()
			local done, failed, changedKind = { }, nil, { }
			for _, wanted in ipairs(args.nodes or { }) do
				local ok, added, converted
				if args.within_loadout then
					ok, added = pcall(adapter.AllocateWithinLoadout, wanted, args.within_loadout, { attribute = args.attribute })
				else
					ok, added, converted = pcall(adapter.AllocateNode, wanted, { attribute = args.attribute, weaponSet = args.weapon_set })
				end
				if not ok and tostring(added):find("already allocated", 1, true) then
					done[#done + 1] = { node = tostring(wanted), pointsSpent = 0, note = "already allocated" }
				elseif not ok then
					failed = { node = tostring(wanted), error = tostring(added) }
					break
				else
					local names = { }
					for position, entry in ipairs(added) do
						names[position] = entry.name .. (entry.attribute and (" (" .. entry.attribute .. ")") or "") .. (entry.weaponSet and (" [set " .. tostring(entry.weaponSet) .. "]") or "")
					end
					if adapter.GetPointBudget().passivePointsLeft < 0 and not args.allow_overspend then
						-- Take the node back so the tree is left within its points
						pcall(adapter.Undo, "tree")
						if adapter.GetPointBudget().passivePointsLeft < 0 then
							done[#done + 1] = { node = tostring(wanted), nodesAllocated = #added, allocated = names }
							failed = { node = tostring(wanted), error = "Stopped: this node took the tree past the passive points a character of this level has, and it could not be taken back. Undo it or raise the level" }
						else
							failed = { node = tostring(wanted), error = "Not taken: it needs " .. #added .. " point(s), more than a character of this level has left. Nothing after it was tried" }
							converted = nil
						end
					else
						done[#done + 1] = { node = tostring(wanted), nodesAllocated = #added, allocated = names }
					end
					for _, entry in ipairs(converted or { }) do
						changedKind[#changedKind + 1] = entry
					end
				end
				if failed then
					break
				end
			end
			local result = adapter.GetPointBudget()
			result.done = done
			result.stoppedAt = failed
			if #changedKind > 0 then
				result.changedKind = changedKind
				result.changedKindNote = "A route passed through nodes of another kind, and Path of Building changed them as listed (a weapon set node that ordinary nodes hang from becomes ordinary)."
			end
			if result.passivePointsLeft < 0 then
				result.overspent = "This spends " .. (-result.passivePointsLeft) .. " more passive point(s) than a level " .. result.level .. " character has."
				result.warnings = { "OVERSPENT: " .. result.overspent }
			end
			return result
		end)
	end,
})

register({
	name = "copy_tree_from_loadout",
	description = "Fill the active loadout's tree from a later stage's tree, so the earlier stage is a part of the later one and nothing is refunded on the way. Nodes named in first are taken first, in order, each by the later tree's route; then, unless fill=false, the later tree's remaining nodes are added nearest first until the passive points for the current level run out. Point kinds and attribute choices are copied from the later tree. Ascendancy nodes are only taken when named in first. Set the level before calling. The fill order is by nearness, not by value: name the nodes that matter most at this stage in first.",
	inputSchema = schema.input({
		loadout = schema.string("The later stage's loadout to copy from."),
		first = schema.list("Node names or ids to take first, most important first.", { type = "string" }),
		points = schema.integer("Passive points to spend. Default is the points left at the current level."),
		fill = schema.boolean("After the named nodes, keep adding the later tree's nearest nodes until the points run out. Default true."),
	}, { "loadout" }),
	handler = function(args)
		return change(function()
			local result = adapter.CopyTreeFromLoadout(args.loadout, { first = args.first, points = args.points, fill = args.fill })
			result.points = adapter.GetPointBudget()
			return result
		end)
	end,
})
