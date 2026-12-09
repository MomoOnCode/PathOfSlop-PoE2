-- Path of Building agent fork
--
-- Module: Adapter
-- The only file that reaches into PoB's own objects. Tools call these functions and never touch
-- PoB classes directly, so an upstream rename is fixed here and nowhere else.
--
local Adapter = { }

-- Sidebar stats reported by the summary, in display order
local SUMMARY_STATS = {
	"Life", "Mana", "EnergyShield", "Spirit", "Armour", "Evasion",
	"FireResist", "ColdResist", "LightningResist", "ChaosResist",
	"Str", "Dex", "Int",
	"TotalDPS", "CombinedDPS", "FullDPS", "TotalEHP",
}

--- The build open in the window. Raises when the build list is showing instead.
function Adapter.GetBuild()
	if not main or main.mode ~= "BUILD" then
		error("No build is open in the Path of Building window", 0)
	end
	local build = main.modes["BUILD"]
	if not build or not build.spec or not build.calcsTab then
		error("The build is still loading", 0)
	end
	return build
end

function Adapter.GetPobVersion()
	return tostring(launch.versionNumber or "unknown")
end

function Adapter.GetBuildSummary()
	local build = Adapter.GetBuild()
	local spec = build.spec
	local used, ascendancyUsed = spec:CountAllocNodes()
	local mainGroup = build.skillsTab and build.skillsTab.socketGroupList[build.mainSocketGroup]
	local output = build.calcsTab.mainOutput or { }
	local stats = setmetatable({ }, { __jsontype = "object" })
	for _, name in ipairs(SUMMARY_STATS) do
		local value = output[name]
		if type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge then
			stats[name] = value
		end
	end
	return {
		name = build.buildName,
		fileName = build.dbFileName or nil,
		unsaved = build.unsaved and true or false,
		className = spec.curClassName,
		ascendancyName = spec.curAscendClassName,
		level = build.characterLevel,
		passivePointsUsed = used,
		ascendancyPointsUsed = ascendancyUsed,
		mainSkill = mainGroup and (mainGroup.displayLabel or mainGroup.label) or nil,
		gameVersion = build.targetVersion,
		pobVersion = Adapter.GetPobVersion(),
		stats = stats,
	}
end

return Adapter
