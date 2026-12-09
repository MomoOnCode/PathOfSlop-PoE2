-- Path of Building agent fork
--
-- Tools: trade search. These use the login the player made in Path of Building's own Trader
-- window and go through its rate limiter. Searches are deliberately slow and few.
--
local api = ...
local register, adapter, schema, defer = api.register, api.adapter, api.schema, api.defer

local WAIT_FRAMES = 15 -- frames between checks while waiting
local MAX_WAITS = 100 -- then hand back a "running" answer rather than hold the call open

--- Waits for a condition over later frames, then returns result().
local function waitFor(isReady, result)
	local waits = 0
	local function check()
		waits = waits + 1
		if isReady() or waits >= MAX_WAITS then
			return result()
		end
		return defer(WAIT_FRAMES, check)
	end
	return defer(WAIT_FRAMES, check)
end

register({
	name = "trade_status",
	description = "Report whether the player is logged in to trade in Path of Building, the leagues that can be searched, and how long until another search is allowed. Searching needs the player to log in themselves: Items tab > Trade for these items > the login button. Never ask the player for a password or session id.",
	inputSchema = schema.input({ }),
	readOnly = true,
	handler = function(args)
		adapter.TradeFetchLeagues()
		return waitFor(adapter.TradeLeaguesReady, adapter.TradeStatus)
	end,
})

register({
	name = "trade_search",
	description = "Search the trade site for a better item for one slot, like the Trader's Find best. PoB works out which modifiers help this build most (by the given stat weights), sends one weighted search, and returns up to 10 listings with price and what each would do to the build's stats, plus a url to the same search. Costs the player's account two trade requests, so use it sparingly: one slot at a time, at least 15 seconds apart, and only when the player wants live listings. If the player is not logged in, no search is sent and only the url is returned. To try a listing, pass its itemText to add_item.",
	inputSchema = schema.input({
		slot = schema.string("Slot to search for, e.g. Helmet, Ring 1, Weapon 1."),
		league = schema.string("League to search. Default is the one chosen in the Trader window. trade_status lists them."),
		weights = { type = "array", description = "What counts as better. Default Full DPS 1 and Effective Hit Pool 0.5.", items = { type = "object", properties = { stat = { type = "string", description = "Stat name, see list_rank_stats." }, weight = { type = "number" } }, required = { "stat" } } },
		max_price = schema.number("Highest price to show."),
		currency = schema.string("Currency for max_price. Default is an exalted orb equivalent.", { "exalted", "chaos", "divine", "regal", "vaal", "alch" }),
		max_level = schema.integer("Highest level requirement, for leveling gear."),
		jewel_type = schema.string("For jewel sockets: ordinary or radius jewels.", { "Base", "Radius" }),
	}, { "slot" }),
	handler = function(args)
		local searchId = adapter.TradeStartSearch(args.slot, {
			league = args.league, weights = args.weights, maxPrice = args.max_price, currency = args.currency,
			maxLevel = args.max_level, jewelType = args.jewel_type,
		})
		return waitFor(function()
			return adapter.TradeSearchDone(searchId)
		end, function()
			return adapter.TradeResult(searchId)
		end)
	end,
})

register({
	name = "trade_result",
	description = "Read a trade search again, or one that was still running when trade_search returned. Sends nothing to the trade site.",
	inputSchema = schema.input({ search_id = schema.integer("Search id from trade_search. Default is the latest.") }),
	readOnly = true,
	handler = function(args)
		return adapter.TradeResult(args.search_id)
	end,
})
