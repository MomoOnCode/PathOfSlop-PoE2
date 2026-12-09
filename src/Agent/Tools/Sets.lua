-- Path of Building agent fork
--
-- Tools: the individual sets behind loadouts. A build can hold several passive trees, item sets,
-- skill sets and config sets, each switched on its own tab. A loadout is one of each sharing a
-- name; the loadout tools manage all four together, these manage one kind at a time.
--
local api = ...
local register, adapter, schema, change = api.register, api.adapter, api.schema, api.change

local kindParam = schema.string("Which kind of set.", { "tree", "items", "skills", "config" })

register({
	name = "list_sets",
	description = "List the build's passive trees, item sets, skill sets and config sets, with the active one of each. Sets of different kinds that share a name form a loadout.",
	inputSchema = schema.input({ }),
	readOnly = true,
	handler = function(args)
		return adapter.ListSets()
	end,
})

register({
	name = "create_set",
	description = "Create one passive tree, item set, skill set or config set on its own, and make it active. Use this when only one part varies, e.g. a second item set for the same tree. To create all four together under one name, use create_loadout. By default the new set is a copy of the active one.",
	inputSchema = schema.input({
		kind = kindParam,
		name = schema.string("Name of the new set."),
		copy_from = schema.string("Set to copy. Default is the active set of that kind."),
		empty = schema.boolean("Start empty instead of copying."),
	}, { "kind", "name" }),
	handler = function(args)
		return change(function()
			local source
			if not args.empty then
				source = args.copy_from or adapter.ListSets()[tostring(args.kind):lower()]
				source = type(source) == "table" and source.active or source
			end
			adapter.CreateSet(args.kind, args.name, source)
			return adapter.ListSets()
		end)
	end,
})

register({
	name = "set_active_set",
	description = "Switch one passive tree, item set, skill set or config set, leaving the other kinds as they are. To switch all four together, use set_active_loadout.",
	inputSchema = schema.input({ kind = kindParam, name = schema.string("Set name.") }, { "kind", "name" }),
	handler = function(args)
		return change(function()
			adapter.SetActiveSet(args.kind, args.name)
			return adapter.ListSets()
		end)
	end,
})

register({
	name = "rename_set",
	description = "Rename one passive tree, item set, skill set or config set. To rename a whole loadout, use rename_loadout.",
	inputSchema = schema.input({
		kind = kindParam,
		name = schema.string("Current name."),
		new_name = schema.string("New name."),
	}, { "kind", "name", "new_name" }),
	handler = function(args)
		adapter.RenameSet(args.kind, args.name, args.new_name)
		return adapter.ListSets()
	end,
})

register({
	name = "delete_set",
	description = "Delete one passive tree, item set, skill set or config set. Items themselves stay in the build. Needs confirm=true.",
	inputSchema = schema.input({
		kind = kindParam,
		name = schema.string("Set name."),
		confirm = schema.boolean("Must be true."),
	}, { "kind", "name", "confirm" }),
	handler = function(args)
		if args.confirm ~= true then
			error("delete_set removes the set. Pass confirm=true to do it", 0)
		end
		return change(function()
			adapter.DeleteSet(args.kind, args.name)
			return adapter.ListSets()
		end)
	end,
})
