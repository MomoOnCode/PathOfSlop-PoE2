-- Worked interaction chains: real builds that run on an interaction, written out link by link.
-- They are examples of how such builds are put together, not builds to copy. Game text here was
-- true when the entry was written; an agent must check every line against the current data.
--
-- To add one: give its source, the idea in a sentence, each link with the line of game text that
-- makes it a link and the word that would find it with search_everything, what cannot be learned
-- from the data, and the general moves it shows (add any new move to the list at the top).

return {
	howToUse = "These are worked examples of builds that run on an interaction. Read them for the moves, not for the items: the same moves apply to other skills. Every line of game text was true when the entry was written (see 'checked'); confirm each one with search_everything or get_gem before relying on it.",

	-- The general moves the examples show. Ask each of these of any build idea.
	moves = {
		{ move = "Read what the skill is fed by, not what it deals", detail = "The engine is usually in the lines Path of Building marks 'Not supported': the resource the skill needs and what the amount scales with. Scale that, not the damage." },
		{ move = "Remove the limit instead of working around it", detail = "A cooldown, a recovery period or a cost is often removed outright by one notable or unique, at a price that does not touch the part you care about. Search the skill's family name (e.g. 'Archon') across passives, including notables that can only be anointed." },
		{ move = "Raise a quantity the game expects to be fixed", detail = "Enemy Power, Presence radius, an attribute total, a charge count: when a skill scales with something players do not normally change, search that word. A few uniques usually add to it or double it, and they stack with each other." },
		{ move = "Turn a curse into a source of hits", detail = "Some curses do something each time the cursed enemy is hit (explode, chain, trigger). Put one in a skill that applies curses as an aura and every enemy near you becomes a trigger. Search 'Cursed' as well as 'Curse'." },
		{ move = "Let something else do the hitting", detail = "Minions made by a support, a haunting presence from a unique, a triggered skill: each hit they land can set off your on-hit effects with no button pressed. Search 'Trigger', 'Minion' on supports, and what creates them." },
		{ move = "Make every hit the right type", detail = "When the engine needs hits of one damage type, a small 'gain damage as extra' source (an ascendancy node, a rune, a jewel) makes every hit count, whatever skill dealt it." },
		{ move = "Close the loop", detail = "The strongest chains feed themselves: the thing the resource pays for also generates the resource. Check that each link's output is the next link's input, and find what gives the very first push." },
		{ move = "Reuse the quantity", detail = "Once a quantity is pushed up for one purpose, search it again: other skills, often ones granted free by the same uniques, scale with it too." },
		{ move = "Use the second weapon set for what the loop is bad at", detail = "A loop that clears packs by walking often has little single-target damage. A second weapon set with its own triggered skill, bound to its own passives, covers bosses." },
	},

	chains = {
		{
			name = "Permanent Archon of Chayula (chaos tornados)",
			class = "Monk, Acolyte of Chayula",
			source = "Grinding Gear Games 'Build of the Week' showcase of a build by FlickerSlide (June 2026), and a player's own character built the same way",
			checked = "Game text checked against Path of Building 0.24.0 (patch 0.5) in December 2026",
			idea = "Keep a short ascendancy buff up for ever by removing its cooldown and feeding its resource from enemy Power, which three uniques inflate; a curse aura and minions supply the constant hits with no button pressed.",
			links = {
				{ link = 1, role = "The payoff", what = "Archon of Chayula (hidden ascendancy notable, from the endgame Breach storyline)", text = "Trigger Chayula's Will every 3 seconds. Chayula's Will: Conjure a Chaos tornado that chases down and Slows enemies.", find = "get_gem Archon of Chayula" },
				{ link = 2, role = "Remove the limit", what = "Dominion, a notable that can only be anointed on the amulet", text = "Archon Buffs have no recovery period after you lose one. 50% reduced effect of Archon Buffs on you.", find = "search_everything 'Archon'", why = "The buff is short with a longer recovery. Without the recovery it can be recast the moment it ends. The reduced buff effect does not slow or weaken the tornados." },
				{ link = 3, role = "What feeds it", what = "The Archon skill's own Glory line", text = "Requires 100 Glory to use. Generates 100% of Monster Power as Glory for this Skill on dealing Chaos Hit damage to an enemy or inflicting a Chaos damage over time Debuff on an enemy.", find = "get_gem Archon of Chayula (a 'Not supported in PoB yet' line)", why = "Glory per hit is the enemy's Power. Ordinary Power (normal 1, magic 2, rare 10, unique 20) is too little to refill 100 Glory before the buff ends." },
				{ link = 4, role = "Raise the quantity", what = "Sadist's Mercy (one-hand mace) and Redblade Banner (shield)", text = "Hits with this Weapon inflict Gruelling Madness. Enemies in your Presence have additional Power equal to their Gruelling Madness. / Enemies in your Presence count as having double Power.", find = "search_everything 'Power' exclude 'Power Charge'", why = "One adds Power to everything hit, the other doubles it. Both work only inside Presence, so Presence area on the tree matters." },
				{ link = 5, role = "Constant hits, no buttons", what = "Repulsion socketed in Blasphemy, with Living Lightning support", text = "Repulsion: Hitting these enemies removes the Curse to Trigger an explosion. / Blasphemy: Socketed Curse Skills apply in an Aura around you. / Living Lightning: Minions are created when dealing Lightning damage with Supported Skills ... target nearby enemies with Chaining Attacks.", find = "search_everything 'Cursed'; search_everything 'lightning hit' only supportGems", why = "The aura keeps every nearby enemy cursed. Any hit on a cursed enemy makes it explode, which is a hit of yours on its neighbours. The lightning minions hit other cursed enemies and set off more explosions. A jewel adding lightning damage to hits makes sure the minions spawn." },
				{ link = 6, role = "Make every hit the right type", what = "Acolyte of Chayula 'Damage as Chaos' ascendancy passives", text = "Gain a percentage of damage as extra Chaos damage.", find = "search_everything 'Acolyte of Chayula'", why = "The explosions and minion hits are not chaos skills. With extra chaos on everything, each of them is a Chaos Hit and so gives Glory." },
				{ link = 7, role = "The first push, and damage of its own", what = "Vestige of Darkness (helmet)", text = "The Bodach haunts your Presence.", find = "search_uniques 'Vestige of Darkness'", why = "The Bodach attacks enemies near you by itself, which starts the explosion loop without a button. In play it hits hard over a large area and scales with enemy Power.", notInData = true },
				{ link = 8, role = "Close the loop", what = "The tornados themselves", text = "Chayula's Will: Attack. Converts 70% of Physical damage to Chaos damage.", find = "get_gem Archon of Chayula", why = "Each tornado hit is a Chaos Hit on an enemy whose Power has been inflated, so the buff's own output refills the Glory that recasts it." },
				{ link = 9, role = "Reuse the quantity", what = "Harbinger of Madness, granted by Sadist's Mercy", text = "Unstable Apparitions deal 5% more damage per Power of the enemy they're drawn from.", find = "search_everything 'Power' only skillGems" },
				{ link = 10, role = "Second weapon set for bosses", what = "Brutus' Lead Sprinkler (mace) on a character with very high Strength", text = "Hits with this Weapon have 5% chance to Trigger Molten Shower per 25 Strength.", find = "search_everything 'per 25 Strength'", why = "At 500 Strength every hit triggers it. The character stacks Strength anyway to meet the gear, so the swap costs little." },
			},
			notInTheData = {
				"What the Bodach does, and that it scales with enemy Power: known only from play.",
				"The Archon buff's base duration and recovery time.",
				"That Glory keeps building while the buff is already up.",
				"Whether two 'double Power' effects multiply each other.",
			},
			whatPathOfBuildingShows = "Almost nothing: the main skill reads 0 DPS and about 25 lines are not calculated, including every link above except the tornado's per-hit damage. Give defences and per-hit numbers, describe the loop in words, and do not present a total DPS.",
			lessons = {
				"An agent given only 'Vestige of Darkness, permanent Archon' found links 1 to 4, 8 and 9 from the data, and missed link 5 twice: it looked for things that apply a chaos debuff and never asked what makes a cursed enemy produce hits.",
				"No single item here is strong alone. The build is the chain.",
			},
		},
	},
}
