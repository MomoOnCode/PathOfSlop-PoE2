-- Path of Building agent fork
--
-- Guidance for an agent building Path of Exile 2 characters, returned by the get_build_guide tool.
-- It holds method, not game numbers: numbers change every patch and Path of Building has the
-- current ones, so the guide says which tool to read them from.
--
return [[
HOW TO BUILD A PATH OF EXILE 2 CHARACTER WITH THESE TOOLS

Path of Exile 2 is an action RPG: a campaign, then an endgame of maps and pinnacle bosses. A build is a class and ascendancy (which set where the character starts on a shared passive tree, not what weapon or skill it uses), skill gems with support gems, and gear. The game changes every patch. Never state a game number from memory: read it from this window (get_stats, get_breakdown, get_calcs, search_nodes, search_gems), which holds the current data.

WORKING WITH THE PLAYER
- The player is watching the window. Make one meaningful change at a time, say why, and report the before/after numbers each edit returns.
- Explore with preview_change, rank_nodes and rank_supports (nothing changes on screen), then commit the option you chose so the player sees it.
- Rankings measure one stat. Read what a node or gem does before taking it: the top damage pick can remove a defence the build relies on.

ORDER OF WORK
1. One engine. Pick one main skill and one way of dealing damage (hits, crits, an ailment, or damage over time) and make it work on ordinary gear. Splitting investment leaves everything weak.
2. Make the numbers honest before optimising (see LOOKING THINGS UP
- get_gem shows a gem's requirements, costs and stat lines. search_bases finds the item bases a character of a given level can wear, and search_affixes the modifiers and ranges that can roll on one. Write rares on a base that fits the stage, not on a starter base.
- Searches return a page: when total is larger than what came back, pass offset to read on.
- Set the level for a stage first (set_level). allocate_node then reports passive points used and left for that level.
- Some skills, triggered ones especially, get no DPS figure from Path of Building. Judge them by AverageDamage per hit and say that uptime and trigger rate are your own estimate.

HONEST NUMBERS).
3. Scale each damage layer a little rather than one layer a lot. Layers multiply each other: base damage (weapon for attacks, gem level for spells), added damage, "increased" modifiers (all summed into one multiplier, so each new one is worth less), "more" modifiers (each multiplies separately), critical hits, speed and hit chance, the enemy's resistance (lowered by exposure, curses and penetration), and debuffs that make the enemy take more damage. If one layer is missing, adding it beats stacking another.
4. Defence in layers: avoid (evasion, block), mitigate (resistances, armour), and recover (regeneration, leech, energy shield recharge, flasks), on top of a pool of life or energy shield. Commit to one main layer plus a pool. Know each layer's gap: armour does little against large hits and is mainly for physical damage; evasion does nothing against damage over time; energy shield needs a recharge or recovery plan. Check get_breakdown rather than assuming.
5. Sustain. The skill must be affordable: check mana cost against mana and regeneration again after every speed increase, and keep spirit within what the build has.
6. Requirements. Gear, gems and supports need strength, dexterity or intelligence. A gear swap can silently break them.

HONEST NUMBERS
- Set the enemy to the content you are claiming (set_config_option enemyIsBoss) and the resistance penalty to the right act or endgame. Say which you used.
- A configuration box (enemy shocked, charges, stages, "recently" effects, flasks) may only be ticked if the build has a real source for it with realistic uptime. Effects that need kills do not exist on a boss.
- Full DPS should include only skills that really are used together.
- Maximum hit taken per damage type answers "will this one-shot me". Effective hit pool is a modelled average and is not the same thing.
- Lines Path of Building does not understand (list_unsupported_mods) are missing from the numbers. Do not paper over them with custom modifiers unless you tell the player exactly what you assumed.
- Judge damage as sustained damage on a boss with realistic uptime, not a peak.

PROGRESSION (GUIDES)
- A guide is a set of loadouts, one per stage (for example each act, early maps, endgame), each copied from the one before with create_loadout and then edited. Later trees should contain earlier ones; check_progression finds passives a later stage drops, and mark_respec_stage records a deliberate respec.
- Leveling skills may differ from the endgame skill. Say when to swap and what the swap needs.
- Use gear a player at that stage could actually have. Never make a build depend on a rare unique to function; offer the budget version first. Give every gear slot a job and upgrade the weakest.
- Rough targets by stage: resistances rising through the campaign; all three elemental resistances at the cap when entering maps under the endgame penalty; for pinnacle bosses also chaos resistance, a maximum-hit check for each damage type against the boss setting, and an answer to stuns and freezes.
- Write the plan into the build's notes (set_notes) so it travels with the build.

COMMON MISTAKES
Damage before resistances and recovery. Taking every nearby damage node. Ignoring the points spent travelling to a node. Taking a keystone without reading its downside. Trusting a number that depends on a ticked box. Following advice from an older patch.

BEFORE CALLING A BUILD DONE
Run check_build and deal with every problem it lists. Then tell the player: the enemy and penalty settings used, every configuration option you set and its source, resistances, pool, maximum hit per damage type, recovery, anything Path of Building could not calculate, and the Path of Building version.
]]
