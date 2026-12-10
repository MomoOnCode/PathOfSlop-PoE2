-- Path of Building agent fork
--
-- Guidance for an agent building Path of Exile 2 characters, returned by the get_build_guide tool.
-- It holds method, not game numbers: numbers change every patch and Path of Building has the
-- current ones, so the guide says which tool to read them from.
--
-- Fact-check from time to time (last checked December 2026, game patch 0.5.5, PoB 0.24.0):
--   * the shape of published guides the notes template follows (Maxroll, Mobalytics, poe-vault);
--   * the search box syntax in SEARCH STRINGS;
--   * that the game still has no vendor recipes;
--   * the defence descriptions in ORDER OF WORK step 4.
-- Read against the 1.0 patch notes on 2026-12-09: nothing in them changes the method below. They
-- remove the Interludes, add Acts 5 and 6, move jewel sockets off the main paths of the passive
-- tree, and rename the Reforging Bench to the Forgemaster's Bench. They do not mention any change
-- to how ascendancy points are earned or to the search box.
--
return [[
HOW TO BUILD A PATH OF EXILE 2 CHARACTER WITH THESE TOOLS

Path of Exile 2 is an action RPG: a campaign, then an endgame of maps and pinnacle bosses. A build is a class and ascendancy (which set where the character starts on a shared passive tree, not what weapon or skill it uses), skill gems with support gems, and gear. The game changes every patch. Never state a game number from memory: read it from this window (get_stats, get_breakdown, get_calcs, search_nodes, search_gems), which holds the current data.

WORKING WITH THE PLAYER
- The player is watching the window. Make one meaningful change at a time, say why, and report the before/after numbers each edit returns.
- Explore with preview_change, rank_nodes and rank_supports (nothing changes on screen), then commit the option you chose so the player sees it.
- Rankings measure one stat. Read what a node or gem does before taking it: the top damage pick can remove a defence the build relies on.

ORDER OF WORK
1. One engine. Pick one main skill and one way of dealing damage (hits, crits, an ailment, or damage over time) and make it work on ordinary gear. Splitting investment leaves everything weak. The engine may be an interaction Path of Building cannot calculate (see BUILDS PATH OF BUILDING CANNOT CALCULATE); do not pass one over for a weaker build just because its number shows.
2. Make the numbers honest before optimising (see HONEST NUMBERS).
3. Scale each damage layer a little rather than one layer a lot. Layers multiply each other: base damage (weapon for attacks, gem level for spells), added damage, "increased" modifiers (all summed into one multiplier, so each new one is worth less), "more" modifiers (each multiplies separately), critical hits, speed and hit chance, the enemy's resistance (lowered by exposure, curses and penetration), and debuffs that make the enemy take more damage. If one layer is missing, adding it beats stacking another.
4. Defence in layers: avoid (evasion, block), mitigate (resistances, armour), and recover (regeneration, leech, energy shield recharge, flasks), on top of a pool of life or energy shield. Commit to one main layer plus a pool. Know each layer's gap: armour does little against large hits and is mainly for physical damage; evasion does nothing against damage over time; energy shield needs a recharge or recovery plan. Check get_breakdown rather than assuming.
5. Sustain. The skill must be affordable: check mana cost against mana and regeneration again after every speed increase, and keep spirit within what the build has.
6. Requirements. Gear, gems and supports need strength, dexterity or intelligence. A gear swap can silently break them.

WEAPON SETS AND SKILL OPTIONS
- A character carries two weapon sets and the game swaps to the right one per skill. Use the second set when a skill needs a different weapon or different passives: equip into Weapon 1 Swap, bind the skill with set_skill_group weapon_set, and spend that set's own passive points with allocate_node weapon_set. get_weapon_sets shows the whole arrangement. Say in the notes which skills use which set and why.
- Many skills have several versions, parts or stages, and Path of Building measures only the one selected. get_skill_options shows them; set them to what the player really does, and never leave stages at a maximum the player cannot keep up.
- Weapon set points: each quest passive point can buy one node in set 1 and one in set 2, so the two sets' nodes are counted in pairs. A node allocated with weapon_set makes the whole way to it a set point, so lay the way as ordinary points first. A set's node cannot be reached through the other set's nodes, and ordinary nodes cannot hang from a set node (Path of Building turns the set node ordinary and says so under changedKind).
- Each set can hold as many set points as quest passive points collected by that level (check_build shows weaponSetPointsEach).
- Only the set in hand counts: resistances or life on a set-2 shield do nothing while set 1 is out. Cap resistances without relying on the off set.
- get_skill_stats reads any skill's numbers without changing the main skill. The main skill is remembered per loadout.
- For some skills (slams and others reported per use) Path of Building's CombinedDPS is the damage of one use and ignores speed; rankings say so in statNote. Rank those with stat TotalDPS.
- Minion skills: the damage is the minion's. The player's DPS reads 0; read get_stats with actor minion, or Full DPS once the group is included, and edits report the minion's changes as Minion.<stat>. Set count on the group to the number of minions the spirit really pays for.

LOOKING THINGS UP
- get_gem shows a gem's requirements, costs and stat lines. search_bases finds the item bases a character of a given level can wear, and search_affixes the modifiers and ranges that can roll on one. Write rares on a base that fits the stage, not on a starter base.
- Searches return a page: when total is larger than what came back, pass offset to read on.
- Set the level for a stage first (set_level). allocate_node then reports passive points used and left for that level.
- Some skills, triggered ones especially, get no DPS figure from Path of Building. Judge them by AverageDamage per hit and say that uptime and trigger rate are your own estimate.
- An added item has no rune sockets until set_runes gives it some; search_bases shows the most a base can have. Early leveling items realistically have few or none.
- Item text is taken as written. Write a base's implicit line yourself (search_bases shows it), and add a 'Quality: N' line only if the player would really have that quality; without one it is 0 (a unique taken from the database comes at 20 quality and middling rolls).
- add_item and add_items check what you wrote and put anything doubtful under warnings: lines Path of Building could not read, modifiers the base cannot roll, more prefixes or suffixes than the rarity allows, a value above the top tier, a tier the item level is too low for. Fix the item or, for an essence, desecrated or corrupted line, keep it and say so in the notes. A rare's level requirement in Path of Building is only its base's, so set the Item Level line honestly for a levelling stage.
- Gear beyond the main slots: jewels go in allocated jewel sockets (list_jewel_sockets); runes with rank_runes then set_runes (a rune with a limit counts once, and Path of Building warns when you pass it); an amulet anoint with rank_anoints then set_anoint. Flasks and charms can be equipped, but Path of Building calculates almost nothing of them: do not count on them in any number, and say in the notes what they are for.
- set_custom_modifiers reports lines Path of Building could not read; a line it cannot read does nothing.
- For where damage comes from, get_breakdown works on names like MainHand.AverageHit, MainHand.CritChance or MainHand.Lightning (the damage type), and get_calcs lists the names behind each row.
- When comparing with another build (get_comparison), read its setup first: the two may be measured against different enemies.
- Skill group numbers can shift when an item that grants a skill is equipped or removed. Address a group by its label or skill name instead of its number after item changes.
- A ranking marked stoppedEarly hit its time limit and is incomplete: narrow it (type, max_distance, a filter) to get the rest.
- rank_supports max_tier keeps the list to support tiers the character can have at that stage.

HONEST NUMBERS
- Set the enemy to the content you are claiming (set_config_option enemyIsBoss, a list: None, Boss, Pinnacle, Uber). A new build starts on the hardest enemy and penalty, and a copied loadout keeps its source's and the resistance penalty to the right act or endgame. Say which you used.
- A configuration box (enemy shocked, charges, stages, "recently" effects, flasks) may only be ticked if the build has a real source for it with realistic uptime. Effects that need kills do not exist on a boss.
- Set the distance to the enemy (set_config_option enemyDistance) to where the character really fights. Ten units are one metre. The default is close range, which credits "close" bonuses and denies "far" ones: wrong for a bow or a spell cast from range.
- Some effects count without any box being ticked: an enabled mark or curse group applies to every hit (check_build lists these under alwaysApplied), and some options start at a generous default. check_build lists every condition in force under conditionsSet, including ones you never set; go through them all.
- rank_nodes and rank_supports count conditional bonuses in full. Entries marked conditional need a real source for the condition; for a node several points away compare gain with ownGainPercent to see what the node itself gives.
- An effect that is only up part of the time (an infusion, a buff from a kill, a curse on a boss that resists it) has only an on/off box. Leave it off for the headline number and give the "with it" number alongside, saying what it needs.
- If get_gem says part of a skill is not supported by Path of Building, do not put that skill in Full DPS; its figure can be badly off.
- Gems need a character level for each gem level. fit_gem_levels sets every gem in the loadout to the highest level the stage's character can use; run it after copying a loadout to another level.
- A skill with several versions (a crossbow's projectile and beam, a hit and its explosion) is measured one version at a time and the versions are not added up. Pick the version that is the skill's real damage with set_skill_options, and say in the notes which one the number is.
- A skill that keeps dealing damage on its own after one use (a storm, a wall, ground that burns) gets a DPS figure of one hit times cast speed, which is not what it does. Keep such skills out of Full DPS and describe them in words.
- Where neither these tools nor a current source gives a fact (when a gem tier or an ascendancy point arrives, how many supports a skill holds at a stage), write "unverified" beside it. That is better than a confident guess.
- Item ids are reused after delete_item: read ids from each result, do not count them.
- A new character has no spirit of its own: it all comes from quest rewards and gear, so an early stage has little or none.
- Full DPS should include only skills that really are used together. A group is not included until you include it (set_skill_group include_in_full_dps); with none included Full DPS reads 0.
- Maximum hit taken per damage type answers "will this one-shot me". Effective hit pool is a modelled average and is not the same thing.
- Lines Path of Building does not understand (list_unsupported_mods) are missing from the numbers. Do not paper over them with custom modifiers unless you tell the player exactly what you assumed.
- Judge damage as sustained damage on a boss with realistic uptime, not a peak.

BUILDS PATH OF BUILDING CANNOT CALCULATE
Many of the strongest builds run on an interaction, not on a number: a skill that scales with something unusual, and items that push that thing far past what was intended. Path of Building often calculates none of it, and the rankings here will steer you away from it, because they only see numbers.
- Find what the skill really scales with. Read every line of the gem (get_gem), above all the lines marked "Not supported in PoB yet": resources such as Glory or Rage, enemy Power, Presence, an attribute total, a trigger chance. Those lines are the engine.
- Then look for everything that moves that quantity: search_everything with the word itself ("Power", "Presence", "per 25 Strength", "Trigger") covers uniques, gems and supports with their full effect text, passives of every ascendancy, modifiers and runes in one call. Search each new word a result gives you (a debuff a unique inflicts, a state a gem needs) the same way, and read what each hit does.
- Ask of every link "what makes this happen without the player doing it?": a curse turned into an aura, a support that triggers on something the build already does, a minion or a haunting presence that hits for you. Search for the condition's own word ("Cursed", "when Hit", "on Kill") to find what fires on it. A unique whose line multiplies it, a second that adds to it and a stat total that feeds a trigger make a chain. Write the chain out link by link before building anything.
- An example of the shape (check each line in the current data): a buff that gains Glory from enemy Power, a weapon that adds Power to enemies it hits, a shield that doubles enemy Power, and a weapon whose trigger chance grows with Strength on a character built to stack Strength. No single piece is strong; together they are the build.
- Such a build usually wants both weapon sets, several build-defining uniques, and tree points spent on a quantity the rankings show as worth nothing.
- Tell the player plainly which links Path of Building cannot calculate, give the numbers it can (defences, the per-hit damage of each piece), and do not present a DPS figure for the whole. Ask the player about any link you cannot verify; they may have played it.
- When the player has a character or a reference build, load it or add it as a comparison first, work out its chain as above, and build from that. A real character is better evidence of what works than any ranking.

PROGRESSION (GUIDES)
- A guide is a set of loadouts, one per stage, each copied from the one before with create_loadout and then edited. Stage the campaign by act, with a level or quest trigger for each change inside an act (the points where a skill, spirit or an ascendancy unlocks); stage the endgame by gear and progress (early maps, mid, late), not by level. get_progression_stages gives the acts, the zone levels of their permanent rewards and the resistance penalty for each.
- Order of building: design the final tree first, in the last loadout. Then make each earlier stage and fill it only with nodes the later tree has (rank_nodes and allocate_node with within_loadout), so nothing is refunded on the way. The quick way: create the earlier stage with its level, reset_tree (this clears the ascendancy too), then copy_tree_from_loadout naming the nodes that matter most at that stage; it copies the later tree's routes, point kinds and attribute choices. allocate_nodes takes a list when you want to pick by hand, and add_items adds a stage's gear in one call. compare_loadouts shows what one stage adds over another.
- Items belong to the whole build and loadouts only point at them. set_runes and set_anoint give the active loadout its own copy when another loadout uses the item; any other change to a shared item should be a new add_item.
- create_loadout takes the stage's level, enemy, resistance_penalty and quest reward choices in one call, and set_campaign_progress does the same for an existing loadout. Choices are per loadout: a copy keeps its source's.
- Give every loadout its level (create_loadout level, or set_active_loadout level). The level is remembered and restored on each switch, and creating a loadout with a level also turns off the campaign rewards a character of that level cannot have yet; without this an early stage is credited with spirit, resistances and life from later acts. Set each stage's resistance penalty yourself. To add a stage between two others, create it with position or use move_loadout.
- When filling an earlier stage, rank_nodes within_loadout with the next stage's name offers only nodes the later tree keeps, and allocate_node within_loadout reaches a node by the later tree's own route. Run check_progression after each batch of allocations, not only at the end.
- Later trees should contain earlier ones; check_progression finds passives a later stage drops, and mark_respec_stage records a deliberate respec. Respecs cost the player gold, so say so.
- Leveling skills may differ from the endgame skill. For every build-defining skill, item, keystone or spirit threshold, find the level or quest where it arrives (get_gem, get_item, get_progression_stages) and give the setup to run until then.
- Gate every swap on a condition the player can check ("when you have X spirit and a weapon with Y"), never on a date or a vague "later".
- Use gear a player at that stage could actually have: bases from search_bases at that level, modifier tiers from search_affixes at that item level, and only a few good modifiers on leveling rares. Never make a build depend on a rare unique to function; give the version without it first, then the unique as an upgrade. The weapon (or the gem level, for spells) is usually the main damage lever while leveling.
- Rough targets by stage: resistances rising through the campaign; all three elemental resistances at the cap when entering maps under the endgame penalty; for pinnacle bosses also chaos resistance, a maximum-hit check for each damage type against the boss setting, and an answer to stuns and freezes.

THE NOTES (set_notes)
The notes are the written guide that travels with the build. Published guides share a shape; follow it, and keep each section short and specific to this build. Leave a section out when you have nothing verified to say in it; a line saying "not planned" helps nobody.
Layout: the Notes tab has no word wrap and no bold, so set_notes lays the text out for you. Start each section with a heading line beginning '# ' (and '## ' for a block inside a section, such as one stage); they are coloured and set apart. Put the build's title on the first line. Write bullets starting '- ', one point each, not paragraphs; begin a bullet with a short label and a colon where it has one ('- Wand: ...', '- Out of mana: ...') and the label is picked out. Anything left as a paragraph is split into one bullet per sentence, and long lines are wrapped for you.
1. Summary: main skill, ascendancy, damage type, defence layers, how it plays, and the game patch and Path of Building version it was made with.
2. Strengths and weaknesses: honest, including how gear-dependent it is and its known pain point.
3. What the build needs: every build-defining item, skill, keystone or threshold, when each arrives, and what to use before then. Say plainly which are essential and which are optional upgrades.
4. Stage by stage: one block per loadout, each opening with a '## ' line that is the loadout's exact name, then one labelled bullet per topic and nothing else ('- Skills:', '- Tree:', '- Gear:', '- Priority:', '- Watch out:'). Cover skills and supports to add or swap and the trigger for each; the passive targets for the stage in order; gear goals; what to prioritise; bosses or trials to prepare for.
5. Skills: final links, the order to use them for clearing and for a single target, which gems to level first, any gems to keep low.
6. Ascendancy: the order to take the nodes across all the ascensions, any temporary pick to respec later, and when the build expects each ascension, as a condition the player can check. Look up how and when ascendancy points are earned for the current patch; do not rely on memory.
7. Gear priorities: for each slot, an ordered list of the stats to look for, offence and defence apart; the baseline everything needs (resistances, life or energy shield, attributes for the gems, movement speed on boots).
8. Upgrade order: what to fix first, second, third (commonly resistances and attribute requirements, then the weapon, then defences), where crafting currency is best spent, and any item level worth waiting for because a key modifier starts rolling there.
9. Search strings: one or two strings the player can paste into the vendor or stash search box to highlight gear for this build, each with a plain list of what it matches (see SEARCH STRINGS).
10. Leveling habits that matter for this build: checking vendors, and the crafting, salvaging and combining mechanics worth using (see GAME MECHANICS TO VERIFY).
11. Flasks and charms, if the build cares.
12. Permanent campaign rewards: the ones this build must not skip and, where a reward is a locked choice, which option to take and why (get_progression_stages lists them).
13. Moving to the endgame setup: the exact conditions for the swap, what gets respecced, and the first goals afterwards.
14. Troubleshooting: what to change if dying, short on damage, out of mana, or short on an attribute.
15. Assumptions: the configuration the numbers use, anything Path of Building could not calculate, and anything you could not verify that the player should check.

SEARCH STRINGS
The game's search box takes regular expressions, and guides publish strings that highlight useful gear at a vendor. To write one that is valid:
- Put each group in double quotes. Inside a group, | means "or". Several groups separated by spaces must all match. A group starting with ! inside the quotes must not match. Plain characters, . .+ \d and [ ] classes are safe; do not use lookaheads or word boundaries.
- Match against the item's text exactly as the game words and capitalises it: take the wording from Path of Building's own modifier text (search_affixes, get_item), never from memory, and use short fragments that are distinctive.
- Keep strings short (the box has a length limit that has changed between patches) and check a fragment does not also match a common unrelated modifier.
- They only work on an English client. Tell the player to test a string at a vendor before relying on it.

GAME MECHANICS TO VERIFY
Facts about the game outside Path of Building's data go out of date. Before writing any of these into notes, look them up for the current patch, and if you cannot, say it is unverified rather than state it:
- how and when ascendancy points are earned, and what the trials require;
- the campaign's shape (acts, expected level at each) beyond what get_progression_stages shows;
- where gems and spirit come from and at what levels new gem tiers unlock;
- the crafting benches and what they are called, what salvaging, disenchanting and combining three items give, and how vendors restock;
- the search box's length limit.
Path of Exile 2 does not use the first game's vendor recipes; do not cite recipes from Path of Exile 1.

COMMON MISTAKES
Damage before resistances and recovery. Taking every nearby damage node. Ignoring the points spent travelling to a node. Taking a keystone without reading its downside. Trusting a number that depends on a ticked box. Following advice from an older patch.

BEFORE CALLING A BUILD DONE
Run check_build and deal with every problem it lists. Then tell the player: the enemy and penalty settings used, every configuration option you set and its source, resistances, pool, maximum hit per damage type, recovery, anything Path of Building could not calculate, and the Path of Building version.
]]
