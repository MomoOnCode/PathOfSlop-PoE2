-- Path of Building agent fork
--
-- Tools: the Configuration tab.
--
local api = ...
local register, adapter, schema, change, object = api.register, api.adapter, api.schema, api.change, api.object

register({
	name = "list_config_options",
	description = "List Configuration tab options with their current values: enemy level and resistances, boss type, charges, conditions such as 'Is the enemy Shocked?', and skill-specific options. By default only options that apply to this build or are set; use filter to search all of them by name, label or section.",
	inputSchema = schema.input({
		filter = schema.string("Text to look for in option names, labels and section names, e.g. 'enemy', 'boss', 'power charge'."),
		all = schema.boolean("List every option, including ones that do not apply to this build."),
		in_force = schema.boolean("Only options that are switched on or have a value, for a short list of what the numbers currently assume. Quest rewards counted come as questRewardsCounted, and options nobody set whose default is in the numbers as defaultsCounted."),
	}),
	readOnly = true,
	handler = function(args)
		local options = adapter.ListConfigOptions(type(args.filter) == "string" and args.filter ~= "" and args.filter or nil, args.all)
		local questRewards, defaults
		if args.in_force then
			local kept = { }
			for _, option in ipairs(options) do
				if option.applies and option.value ~= nil and option.value ~= false and option.section ~= "Quest Rewards" then
					kept[#kept + 1] = option
				elseif option.applies and option.value ~= nil and option.value ~= false then
					questRewards = questRewards or { }
					if option.value ~= "None" then
						questRewards[#questRewards + 1] = option.label .. (option.value ~= true and (" = " .. tostring(option.value):gsub("%s+", " ")) or "")
					end
				elseif option.applies and option.value == nil and option.default ~= nil and option.default ~= false and option.default ~= 0 and not option.section:find("Enemy") then
					-- Not set by anyone, but Path of Building's default is counted in the numbers
					option.help = nil
					option.choices = nil
					defaults = defaults or { }
					defaults[#defaults + 1] = option
				end
			end
			options = kept
		end
		return { count = #options, options = options, questRewardsCounted = questRewards, defaultsCounted = defaults }
	end,
})

register({
	name = "set_config_option",
	description = "Set one Configuration tab option. Checkboxes take true or false, counts take a number, lists take one of the option's choice values. Omit value to clear the option back to its default.",
	inputSchema = schema.input({
		option = schema.string("Option name, from list_config_options (the name field, not the label)."),
		value = object({ description = "New value: boolean, number or string depending on the option." }),
	}, { "option" }),
	handler = function(args)
		return change(function()
			return { option = args.option, value = adapter.SetConfigOption(args.option, args.value) }
		end)
	end,
})

register({
	name = "get_custom_modifiers",
	description = "Read the custom modifier groups of the Configuration tab.",
	inputSchema = schema.input({ }),
	readOnly = true,
	handler = function(args)
		return { groups = adapter.GetCustomModifiers() }
	end,
})

register({
	name = "set_custom_modifiers",
	description = "Replace the text of a custom modifier group on the Configuration tab: one modifier per line, written as on an item (e.g. '+50 to maximum Life'). Useful for standing in for effects Path of Building does not model. Without a title it replaces the first group; a new title adds a group.",
	inputSchema = schema.input({
		text = schema.string("The modifier lines. Empty text clears the group."),
		title = schema.string("Which group, by title."),
		enabled = schema.boolean("Enable or disable the group."),
		remove = schema.boolean("Delete the titled group instead of changing it."),
	}),
	handler = function(args)
		return change(function()
			if args.remove then
				return { groups = adapter.RemoveCustomModifierGroup(args.title) }
			end
			local groups = adapter.SetCustomModifiers(args.text or "", args.title, args.enabled)
			local problems = adapter.CustomModifierProblems()
			return { groups = groups, warnings = #problems > 0 and problems or nil }
		end)
	end,
})
