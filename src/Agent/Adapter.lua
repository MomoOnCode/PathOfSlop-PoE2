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

--- Passive points a tree uses, as the game counts them: weapon set points come in pairs (one
--- point buys a node in each set), so only the larger set's count is added to the ordinary ones.
function Adapter.CountPoints(spec)
	local used, ascendancyUsed, _, sockets, weaponSet1, weaponSet2 = spec:CountAllocNodes()
	weaponSet1, weaponSet2 = weaponSet1 or 0, weaponSet2 or 0
	return used - math.min(weaponSet1, weaponSet2), ascendancyUsed, weaponSet1, weaponSet2, sockets
end

function Adapter.GetBuildSummary()
	local build = Adapter.GetBuild()
	local spec = build.spec
	local used, ascendancyUsed = Adapter.CountPoints(spec)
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

-- Reading stats ------------------------------------------------------------------------

--- Removes PoB colour codes (^7, ^xRRGGBB) from text.
function Adapter.Plain(text)
	return (StripEscapes(tostring(text)))
end

local function isFinite(value)
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

--- The calc actor ("player" or "minion") for the main skill, as shown in the sidebar.
local function getActor(build, actorName)
	local actor = build.calcsTab.mainEnv[actorName or "player"]
	if not actor then
		error("This build has no " .. tostring(actorName) .. " to read stats from", 0)
	end
	return actor
end

--- Looks up "Life" or "MainHand.Accuracy" in an output table.
local function readOutput(output, name)
	local parent, child = name:match("^([^.]+)%.([^.]+)$")
	if parent then
		return type(output[parent]) == "table" and output[parent][child] or nil
	end
	return output[name]
end

--- The stats listed in the sidebar, in order, with the values PoB shows.
--- build defaults to the open build; a comparison build can be passed instead.
function Adapter.GetSidebarStats(actorName, build)
	build = build or Adapter.GetBuild()
	local actor = getActor(build, actorName)
	local output = actor.output
	local skillFlags = actor.mainSkill.activeEffect.statSet.skillFlags
	local statList = (actorName == "minion") and build.minionDisplayStats or build.displayStats
	local list = { }
	for _, statData in ipairs(statList) do
		if statData.stat and statData.stat ~= "SkillDPS" and not statData.hideStat
			and (not statData.flag or skillFlags[statData.flag]) and not (statData.notFlag and skillFlags[statData.notFlag]) then
			local value = output[statData.stat]
			if value and statData.childStat then
				value = value[statData.childStat]
			end
			local shown
			if statData.condFunc then
				shown = value and statData.condFunc(value, output)
			else
				shown = value and value ~= 0
			end
			if shown and isFinite(value) then
				list[#list + 1] = {
					stat = statData.childStat and (statData.stat .. "." .. statData.childStat) or statData.stat,
					label = Adapter.Plain(statData.label or statData.stat),
					value = value,
				}
			end
		end
	end
	return list
end

--- A flat name -> value table of the sidebar stats, for before/after comparisons.
function Adapter.SnapshotStats()
	local snapshot = { }
	for _, entry in ipairs(Adapter.GetSidebarStats("player")) do
		snapshot[entry.stat] = entry.value
	end
	-- A minion skill's numbers are the minion's, not the player's
	local build = Adapter.GetBuild()
	if build.calcsTab.mainEnv and build.calcsTab.mainEnv.minion then
		local ok, stats = pcall(Adapter.GetSidebarStats, "minion")
		if ok then
			for _, entry in ipairs(stats) do
				snapshot["Minion." .. entry.stat] = entry.value
			end
		end
	end
	-- A copy of every plain number in the output, for stats the sidebar is not showing
	local raw = { }
	for name, value in pairs(getActor(build, "player").output) do
		if type(value) == "number" and isFinite(value) then
			raw[name] = value
		end
	end
	return snapshot, raw
end

--- Values of named output stats. Unknown names come back as missing.
function Adapter.GetOutputValues(names, actorName)
	local output = getActor(Adapter.GetBuild(), actorName).output
	local values, missing = setmetatable({ }, { __jsontype = "object" }), { }
	for _, name in ipairs(names) do
		local value = readOutput(output, name)
		if isFinite(value) or type(value) == "string" or type(value) == "boolean" then
			values[name] = value
		else
			missing[#missing + 1] = name
		end
	end
	return values, missing
end

--- Every numeric output stat whose name contains the text (case ignored).
function Adapter.SearchOutput(text, actorName)
	local output = getActor(Adapter.GetBuild(), actorName).output
	local values = setmetatable({ }, { __jsontype = "object" })
	text = text:lower()
	for name, value in pairs(output) do
		if type(name) == "string" then
			if isFinite(value) and name:lower():find(text, 1, true) then
				values[name] = value
			elseif type(value) == "table" then
				for child, childValue in pairs(value) do
					local full = name .. "." .. tostring(child)
					if isFinite(childValue) and full:lower():find(text, 1, true) then
						values[full] = childValue
					end
				end
			end
		end
	end
	return values
end

-- Breakdowns ----------------------------------------------------------------------------

local breakdownControl

--- Turns the sections PoB would draw in a breakdown popup into plain tables.
local function renderSections(sectionList)
	local sections = { }
	for _, section in ipairs(sectionList) do
		if section.type == "TEXT" then
			local lines = { }
			for _, line in ipairs(section.lines) do
				lines[#lines + 1] = Adapter.Plain(line)
			end
			sections[#sections + 1] = { lines = lines }
		elseif section.type == "TABLE" then
			local columns, rows = { }, { }
			for _, col in ipairs(section.colList) do
				local used = false
				for _, row in ipairs(section.rowList) do
					if row[col.key] and row[col.key] ~= "" then
						used = true
						break
					end
				end
				if used then
					columns[#columns + 1] = col
				end
			end
			for _, row in ipairs(section.rowList) do
				local out = setmetatable({ }, { __jsontype = "object" })
				for _, col in ipairs(columns) do
					if row[col.key] ~= nil and row[col.key] ~= "" then
						out[Adapter.Plain(col.label)] = Adapter.Plain(row[col.key])
					end
				end
				rows[#rows + 1] = out
			end
			sections[#sections + 1] = {
				label = section.label and Adapter.Plain(section.label) or nil,
				rows = rows,
				footer = section.footer and Adapter.Plain(section.footer) or nil,
			}
		end
	end
	return sections
end

--- The breakdown PoB shows when a stat is hovered: how the number was reached and which mods feed it.
function Adapter.GetBreakdown(stat, actorName)
	local build = Adapter.GetBuild()
	actorName = actorName or "player"
	local actor = getActor(build, actorName)
	if not breakdownControl or breakdownControl.calcsTab ~= build.calcsTab then
		-- A private copy of PoB's breakdown popup, never drawn; it only formats the data
		breakdownControl = new("CalcBreakdownControl"):CalcBreakdownControl(build.calcsTab)
		breakdownControl.envName = "mainEnv"
		breakdownControl.clearDisplayFunc = function() end
	end
	local modNames, ignoredSections
	local statList = (actorName == "minion") and build.minionDisplayStats or build.displayStats
	for _, statData in ipairs(statList) do
		local name = statData.stat and (statData.childStat and (statData.stat .. "." .. statData.childStat) or statData.stat)
		if name == stat or statData.breakdown == stat then
			stat = build:GetStatBreakdownKey(statData, actorName) or stat
			modNames = statData.modNames
			if statData.ignoredSections then
				ignoredSections = { }
				for _, label in ipairs(statData.ignoredSections) do
					ignoredSections[label] = true
				end
			end
			break
		end
	end
	local displayData = build:GetSidebarBreakdown(stat, modNames, ignoredSections, actorName)
	breakdownControl:SetBreakdownData()
	breakdownControl:SetBreakdownData(displayData, false, actorName)
	local sections = breakdownControl.shown and renderSections(breakdownControl.sectionList) or { }
	breakdownControl:SetBreakdownData()
	local value = readOutput(actor.output, stat)
	return {
		stat = stat,
		value = isFinite(value) and value or nil,
		sections = sections,
	}
end

--- The Calcs tab as data: every section, row and value that applies to the skill selected on that tab.
function Adapter.GetCalcSections(filter)
	local build = Adapter.GetBuild()
	local calcsTab = build.calcsTab
	local actor = calcsTab.calcsEnv.player
	filter = filter and filter:lower()
	local sections = { }
	for _, section in ipairs(calcsTab.sectionList) do
		if calcsTab:CheckFlag(section, actor, actor) then
			for _, subSection in ipairs(section.subSection) do
				local rows = { }
				for _, row in ipairs(subSection.data) do
					if row.label and calcsTab:CheckFlag(row, actor, actor) then
						local values, stats = { }, { }
						for _, colData in ipairs(row) do
							if colData.format then
								local ok, text = pcall(section.FormatStr, section, colData.format, actor, colData)
								values[#values + 1] = ok and Adapter.Plain(text) or "?"
								for name in colData.format:gmatch("output:([%a%.:]+)}") do
									stats[#stats + 1] = name
								end
							end
						end
						local label = Adapter.Plain(row.label)
						local sectionLabel = Adapter.Plain(subSection.label or "")
						if #values > 0 and (not filter or label:lower():find(filter, 1, true) or sectionLabel:lower():find(filter, 1, true)) then
							-- One stat per value names the columns; rows without stat names follow the row above
							rows[#rows + 1] = { label = label, values = values, stats = #stats > 0 and stats or nil }
						end
					end
				end
				if #rows > 0 then
					sections[#sections + 1] = { section = Adapter.Plain(subSection.label or ""), rows = rows }
				end
			end
		end
	end
	return sections
end

-- Unsupported mods ------------------------------------------------------------------------

local MOD_LINE_LISTS = { "enchantModLines", "runeModLines", "implicitModLines", "explicitModLines", "buffModLines" }

--- Mod lines PoB shows in red: text it could not turn into numbers, wholly or in part.
function Adapter.GetUnsupportedMods()
	local build = Adapter.GetBuild()
	local found = { }
	for _, slot in pairs(build.itemsTab.slots) do
		local item = slot.selItemId and build.itemsTab.items[slot.selItemId]
		if item then
			for _, listName in ipairs(MOD_LINE_LISTS) do
				for _, modLine in ipairs(item[listName] or { }) do
					if modLine.extra and item:CheckModLineVariant(modLine) then
						found[#found + 1] = {
							source = "item",
							name = Adapter.Plain(item.name),
							slot = slot.slotName,
							line = Adapter.Plain(modLine.line),
							unparsed = Adapter.Plain(modLine.extra),
						}
					end
				end
			end
		end
	end
	for _, node in pairs(build.spec.allocNodes) do
		for index, line in ipairs(node.sd or { }) do
			local mod = node.mods and node.mods[index]
			if line ~= " " and mod and (mod.extra or not mod.list) then
				found[#found + 1] = {
					source = "passive",
					name = node.dn,
					nodeId = node.id,
					line = Adapter.Plain(line),
					unparsed = mod.extra and Adapter.Plain(mod.extra) or nil,
				}
			end
		end
	end
	table.sort(found, function(a, b)
		if a.source ~= b.source then
			return a.source < b.source
		end
		return a.name < b.name
	end)
	return found
end

-- Recalculating ---------------------------------------------------------------------------

--- PoB recalculates on its next frame after an edit. This does the same at once if it has not yet.
function Adapter.EnsureCalculated()
	local build = Adapter.GetBuild()
	if build.buildFlag then
		wipeGlobalCache()
		build.outputRevision = build.outputRevision + 1
		build.buildFlag = false
		build.calcsTab:BuildOutput()
		build:RefreshStatList()
	end
end

--- Warnings PoB shows under the sidebar, e.g. too many passive points.
function Adapter.GetWarnings()
	local build = Adapter.GetBuild()
	local warnings = { }
	for _, line in pairs(build.controls.warnings.lines or { }) do
		warnings[#warnings + 1] = Adapter.Plain(line)
	end
	return warnings
end

-- Window ------------------------------------------------------------------------------------

local VIEW_MODES = { tree = "TREE", skills = "SKILLS", items = "ITEMS", calcs = "CALCS", config = "CONFIG", notes = "NOTES", party = "PARTY", import = "IMPORT", compare = "COMPARE" }

--- Switches the tab shown in the window.
function Adapter.ShowTab(name)
	local mode = VIEW_MODES[tostring(name):lower()]
	if not mode then
		error("Unknown tab '" .. tostring(name) .. "'. Use tree, skills, items, calcs, config, notes, party, import or compare", 0)
	end
	Adapter.GetBuild().viewMode = mode
end

function Adapter.GetShownTab()
	return Adapter.GetBuild().viewMode:lower()
end

local UNDO_AREAS = {
	tree = function(build) return build.spec end,
	skills = function(build) return build.skillsTab end,
	items = function(build) return build.itemsTab end,
	config = function(build) return build.configTab end,
}

--- Undo or redo the last edit in one area, like Ctrl+Z on that tab.
function Adapter.Undo(area, redo)
	local build = Adapter.GetBuild()
	local getter = UNDO_AREAS[tostring(area):lower()]
	if not getter then
		error("Unknown area '" .. tostring(area) .. "'. Use tree, skills, items or config", 0)
	end
	local target = getter(build)
	local stack = redo and target.redo or target.undo
	if not stack or #stack == 0 then
		error("Nothing to " .. (redo and "redo" or "undo") .. " in " .. area, 0)
	end
	if redo then
		target:Redo()
	else
		target:Undo()
	end
	build.buildFlag = true
end

-- Build files and codes ------------------------------------------------------------------

function Adapter.HasBuild()
	return main.mode == "BUILD" and main.modes["BUILD"].spec ~= nil
end

function Adapter.IsUnsaved()
	return Adapter.HasBuild() and main.modes["BUILD"].unsaved and true or false
end

--- Tells PoB not to write the open build to disk as it is replaced. Run from source, PoB saves
--- a build whenever it closes it, which would turn "discard unsaved changes" into a save.
local function leaveWithoutSaving()
	if Adapter.HasBuild() then
		main.modes["BUILD"].abortSave = true
	end
end

function Adapter.OpenNewBuild()
	leaveWithoutSaving()
	main:SetMode("BUILD", false, "Unnamed build")
end

function Adapter.OpenBuildXML(xmlText, name)
	-- Check it first: PoB closes the open build before it finds out the XML is bad
	local dbXML, errMsg = common.xml.ParseXML(xmlText)
	if errMsg or not dbXML or not dbXML[1] or dbXML[1].elem ~= "PathOfBuilding2" then
		error("That is not a Path of Building (PoE2) build" .. (errMsg and (": " .. tostring(errMsg)) or ""), 0)
	end
	leaveWithoutSaving()
	main:SetMode("BUILD", false, name or "Imported build", xmlText)
end

--- Turns a share code into build XML, or returns nil if it is not one.
function Adapter.DecodeBuildCode(code)
	code = code:gsub("%s+", "")
	if code == "" or code:match("[^%w%-_=+/]") then
		return nil
	end
	local ok, xmlText = pcall(function()
		return Inflate(common.base64.decode(code:gsub("-", "+"):gsub("_", "/")))
	end)
	if ok and type(xmlText) == "string" and xmlText:match("<PathOfBuilding") then
		return xmlText
	end
	return nil
end

--- The share code for the open build, as the Import/Export tab generates it.
function Adapter.EncodeBuildCode()
	local build = Adapter.GetBuild()
	local xmlText = build:SaveDB("code")
	if not xmlText then
		error("Path of Building could not serialise the build", 0)
	end
	return (common.base64.encode(Deflate(xmlText)):gsub("+", "-"):gsub("/", "_"))
end

--- Resolves a build name or relative path inside PoB's builds folder. Paths outside it are refused.
local function resolveBuildFile(name)
	name = tostring(name):gsub("\\", "/"):gsub("^%s+", ""):gsub("%s+$", "")
	local root = main.buildPath:gsub("\\", "/")
	if name:sub(1, #root):lower() == root:lower() then
		name = name:sub(#root + 1)
	end
	if name == "" or name:match("^/") or name:match("^%a:") or name:match("%.%.") or name:match('[:%*%?"<>|%c]') then
		error("Build files must be inside the builds folder: " .. main.buildPath, 0)
	end
	if not name:lower():match("%.xml$") then
		name = name .. ".xml"
	end
	local subPath, fileName = name:match("^(.*/)([^/]+)$")
	if not subPath then
		subPath, fileName = "", name
	end
	return main.buildPath .. subPath .. fileName, (fileName:gsub("%.[xX][mM][lL]$", "")), subPath
end

local function fileExists(path)
	local file = io.open(path, "r")
	if file then
		file:close()
		return true
	end
	return false
end

function Adapter.OpenBuildFile(name)
	local path, buildName = resolveBuildFile(name)
	if not fileExists(path) then
		error("No build file at " .. path, 0)
	end
	leaveWithoutSaving()
	main:SetMode("BUILD", path, buildName)
	return path
end

--- Saves the open build. With a name, saves it under that name in the builds folder.
function Adapter.SaveBuild(name, overwrite)
	local build = Adapter.GetBuild()
	if name and name ~= "" then
		local path, buildName, subPath = resolveBuildFile(name)
		if path ~= build.dbFileName and fileExists(path) and not overwrite then
			error("A build named '" .. buildName .. "' already exists. Pass force=true to overwrite it", 0)
		end
		if subPath ~= "" then
			MakeDir(main.buildPath .. subPath)
		end
		build.dbFileName = path
		build.buildName = buildName
		build.dbFileSubPath = subPath
	elseif not build.dbFileName then
		error("This build has never been saved. Give it a name", 0)
	end
	if build:SaveDBFile() then
		error("Path of Building could not write " .. tostring(build.dbFileName), 0)
	end
	build.spec:SetWindowTitleWithBuildClass()
	return build.dbFileName
end

--- Build files and folders in one folder of the builds directory.
function Adapter.ListBuildFiles(subPath)
	subPath = tostring(subPath or ""):gsub("\\", "/")
	if subPath ~= "" and not subPath:match("/$") then
		subPath = subPath .. "/"
	end
	if subPath:match("%.%.") or subPath:match("^/") or subPath:match("^%a:") then
		error("Folder must be inside the builds folder", 0)
	end
	local builds, folders = { }, { }
	local handle = NewFileSearch(main.buildPath .. subPath .. "*.xml")
	while handle do
		builds[#builds + 1] = subPath .. handle:GetFileName():gsub("%.xml$", "")
		if not handle:NextFile() then
			break
		end
	end
	handle = NewFileSearch(main.buildPath .. subPath .. "*", true)
	while handle do
		folders[#folders + 1] = subPath .. handle:GetFileName()
		if not handle:NextFile() then
			break
		end
	end
	table.sort(builds)
	table.sort(folders)
	return builds, folders
end

--- Starts downloading a build from a build-site link. state.done is set when it finishes.
function Adapter.DownloadBuildLink(link)
	local state = { }
	for _, site in ipairs(buildSites.websiteList) do
		if link:match(site.matchURL) then
			buildSites.DownloadBuild(link, site, function(isSuccess, data)
				state.done = true
				if isSuccess then
					state.code = data
				else
					state.error = tostring(data)
				end
			end)
			return state
		end
	end
	local names = { }
	for _, site in ipairs(buildSites.websiteList) do
		names[#names + 1] = site.label
	end
	error("Not a link Path of Building can import. Supported sites: " .. table.concat(names, ", "), 0)
end

-- Character -----------------------------------------------------------------------------

local function findByName(list, name, what)
	local wanted = tostring(name):lower()
	local names = { }
	for id, entry in pairs(list) do
		if entry.name:lower() == wanted then
			return id, entry
		end
		names[#names + 1] = entry.name
	end
	table.sort(names)
	error("Unknown " .. what .. " '" .. tostring(name) .. "'. Choices: " .. table.concat(names, ", "), 0)
end

--- Changes class. Refuses when that would wipe the tree, unless force is set.
function Adapter.SetClass(name, force)
	local build = Adapter.GetBuild()
	local spec = build.spec
	local classId = findByName(spec.tree.classes, name, "class")
	if classId == spec.curClassId then
		return
	end
	if spec:CountAllocNodes() > 0 and not spec:IsClassConnected(classId) and not force then
		error("Changing class to " .. name .. " resets the passive tree, because the tree is not connected to that class's start. Pass force=true to do it", 0)
	end
	spec:SelectClass(classId)
	spec:AddUndoState()
	spec:SetWindowTitleWithBuildClass()
	build.treeTab.viewer.searchStrCached = ""
	build.buildFlag = true
end

function Adapter.SetAscendancy(name)
	local build = Adapter.GetBuild()
	local spec = build.spec
	local ascendId = findByName(spec.tree.classes[spec.curClassId].classes, name, "ascendancy for " .. spec.curClassName)
	if ascendId ~= spec.curAscendClassId then
		spec:SelectAscendClass(ascendId)
		spec:AddUndoState()
		spec:SetWindowTitleWithBuildClass()
		build.buildFlag = true
	end
end

function Adapter.SetLevel(level)
	local build = Adapter.GetBuild()
	level = math.floor(tonumber(level) or 0)
	if level < 1 or level > 100 then
		error("Level must be between 1 and 100", 0)
	end
	build.characterLevel = level
	build.characterLevelAutoMode = false
	build.controls.characterLevel:SetText(level)
	build.controls.levelScalingButton.label = "Manual"
	build.configTab:BuildModList()
	build.modFlag = true
	build.buildFlag = true
end

-- Passive tree ---------------------------------------------------------------------------

local ATTRIBUTES = { str = 1, strength = 1, dex = 2, dexterity = 2, int = 3, intelligence = 3 }
local ATTRIBUTE_NAMES = { "Strength", "Dexterity", "Intelligence" }
local HIDDEN_NODE_TYPES = { ClassStart = true, AscendClassStart = true, OnlyImage = true, Mastery = true }

local function describeNode(node, withStats)
	local out = {
		id = node.id,
		name = node.dn,
		type = node.isAttribute and "Attribute" or node.type,
		ascendancy = node.ascendancyName,
		allocated = node.alloc and true or false,
		weaponSet = (node.alloc and (node.allocMode or 0) > 0) and node.allocMode or nil,
	}
	if not node.alloc then
		out.pointsToReach = node.path and #node.path or nil
		out.reachable = node.path ~= nil
		if not node.path then
			local spec = Adapter.GetBuild().spec
			if node.ascendancyName and node.ascendancyName ~= spec.curAscendClassBaseName and node.ascendancyName ~= spec.curAscendClassName then
				out.unreachableBecause = "it belongs to the " .. node.ascendancyName .. " ascendancy, which this character has not chosen"
			elseif node.recipe and #node.recipe >= 1 then
				out.unreachableBecause = "it is not connected to the tree: it can only be gained by anointing it onto an amulet (set_anoint)"
			elseif node.unlockConstraint then
				out.unreachableBecause = "it is locked until another node is allocated"
			else
				out.unreachableBecause = "nothing allocated connects to it (for example it sits behind another class's start or an unchosen ascendancy)"
			end
		end
	end
	if withStats then
		local stats = { }
		for _, line in ipairs(node.sd or { }) do
			if line ~= " " then
				stats[#stats + 1] = Adapter.Plain(line)
			end
		end
		out.stats = stats
	end
	return out
end

--- True for ascendancy nodes of an ascendancy the character has not picked.
local function isOtherAscendancy(spec, node)
	return node.ascendancyName and node.ascendancyName ~= spec.curAscendClassBaseName and node.ascendancyName ~= spec.curAscendClassName
end

--- Finds a node by id, or by exact name when only one node has that name.
function Adapter.FindNode(idOrName)
	local spec = Adapter.GetBuild().spec
	local id = tonumber(idOrName)
	if id then
		local node = spec.nodes[id]
		if not node or HIDDEN_NODE_TYPES[node.type] then
			error("No passive node with id " .. tostring(idOrName), 0)
		end
		return node
	end
	local wanted = tostring(idOrName):lower()
	local matches = { }
	for _, node in pairs(spec.nodes) do
		if not HIDDEN_NODE_TYPES[node.type] and node.dn and node.dn:lower() == wanted and not isOtherAscendancy(spec, node) then
			matches[#matches + 1] = node
		end
	end
	if #matches == 0 then
		error("No passive node named '" .. tostring(idOrName) .. "'. Use search_nodes to find it", 0)
	elseif #matches > 1 then
		error(#matches .. " passive nodes are named '" .. tostring(idOrName) .. "'. Use search_nodes and pass the id of the one you want", 0)
	end
	return matches[1]
end

--- Passive nodes whose name or stat text contains every word of the query, nearest first.
function Adapter.SearchNodes(query, options)
	local spec = Adapter.GetBuild().spec
	options = options or { }
	local words = { }
	for word in tostring(query or ""):lower():gmatch("%S+") do
		words[#words + 1] = word
	end
	local wantType = options.type and options.type:lower()
	local found = { }
	for _, node in pairs(spec.nodes) do
		local nodeType = node.isAttribute and "attribute" or tostring(node.type):lower()
		if not HIDDEN_NODE_TYPES[node.type] and node.dn
			and (not wantType or nodeType == wantType)
			and (options.allocated == nil or (node.alloc and true or false) == options.allocated)
			and (options.allAscendancies or not isOtherAscendancy(spec, node)) then
			local text = (node.dn .. "\n" .. (node.ascendancyName or "") .. "\n" .. table.concat(node.sd or { }, "\n")):lower()
			local matched = true
			for _, word in ipairs(words) do
				if not text:find(word, 1, true) then
					matched = false
					break
				end
			end
			if matched then
				found[#found + 1] = node
			end
		end
	end
	table.sort(found, function(a, b)
		local distA = a.alloc and 0 or (a.path and #a.path or 999)
		local distB = b.alloc and 0 or (b.path and #b.path or 999)
		if distA ~= distB then
			return distA < distB
		end
		return a.id < b.id
	end)
	local limit = math.max(1, math.min(tonumber(options.limit) or 25, 200))
	local offset = math.max(0, tonumber(options.offset) or 0)
	local list = { }
	for index = offset + 1, math.min(#found, offset + limit) do
		list[#list + 1] = describeNode(found[index], true)
	end
	return list, #found
end

function Adapter.GetPointCounts()
	local build = Adapter.GetBuild()
	local used, ascendancyUsed, weaponSet1, weaponSet2, sockets = Adapter.CountPoints(build.spec)
	return {
		passivePointsUsed = used,
		ascendancyPointsUsed = ascendancyUsed,
		weaponSet1PointsUsed = weaponSet1,
		weaponSet2PointsUsed = weaponSet2,
		jewelSocketsAllocated = sockets,
	}
end

--- Allocates a node and the shortest path to it. Returns the nodes that were added.
function Adapter.AllocateNode(idOrName, options)
	local build = Adapter.GetBuild()
	local spec = build.spec
	options = options or { }
	local node = Adapter.FindNode(idOrName)
	if node.alloc then
		error(node.dn .. " is already allocated", 0)
	elseif not node.path then
		error(node.dn .. " cannot be reached from the current tree", 0)
	end
	local weaponSet = tonumber(options.weaponSet) or 0
	if weaponSet < 0 or weaponSet > 2 then
		error("weaponSet must be 0 (normal), 1 or 2", 0)
	end
	if options.attribute then
		local index = ATTRIBUTES[tostring(options.attribute):lower()]
		if not index then
			error("attribute must be Strength, Dexterity or Intelligence", 0)
		end
		spec.attributeIndex = index
	end
	local before = { }
	for id in pairs(spec.allocNodes) do
		before[id] = true
	end
	local nodeId, nodeName = node.id, node.dn
	local modesBefore = { }
	for id, allocNode in pairs(spec.allocNodes) do
		modesBefore[id] = allocNode.allocMode or 0
	end
	local previousMode = spec.allocMode
	spec.allocMode = weaponSet
	if node.isAttribute then
		spec:SwitchAttributeNode(nodeId, spec.attributeIndex or 1)
		node = spec.nodes[nodeId]
	end
	local pathIds = { }
	for index, pathNode in ipairs(node.path) do
		pathIds[index] = pathNode.id
	end
	spec:AllocNode(node)
	spec.allocMode = previousMode
	-- Attribute nodes on the way can each take their own choice, nearest first
	if type(options.attributes) == "table" and #options.attributes > 0 then
		local position, switched = 0, false
		for index = #pathIds, 1, -1 do
			local pathNode = spec.nodes[pathIds[index]]
			if pathNode and pathNode.alloc and not before[pathNode.id] and spec.tree.nodes[pathNode.id] and spec.tree.nodes[pathNode.id].isAttribute then
				position = position + 1
				local choice = options.attributes[position] or options.attributes[#options.attributes]
				local index = ATTRIBUTES[tostring(choice):lower()]
				if not index then
					error("attributes must each be Strength, Dexterity or Intelligence", 0)
				end
				spec:SwitchAttributeNode(pathNode.id, index)
				switched = true
			end
		end
		if switched then
			spec:BuildAllDependsAndPaths()
		end
	end
	-- Path of Building may take another route than the shortest one (it does for weapon set
	-- points), so list everything that is newly allocated: the expected path first, then the rest
	local added, listed = { }, { }
	local function list(allocNode)
		if allocNode and not before[allocNode.id] and not listed[allocNode.id] and not HIDDEN_NODE_TYPES[allocNode.type] then
			listed[allocNode.id] = true
			local entry = describeNode(allocNode, false)
			if spec.tree.nodes[allocNode.id] and spec.tree.nodes[allocNode.id].isAttribute then
				entry.attribute = allocNode.dn
			end
			added[#added + 1] = entry
		end
	end
	for index = #pathIds, 1, -1 do
		list(spec.allocNodes[pathIds[index]])
	end
	local others = { }
	for id in pairs(spec.allocNodes) do
		if not before[id] and not listed[id] then
			others[#others + 1] = id
		end
	end
	table.sort(others)
	for _, id in ipairs(others) do
		list(spec.allocNodes[id])
	end
	if #added == 0 then
		error("Path of Building would not allocate " .. nodeName .. " as a weapon set " .. weaponSet .. " point: the way to it runs through nodes of the other weapon set, or through nodes a weapon set point cannot be (keystones, jewel sockets). Allocate the way there as ordinary points first (allocate_node without weapon_set), then the node itself with weapon_set", 0)
	end
	local converted = { }
	for id, mode in pairs(modesBefore) do
		local allocNode = spec.allocNodes[id]
		if allocNode and (allocNode.allocMode or 0) ~= mode then
			converted[#converted + 1] = { id = id, name = allocNode.dn, was = mode == 0 and "ordinary" or ("weapon set " .. mode), becomes = (allocNode.allocMode or 0) == 0 and "ordinary" or ("weapon set " .. allocNode.allocMode) }
		end
	end
	spec:AddUndoState()
	build.buildFlag = true
	return added, converted
end

--- Deallocates a node and everything that only connects to the tree through it.
function Adapter.DeallocateNode(idOrName)
	local build = Adapter.GetBuild()
	local spec = build.spec
	local node = Adapter.FindNode(idOrName)
	if not node.alloc then
		error(node.dn .. " is not allocated", 0)
	end
	local before = { }
	for id, allocNode in pairs(spec.allocNodes) do
		before[id] = { id = id, name = allocNode.dn, type = (spec.tree.nodes[id] and spec.tree.nodes[id].isAttribute) and "Attribute" or allocNode.type, weaponSet = (allocNode.allocMode or 0) ~= 0 and allocNode.allocMode or nil }
	end
	spec:DeallocNode(node)
	spec:BuildAllDependsAndPaths()
	-- Everything that is gone, including weapon set nodes that hung from the removed ones
	local removed = { }
	for id, entry in pairs(before) do
		if not spec.allocNodes[id] and not HIDDEN_NODE_TYPES[entry.type] then
			removed[#removed + 1] = entry
		end
	end
	table.sort(removed, function(a, b)
		return a.id < b.id
	end)
	spec:AddUndoState()
	build.buildFlag = true
	return removed
end

--- Changes which attribute an allocated attribute node gives.
function Adapter.SetNodeAttribute(idOrName, attribute)
	local build = Adapter.GetBuild()
	local spec = build.spec
	local node = Adapter.FindNode(idOrName)
	local index = ATTRIBUTES[tostring(attribute):lower()]
	if not index then
		error("attribute must be Strength, Dexterity or Intelligence", 0)
	elseif not spec.tree.nodes[node.id] or not spec.tree.nodes[node.id].isAttribute then
		error(node.dn .. " is not an attribute node", 0)
	elseif not node.alloc then
		error(node.dn .. " is not allocated. Use allocate_node with attribute", 0)
	end
	spec.attributeIndex = index
	spec:SwitchAttributeNode(node.id, index)
	spec:BuildAllDependsAndPaths()
	spec:AddUndoState()
	build.buildFlag = true
	return ATTRIBUTE_NAMES[index]
end

function Adapter.ResetTree()
	local build = Adapter.GetBuild()
	build.spec:ResetNodes()
	build.spec:BuildAllDependsAndPaths()
	build.spec:AddUndoState()
	build.buildFlag = true
end

--- The allocated nodes of the active tree.
function Adapter.GetTree(withStats)
	local build = Adapter.GetBuild()
	local spec = build.spec
	local nodes = { }
	for _, node in pairs(spec.allocNodes) do
		if not HIDDEN_NODE_TYPES[node.type] then
			nodes[#nodes + 1] = describeNode(node, withStats)
		end
	end
	local rank = { Keystone = 1, Notable = 2, Socket = 3, Normal = 4 }
	table.sort(nodes, function(a, b)
		local rankA, rankB = rank[a.type] or 5, rank[b.type] or 5
		if rankA ~= rankB then
			return rankA < rankB
		end
		return a.id < b.id
	end)
	local result = Adapter.GetPointCounts()
	result.className = spec.curClassName
	result.ascendancyName = spec.curAscendClassName
	result.treeName = spec.title or "Default"
	result.nodes = nodes
	return result
end

--- The allocated nodes of a tree spec by id, for comparing loadouts.
local function allocatedNodes(spec)
	local nodes = { }
	for id, node in pairs(spec.allocNodes) do
		if not HIDDEN_NODE_TYPES[node.type] then
			nodes[id] = node
		end
	end
	return nodes
end

-- Skills ---------------------------------------------------------------------------------

local function describeGem(gemInstance, index)
	local effect = gemInstance.gemData and gemInstance.gemData.grantedEffect or gemInstance.grantedEffect
	return {
		index = index,
		name = gemInstance.nameSpec,
		level = gemInstance.level,
		quality = gemInstance.quality,
		enabled = gemInstance.enabled and true or false,
		count = (gemInstance.count or 1) ~= 1 and gemInstance.count or nil,
		support = effect and effect.support and true or nil,
		error = gemInstance.errMsg and Adapter.Plain(gemInstance.errMsg) or nil,
	}
end

local function describeGroup(build, group, index)
	local gems = { }
	for gemIndex, gemInstance in ipairs(group.gemList) do
		gems[gemIndex] = describeGem(gemInstance, gemIndex)
	end
	return {
		index = index,
		label = Adapter.Plain((group.label and group.label:match("%S")) and group.label or group.displayLabel or ""),
		enabled = group.enabled and true or false,
		includeInFullDPS = group.includeInFullDPS and true or false,
		isMainSkill = build.mainSocketGroup == index,
		weaponSet = Adapter.Plain(build.skillsTab:GetSocketGroupWeaponSetLabel(group)),
		grantedBy = group.source and Adapter.Plain(group.source) or nil,
		gems = gems,
	}
end

function Adapter.ListSkillGroups(build)
	build = build or Adapter.GetBuild()
	local groups = { }
	for index, group in ipairs(build.skillsTab.socketGroupList) do
		groups[index] = describeGroup(build, group, index)
	end
	return groups
end

--- A skill group by number, or by its label or the name of a skill in it. Numbers shift when an
--- item that grants a skill is equipped or removed; names do not.
local function getGroup(build, index)
	local list = build.skillsTab.socketGroupList
	local group = list[tonumber(index) or 0]
	if group then
		return group
	end
	if type(index) == "string" and not tonumber(index) then
		local wanted = index:lower()
		local exact, partial = { }, { }
		for _, candidate in ipairs(list) do
			local names = { Adapter.Plain(candidate.label or ""):lower(), Adapter.Plain(candidate.displayLabel or ""):lower() }
			for _, gemInstance in ipairs(candidate.gemList or { }) do
				names[#names + 1] = tostring(gemInstance.nameSpec or ""):lower()
			end
			local isExact, isPartial = false, false
			for position, name in ipairs(names) do
				if name == wanted then
					isExact = true
				elseif position <= 2 and name ~= "" and name:find(wanted, 1, true) then
					isPartial = true
				end
			end
			if isExact then
				exact[#exact + 1] = candidate
			elseif isPartial then
				partial[#partial + 1] = candidate
			end
		end
		local found = #exact > 0 and exact or partial
		if #found == 1 then
			return found[1]
		elseif #found > 1 then
			error("'" .. index .. "' matches " .. #found .. " skill groups. Use the group number from list_skills", 0)
		end
	end
	error("No skill group " .. tostring(index) .. ". There are " .. #list .. "; list_skills shows their numbers and labels", 0)
end

local function groupIndex(build, group)
	for index, other in ipairs(build.skillsTab.socketGroupList) do
		if other == group then
			return index
		end
	end
end

--- Builds a gem entry the way the Skills tab does when a gem is typed in.
local function makeGem(build, spec)
	if type(spec) == "string" then
		spec = { name = spec }
	end
	if type(spec) ~= "table" or type(spec.name) ~= "string" or spec.name == "" then
		error("Each gem needs a name", 0)
	end
	local errMsg, gemData = build.skillsTab:FindSkillGem(spec.name)
	if not gemData then
		error("Unknown gem '" .. spec.name .. "'" .. (errMsg and (": " .. Adapter.Plain(errMsg)) or "") .. ". Use search_gems to find it", 0)
	end
	local gemInstance = {
		nameSpec = gemData.name,
		gemId = gemData.id,
		level = tonumber(spec.level),
		quality = tonumber(spec.quality) or build.skillsTab.defaultGemQuality or 0,
		enabled = spec.enabled ~= false,
		enableGlobal1 = true,
		enableGlobal2 = true,
		count = tonumber(spec.count) or 1,
		corrupted = false,
		corruptLevel = 0,
	}
	if not gemInstance.level then
		gemInstance.new = true -- PoB then picks the gem's default level
		gemInstance.level = 1
	end
	return gemInstance
end

local function afterSkillEdit(build, group)
	local skillsTab = build.skillsTab
	if group then
		skillsTab.controls.groupList.selValue = group
		skillsTab.controls.groupList.selIndex = groupIndex(build, group)
		skillsTab:SetDisplayGroup(group)
	end
	skillsTab:AddUndoState()
	build.buildFlag = true
end

--- Adds a skill group. gems is a list of names or { name, level, quality, enabled, count }.
function Adapter.AddSkillGroup(gems, options)
	local build = Adapter.GetBuild()
	options = options or { }
	if type(gems) ~= "table" or #gems == 0 then
		error("gems must list at least one gem", 0)
	end
	local group = { label = tostring(options.label or ""), enabled = options.enabled ~= false, gemList = { } }
	for _, spec in ipairs(gems) do
		group.gemList[#group.gemList + 1] = makeGem(build, spec)
	end
	table.insert(build.skillsTab.socketGroupList, group)
	afterSkillEdit(build, group)
	local index = #build.skillsTab.socketGroupList
	if options.main then
		build.mainSocketGroup = index
		build.modFlag = true
	end
	return describeGroup(build, group, index)
end

function Adapter.RemoveSkillGroup(index)
	local build = Adapter.GetBuild()
	local skillsTab = build.skillsTab
	local group = getGroup(build, index)
	index = groupIndex(build, group)
	if group.source then
		error("This skill group is granted by an item or passive and cannot be removed", 0)
	end
	table.remove(skillsTab.socketGroupList, index)
	if skillsTab.displayGroup == group then
		skillsTab:SetDisplayGroup()
	end
	skillsTab.controls.groupList.selValue = nil
	if build.mainSocketGroup > index then
		build.mainSocketGroup = build.mainSocketGroup - 1
	end
	if build.calcsTab.input.skill_number > index then
		build.calcsTab.input.skill_number = build.calcsTab.input.skill_number - 1
	end
	build.mainSocketGroup = math.max(1, math.min(build.mainSocketGroup, #skillsTab.socketGroupList))
	afterSkillEdit(build)
end

--- Adds, changes or removes one gem in a group. gemIndex nil adds at the end.
function Adapter.SetGem(groupNumber, gemIndex, change)
	local build = Adapter.GetBuild()
	local group = getGroup(build, groupNumber)
	gemIndex = tonumber(gemIndex)
	if change.remove then
		if not gemIndex or not group.gemList[gemIndex] then
			error("No gem " .. tostring(gemIndex) .. " in that group", 0)
		elseif gemIndex == 1 and group.source then
			error("This gem is granted by an item or passive and cannot be removed", 0)
		end
		table.remove(group.gemList, gemIndex)
	elseif not gemIndex or gemIndex == #group.gemList + 1 then
		group.gemList[#group.gemList + 1] = makeGem(build, change)
	else
		local gemInstance = group.gemList[gemIndex]
		if not gemInstance then
			error("No gem " .. tostring(gemIndex) .. " in that group. It has " .. #group.gemList, 0)
		end
		if gemIndex == 1 and group.source and (change.name or change.level ~= nil or change.quality ~= nil or change.count ~= nil) then
			error("Group " .. tostring(groupNumber) .. " (" .. Adapter.Plain(group.displayLabel or group.label or "") .. ") is granted by an item or passive: its skill and level come from there and cannot be edited. Group numbers can shift when items change, so check list_skills", 0)
		end
		if change.name and change.name ~= "" then
			if gemIndex == 1 and group.label and group.label == gemInstance.nameSpec then
				group.label = nil
			end
			gemInstance = makeGem(build, { name = change.name, level = change.level, quality = change.quality or gemInstance.quality, enabled = gemInstance.enabled, count = gemInstance.count })
			group.gemList[gemIndex] = gemInstance
		end
		if change.level ~= nil then
			gemInstance.level = tonumber(change.level) or gemInstance.level
		end
		if change.quality ~= nil then
			gemInstance.quality = tonumber(change.quality) or gemInstance.quality
		end
		if change.enabled ~= nil then
			gemInstance.enabled = change.enabled and true or false
		end
		if change.count ~= nil then
			gemInstance.count = tonumber(change.count) or 1
		end
	end
	afterSkillEdit(build, group)
	return describeGroup(build, group, groupIndex(build, group))
end

--- Changes a group's label or enabled state.
function Adapter.SetSkillGroup(groupNumber, change)
	local build = Adapter.GetBuild()
	local group = getGroup(build, groupNumber)
	if change.label ~= nil then
		group.label = tostring(change.label)
	end
	if change.enabled ~= nil then
		group.enabled = change.enabled and true or false
	end
	if change.includeInFullDPS ~= nil then
		group.includeInFullDPS = change.includeInFullDPS and true or false
	end
	if change.count ~= nil then
		group.groupCount = math.max(0, tonumber(change.count) or 1)
	end
	if change.weaponSet ~= nil then
		local wanted = tostring(change.weaponSet):lower()
		if wanted ~= "1" and wanted ~= "2" and wanted ~= "both" then
			error("weapon_set must be 1, 2 or both", 0)
		elseif build.skillsTab:IsSocketGroupWeaponSetLocked(group) then
			error("This skill group's weapon set is fixed by the item that grants it", 0)
		end
		group.set1 = wanted ~= "2"
		group.set2 = wanted ~= "1"
	end
	afterSkillEdit(build, group)
	return describeGroup(build, group, groupIndex(build, group))
end

--- Picks the main skill: the group, and optionally which active skill inside it.
function Adapter.SetMainSkill(groupNumber, activeSkillIndex)
	local build = Adapter.GetBuild()
	local group = getGroup(build, groupNumber)
	for index, other in ipairs(build.skillsTab.socketGroupList) do
		if other == group then
			build.mainSocketGroup = index
		end
	end
	if activeSkillIndex then
		group.mainActiveSkill = tonumber(activeSkillIndex) or 1
	end
	build.modFlag = true
	build.buildFlag = true
end

--- Splits a query into lower-case words.
local function queryWords(query)
	local words = { }
	for word in tostring(query or ""):lower():gmatch("%S+") do
		words[#words + 1] = word
	end
	return words
end

local function hasAllWords(text, words)
	for _, word in ipairs(words) do
		if not text:find(word, 1, true) then
			return false
		end
	end
	return true
end

--- Sorts by name, cuts the list to the limit, and returns it with the full count.
local function sortAndLimit(found, limit, default, max, offset)
	table.sort(found, function(a, b)
		return a.name < b.name
	end)
	limit = math.max(1, math.min(tonumber(limit) or default, max))
	offset = math.max(0, tonumber(offset) or 0)
	local total = #found
	local page = { }
	for index = offset + 1, math.min(total, offset + limit) do
		page[#page + 1] = found[index]
	end
	return page, total
end

--- Gems whose name or tags contain every word of the query.
function Adapter.SearchGems(query, options)
	local build = Adapter.GetBuild()
	options = options or { }
	local words = queryWords(query)
	local found = { }
	for _, gemData in pairs(build.data.gems) do
		local effect = gemData.grantedEffect
		local isSupport = effect and effect.support and true or false
		if effect and not effect.hideFromSideBar and (options.support == nil or options.support == isSupport) then
			local text = (gemData.name .. " " .. (gemData.tagString or "") .. " " .. (gemData.gemType or "") .. " " .. (type(effect.description) == "string" and Adapter.Plain(effect.description) or "")):lower()
			if hasAllWords(text, words) then
				found[#found + 1] = {
					name = gemData.name,
					type = gemData.gemType,
					tags = gemData.tagString,
					support = isSupport,
					tier = gemData.Tier,
					maxLevel = gemData.naturalMaxLevel,
					weapon = gemData.weaponRequirements,
					description = type(effect.description) == "string" and Adapter.Plain(effect.description) or nil,
				}
			end
		end
	end
	return sortAndLimit(found, options.limit, 25, 200, options.offset)
end

-- Items -----------------------------------------------------------------------------------

local function modLines(item)
	local lines = { }
	for _, listName in ipairs(MOD_LINE_LISTS) do
		for _, modLine in ipairs(item[listName] or { }) do
			if item:CheckModLineVariant(modLine) then
				lines[#lines + 1] = Adapter.Plain(modLine.line)
			end
		end
	end
	return lines
end

local function describeItem(item, full)
	local out = {
		id = item.id,
		name = Adapter.Plain(item.name or ""),
		base = item.baseName,
		type = item.type,
		rarity = item.rarity,
	}
	if full then
		out.mods = modLines(item)
	end
	return out
end

local function getItem(build, id)
	local item = build.itemsTab.items[tonumber(id) or 0]
	if not item then
		error("No item with id " .. tostring(id) .. ". Use list_items", 0)
	end
	return item
end

local function getSlot(build, slotName)
	local wanted = tostring(slotName):lower()
	for name, slot in pairs(build.itemsTab.slots) do
		if name:lower() == wanted then
			return slot
		end
	end
	local names = { }
	for _, slot in ipairs(build.itemsTab.orderedSlots) do
		if slot:IsShown() then
			names[#names + 1] = slot.slotName
		end
	end
	error("Unknown slot '" .. tostring(slotName) .. "'. Slots in use: " .. table.concat(names, ", "), 0)
end

--- Equipped items by slot, and the items in the build that are not equipped.
function Adapter.ListItems(full, build)
	build = build or Adapter.GetBuild()
	local itemsTab = build.itemsTab
	local equipped, usedIds = { }, { }
	for _, slot in ipairs(itemsTab.orderedSlots) do
		local item = slot.selItemId ~= 0 and itemsTab.items[slot.selItemId]
		if item then
			usedIds[item.id] = true
			local entry = describeItem(item, full)
			entry.slot = slot.slotName
			equipped[#equipped + 1] = entry
		elseif slot:IsShown() and not slot.nodeId and not slot.slotName:match("Socket") then
			equipped[#equipped + 1] = { slot = slot.slotName, empty = true }
		end
	end
	local unequipped = { }
	for _, id in ipairs(itemsTab.itemOrderList) do
		if not usedIds[id] and itemsTab.items[id] then
			unequipped[#unequipped + 1] = describeItem(itemsTab.items[id], full)
		end
	end
	return {
		itemSet = itemsTab.activeItemSet and (itemsTab.activeItemSet.title or "Default") or nil,
		equipped = equipped,
		unequipped = unequipped,
	}
end

--- One item in full, with the item text PoB would copy to the clipboard.
function Adapter.GetItem(id)
	local build = Adapter.GetBuild()
	local item = getItem(build, id)
	local out = describeItem(item, true)
	out.text = item.raw and Adapter.Plain(item.raw) or nil
	return out
end

--- Equips an item of the build in a slot (or its natural slot).
function Adapter.EquipItem(id, slotName)
	local build = Adapter.GetBuild()
	local itemsTab = build.itemsTab
	local item = getItem(build, id)
	local slot = getSlot(build, slotName or item:GetPrimarySlot())
	if not itemsTab:IsItemValidForSlot(item, slot.slotName) then
		error(Adapter.Plain(item.name) .. " cannot go in " .. slot.slotName, 0)
	end
	slot:SetSelItemId(item.id)
	itemsTab:PopulateSlots()
	itemsTab:AddUndoState()
	build.buildFlag = true
	return slot.slotName
end

--- Parses item text (as copied from the game or PoB) and adds it to the build.
function Adapter.AddItem(text, options)
	local build = Adapter.GetBuild()
	local itemsTab = build.itemsTab
	options = options or { }
	local item = new("Item"):Item(tostring(text))
	if not item.base then
		error("Path of Building could not read that item: no known base type was found in the text", 0)
	end
	item:NormaliseQuality()
	-- PoB raises low quality to its default (20%); keep what the text says, and none if it says nothing
	if item.base and item.base.quality and not item.uniqueID then
		local stated = tostring(text):match("Quality[^:\n]*:%s*%+?(%d+)")
		item.quality = tonumber(stated) or 0
	end
	item:BuildModList()
	local slot
	if options.equip ~= false then
		slot = getSlot(build, options.slot or item:GetPrimarySlot())
		if not itemsTab:IsItemValidForSlot(item, slot.slotName) then
			error(Adapter.Plain(item.name) .. " cannot go in " .. slot.slotName, 0)
		end
	end
	itemsTab:AddItem(item, true)
	if slot then
		slot:SetSelItemId(item.id)
	end
	itemsTab:PopulateSlots()
	itemsTab:AddUndoState()
	build.buildFlag = true
	local out = describeItem(item, true)
	out.slot = slot and slot.slotName or nil
	return out
end

function Adapter.UnequipSlot(slotName)
	local build = Adapter.GetBuild()
	local slot = getSlot(build, slotName)
	if slot.selItemId == 0 then
		error(slot.slotName .. " is already empty", 0)
	end
	slot:SetSelItemId(0)
	build.itemsTab:PopulateSlots()
	build.itemsTab:AddUndoState()
	build.buildFlag = true
end

function Adapter.DeleteItem(id)
	local build = Adapter.GetBuild()
	local item = getItem(build, id)
	local name = Adapter.Plain(item.name)
	build.itemsTab:DeleteItem(item)
	build.buildFlag = true
	return name
end

--- Unique items in PoB's database whose name, type or mod text contains every word of the query.
function Adapter.SearchUniques(query, options)
	options = options or { }
	local words = queryWords(query)
	local wantType = options.type and options.type:lower()
	local found = { }
	for _, item in pairs(main.uniqueDB.list) do
		if not wantType or tostring(item.type):lower() == wantType then
			local lines = modLines(item)
			local text = (tostring(item.name) .. "\n" .. tostring(item.type) .. "\n" .. table.concat(lines, "\n")):lower()
			if hasAllWords(text, words) then
				found[#found + 1] = { name = Adapter.Plain(item.name), base = item.baseName, type = item.type, mods = lines }
			end
		end
	end
	return sortAndLimit(found, options.limit, 15, 100)
end

--- Item text for a unique from PoB's database, ready for AddItem.
function Adapter.GetUniqueText(name)
	local wanted = tostring(name):lower():gsub("^the ", "")
	for _, item in pairs(main.uniqueDB.list) do
		local full = Adapter.Plain(item.name):lower():gsub("^the ", "")
		if full == wanted or full:match("^(.-),") == wanted then
			return item.raw or item:BuildRaw()
		end
	end
	error("No unique named '" .. tostring(name) .. "' in Path of Building. Use search_uniques", 0)
end

-- Configuration ---------------------------------------------------------------------------

local function configVars()
	return require("Modules.ConfigOptions")
end

local function describeConfigVar(configTab, varData, section)
	local control = configTab.varControls[varData.var]
	local out = {
		name = varData.var,
		label = (Adapter.Plain(varData.label or ""):gsub(":%s*$", "")),
		section = section,
		type = varData.type,
		value = configTab.input[varData.var],
		applies = control and control:IsShown() and true or false,
	}
	if out.value == nil and configTab.placeholder[varData.var] ~= nil then
		out.default = configTab.placeholder[varData.var]
	end
	if varData.type == "list" and type(varData.list) == "table" then
		local choices = { }
		for _, choice in ipairs(varData.list) do
			choices[#choices + 1] = { value = choice.val, label = Adapter.Plain(choice.label or tostring(choice.val)) }
		end
		out.choices = choices
	end
	if type(varData.tooltip) == "string" then
		out.help = Adapter.Plain(varData.tooltip)
	end
	return out
end

--- Options of the Configuration tab. By default only those that apply to this build or are set.
function Adapter.ListConfigOptions(filter, includeAll)
	local build = Adapter.GetBuild()
	local configTab = build.configTab
	filter = filter and filter:lower()
	local options = { }
	local section
	for _, varData in ipairs(configVars()) do
		if varData.section then
			section = varData.section
		elseif varData.var and varData.type and section ~= "Custom Modifiers" then
			local entry = describeConfigVar(configTab, varData, section)
			local isSet = entry.value ~= nil and entry.value ~= false
			local matches = not filter or (entry.name .. " " .. entry.label .. " " .. tostring(section)):lower():find(filter, 1, true)
			if matches and (includeAll or filter or entry.applies or isSet) then
				options[#options + 1] = entry
			end
		end
	end
	return options
end

--- Sets one Configuration tab option by its name. A nil value clears it.
function Adapter.SetConfigOption(name, value)
	local build = Adapter.GetBuild()
	local configTab = build.configTab
	local varData
	for _, candidate in ipairs(configVars()) do
		if candidate.var == name then
			varData = candidate
			break
		end
	end
	if not varData then
		error("Unknown config option '" .. tostring(name) .. "'. Use list_config_options with a filter to find its name", 0)
	end
	local input = configTab.configSets[configTab.activeConfigSetId].input
	if value == nil then
		input[name] = nil
	elseif varData.type == "check" then
		if type(value) ~= "boolean" then
			error(name .. " is a checkbox: pass true or false", 0)
		end
		input[name] = value
	elseif varData.type == "count" or varData.type == "integer" or varData.type == "countAllowZero" or varData.type == "float" then
		local number = tonumber(value)
		if not number then
			error(name .. " needs a number", 0)
		end
		input[name] = number
	elseif varData.type == "list" then
		local matched
		for _, choice in ipairs(varData.list) do
			local function squash(text)
				return (Adapter.Plain(tostring(text)):gsub("%s+", " "):lower())
			end
			if choice.val == value or squash(choice.val) == squash(value) or squash(choice.label or "") == squash(value) then
				matched = choice
				break
			end
		end
		if not matched then
			local names = { }
			for _, choice in ipairs(varData.list) do
				names[#names + 1] = tostring(choice.val)
			end
			error(name .. " must be one of: " .. table.concat(names, ", "), 0)
		end
		input[name] = matched.val
	else
		input[name] = tostring(value)
	end
	configTab:UpdateControls()
	configTab:AddUndoState()
	configTab:BuildModList()
	build.buildFlag = true
	return input[name]
end

--- The custom modifier groups of the Configuration tab.
function Adapter.GetCustomModifiers()
	local configTab = Adapter.GetBuild().configTab
	local groups = { }
	for index, block in ipairs(configTab.configSets[configTab.activeConfigSetId].customModsList or { }) do
		groups[index] = { index = index, title = block.title, enabled = block.enabled and true or false, text = block.text or "" }
	end
	return groups
end

--- Replaces the text of one custom modifier group. No title means the first group; a new title adds a group.
function Adapter.SetCustomModifiers(text, title, enabled)
	local build = Adapter.GetBuild()
	local configTab = build.configTab
	local list = configTab.configSets[configTab.activeConfigSetId].customModsList
	local block
	if not title then
		block = list[1]
	else
		for _, candidate in ipairs(list) do
			if candidate.title == title then
				block = candidate
				break
			end
		end
	end
	if not block then
		block = { title = title or "Default", enabled = true, text = "" }
		table.insert(list, block)
	end
	block.text = tostring(text or "")
	if enabled ~= nil then
		block.enabled = enabled and true or false
	end
	configTab:UpdateCustomModsControls()
	configTab:AddUndoState()
	configTab:BuildModList()
	build.buildFlag = true
	return Adapter.GetCustomModifiers()
end

-- Notes -----------------------------------------------------------------------------------

function Adapter.GetNotes()
	return Adapter.GetBuild().notesTab.controls.edit.buf or ""
end

function Adapter.SetNotes(text)
	local build = Adapter.GetBuild()
	build.notesTab.controls.edit:SetText(tostring(text or ""))
	build.notesTab.modFlag = true
end

-- Comparison builds -----------------------------------------------------------------------
-- PoB's Compare tab holds other builds next to the open one, each fully calculated.

local function getComparison(index)
	local compareTab = Adapter.GetBuild().compareTab
	local entry = compareTab.compareEntries[tonumber(index) or compareTab.activeCompareIndex]
	if not entry then
		error("No comparison build " .. tostring(index) .. ". There are " .. #compareTab.compareEntries .. "; add one with add_comparison", 0)
	end
	return entry, compareTab
end

--- Reads the XML of a saved build in the builds folder.
function Adapter.ReadBuildFile(name)
	local path = resolveBuildFile(name)
	local file = io.open(path, "r")
	if not file then
		error("No build file at " .. path, 0)
	end
	local xmlText = file:read("*a")
	file:close()
	return xmlText
end

--- Adds a build to the Compare tab without touching the open build. Returns its number.
function Adapter.AddComparison(xmlText, label)
	local compareTab = Adapter.GetBuild().compareTab
	local dbXML, errMsg = common.xml.ParseXML(xmlText)
	if errMsg or not dbXML or not dbXML[1] or dbXML[1].elem ~= "PathOfBuilding2" then
		error("That is not a Path of Building (PoE2) build" .. (errMsg and (": " .. tostring(errMsg)) or ""), 0)
	end
	if not compareTab:ImportBuild(xmlText, label or "Comparison build") then
		error("Path of Building could not load that build for comparison", 0)
	end
	return #compareTab.compareEntries
end

function Adapter.ListComparisons()
	local compareTab = Adapter.GetBuild().compareTab
	local list = { }
	for index, entry in ipairs(compareTab.compareEntries) do
		local used, ascendancyUsed = entry.spec:CountAllocNodes()
		list[index] = {
			index = index,
			label = entry.label,
			className = entry.spec.curClassName,
			ascendancyName = entry.spec.curAscendClassName,
			level = entry.characterLevel,
			passivePointsUsed = used,
			ascendancyPointsUsed = ascendancyUsed,
			shownInCompareTab = index == compareTab.activeCompareIndex,
		}
	end
	return list
end

function Adapter.RemoveComparison(index)
	local entry, compareTab = getComparison(index)
	for position, other in ipairs(compareTab.compareEntries) do
		if other == entry then
			compareTab:RemoveBuild(position)
			break
		end
	end
	return entry.label
end

--- Sidebar stats of the open build and a comparison build, side by side.
function Adapter.CompareStats(index)
	local entry = getComparison(index)
	local order, rows = { }, { }
	for _, stat in ipairs(Adapter.GetSidebarStats("player")) do
		rows[stat.stat] = { stat = stat.stat, label = stat.label, open = stat.value }
		order[#order + 1] = stat.stat
	end
	for _, stat in ipairs(Adapter.GetSidebarStats("player", entry)) do
		if not rows[stat.stat] then
			rows[stat.stat] = { stat = stat.stat, label = stat.label }
			order[#order + 1] = stat.stat
		end
		rows[stat.stat].compared = stat.value
	end
	-- A stat one sidebar hides is read from that build's full output, not taken as 0
	local openOutput, comparedOutput = getActor(Adapter.GetBuild(), "player").output, getActor(entry, "player").output
	for _, row in pairs(rows) do
		if row.open == nil then
			row.open = type(openOutput[row.stat]) == "number" and openOutput[row.stat] or 0
		end
		if row.compared == nil then
			row.compared = type(comparedOutput[row.stat]) == "number" and comparedOutput[row.stat] or 0
		end
	end
	local list = { }
	for _, name in ipairs(order) do
		local row = rows[name]
		row.difference = row.compared - row.open
		list[#list + 1] = row
	end
	return list
end

--- Passive nodes the open build and a comparison build do not share.
function Adapter.CompareTrees(index)
	local entry = getComparison(index)
	local openNodes = allocatedNodes(Adapter.GetBuild().spec)
	local comparedNodes = allocatedNodes(entry.spec)
	local function difference(from, other)
		local named, small = { }, 0
		for id, node in pairs(from) do
			if not other[id] then
				if node.type == "Normal" then
					small = small + 1
				else
					named[#named + 1] = describeNode(node, true)
				end
			end
		end
		table.sort(named, function(a, b)
			return a.id < b.id
		end)
		return { notablesAndKeystones = named, smallPassives = small }
	end
	return {
		onlyInOpenBuild = difference(openNodes, comparedNodes),
		onlyInComparedBuild = difference(comparedNodes, openNodes),
	}
end

function Adapter.GetComparisonItems(index)
	return Adapter.ListItems(true, (getComparison(index)))
end

function Adapter.GetComparisonSkills(index)
	return Adapter.ListSkillGroups((getComparison(index)))
end

--- Shows one comparison build in the Compare tab.
function Adapter.ShowComparison(index)
	local entry, compareTab = getComparison(index)
	for position, other in ipairs(compareTab.compareEntries) do
		if other == entry then
			compareTab.activeCompareIndex = position
		end
	end
	compareTab:UpdateBuildSelector()
	Adapter.GetBuild().viewMode = "COMPARE"
end

-- Individual sets --------------------------------------------------------------------------
-- A build holds several passive trees, item sets, skill sets and config sets. A loadout is one
-- of each that share a name; these functions manage each kind on its own.

--- Item, skill and config sets share one shape: sets by id, an order list, and an active id.
local SET_KINDS = {
	items = {
		label = "item set",
		tab = function(build) return build.itemsTab end,
		sets = "itemSets", order = "itemSetOrderList", active = "activeItemSetId",
		new = "NewItemSet", copy = "CopyItemSet", rename = "RenameItemSet", delete = "DeleteItemSet",
		activate = function(tab, id) tab:SetActiveItemSet(id) end,
	},
	skills = {
		label = "skill set",
		tab = function(build) return build.skillsTab end,
		sets = "skillSets", order = "skillSetOrderList", active = "activeSkillSetId",
		new = "NewSkillSet", copy = "CopySkillSet", rename = "RenameSkillSet", delete = "DeleteSkillSet",
		activate = function(tab, id) tab:SetActiveSkillSet(id) end,
	},
	config = {
		label = "config set",
		tab = function(build) return build.configTab end,
		sets = "configSets", order = "configSetOrderList", active = "activeConfigSetId",
		new = "NewConfigSet", copy = "CopyConfigSet", rename = "RenameConfigSet", delete = "DeleteConfigSet",
		activate = function(tab, id) tab:SetActiveConfigSet(id) end,
	},
}

local function getSetKind(kind)
	kind = tostring(kind):lower()
	if kind ~= "tree" and not SET_KINDS[kind] then
		error("kind must be tree, items, skills or config", 0)
	end
	return kind, SET_KINDS[kind]
end

--- Names of the sets of one kind, in order, with the active one's position.
local function setNames(build, kind)
	local names, activeIndex = { }, nil
	if kind == "tree" then
		for index, spec in ipairs(build.treeTab.specList) do
			names[index] = spec.title or "Default"
		end
		activeIndex = build.treeTab.activeSpec
	else
		local info = SET_KINDS[kind]
		local tab = info.tab(build)
		for index, id in ipairs(tab[info.order]) do
			names[index] = tab[info.sets][id].title or "Default"
			if id == tab[info.active] then
				activeIndex = index
			end
		end
	end
	return names, activeIndex
end

local function findSet(build, kind, name)
	local names = setNames(build, kind)
	for index, candidate in ipairs(names) do
		if candidate == name then
			return index
		end
	end
	local label = kind == "tree" and "tree" or SET_KINDS[kind].label
	error("No " .. label .. " named '" .. tostring(name) .. "'. Choices: " .. table.concat(names, ", "), 0)
end

local function checkNewSetName(build, kind, name)
	name = tostring(name or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if name == "" then
		error("A name is required", 0)
	end
	for _, candidate in ipairs(setNames(build, kind)) do
		if candidate == name then
			error("'" .. name .. "' already exists", 0)
		end
	end
	return name
end

--- Every tree, item set, skill set and config set in the build, with the active one of each.
function Adapter.ListSets()
	local build = Adapter.GetBuild()
	local result = { }
	for _, kind in ipairs({ "tree", "items", "skills", "config" }) do
		local names, activeIndex = setNames(build, kind)
		result[kind] = { names = names, active = names[activeIndex] }
	end
	return result
end

--- Creates one tree, item set, skill set or config set and makes it active.
function Adapter.CreateSet(kind, name, copyFrom)
	local build = Adapter.GetBuild()
	local info
	kind, info = getSetKind(kind)
	name = checkNewSetName(build, kind, name)
	if kind == "tree" then
		local treeTab = build.treeTab
		if copyFrom then
			treeTab:CopyTree(findSet(build, kind, copyFrom), name)
		else
			local spec = new("PassiveSpec"):PassiveSpec(build, latestTreeVersion)
			spec.title = name
			spec:SelectClass(build.spec.curClassId)
			spec:SelectAscendClass(build.spec.curAscendClassId)
			table.insert(treeTab.specList, spec)
		end
		treeTab.modFlag = true
		treeTab:SetActiveSpec(#treeTab.specList)
	else
		local tab = info.tab(build)
		local newSet
		if copyFrom then
			newSet = tab[info.copy](tab, tab[info.order][findSet(build, kind, copyFrom)], name)
		else
			local newId = 1
			for id in pairs(tab[info.sets]) do
				newId = math.max(newId, id + 1)
			end
			newSet = tab[info.new](tab, newId, name)
		end
		info.activate(tab, newSet.id)
	end
	build:SyncLoadouts()
	build.modFlag = true
	build.buildFlag = true
end

function Adapter.SetActiveSet(kind, name)
	local build = Adapter.GetBuild()
	local info
	kind, info = getSetKind(kind)
	local index = findSet(build, kind, name)
	if kind == "tree" then
		build.treeTab:SetActiveSpec(index)
	else
		local tab = info.tab(build)
		info.activate(tab, tab[info.order][index])
	end
	build.buildFlag = true
end

function Adapter.RenameSet(kind, name, newName)
	local build = Adapter.GetBuild()
	local info
	kind, info = getSetKind(kind)
	local index = findSet(build, kind, name)
	newName = checkNewSetName(build, kind, newName)
	if kind == "tree" then
		build.treeTab.specList[index].title = newName
		build.treeTab.modFlag = true
	else
		local tab = info.tab(build)
		tab[info.rename](tab, tab[info.order][index], newName)
	end
	build:SyncLoadouts()
	return newName
end

--- Deletes one set. If it was active, the one before it becomes active.
function Adapter.DeleteSet(kind, name)
	local build = Adapter.GetBuild()
	local info
	kind, info = getSetKind(kind)
	local index = findSet(build, kind, name)
	local names, activeIndex = setNames(build, kind)
	if #names <= 1 then
		error("A build must keep at least one " .. (kind == "tree" and "tree" or info.label), 0)
	end
	if kind == "tree" then
		local treeTab = build.treeTab
		local activeSpec = build.spec
		table.remove(treeTab.specList, index)
		if index == activeIndex then
			treeTab:SetActiveSpec(math.max(1, index - 1))
		else
			treeTab.activeSpec = isValueInArray(treeTab.specList, activeSpec)
		end
		treeTab.modFlag = true
	else
		local tab = info.tab(build)
		if index == activeIndex then
			info.activate(tab, tab[info.order][index == 1 and 2 or index - 1])
		end
		tab[info.delete](tab, tab[info.order][index], index)
	end
	build:SyncLoadouts()
	build.modFlag = true
	build.buildFlag = true
end

-- Loadouts -------------------------------------------------------------------------------
-- A loadout is a tree plus the item, skill and config sets that share its name. These are built
-- on the set functions above rather than PoB's own loadout functions, which match sets by the
-- tree's displayed name and so stop working when a tree is from an older game version.

local OTHER_KINDS = { "items", "skills", "config" }

local function hasSet(build, kind, name)
	for _, candidate in ipairs(setNames(build, kind)) do
		if candidate == name then
			return true
		end
	end
	return false
end

--- Loadouts in order: one per tree, with the sets of the same name that belong to it.
function Adapter.ListLoadouts()
	local build = Adapter.GetBuild()
	local activeSpec = build.treeTab.specList[build.treeTab.activeSpec]
	local loadouts = { }
	for index, spec in ipairs(build.treeTab.specList) do
		local name = spec.title or "Default"
		local used, ascendancyUsed = Adapter.CountPoints(spec)
		loadouts[index] = {
			name = name,
			active = spec == activeSpec,
			className = spec.curClassName,
			ascendancyName = spec.curAscendClassName,
			passivePointsUsed = used,
			ascendancyPointsUsed = ascendancyUsed,
			hasOwnItemSet = hasSet(build, "items", name),
			hasOwnSkillSet = hasSet(build, "skills", name),
			hasOwnConfigSet = hasSet(build, "config", name),
		}
	end
	return loadouts
end

function Adapter.GetActiveLoadoutName()
	local build = Adapter.GetBuild()
	local spec = build.treeTab.specList[build.treeTab.activeSpec]
	return spec and (spec.title or "Default") or nil
end

--- Creates a tree, item set, skill set and config set under one name and makes them active.
--- copyFrom names the loadout to copy; nil makes empty ones.
function Adapter.CreateLoadout(name, copyFrom)
	local build = Adapter.GetBuild()
	name = checkNewSetName(build, "tree", name)
	for _, kind in ipairs(OTHER_KINDS) do
		checkNewSetName(build, kind, name)
	end
	if copyFrom then
		findSet(build, "tree", copyFrom)
	end
	Adapter.CreateSet("tree", name, copyFrom)
	for _, kind in ipairs(OTHER_KINDS) do
		local source
		if copyFrom then
			-- A loadout without its own set of this kind is using whichever one is active
			local names, activeIndex = setNames(build, kind)
			source = hasSet(build, kind, copyFrom) and copyFrom or names[activeIndex]
		end
		Adapter.CreateSet(kind, name, source)
	end
end

--- Switches to a loadout: its tree, and each set of the same name that exists.
function Adapter.SetActiveLoadout(name)
	local build = Adapter.GetBuild()
	Adapter.SetActiveSet("tree", name)
	for _, kind in ipairs(OTHER_KINDS) do
		if hasSet(build, kind, name) then
			Adapter.SetActiveSet(kind, name)
		end
	end
end

function Adapter.RenameLoadout(name, newName)
	local build = Adapter.GetBuild()
	findSet(build, "tree", name)
	newName = checkNewSetName(build, "tree", newName)
	for _, kind in ipairs(OTHER_KINDS) do
		if hasSet(build, kind, name) then
			checkNewSetName(build, kind, newName)
		end
	end
	Adapter.RenameSet("tree", name, newName)
	for _, kind in ipairs(OTHER_KINDS) do
		if hasSet(build, kind, name) then
			Adapter.RenameSet(kind, name, newName)
		end
	end
	return newName
end

--- Deletes a loadout's tree and its sets, and returns the name of the loadout that is active afterwards.
function Adapter.DeleteLoadout(name)
	local build = Adapter.GetBuild()
	local index = findSet(build, "tree", name)
	local names = setNames(build, "tree")
	if #names <= 1 then
		error("A build must keep at least one loadout", 0)
	end
	if Adapter.GetActiveLoadoutName() == name then
		Adapter.SetActiveLoadout(names[index == 1 and 2 or index - 1])
	end
	Adapter.DeleteSet("tree", name)
	for _, kind in ipairs(OTHER_KINDS) do
		if hasSet(build, kind, name) and #setNames(build, kind) > 1 then
			Adapter.DeleteSet(kind, name)
		end
	end
	return Adapter.GetActiveLoadoutName()
end

--- Nodes allocated in the parent loadout's tree but not in the child's: what a player would have to refund.
function Adapter.CompareLoadoutTrees(parentName, childName)
	local build = Adapter.GetBuild()
	local parentSpec = build.treeTab.specList[findSet(build, "tree", parentName)]
	local childSpec = build.treeTab.specList[findSet(build, "tree", childName)]
	local childNodes = allocatedNodes(childSpec)
	local missing = { }
	for id, node in pairs(allocatedNodes(parentSpec)) do
		if not childNodes[id] then
			missing[#missing + 1] = { id = id, name = node.dn, type = node.type }
		end
	end
	table.sort(missing, function(a, b)
		return a.id < b.id
	end)
	return missing
end

--- Asks PoB to recalculate on its next frame.
function Adapter.RequestRecalculation()
	Adapter.GetBuild().buildFlag = true
end

-- What-if calculations -------------------------------------------------------------------
-- PoB keeps a calculator that works out the build's numbers with a change applied, without
-- making the change. The tree heat map, item tooltips and gem sorting all use it; so do these.

local RANK_TIME_LIMIT = 8000 -- milliseconds a ranking may hold up the window

--- Sidebar stats read from a given calculation output, as a flat name -> value table.
local function snapshotOutput(build, output)
	local skillFlags = getActor(build, "player").mainSkill.activeEffect.statSet.skillFlags
	local snapshot = { }
	for _, statData in ipairs(build.displayStats) do
		if statData.stat and statData.stat ~= "SkillDPS" and not statData.hideStat
			and (not statData.flag or skillFlags[statData.flag]) and not (statData.notFlag and skillFlags[statData.notFlag]) then
			local value = output[statData.stat]
			if value and statData.childStat then
				value = value[statData.childStat]
			end
			if isFinite(value) and value ~= 0 then
				snapshot[statData.childStat and (statData.stat .. "." .. statData.childStat) or statData.stat] = value
			end
		end
	end
	return snapshot
end

local function getCalculator(build)
	Adapter.EnsureCalculated()
	local calcFunc, calcBase = build.calcsTab:GetMiscCalculator()
	if not calcFunc then
		error("Path of Building has not calculated this build yet", 0)
	end
	return calcFunc, calcBase
end

--- The stat a ranking measures: one of PoB's own "sort by" stats, or any output name.
local function getPowerStat(name)
	name = tostring(name or "CombinedDPS")
	local wanted = name:lower()
	for _, entry in ipairs(data.powerStatList) do
		if entry.stat and (entry.stat:lower() == wanted or entry.label:lower() == wanted) then
			return entry
		end
	end
	return { stat = name, label = name }
end

local function readPowerStat(output, powerStat)
	local value = data.powerStatList.GetFromOutput(output, powerStat)
	return isFinite(value) and value or 0
end

--- Whether a line of text has a condition the calculation may be counting in full.
local function conditionalText(text)
	text = (" " .. tostring(text or "") .. " "):lower():gsub("per second", "")
	for _, word in ipairs({ " if ", " while ", "recently", " against ", " within ", " per ", "further than", "closer than", " during ", " when " }) do
		if text:find(word, 1, true) then
			return true
		end
	end
	return false
end

local function percentOf(gain, base)
	if base == 0 then
		return nil
	end
	return math.floor(gain / math.abs(base) * 10000 + 0.5) / 100
end

--- Works out the build's stats with changes applied, without applying them.
--- changes: addNodes, removeNodes (ids or names), itemText or itemId with optional slot, emptySlot.
function Adapter.Preview(changes)
	local build = Adapter.GetBuild()
	local calcFunc, calcBase = getCalculator(build)
	local override, summary = { }, { }
	if changes.addNodes and #changes.addNodes > 0 then
		override.addNodes = { }
		local added = { }
		for _, idOrName in ipairs(changes.addNodes) do
			local node = Adapter.FindNode(idOrName)
			if node.alloc then
				error(node.dn .. " is already allocated", 0)
			elseif not node.path then
				error(node.dn .. " cannot be reached from the current tree", 0)
			end
			for _, pathNode in ipairs(node.path) do
				if not override.addNodes[pathNode] then
					override.addNodes[pathNode] = true
					added[#added + 1] = { id = pathNode.id, name = pathNode.dn }
				end
			end
		end
		summary.nodesAdded = added
		summary.pointsSpent = #added
	end
	if changes.removeNodes and #changes.removeNodes > 0 then
		override.removeNodes = { }
		local removed = { }
		for _, idOrName in ipairs(changes.removeNodes) do
			local node = Adapter.FindNode(idOrName)
			if not node.alloc then
				error(node.dn .. " is not allocated", 0)
			end
			for _, dependent in ipairs(node.depends or { node }) do
				if not override.removeNodes[dependent] then
					override.removeNodes[dependent] = true
					removed[#removed + 1] = { id = dependent.id, name = dependent.dn }
				end
			end
		end
		summary.nodesRemoved = removed
		summary.pointsRefunded = #removed
	end
	if changes.itemText or changes.itemId then
		local item
		if changes.itemText then
			item = new("Item"):Item(tostring(changes.itemText))
			if not item.base then
				error("Path of Building could not read that item: no known base type was found in the text", 0)
			end
			item:NormaliseQuality()
			item:BuildModList()
		else
			item = getItem(build, changes.itemId)
		end
		local slot = getSlot(build, changes.slot or item:GetPrimarySlot())
		if not build.itemsTab:IsItemValidForSlot(item, slot.slotName) then
			error(Adapter.Plain(item.name) .. " cannot go in " .. slot.slotName, 0)
		end
		override.repSlotName = slot.slotName
		override.repItem = item
		local current = build.itemsTab.items[slot.selItemId]
		summary.item = Adapter.Plain(item.name)
		summary.slot = slot.slotName
		summary.replaces = current and Adapter.Plain(current.name) or nil
	elseif changes.emptySlot then
		local slot = getSlot(build, changes.emptySlot)
		override.repSlotName = slot.slotName
		local current = build.itemsTab.items[slot.selItemId]
		summary.slot = slot.slotName
		summary.removes = current and Adapter.Plain(current.name) or nil
	end
	if not next(override) then
		error("Nothing to preview. Give nodes to add or remove, an item, or a slot to empty", 0)
	end
	local output = calcFunc(override)
	return summary, snapshotOutput(build, calcBase), snapshotOutput(build, output)
end

--- Ranks passive nodes by what they would add to one stat.
--- Unallocated nodes are costed with the path to reach them; with options.allocated, ranks what each
--- allocated node (and everything that depends on it) is worth, least valuable first.
function Adapter.RankNodes(options)
	local build = Adapter.GetBuild()
	local spec = build.spec
	options = options or { }
	local calcFunc, calcBase = getCalculator(build)
	local powerStat = getPowerStat(options.stat)
	local base = readPowerStat(calcBase, powerStat)
	local statNote
	if not options.stat and (calcBase.CombinedDPS or 0) > 0 and calcBase.CombinedDPS == calcBase.AverageDamage and (calcBase.TotalDPS or 0) > 0 then
		statNote = "For this skill Path of Building's CombinedDPS is the damage of one use, so this ranking does not value attack or cast speed. Rank with stat TotalDPS to count speed."
	end
	local maxDistance = math.max(1, math.min(tonumber(options.maxDistance) or 3, 10))
	local wantedType = options.type and tostring(options.type):lower() or nil
	local allowed = options.withinLoadout and Adapter.LoadoutNodeIds(options.withinLoadout) or nil
	local function pathAllowed(node)
		if not allowed then
			return true
		end
		for _, member in ipairs(node.path) do
			if not allowed[member.id] then
				return false
			end
		end
		return true
	end
	local candidates = { }
	local _, ascendancyUsed = spec:CountAllocNodes()
	local ascendancyFull = (ascendancyUsed or 0) >= 8
	for _, node in pairs(spec.nodes) do
		local typeName = node.isAttribute and "Attribute" or node.type
		if node.modKey ~= "" and not HIDDEN_NODE_TYPES[node.type] and not isOtherAscendancy(spec, node)
			and (options.allocated or not (node.ascendancyName and ascendancyFull))
			and not build.calcsTab.mainEnv.grantedPassives[node.id]
			and (not wantedType or tostring(typeName):lower() == wantedType) then
			if options.allocated then
				-- Only nodes near the edge: removing a trunk node removes everything behind it
				if node.alloc and node.depends and #node.depends <= maxDistance and node.type ~= "ClassStart" and node.type ~= "AscendClassStart" then
					candidates[#candidates + 1] = node
				end
			elseif not node.alloc and node.path and #node.path <= maxDistance and pathAllowed(node) then
				candidates[#candidates + 1] = node
			end
		end
	end
	-- Nearest first, so a time limit cuts off the far nodes rather than the near ones
	table.sort(candidates, function(a, b)
		local costA, costB = #(options.allocated and a.depends or a.path), #(options.allocated and b.depends or b.path)
		if costA ~= costB then
			return costA < costB
		end
		return a.id < b.id
	end)
	local start, ranked, cache, stoppedEarly = GetTime(), { }, { }, false
	local ownCache = { }
	for _, node in ipairs(candidates) do
		if GetTime() - start > RANK_TIME_LIMIT then
			stoppedEarly = true
			break
		end
		local group = options.allocated and node.depends or node.path
		local points = #group
		local output = points == 1 and cache[node.modKey]
		if not output then
			local nodes = { }
			for _, member in ipairs(group) do
				nodes[member] = true
			end
			output = calcFunc(options.allocated and { removeNodes = nodes } or { addNodes = nodes })
			if points == 1 then
				cache[node.modKey] = output
			end
		end
		local gain = readPowerStat(output, powerStat) - base
		if options.allocated then
			gain = -gain
		end
		if options.allocated or (options.lowerIsBetter and gain < 0) or (not options.lowerIsBetter and gain > 0) then
			local entry = describeNode(node, true)
			entry.allocated, entry.pointsToReach, entry.reachable = nil, nil, nil
			entry.points = points
			entry.gain = gain
			entry.gainPercent = percentOf(gain, base)
			entry.gainPerPoint = gain / points
			if node.ascendancyName then
				entry.pointType = "ascendancy"
			end
			if points > 1 and not options.allocated then
				-- What the node gives without the nodes on the way to it
				local own = ownCache[node.modKey]
				if not own then
					own = calcFunc({ addNodes = { [node] = true } })
					ownCache[node.modKey] = own
				end
				entry.ownGainPercent = percentOf(readPowerStat(own, powerStat) - base, base)
			end
			if conditionalText(table.concat(entry.stats or { }, " ")) then
				entry.conditional = true
			end
			if node.unknown or node.extra then
				entry.hasUncalculatedLines = true
			end
			if entry.gain == 0 then
				entry.gain, entry.gainPerPoint = 0, 0
			end
			if options.brief then
				entry.stats = nil
			end
			if points > 1 and not options.allocated then
				-- The path runs from the target back to the tree; list the nodes before the target, nearest the tree first
				local via = { }
				for index = points, 2, -1 do
					via[#via + 1] = group[index].dn
				end
				entry.via = via
			end
			ranked[#ranked + 1] = entry
		end
	end
	table.sort(ranked, function(a, b)
		if options.allocated or options.lowerIsBetter then
			return a.gainPerPoint < b.gainPerPoint
		end
		return a.gainPerPoint > b.gainPerPoint
	end)
	local limit = math.max(1, math.min(tonumber(options.limit) or 15, 100))
	for index = #ranked, limit + 1, -1 do
		ranked[index] = nil
	end
	return {
		stat = powerStat.stat,
		current = base,
		nodesChecked = #candidates,
		statNote = statNote,
		stoppedEarly = stoppedEarly or nil,
		nodes = ranked,
	}
end

--- Ranks the support gems that could go in a skill group by what each would add to one stat.
--- options.replace names a gem in the group to leave out while testing, to rank swaps for it.
function Adapter.RankSupports(index, options)
	local build = Adapter.GetBuild()
	local skillsTab = build.skillsTab
	options = options or { }
	local group = getGroup(build, index)
	index = groupIndex(build, group)
	if not (group.displaySkillList and group.displaySkillList[1]) then
		error("Skill group " .. index .. " has no active skill to support", 0)
	end
	local calcFunc = getCalculator(build)
	local powerStat = getPowerStat(options.stat)
	local inGroup, elsewhere, replaced = { }, { }, nil
	for groupNumber, other in ipairs(skillsTab.socketGroupList) do
		for _, gemInstance in ipairs(other.gemList) do
			local name = gemInstance.gemData and gemInstance.gemData.name or gemInstance.nameSpec
			if other == group then
				inGroup[name] = true
				if options.replace and name:lower() == tostring(options.replace):lower() then
					replaced = gemInstance
				end
			elseif name then
				elsewhere[name] = groupNumber
			end
		end
	end
	if options.replace and not replaced then
		error("Skill group " .. index .. " has no gem named '" .. tostring(options.replace) .. "'", 0)
	end
	local candidates = { }
	for _, gemData in pairs(build.data.gems) do
		local effect = gemData.grantedEffect
		if effect and effect.support and not effect.legacy and not effect.fromItem and not effect.fromTree
			and not inGroup[gemData.name] and (options.lineage ~= false or not effect.isLineage)
			and (not tonumber(options.maxTier) or options.lineage == true or not effect.isLineage)
			and (not tonumber(options.maxTier) or (tonumber(gemData.Tier) or 0) <= tonumber(options.maxTier)) then
			for _, activeSkill in ipairs(group.displaySkillList) do
				if calcLib.canGrantedEffectSupportActiveSkill(effect, activeSkill) then
					candidates[#candidates + 1] = gemData
					break
				end
			end
		end
	end
	table.sort(candidates, function(a, b)
		return a.name < b.name
	end)

	local gemList, displayGemList = group.gemList, group.displayGemList
	local wasEnabled = replaced and replaced.enabled
	local slot = #gemList + 1
	local ranked, stoppedEarly, base = { }, false, 0
	local ok, err = pcall(function()
		if replaced then
			replaced.enabled = false
		end
		local override = { mainSocketGroup = index }
		base = readPowerStat(calcFunc(override), powerStat)
		local start = GetTime()
		for _, gemData in ipairs(candidates) do
			if GetTime() - start > RANK_TIME_LIMIT then
				stoppedEarly = true
				break
			end
			gemList[slot] = {
				level = skillsTab:ProcessGemLevel(gemData),
				quality = skillsTab.defaultGemQuality or 0,
				count = 1,
				enabled = true,
				enableGlobal1 = true,
				enableGlobal2 = true,
				gemId = gemData.id,
				nameSpec = gemData.name,
				skillId = gemData.grantedEffectId,
				gemData = gemData,
			}
			local gain = readPowerStat(calcFunc(override), powerStat) - base
			gemList[slot] = nil
			if gain ~= 0 then
				ranked[#ranked + 1] = {
					name = gemData.name,
					gain = gain,
					gainPercent = percentOf(gain, base),
					lineage = gemData.grantedEffect.isLineage or nil,
					tier = gemData.Tier,
					conditional = (type(gemData.grantedEffect.description) == "string" and conditionalText(Adapter.Plain(gemData.grantedEffect.description))) or nil,
					usedInGroup = elsewhere[gemData.name],
					description = type(gemData.grantedEffect.description) == "string" and Adapter.Plain(gemData.grantedEffect.description) or nil,
				}
			end
		end
	end)
	-- Put the group back exactly as it was, whatever happened
	gemList[slot] = nil
	if replaced then
		replaced.enabled = wasEnabled
	end
	group.displayGemList = displayGemList
	skillsTab:ProcessSocketGroup(group)
	build.buildFlag = true
	if not ok then
		error(err, 0)
	end
	table.sort(ranked, function(a, b)
		return a.gain > b.gain
	end)
	local limit = math.max(1, math.min(tonumber(options.limit) or 15, 100))
	for position = #ranked, limit + 1, -1 do
		ranked[position] = nil
	end
	return {
		stat = powerStat.stat,
		group = index,
		without = replaced and options.replace or nil,
		current = base,
		supportsChecked = #candidates,
		stoppedEarly = stoppedEarly or nil,
		supports = ranked,
	}
end

--- The stats a ranking can measure, as PoB lists them in its own "sort by" menus.
function Adapter.ListRankStats()
	local list = { }
	for _, entry in ipairs(data.powerStatList) do
		if entry.stat then
			list[#list + 1] = { stat = entry.stat, label = entry.label }
		end
	end
	return list
end

-- Build check ----------------------------------------------------------------------------

local RESIST_TYPES = { "Fire", "Cold", "Lightning", "Chaos" }

local function configValue(configTab, name)
	local value = configTab.input[name]
	if value == nil then
		value = configTab.placeholder[name]
	end
	return value
end

--- Looks over the open build for the things players check before trusting it: resistances,
--- requirements, reservations, unspent points, empty slots and sockets, and what the numbers assume.
function Adapter.CheckBuild()
	local build = Adapter.GetBuild()
	Adapter.EnsureCalculated()
	local output = build.calcsTab.mainOutput
	local problems, notes = { }, { }
	local function problem(text, ...)
		problems[#problems + 1] = select("#", ...) > 0 and text:format(...) or text
	end
	local function note(text, ...)
		notes[#notes + 1] = select("#", ...) > 0 and text:format(...) or text
	end
	local function number(name)
		local value = readOutput(output, name)
		return isFinite(value) and value or 0
	end

	-- Resistances. Below the cap is a problem at the endgame penalty, and only a note before it.
	local campaignStage = false
	do
		local hardest
		for _, varData in ipairs(configVars()) do
			if varData.var == "resistancePenalty" then
				for _, choice in ipairs(varData.list) do
					local value = tonumber(choice.val)
					if value and (not hardest or value < hardest) then
						hardest = value
					end
				end
			end
		end
		local chosen = tonumber(build.configTab.input.resistancePenalty)
		campaignStage = chosen ~= nil and hardest ~= nil and chosen > hardest
	end
	local resists = { }
	for _, element in ipairs(RESIST_TYPES) do
		local value, missing = number(element .. "Resist"), number("Missing" .. element .. "Resist")
		local cap = value + missing
		resists[element:lower()] = { value = value, cap = cap, overCap = number(element .. "ResistOverCap") }
		if missing > 0 then
			if element == "Chaos" then
				note("Chaos resistance is %d%% (cap %d%%)", value, cap)
			else
				if campaignStage then
					note("%s resistance is %d%%, below the %d%% cap (a campaign stage: aim to close this by the end of the campaign)", element, value, cap)
				else
					problem("%s resistance is %d%%, below the %d%% cap", element, value, cap)
				end
			end
		end
	end

	-- Attribute requirements
	local attributes = { }
	for _, attr in ipairs({ "Str", "Dex", "Int" }) do
		local have, need = number(attr), number("Req" .. attr)
		attributes[attr:lower()] = { value = have, required = need }
		if have < need then
			problem("%s is %d but gear and gems need %d", attr, have, need)
		end
	end

	-- Reservations and costs
	local spirit = { total = number("Spirit"), reserved = number("SpiritReserved"), unreserved = number("SpiritUnreserved") }
	if spirit.unreserved < 0 then
		-- PoB caps the reserved figure at the total; show what the skills really ask for
		spirit.reserved = spirit.total - spirit.unreserved
		problem("Spirit is over-reserved by %d", -spirit.unreserved)
	end
	-- Reservation can differ with the weapon set in hand: check both, and report the worse
	do
		local okCalc, calcFunc = pcall(getCalculator, build)
		if okCalc then
			local worst
			for weaponSet = 1, 2 do
				local okSet, output = pcall(calcFunc, { weaponSet = weaponSet })
				local unreserved = okSet and type(output) == "table" and tonumber(output.SpiritUnreserved)
				if unreserved then
					spirit["unreservedWithSet" .. weaponSet] = unreserved
					worst = worst and math.min(worst, unreserved) or unreserved
				end
			end
			if spirit.unreservedWithSet1 and spirit.unreservedWithSet2 and spirit.unreservedWithSet1 ~= spirit.unreservedWithSet2 then
				note("Unreserved spirit is %d with weapon set 1 in hand and %d with set 2: Path of Building only counts reservations for the set in hand, so the smaller figure is the one to plan with", spirit.unreservedWithSet1, spirit.unreservedWithSet2)
				if worst < 0 and spirit.unreserved >= 0 then
					problem("Spirit is over-reserved by %d when the other weapon set is in hand", -worst)
				end
			end
		end
	end
	if number("ManaUnreserved") < 0 then
		problem("Mana is over-reserved by %d", -number("ManaUnreserved"))
	end
	local mana = { unreserved = number("ManaUnreserved"), costPerUse = number("ManaCost"), regenPerSecond = number("ManaRegenRecovery") }
	if mana.costPerUse > mana.unreserved then
		problem("The main skill costs %d mana but only %d is available", mana.costPerUse, mana.unreserved)
	end
	-- PoB's own figure allows for reloads, clips and cooldowns; cost times speed is the fallback
	mana.costPerSecond = number("ManaPerSecondCost") > 0 and number("ManaPerSecondCost") or mana.costPerUse * number("Speed")
	mana.recoveredPerSecond = mana.regenPerSecond + number("ManaLeechGainRate")
	if mana.costPerUse > 0 and mana.costPerSecond > mana.recoveredPerSecond then
		mana.secondsUntilEmpty = mana.unreserved / (mana.costPerSecond - mana.recoveredPerSecond)
		local report = mana.secondsUntilEmpty < 5 and problem or note
		report("Using the main skill without pause costs %d mana a second against %d recovered: mana lasts about %.0f seconds without a flask or another source", mana.costPerSecond, mana.recoveredPerSecond, mana.secondsUntilEmpty)
	end
	-- Gems above the character's level
	for index, group in ipairs(build.skillsTab.socketGroupList) do
		if group.enabled and not group.source then
			for _, gemInstance in ipairs(group.gemList) do
				local needs = tonumber(gemInstance.reqLevel)
				if gemInstance.enabled and needs and needs > build.characterLevel then
					problem("%s (level %s) in skill group %d needs character level %d but the character is level %d", tostring(gemInstance.nameSpec), tostring(gemInstance.level), index, needs, build.characterLevel)
				end
			end
		end
	end

	-- Passive points
	local used, ascendancyUsed, _, _, weaponSet1, weaponSet2 = build.spec:CountAllocNodes()
	local normalUsed = used - math.min(weaponSet1 or 0, weaponSet2 or 0)
	local questPoints, questPointsTotal = Adapter.QuestPointsAtLevel(build.characterLevel)
	local available = math.max(0, build.characterLevel - 1 + questPoints + number("ExtraPoints"))
	local points = {
		level = build.characterLevel,
		passivePointsUsed = normalUsed,
		passivePointsAvailable = available,
		questPassivePointsCounted = questPoints,
		questPassivePointsTotal = questPointsTotal,
		ascendancyPointsUsed = ascendancyUsed,
		ascendancyPointsMax = 8,
		weaponSet1PointsUsed = weaponSet1,
		weaponSet2PointsUsed = weaponSet2,
	}
	local weaponSetCap = questPoints + number("PassivePointsToWeaponSetPoints")
	points.weaponSetPointsEach = weaponSetCap
	for index, count in ipairs({ weaponSet1 or 0, weaponSet2 or 0 }) do
		if count > weaponSetCap then
			problem("Weapon set %d has %d points but a level %d character has collected about %d for each set", index, count, build.characterLevel, weaponSetCap)
		end
	end
	if normalUsed > available then
		problem("%d passive points are allocated but a level %d character has about %d", normalUsed, build.characterLevel, available)
	elseif normalUsed < available then
		note("%d passive points are unspent at level %d (counting the %d quest points from zones up to that level)", available - normalUsed, build.characterLevel, questPoints)
	end
	if ascendancyUsed < 8 then
		note("%d of 8 ascendancy points are used", ascendancyUsed)
	end

	-- Empty slots and sockets
	local emptySlots, emptyJewelSockets, emptyRuneSockets = { }, { }, { }
	local noSocketItems = 0
	for _, slot in ipairs(build.itemsTab.orderedSlots) do
		local item = build.itemsTab.items[slot.selItemId]
		if slot.nodeId then
			if build.spec.allocNodes[slot.nodeId] and not item then
				emptyJewelSockets[#emptyJewelSockets + 1] = slot.slotName
			end
		elseif not item then
			local name = slot.slotName
			-- Skip slots most characters cannot use: the off hand, swap weapons, a third ring, limb sockets
			if not name:find("Swap") and name ~= "Weapon 2" and name ~= "Ring 3" and not name:find("^Arm ") and not name:find("^Leg ") and not slot.parentSlot and not name:find("Socket") then
				emptySlots[#emptySlots + 1] = name
			end
		elseif (item.itemSocketCount or 0) == 0 and item.base and (tonumber(item.base.socketLimit) or 0) > 0 and not item.uniqueID then
			noSocketItems = noSocketItems + 1
		elseif (item.itemSocketCount or 0) > 0 then
			local empty = 0
			for socket = 1, item.itemSocketCount do
				if not item.runes or not item.runes[socket] or item.runes[socket] == "None" then
					empty = empty + 1
				end
			end
			if empty > 0 then
				emptyRuneSockets[#emptyRuneSockets + 1] = { slot = slot.slotName, item = Adapter.Plain(item.name), empty = empty }
			end
		end
	end
	if #emptySlots > 0 then
		note("Empty slots: %s", table.concat(emptySlots, ", "))
	end
	if #emptyJewelSockets > 0 then
		note("%d allocated jewel socket(s) have no jewel", #emptyJewelSockets)
	end
	if #emptyRuneSockets > 0 then
		note("%d item(s) have empty rune sockets", #emptyRuneSockets)
	end
	if noSocketItems > 0 then
		note("%d equipped item(s) have no rune sockets though their bases can have some (set_runes sockets adds them). Fine for early leveling; later gear normally has sockets", noSocketItems)
	end

	-- What the numbers assume
	local configTab = build.configTab
	local conditions = { }
	for _, option in ipairs(Adapter.ListConfigOptions()) do
		-- Only options that affect this build; quest rewards and the enemy settings are reported apart
		if option.applies and option.value ~= nil and option.value ~= false and option.section ~= "Quest Rewards"
			and option.name ~= "enemyIsBoss" and option.name ~= "resistancePenalty" and option.name ~= "presetBossSkills" then
			conditions[#conditions + 1] = { name = option.name, label = option.label, value = option.value, section = option.section }
		end
	end
	local fullDps = { }
	for index, group in ipairs(build.skillsTab.socketGroupList) do
		if group.includeInFullDPS and group.enabled then
			fullDps[#fullDps + 1] = { group = index, label = Adapter.Plain(group.displayLabel or group.label or ""), count = group.groupCount or 1 }
		end
	end
	-- Curses and marks apply to the enemy for as long as their group is enabled, with no box to tick
	local alwaysApplied = { }
	for index, group in ipairs(build.skillsTab.socketGroupList) do
		if group.enabled then
			for _, gemInstance in ipairs(group.gemList) do
				local tags = gemInstance.enabled and gemInstance.gemData and gemInstance.gemData.tags
				if tags and (tags.curse or tags.mark) and not (gemInstance.gemData.grantedEffect and gemInstance.gemData.grantedEffect.support) then
					alwaysApplied[#alwaysApplied + 1] = { group = index, skill = tostring(gemInstance.nameSpec), kind = tags.mark and "mark" or "curse" }
				end
			end
		end
	end
	if #alwaysApplied > 0 then
		note("%d curse or mark skill(s) are counted as always on the enemy. Disable the group to see the numbers without it, and say which you used", #alwaysApplied)
	end
	if #fullDps == 0 then
		note("No skill group is included in Full DPS, so Full DPS reads 0. Include the main damage skill with set_skill_group include_in_full_dps")
	end
	for _, slot in pairs(build.itemsTab.slots) do
		local item = slot.selItemId and build.itemsTab.items[slot.selItemId]
		local needs = item and item.requirements and tonumber(item.requirements.level)
		if needs and needs > build.characterLevel and not slot.inactive then
			problem("%s in %s needs level %d but the character is level %d", Adapter.Plain(item.name), slot.slotName, needs, build.characterLevel)
		end
	end
	local assumptions = {
		enemy = configValue(configTab, "enemyIsBoss"),
		resistancePenalty = configValue(configTab, "resistancePenalty"),
		enemyDistance = configValue(configTab, "enemyDistance"),
		alwaysApplied = alwaysApplied,
		conditionsSet = conditions,
		fullDpsGroups = fullDps,
		customModifiers = { },
	}
	for _, block in ipairs(Adapter.GetCustomModifiers()) do
		if block.enabled and block.text:find("%S") then
			table.insert(assumptions.customModifiers, block)
		end
	end
	if #conditions > 0 then
		note("%d configuration options are set: each one needs a real source in the build and realistic uptime", #conditions)
	end
	if #assumptions.customModifiers > 0 then
		note("Custom modifiers are set and are counted in the numbers")
	end
	local unsupported = Adapter.GetUnsupportedMods()
	if #unsupported > 0 then
		note("%d modifier line(s) are not understood by Path of Building and are missing from the numbers (list_unsupported_mods)", #unsupported)
	end
	for _, warning in ipairs(Adapter.GetWarnings()) do
		if warning:find("passives available", 1, true) then
			-- Unspent weapon set points are a choice, and PoB counts them against the whole campaign's total
			note("%s (Path of Building counts every quest point; this level has %d for each set)", warning, weaponSetCap)
		else
			problem(warning)
		end
	end

	return {
		problems = problems,
		notes = notes,
		resistances = resists,
		attributes = attributes,
		spirit = spirit,
		mana = mana,
		points = points,
		emptySlots = emptySlots,
		emptyJewelSockets = emptyJewelSockets,
		emptyRuneSockets = emptyRuneSockets,
		defences = {
			life = number("Life"),
			energyShield = number("EnergyShield"),
			mana = number("Mana"),
			armour = number("Armour"),
			evasion = number("Evasion"),
			effectiveHitPool = number("TotalEHP"),
			maximumHitTaken = {
				physical = number("PhysicalMaximumHitTaken"),
				fire = number("FireMaximumHitTaken"),
				cold = number("ColdMaximumHitTaken"),
				lightning = number("LightningMaximumHitTaken"),
				chaos = number("ChaosMaximumHitTaken"),
			},
			lifeRegenPerSecond = number("LifeRegenRecovery"),
			energyShieldRegenPerSecond = number("EnergyShieldRegenRecovery"),
			energyShieldRechargePerSecond = number("EnergyShieldRecharge"),
			energyShieldRechargeDelay = number("EnergyShieldRechargeDelay"),
			stunThreshold = number("StunThreshold"),
			ailmentThreshold = number("AilmentThreshold"),
		},
		assumptions = assumptions,
	}
end

-- Runes, anoints, jewel sockets, affixes ---------------------------------------------------

--- Tells PoB an item already in the build was edited in place.
local function afterItemEdit(build)
	build.itemsTab:PopulateSlots()
	build.itemsTab:AddUndoState()
	build.buildFlag = true
end

local function equippedSlotName(build, item)
	for _, slot in ipairs(build.itemsTab.orderedSlots) do
		if slot.selItemId == item.id then
			return slot.slotName
		end
	end
	error(Adapter.Plain(item.name) .. " is not equipped, so there is nothing to measure it against. Equip it first", 0)
end

--- Items belong to the whole build and item sets only point at them, so editing one in place
--- would change every loadout that uses it. If another item set uses this item, the active set
--- gets its own copy to edit. Returns the id to edit and the names of the sets that keep the old one.
local function detachSharedItem(build, itemId)
	local itemsTab = build.itemsTab
	itemId = tonumber(itemId)
	local item = itemsTab.items[itemId or 0]
	if not item then
		error("No item with id " .. tostring(itemId) .. ". Use list_items", 0)
	end
	local shared = { }
	for setId, set in pairs(itemsTab.itemSets) do
		if setId ~= itemsTab.activeItemSetId then
			for _, slot in pairs(set) do
				if type(slot) == "table" and slot.selItemId == itemId then
					shared[#shared + 1] = set.title or "Default"
					break
				end
			end
		end
	end
	if #shared == 0 then
		return itemId, nil
	end
	local copy = new("Item"):Item(item:BuildRaw())
	copy:BuildModList()
	itemsTab:AddItem(copy, true)
	for _, slot in pairs(itemsTab.slots) do
		if slot.selItemId == itemId then
			slot:SetSelItemId(copy.id)
		end
	end
	table.sort(shared)
	return copy.id, shared
end

local function copyItem(item)
	local copy = new("Item"):Item(item:BuildRaw())
	copy.id = item.id
	return copy
end

local function runeLines(rune)
	local lines = { }
	for _, line in ipairs(rune.lines or { }) do
		lines[#lines + 1] = Adapter.Plain(line)
	end
	return lines
end

local function validRunes(build, item)
	local list = { }
	for _, rune in ipairs(build.itemsTab:GetValidRunesForItem(item)) do
		if rune.name and rune.name ~= "None" then
			list[#list + 1] = rune
		end
	end
	return list
end

local function currentRunes(item)
	local runes = { }
	for socket = 1, item.itemSocketCount or 0 do
		runes[socket] = item.runes and item.runes[socket] or "None"
	end
	return runes
end

--- Runes and soul cores that fit an item, with what each gives on that kind of item.
function Adapter.ListRunes(itemId, query, limit)
	local build = Adapter.GetBuild()
	local item = getItem(build, itemId)
	local words = queryWords(query)
	local found = { }
	for _, rune in ipairs(validRunes(build, item)) do
		local lines = runeLines(rune)
		if hasAllWords((rune.name .. " " .. table.concat(lines, " ")):lower(), words) then
			found[#found + 1] = { name = rune.name, type = rune.type, limit = rune.limit, lines = lines }
		end
	end
	return { item = Adapter.Plain(item.name), sockets = item.itemSocketCount or 0, runes = currentRunes(item), choices = sortAndLimit(found, limit, 40, 300) }
end

--- Sets an item's rune sockets. runes is a list by socket; "None" or a missing entry empties one.
function Adapter.SetRunes(itemId, runes, sockets)
	local build = Adapter.GetBuild()
	-- Edit a copy and swap it in, so undo still has the item as it was
	local sharedWith
	itemId, sharedWith = detachSharedItem(build, itemId)
	local item = copyItem(getItem(build, itemId))
	if sockets ~= nil then
		local count = tonumber(sockets)
		local most = tonumber(item.base and item.base.socketLimit) or 6
		if not count or count < 0 or count > most then
			error(Adapter.Plain(item.name) .. " can have 0 to " .. most .. " rune sockets", 0)
		end
		item.itemSocketCount = count
	end
	if (item.itemSocketCount or 0) == 0 then
		error(Adapter.Plain(item.name) .. " has no rune sockets. Pass sockets to give it some", 0)
	end
	if runes then
		if #runes > item.itemSocketCount then
			error(Adapter.Plain(item.name) .. " has " .. item.itemSocketCount .. " socket(s) but " .. #runes .. " runes were given", 0)
		end
		local byName = { }
		for _, rune in ipairs(validRunes(build, item)) do
			byName[rune.name:lower()] = rune.name
		end
		item.runes = item.runes or { }
		for socket = 1, item.itemSocketCount do
			local wanted = runes[socket]
			if wanted == nil or wanted == "" or tostring(wanted):lower() == "none" then
				item.runes[socket] = "None"
			else
				local name = byName[tostring(wanted):lower()]
				if not name then
					error("'" .. tostring(wanted) .. "' does not fit " .. Adapter.Plain(item.name) .. ". Use list_runes to see what does", 0)
				end
				item.runes[socket] = name
			end
		end
	end
	item:UpdateRunes()
	item:BuildAndParseRaw()
	item:BuildModList()
	build.itemsTab.items[item.id] = item
	afterItemEdit(build)
	return { item = Adapter.Plain(item.name), id = item.id, sockets = item.itemSocketCount, runes = currentRunes(item), copiedBecauseSharedWith = sharedWith }
end

--- Ranks the runes that fit one socket of an equipped item by what each would add to a stat.
function Adapter.RankRunes(itemId, options)
	local build = Adapter.GetBuild()
	options = options or { }
	local item = getItem(build, itemId)
	local slotName = equippedSlotName(build, item)
	local count = item.itemSocketCount or 0
	if count == 0 then
		error(Adapter.Plain(item.name) .. " has no rune sockets", 0)
	end
	local socket = tonumber(options.socket)
	if not socket then
		socket = 1
		for index, name in ipairs(currentRunes(item)) do
			if name == "None" then
				socket = index
				break
			end
		end
	end
	if socket < 1 or socket > count then
		error("socket must be 1 to " .. count, 0)
	end
	local calcFunc = getCalculator(build)
	local powerStat = getPowerStat(options.stat)
	local function measure(runeName)
		local copy = copyItem(item)
		copy.runes[socket] = runeName
		copy:UpdateRunes()
		copy:BuildAndParseRaw()
		return readPowerStat(calcFunc({ repSlotName = slotName, repItem = copy }), powerStat)
	end
	local base = measure("None")
	local ranked, start, stoppedEarly = { }, GetTime(), false
	for _, rune in ipairs(validRunes(build, item)) do
		if GetTime() - start > RANK_TIME_LIMIT then
			stoppedEarly = true
			break
		end
		local gain = measure(rune.name) - base
		if gain ~= 0 then
			ranked[#ranked + 1] = { name = rune.name, type = rune.type, limit = rune.limit, gain = gain, gainPercent = percentOf(gain, base), lines = runeLines(rune) }
		end
	end
	table.sort(ranked, function(a, b)
		return a.gain > b.gain
	end)
	local limit = math.max(1, math.min(tonumber(options.limit) or 15, 100))
	for index = #ranked, limit + 1, -1 do
		ranked[index] = nil
	end
	return {
		stat = powerStat.stat, item = Adapter.Plain(item.name), socket = socket, currentRune = currentRunes(item)[socket],
		withEmptySocket = base, stoppedEarly = stoppedEarly or nil, runes = ranked,
	}
end

local function withAnoint(item, node, enchantSlot)
	local copy = copyItem(item)
	if #copy.enchantModLines >= enchantSlot then
		table.remove(copy.enchantModLines, enchantSlot)
	else
		-- Imported items can carry their anoint as an implicit line instead
		local seen = 0
		for index, modLine in ipairs(copy.implicitModLines) do
			if modLine.line:match("^Allocates ") then
				seen = seen + 1
				if seen == enchantSlot then
					table.remove(copy.implicitModLines, index)
					break
				end
			end
		end
	end
	if node then
		table.insert(copy.enchantModLines, math.min(enchantSlot, #copy.enchantModLines + 1), { enchant = true, line = "Allocates " .. node.dn })
	end
	copy:BuildAndParseRaw()
	return copy
end

local function currentAnoints(item)
	local names = { }
	for _, listName in ipairs({ "enchantModLines", "implicitModLines" }) do
		for _, modLine in ipairs(item[listName] or { }) do
			local name = modLine.line:match("^Allocates (.+)$")
			if name then
				names[#names + 1] = name
			end
		end
	end
	return names
end

--- Anoints an item with a notable passive, or removes its anoint when node is nil.
function Adapter.SetAnoint(itemId, nodeIdOrName, enchantSlot)
	local build = Adapter.GetBuild()
	local sharedWith
	itemId, sharedWith = detachSharedItem(build, itemId)
	local item = getItem(build, itemId)
	enchantSlot = math.max(1, tonumber(enchantSlot) or 1)
	local node
	if nodeIdOrName ~= nil and nodeIdOrName ~= "" then
		node = Adapter.FindNode(nodeIdOrName)
		if not (node.recipe and #node.recipe >= 1) then
			error(node.dn .. " cannot be anointed", 0)
		end
	end
	local anointed = withAnoint(item, node, enchantSlot)
	build.itemsTab.items[item.id] = anointed
	anointed:BuildModList()
	afterItemEdit(build)
	return { item = Adapter.Plain(anointed.name), id = anointed.id, anoints = currentAnoints(anointed), copiedBecauseSharedWith = sharedWith }
end

--- Ranks the notables that could be anointed on an equipped item by what each would add to a stat.
function Adapter.RankAnoints(itemId, options)
	local build = Adapter.GetBuild()
	options = options or { }
	local item = getItem(build, itemId)
	local slotName = equippedSlotName(build, item)
	local enchantSlot = math.max(1, tonumber(options.enchantSlot) or 1)
	local calcFunc = getCalculator(build)
	local powerStat = getPowerStat(options.stat)
	local base = readPowerStat(calcFunc({ repSlotName = slotName, repItem = withAnoint(item, nil, enchantSlot) }), powerStat)
	local candidates = { }
	for _, node in pairs(build.spec.nodes) do
		if node.recipe and #node.recipe >= 1 and not node.alloc and node.dn then
			candidates[#candidates + 1] = node
		end
	end
	table.sort(candidates, function(a, b)
		return a.id < b.id
	end)
	local ranked, start, stoppedEarly, seen = { }, GetTime(), false, { }
	for _, node in ipairs(candidates) do
		if GetTime() - start > RANK_TIME_LIMIT then
			stoppedEarly = true
			break
		end
		if not seen[node.dn] then
			seen[node.dn] = true
			local gain = readPowerStat(calcFunc({ repSlotName = slotName, repItem = withAnoint(item, node, enchantSlot) }), powerStat) - base
			if gain ~= 0 then
				local entry = describeNode(node, true)
				ranked[#ranked + 1] = { name = entry.name, id = entry.id, gain = gain, gainPercent = percentOf(gain, base), stats = entry.stats }
			end
		end
	end
	table.sort(ranked, function(a, b)
		return a.gain > b.gain
	end)
	local limit = math.max(1, math.min(tonumber(options.limit) or 15, 100))
	for index = #ranked, limit + 1, -1 do
		ranked[index] = nil
	end
	return {
		stat = powerStat.stat, item = Adapter.Plain(item.name), currentAnoints = currentAnoints(item),
		withoutAnoint = base, notablesChecked = #candidates, stoppedEarly = stoppedEarly or nil, notables = ranked,
	}
end

--- Jewel sockets on the passive tree: allocated ones first, then the nearest.
function Adapter.ListJewelSockets(limit)
	local build = Adapter.GetBuild()
	local sockets = { }
	for nodeId, slot in pairs(build.itemsTab.sockets) do
		local node = build.spec.nodes[nodeId]
		if node and (node.alloc or node.path) then
			local jewel = build.itemsTab.items[slot.selItemId]
			sockets[#sockets + 1] = {
				slot = slot.slotName,
				nodeId = nodeId,
				allocated = node.alloc and true or false,
				pointsToReach = not node.alloc and #node.path or nil,
				jewel = jewel and Adapter.Plain(jewel.name) or nil,
				jewelId = jewel and jewel.id or nil,
			}
		end
	end
	table.sort(sockets, function(a, b)
		if a.allocated ~= b.allocated then
			return a.allocated
		end
		if (a.pointsToReach or 0) ~= (b.pointsToReach or 0) then
			return (a.pointsToReach or 0) < (b.pointsToReach or 0)
		end
		return a.nodeId < b.nodeId
	end)
	limit = math.max(1, math.min(tonumber(limit) or 20, 100))
	for index = #sockets, limit + 1, -1 do
		sockets[index] = nil
	end
	return sockets
end

--- Modifiers that can roll on an item base (or on an item in the build), for writing a rare by hand.
function Adapter.SearchAffixes(base, options)
	local build = Adapter.GetBuild()
	options = options or { }
	local item
	if tonumber(base) then
		item = getItem(build, base)
	else
		item = new("Item"):Item("Rarity: Rare\nNew Item\n" .. tostring(base))
		if not item.base then
			error("Unknown item base '" .. tostring(base) .. "'. Give the exact base name, e.g. Sapphire Ring", 0)
		end
	end
	if not item.affixes then
		error(Adapter.Plain(item.name) .. " has no modifier list", 0)
	end
	local words = queryWords(options.query)
	local wantedType = options.type and tostring(options.type):lower() or nil
	local maxLevel = tonumber(options.maxLevel)
	local found = { }
	for modId, mod in pairs(item.affixes) do
		if (mod.type == "Prefix" or mod.type == "Suffix") and (not wantedType or mod.type:lower() == wantedType)
			and (not maxLevel or (mod.level or 0) <= maxLevel) and item:GetModSpawnWeight(mod) > 0 then
			local lines = { }
			for _, line in ipairs(mod) do
				lines[#lines + 1] = Adapter.Plain(line)
			end
			if hasAllWords((table.concat(lines, " ") .. " " .. (mod.affix or "") .. " " .. (mod.group or "")):lower(), words) then
				found[#found + 1] = { id = modId, type = mod.type, name = mod.affix, group = mod.group, itemLevel = mod.level, lines = lines }
			end
		end
	end
	-- Strongest tier of each modifier first
	table.sort(found, function(a, b)
		if a.group ~= b.group then
			return tostring(a.group) < tostring(b.group)
		end
		return (a.itemLevel or 0) > (b.itemLevel or 0)
	end)
	if options.bestTierOnly ~= false then
		local best, seen = { }, { }
		for _, entry in ipairs(found) do
			local key = entry.type .. ":" .. tostring(entry.group)
			if not seen[key] then
				seen[key] = true
				best[#best + 1] = entry
			end
		end
		found = best
	end
	local limit = math.max(1, math.min(tonumber(options.limit) or 60, 300))
	local total = #found
	for index = #found, limit + 1, -1 do
		found[index] = nil
	end
	return { base = item.baseName, type = item.type, total = total, modifiers = found }
end

--- Writes each loadout as a .build file for the game's own Build Planner, in the game's folder.
function Adapter.ExportBuildPlanner(name, options)
	local build = Adapter.GetBuild()
	options = options or { }
	local exporter = require("Modules.BuildExportPoE2")
	name = tostring(name or build.buildName or "Unnamed Build")
	local metadata = {
		name = name,
		author = tostring(options.author or "Author"),
		description = tostring(options.description or ""),
		useGeneratedItemText = options.itemNotes ~= false,
	}
	local function setId(kind, loadoutName)
		local info = SET_KINDS[kind]
		local tab = info.tab(build)
		if hasSet(build, kind, loadoutName) then
			return tab[info.order][findSet(build, kind, loadoutName)]
		end
		return tab[info.active]
	end
	local specList = build.treeTab.specList
	local written = { }
	for index, spec in ipairs(specList) do
		local loadoutName = spec.title or "Default"
		local path = exporter.BuildPath(name, spec.treeVersion)
		if #specList > 1 then
			path = exporter.LoadoutPath(exporter.BuildPath(name), loadoutName, spec.treeVersion)
		end
		local existing = io.open(path, "r")
		if existing then
			existing:close()
			if not options.overwrite then
				error("'" .. path .. "' already exists. Pass overwrite=true to replace it", 0)
			end
		end
		local ok, err = exporter.WriteFile(build, path, metadata, {
			specIndex = index, skillSetId = setId("skills", loadoutName), itemSetId = setId("items", loadoutName),
		})
		if not ok then
			error("Could not write '" .. path .. "': " .. tostring(err), 0)
		end
		written[#written + 1] = { loadout = loadoutName, file = path }
	end
	return written
end

-- Trade ------------------------------------------------------------------------------------
-- Uses PoB's own trade classes, so searches go through PoB's rate limiter (which follows the
-- limits the trade site sends back, keeps a margin, and backs off when told to) and use the login
-- the player made in the Trader window. The agent never sees or handles the login itself.

local TRADE_MIN_INTERVAL = 15 -- seconds between searches started here, on top of PoB's limiter
local TRADE_REALM = "poe2"
local trade = { searches = { }, lastId = 0, lastStart = 0 }

local function tradeObjects(build)
	local tradeQuery = build.itemsTab.tradeQuery
	if not main.api then
		main.api = new("PoEAPI"):PoEAPI(main.lastToken, main.lastRefreshToken, main.tokenExpiry)
	end
	if not tradeQuery.tradeQueryGenerator then
		tradeQuery.tradeQueryGenerator = new("TradeQueryGenerator"):TradeQueryGenerator(tradeQuery)
	end
	-- The Trader window drives these itself while it is open; drive them when it is not
	main.onFrameFuncs["AgentTrade"] = function()
		if not main.onFrameFuncs["TradeQueryGenerator"] then
			tradeQuery.tradeQueryGenerator:OnFrame()
		end
		if not main.onFrameFuncs["TradeQueryRequests"] then
			tradeQuery.tradeQueryRequests:ProcessQueue()
		end
	end
	return tradeQuery, tradeQuery.tradeQueryGenerator, tradeQuery.tradeQueryRequests
end

--- Whether the player is logged in to trade, and the leagues fetched so far.
function Adapter.TradeStatus()
	local build = Adapter.GetBuild()
	local tradeQuery = tradeObjects(build)
	local running = 0
	for _, search in pairs(trade.searches) do
		if not search.done then
			running = running + 1
		end
	end
	return {
		loggedIn = main.api.authToken ~= nil,
		league = tradeQuery.pbLeague,
		leagues = trade.leagues,
		searchesRunning = running,
		secondsUntilNextSearch = math.max(0, TRADE_MIN_INTERVAL - (os.time() - trade.lastStart)),
	}
end

--- Asks the trade site for its league list. The answer arrives a few frames later in TradeStatus.
function Adapter.TradeFetchLeagues()
	local _, _, requests = tradeObjects(Adapter.GetBuild())
	if trade.leagues or trade.fetchingLeagues then
		return
	end
	trade.fetchingLeagues = true
	requests:FetchLeagues(TRADE_REALM, function(leagues, errMsg)
		trade.fetchingLeagues = false
		if not errMsg and leagues and #leagues > 0 then
			table.sort(leagues)
			trade.leagues = leagues
		else
			trade.leagueError = tostring(errMsg)
		end
	end)
end

function Adapter.TradeLeaguesReady()
	return trade.leagues ~= nil or not trade.fetchingLeagues
end

--- Starts a weighted search for a better item for one slot, the way the Trader's "Find best" does.
--- Returns a search id; the result arrives later in TradeResult.
function Adapter.TradeStartSearch(slotName, options)
	local build = Adapter.GetBuild()
	options = options or { }
	local tradeQuery, generator, requests = tradeObjects(build)
	local slot = getSlot(build, slotName)
	local wait = TRADE_MIN_INTERVAL - (os.time() - trade.lastStart)
	if wait > 0 then
		error("Wait " .. wait .. " more second(s) before the next trade search. This limit protects the player's account from the trade site's rate limits", 0)
	end
	for _, search in pairs(trade.searches) do
		if not search.done then
			error("Trade search " .. search.id .. " is still running. Read it with trade_result first", 0)
		end
	end
	if generator.calcContext and generator.calcContext.co then
		error("Path of Building is already preparing a trade search in the Trader window", 0)
	end
	local league = options.league or tradeQuery.pbLeague
	if not league or league == "" then
		error("No league chosen. Pass league; trade_status lists them", 0)
	end
	local statWeights = { }
	for _, weight in ipairs(options.weights or { { stat = "FullDPS", weight = 1 }, { stat = "TotalEHP", weight = 0.5 } }) do
		local entry = copyTable(getPowerStat(weight.stat), true)
		entry.weightMult = tonumber(weight.weight) or 1
		statWeights[#statWeights + 1] = entry
	end
	Adapter.EnsureCalculated()

	trade.lastId = trade.lastId + 1
	local search = { id = trade.lastId, slot = slot.slotName, league = league, started = os.time(), stage = "working out which modifiers matter" }
	trade.searches[search.id] = search
	trade.lastStart = os.time()

	generator.tradeTypeIndex = generator.tradeTypeIndex or 1 -- instant buyout
	generator.requesterContext = { }
	generator.requesterCallback = function(_, queryTable, errMsg)
		if errMsg then
			search.done, search.error = true, tostring(errMsg)
			return
		end
		local dkjson = require("dkjson")
		local tradeHelpers = LoadModule("Classes/TradeHelpers")
		local encoded = tradeHelpers.B64GzipEncode(dkjson.encode(queryTable))
		if encoded then
			search.url = requests:buildUrl(tradeQuery.hostName .. "trade2/search", TRADE_REALM, league) .. "/" .. encoded
		end
		if main.api.authToken == nil then
			search.done, search.needsLogin = true, true
			return
		end
		search.stage = "waiting for the trade site"
		local query = dkjson.encode({ query = queryTable, sort = { ["statgroup.0"] = "desc" } })
		requests:SearchWithQuery(TRADE_REALM, league, query, function(items, searchErr)
			search.done = true
			if searchErr then
				search.error = Adapter.Plain(tostring(searchErr))
			else
				search.items = tradeQuery:FilterToSafeItems(items or { }, slot.slotName)
			end
		end, { callbackQueryId = function(queryId)
			search.url = requests:buildUrl(tradeQuery.hostName .. "trade2/search", TRADE_REALM, league, queryId)
		end })
	end
	local startOptions = {
		statWeights = statWeights,
		includeCorrupted = options.includeCorrupted and true or false,
		includeRunes = false,
		jewelType = options.jewelType or "Base",
		maxPrice = tonumber(options.maxPrice),
		maxPriceType = options.currency,
		maxLevel = tonumber(options.maxLevel),
	}
	local ok, err = pcall(generator.StartQuery, generator, slot, startOptions)
	if not ok or not (generator.calcContext and generator.calcContext.co) then
		search.done = true
		search.error = ok and ("Path of Building cannot build a weighted search for " .. slot.slotName) or tostring(err)
	end
	return search.id
end

--- The state of a search and, when it has finished, each listing with what it would do to the build.
function Adapter.TradeResult(searchId, limit)
	local build = Adapter.GetBuild()
	local search = trade.searches[tonumber(searchId) or trade.lastId]
	if not search then
		error("No trade search " .. tostring(searchId), 0)
	end
	local out = { searchId = search.id, slot = search.slot, league = search.league, url = search.url }
	if not search.done then
		out.status = "running"
		out.stage = search.stage
		out.secondsSoFar = os.time() - search.started
		return out
	end
	if search.error then
		out.status = "failed"
		out.error = search.error
		return out
	end
	if search.needsLogin then
		out.status = "needs login"
		out.message = "The player is not logged in to trade in Path of Building, so no search was sent. They can open the url in a browser, or log in from Items > Trade for these items and search again."
		return out
	end
	out.status = "done"
	local calcFunc, calcBase = getCalculator(build)
	local before = snapshotOutput(build, calcBase)
	local listings = { }
	limit = math.max(1, math.min(tonumber(limit) or 10, 10))
	for index, entry in ipairs(search.items or { }) do
		if index > limit then
			break
		end
		local item = new("Item"):Item(entry.item_string)
		local listing = { price = entry.amount, currency = entry.currency, name = item.base and Adapter.Plain(item.name) or nil, itemText = entry.item_string }
		if item.base then
			item:BuildModList()
			local after = snapshotOutput(build, calcFunc({ repSlotName = search.slot, repItem = item }))
			local changes = setmetatable({ }, { __jsontype = "object" })
			for name, value in pairs(after) do
				local old = before[name] or 0
				if math.abs(value - old) > math.max(0.005, math.abs(old) * 0.001) then
					changes[name] = { before = math.floor(old * 100 + 0.5) / 100, after = math.floor(value * 100 + 0.5) / 100 }
				end
			end
			listing.statChanges = changes
		end
		listings[#listings + 1] = listing
	end
	out.listings = listings
	out.found = #(search.items or { })
	return out
end

function Adapter.TradeSearchDone(searchId)
	local search = trade.searches[searchId]
	return not search or search.done
end

-- Lookups an agent needs when writing gear and choosing gems ---------------------------------

--- Item base types, e.g. to find the evasion body armours a level 40 character can wear.
function Adapter.SearchBases(query, options)
	local build = Adapter.GetBuild()
	options = options or { }
	local words = queryWords(query)
	local wantedType = options.type and tostring(options.type):lower() or nil
	local maxLevel, minLevel = tonumber(options.maxLevel), tonumber(options.minLevel)
	local found = { }
	for name, base in pairs(build.data.itemBases) do
		local level = base.req and base.req.level or 1
		local kind = base.type .. (base.subType and (" " .. base.subType) or "")
		if not base.hidden and (not wantedType or base.type:lower() == wantedType or kind:lower() == wantedType)
			and (not maxLevel or level <= maxLevel) and (not minLevel or level >= minLevel)
			and hasAllWords((name .. " " .. kind .. " " .. (base.implicit or "")):lower(), words) then
			local entry = { name = name, type = base.type, subType = base.subType, level = level, requirements = base.req, sockets = base.socketLimit }
			if base.implicit then
				entry.implicit = Adapter.Plain(base.implicit)
			end
			if base.armour then
				entry.defences = base.armour
			end
			if base.weapon then
				local weapon = base.weapon
				entry.weapon = {
					physicalDamage = weapon.PhysicalMin and (weapon.PhysicalMin .. "-" .. weapon.PhysicalMax) or nil,
					critChance = weapon.CritChanceBase, attacksPerSecond = weapon.AttackRateBase, range = weapon.Range,
				}
			end
			if base.spirit then
				entry.spirit = base.spirit
			end
			found[#found + 1] = entry
		end
	end
	-- Highest level first: the best base a character can use is usually the one wanted
	table.sort(found, function(a, b)
		if a.level ~= b.level then
			return a.level > b.level
		end
		return a.name < b.name
	end)
	local total = #found
	local offset = math.max(0, tonumber(options.offset) or 0)
	local limit = math.max(1, math.min(tonumber(options.limit) or 25, 200))
	local page = { }
	for index = offset + 1, math.min(total, offset + limit) do
		page[#page + 1] = found[index]
	end
	return page, total
end

--- The kinds of item base there are, for SearchBases' type filter.
function Adapter.ListBaseTypes()
	local seen, list = { }, { }
	for _, base in pairs(Adapter.GetBuild().data.itemBases) do
		local kind = base.type .. (base.subType and (" " .. base.subType) or "")
		if not seen[kind] and not base.hidden then
			seen[kind] = true
			list[#list + 1] = kind
		end
	end
	table.sort(list)
	return list
end

--- Everything PoB's gem tooltip says about a gem: requirements, costs, and stat lines at a level.
function Adapter.GetGem(name, level, quality)
	local build = Adapter.GetBuild()
	local errMsg, gemData = build.skillsTab:FindSkillGem(tostring(name))
	if not gemData then
		error("Unknown gem '" .. tostring(name) .. "'" .. (errMsg and (": " .. Adapter.Plain(errMsg)) or "") .. ". Use search_gems to find it", 0)
	end
	local effect = gemData.grantedEffect
	local gemInstance = {
		nameSpec = gemData.name, gemId = gemData.id, gemData = gemData, skillId = gemData.grantedEffectId,
		level = tonumber(level) or build.skillsTab:ProcessGemLevel(gemData) or 1,
		quality = tonumber(quality) or 0, enabled = true, enableGlobal1 = true, enableGlobal2 = true, count = 1,
	}
	local out = {
		name = gemData.name, type = gemData.gemType, tags = gemData.tagString, support = effect.support and true or false,
		lineage = effect.isLineage or nil, tier = gemData.Tier, level = gemInstance.level, maxLevel = gemData.naturalMaxLevel,
		weapon = gemData.weaponRequirements,
		requirementWeights = { str = gemData.reqStr, dex = gemData.reqDex, int = gemData.reqInt },
	}
	local tooltip = new("Tooltip"):Tooltip()
	local ok, err = pcall(LoadModule("Classes/GemTooltip").AddGemTooltip, tooltip, build, gemInstance, { })
	local lines = { }
	if ok then
		for _, line in ipairs(tooltip.lines) do
			if line.text then
				local text = Adapter.Plain(line.text):gsub("^%s+", ""):gsub("%s+$", "")
				if text ~= "" then
					lines[#lines + 1] = text
				end
			end
		end
	else
		out.tooltipError = tostring(err)
	end
	out.text = lines
	return out
end

--- Passive points used and what a character of this level has, assuming every quest point.
function Adapter.GetPointBudget()
	local build = Adapter.GetBuild()
	local used, ascendancyUsed, _, _, weaponSet1, weaponSet2 = build.spec:CountAllocNodes()
	local output = build.calcsTab and build.calcsTab.mainOutput or { }
	local normalUsed = used - math.min(weaponSet1 or 0, weaponSet2 or 0)
	local questPoints = Adapter.QuestPointsAtLevel(build.characterLevel)
	local available = math.max(0, build.characterLevel - 1 + questPoints + (tonumber(output.ExtraPoints) or 0))
	return {
		level = build.characterLevel,
		passivePointsUsed = normalUsed,
		passivePointsAvailable = available,
		questPassivePointsCounted = questPoints,
		passivePointsLeft = available - normalUsed,
		ascendancyPointsUsed = ascendancyUsed,
		weaponSet1PointsUsed = weaponSet1,
		weaponSet2PointsUsed = weaponSet2,
	}
end

-- Campaign timeline -------------------------------------------------------------------------

--- The campaign as PoB's data describes it: for each act, the zone levels its permanent quest
--- rewards are found at and what they give, plus the resistance penalty settings.
function Adapter.GetProgressionStages()
	local build = Adapter.GetBuild()
	local stages, byName = { }, { }
	local questPoints = 0
	for _, quest in ipairs(build.data.questRewards) do
		local name = quest.Description or ("Act " .. tostring(quest.Act))
		if quest.Type == "Cruel" then
			name = name .. " (Cruel)"
		end
		local stage = byName[name]
		if not stage then
			stage = { name = name, firstRewardZoneLevel = quest.AreaLevel, lastRewardZoneLevel = quest.AreaLevel, rewards = { } }
			byName[name] = stage
			stages[#stages + 1] = stage
		end
		stage.firstRewardZoneLevel = math.min(stage.firstRewardZoneLevel, quest.AreaLevel)
		stage.lastRewardZoneLevel = math.max(stage.lastRewardZoneLevel, quest.AreaLevel)
		local reward = { zone = quest.Area, from = quest.Info, zoneLevel = quest.AreaLevel }
		if quest.Options then
			reward.chooseOne = { }
			for index, option in ipairs(quest.Options) do
				reward.chooseOne[index] = (Adapter.Plain(option):gsub("%s+", " "))
			end
		else
			reward.gives = Adapter.Plain(quest.Stat or "")
		end
		if quest.questPoints then
			questPoints = questPoints + quest.questPoints
			reward.passivePoints = quest.questPoints
		end
		stage.rewards[#stage.rewards + 1] = reward
		stage.questPassivePointsByEnd = questPoints
	end
	local penalties = { }
	for _, varData in ipairs(configVars()) do
		if varData.var == "resistancePenalty" then
			for index, choice in ipairs(varData.list) do
				penalties[index] = { value = choice.val, label = Adapter.Plain(choice.label) }
			end
		end
	end
	return {
		stages = stages,
		resistancePenaltySettings = penalties,
		passivePointsFromLevels = "one per character level after the first",
		questPassivePoints = "The game words these as Weapon Set Passive Skill Points. They are the only passive points quests give: each is an ordinary passive point that may instead be spent on a node only one weapon set uses. Points at a level = level - 1 + the quest points collected so far.",
		ascendancyTiming = "Not in Path of Building's data. Look up when each ascendancy trial becomes available for the current patch.",
		ascendancyPointsMax = 8,
	}
end

-- Skill options and weapon sets ------------------------------------------------------------

local function activeSkillOf(group, activeSkillIndex)
	local list = group.displaySkillList
	if not (list and list[1]) then
		error("That skill group has no active skill", 0)
	end
	local index = tonumber(activeSkillIndex) or group.mainActiveSkill or 1
	local activeSkill = list[index]
	if not activeSkill then
		error("That skill group has " .. #list .. " active skill(s); there is no number " .. tostring(index), 0)
	end
	return activeSkill, index
end

local function minionChoices(build, activeSkill)
	local effect = activeSkill.activeEffect.grantedEffect
	local choices = { }
	for _, minionId in ipairs(activeSkill.minionList or effect.minionList or { }) do
		local minion = build.data.minions[minionId]
		if minion then
			choices[#choices + 1] = { id = minionId, name = minion.name }
		end
	end
	return choices
end

--- The per-skill choices PoB shows under the main skill: which version of the skill is measured
--- (stat set), which part, how many stages, mines, and which minion.
function Adapter.GetSkillOptions(groupNumber)
	local build = Adapter.GetBuild()
	Adapter.EnsureCalculated()
	local group = getGroup(build, groupNumber)
	local skills = { }
	for index, activeSkill in ipairs(group.displaySkillList or { }) do
		local effect = activeSkill.activeEffect.grantedEffect
		local src = activeSkill.activeEffect.srcInstance
		local entry = { activeSkill = index, name = effect.name, selected = index == (group.mainActiveSkill or 1) }
		if effect.statSets and #effect.statSets > 1 then
			entry.statSets = { }
			for setIndex, statSet in ipairs(effect.statSets) do
				entry.statSets[setIndex] = Adapter.Plain(statSet.label or ("Set " .. setIndex))
			end
			entry.statSet = src.statSet and src.statSet[effect.id] or 1
		end
		if effect.parts and #effect.parts > 1 then
			entry.parts = { }
			for partIndex, part in ipairs(effect.parts) do
				entry.parts[partIndex] = Adapter.Plain(part.name)
			end
			entry.part = src.skillPart or 1
		end
		local part = effect.parts and effect.parts[src.skillPart or 1]
		local flags = activeSkill.activeEffect.statSet and activeSkill.activeEffect.statSet.skillFlags or { }
		if (part and part.stages) or flags.multiStage then
			entry.stages = src.skillStageCount or (part and part.stagesMin) or activeSkill.skillData.stagesMin or 1
			entry.stagesMax = activeSkill.skillData.stagesMax or (part and part.stagesMax) or nil
		end
		if flags.mine then
			entry.mineCount = src.skillMineCount
		end
		local minions = minionChoices(build, activeSkill)
		if #minions > 0 then
			entry.minions = minions
			entry.minion = src.skillMinion or minions[1].id
		end
		skills[index] = entry
	end
	return {
		group = tonumber(groupNumber),
		weaponSet = Adapter.Plain(build.skillsTab:GetSocketGroupWeaponSetLabel(group)),
		includeInFullDPS = group.includeInFullDPS and true or false,
		activeSkills = skills,
	}
end

--- Sets the per-skill choices for one active skill of a group.
function Adapter.SetSkillOptions(groupNumber, options)
	local build = Adapter.GetBuild()
	Adapter.EnsureCalculated()
	local group = getGroup(build, groupNumber)
	local activeSkill = activeSkillOf(group, options.activeSkill)
	local effect = activeSkill.activeEffect.grantedEffect
	local src = activeSkill.activeEffect.srcInstance
	local function pick(value, names, what)
		local index = tonumber(value)
		if not index then
			for nameIndex, name in ipairs(names) do
				if Adapter.Plain(name):lower() == tostring(value):lower() then
					index = nameIndex
				end
			end
		end
		if not index or not names[index] then
			local plain = { }
			for nameIndex, name in ipairs(names) do
				plain[nameIndex] = Adapter.Plain(name)
			end
			error("Unknown " .. what .. " '" .. tostring(value) .. "'. Choices: " .. table.concat(plain, ", "), 0)
		end
		return index
	end
	if options.statSet ~= nil then
		local names = { }
		for index, statSet in ipairs(effect.statSets or { }) do
			names[index] = statSet.label or ("Set " .. index)
		end
		local index = pick(options.statSet, names, "version")
		src.statSet = src.statSet or { }
		src.statSet[effect.id] = index
		src.statSetCalcs = src.statSetCalcs or { }
		src.statSetCalcs[effect.id] = index
	end
	if options.part ~= nil then
		local names = { }
		for index, part in ipairs(effect.parts or { }) do
			names[index] = part.name
		end
		if #names == 0 then
			error(effect.name .. " has no parts to choose between", 0)
		end
		src.skillPart = pick(options.part, names, "part")
		src.skillPartCalcs = src.skillPart
	end
	if options.stages ~= nil then
		local stages = tonumber(options.stages)
		if not stages or stages < 0 then
			error("stages must be a number", 0)
		end
		local part = effect.parts and effect.parts[src.skillPart or 1]
		local flags = activeSkill.activeEffect.statSet and activeSkill.activeEffect.statSet.skillFlags or { }
		if not ((part and part.stages) or flags.multiStage) then
			error(effect.name .. " has no stages to set", 0)
		end
		local most = activeSkill.skillData.stagesMax or (part and part.stagesMax)
		if most and stages > most then
			error(effect.name .. " has at most " .. tostring(most) .. " stages", 0)
		end
		src.skillStageCount = stages
		src.skillStageCountCalcs = stages
	end
	if options.mineCount ~= nil then
		src.skillMineCount = tonumber(options.mineCount)
		src.skillMineCountCalcs = src.skillMineCount
	end
	if options.minion ~= nil then
		local chosen
		local minions = minionChoices(build, activeSkill)
		for _, minion in ipairs(minions) do
			if minion.id == options.minion or minion.name:lower() == tostring(options.minion):lower() then
				chosen = minion
			end
		end
		if not chosen then
			local names = { }
			for index, minion in ipairs(minions) do
				names[index] = minion.name
			end
			error("Unknown minion '" .. tostring(options.minion) .. "'. Choices: " .. table.concat(names, ", "), 0)
		end
		src.skillMinion = chosen.id
		src.skillMinionCalcs = chosen.id
	end
	build.modFlag = true
	build.buildFlag = true
end

--- Which weapon set is in hand: 1 or 2. Skills bound to one set always use that set's weapons.
function Adapter.GetActiveWeaponSet()
	return Adapter.GetBuild().itemsTab.activeItemSet.useSecondWeaponSet and 2 or 1
end

function Adapter.SetActiveWeaponSet(weaponSet)
	local build = Adapter.GetBuild()
	weaponSet = tonumber(weaponSet)
	if weaponSet ~= 1 and weaponSet ~= 2 then
		error("weapon_set must be 1 or 2", 0)
	end
	build.itemsTab.activeItemSet.useSecondWeaponSet = weaponSet == 2
	build.itemsTab:AddUndoState()
	build.buildFlag = true
end

--- The two weapon sets: what is in each hand of each, and the passive points given to each.
function Adapter.GetWeaponSets()
	local build = Adapter.GetBuild()
	local function slotItem(name)
		local slot = build.itemsTab.slots[name]
		local item = slot and build.itemsTab.items[slot.selItemId]
		return item and Adapter.Plain(item.name) or nil
	end
	local _, _, _, _, weaponSet1, weaponSet2 = build.spec:CountAllocNodes()
	local groups = { }
	for index, group in ipairs(build.skillsTab.socketGroupList) do
		groups[index] = {
			group = index,
			label = Adapter.Plain((group.label and group.label:match("%S")) and group.label or group.displayLabel or ""),
			weaponSet = Adapter.Plain(build.skillsTab:GetSocketGroupWeaponSetLabel(group)),
		}
	end
	return {
		active = Adapter.GetActiveWeaponSet(),
		set1 = { mainHand = slotItem("Weapon 1"), offHand = slotItem("Weapon 2"), slots = { "Weapon 1", "Weapon 2" }, passivePoints = weaponSet1 },
		set2 = { mainHand = slotItem("Weapon 1 Swap"), offHand = slotItem("Weapon 2 Swap"), slots = { "Weapon 1 Swap", "Weapon 2 Swap" }, passivePoints = weaponSet2 },
		skillGroups = groups,
	}
end

-- Stage bookkeeping ------------------------------------------------------------------------

--- Lines the loadout tools keep in the notes. Replacing the notes must not lose them.
Adapter.NOTE_MARKS = { "Respec stage: ", "Stage level: ", "Stage main skill: " }

local function isNoteMark(line)
	for _, prefix in ipairs(Adapter.NOTE_MARKS) do
		if line:sub(1, #prefix) == prefix then
			return true
		end
	end
	return false
end

--- Replaces the notes but carries over the loadout tools' own lines when the new text lacks them.
function Adapter.SetNotesKeepingMarks(text, format)
	text = tostring(text or "")
	local present = { }
	for line in (text .. "\n"):gmatch("(.-)\r?\n") do
		present[line] = true
	end
	local kept = { }
	for line in (Adapter.GetNotes() .. "\n"):gmatch("(.-)\r?\n") do
		if isNoteMark(line) and not present[line] then
			kept[#kept + 1] = line
		end
	end
	if #kept > 0 then
		text = text:gsub("%s+$", "") .. "\n\n" .. table.concat(kept, "\n")
	end
	if format then
		text = Adapter.FormatNotes(text)
	end
	Adapter.SetNotes(text)
	return text, #kept
end

--- Passive points from campaign quests that a character of this level has probably collected:
--- those whose zone is at or below the character's level.
function Adapter.QuestPointsAtLevel(level)
	local points, total = 0, 0
	for _, quest in ipairs(Adapter.GetBuild().data.questRewards) do
		if quest.questPoints then
			total = total + quest.questPoints
			if (quest.AreaLevel or 0) <= level then
				points = points + quest.questPoints
			end
		end
	end
	return points, total
end

--- Sets the campaign's permanent rewards in the active config set to what a character of this
--- level has probably collected: rewards from zones at or below the level are on, later ones off.
function Adapter.SetCampaignProgress(level)
	local build = Adapter.GetBuild()
	level = tonumber(level) or build.characterLevel
	local configTab = build.configTab
	local input = configTab.configSets[configTab.activeConfigSetId].input
	local known = { }
	for _, varData in ipairs(configVars()) do
		if varData.var then
			known[varData.var] = varData
		end
	end
	local on, off, choices = { }, { }, { }
	for _, quest in ipairs(build.data.questRewards) do
		local key = "quest" .. tostring(quest.Description) .. tostring(quest.Area) .. tostring(quest.Info)
		local varData = quest.useConfig ~= false and known[key]
		if varData then
			local reached = (quest.AreaLevel or 0) <= level
			local label = quest.Description .. ": " .. quest.Area .. " (" .. quest.Info .. ", zone level " .. tostring(quest.AreaLevel) .. ")"
			if varData.type == "check" then
				input[key] = reached
				local list = reached and on or off
				list[#list + 1] = label .. " - " .. Adapter.Plain(quest.Stat or "")
			elseif varData.type == "list" then
				if not reached then
					input[key] = "None"
					off[#off + 1] = label .. " - a choice"
				else
					local options = { }
					for index, option in ipairs(quest.Options or { }) do
						options[index] = (Adapter.Plain(option):gsub("%s+", " "))
					end
					choices[#choices + 1] = {
						option = key,
						reward = label,
						chosen = (input[key] and input[key] ~= "None") and (Adapter.Plain(input[key]):gsub("%s+", " ")) or nil,
						chooseOne = options,
					}
				end
			end
		end
	end
	configTab:UpdateControls()
	configTab:AddUndoState()
	configTab:BuildModList()
	build.buildFlag = true
	local questPoints, questPointsTotal = Adapter.QuestPointsAtLevel(level)
	return {
		level = level,
		collected = on,
		notYet = off,
		choices = choices,
		questPassivePoints = questPoints,
		questPassivePointsTotal = questPointsTotal,
		note = "Based on zone levels: a reward counts as collected when its zone is at or below the character's level. Choices marked without 'chosen' are set with set_config_option.",
	}
end

--- Moves a loadout to a position in the order (1 is first). The stage order is the order
--- check_progression walks.
function Adapter.MoveLoadout(name, position)
	local build = Adapter.GetBuild()
	local treeTab = build.treeTab
	local from = findSet(build, "tree", name)
	local count = #treeTab.specList
	position = math.max(1, math.min(tonumber(position) or count, count))
	local activeSpec = treeTab.specList[treeTab.activeSpec]
	local spec = table.remove(treeTab.specList, from)
	table.insert(treeTab.specList, position, spec)
	for index, candidate in ipairs(treeTab.specList) do
		if candidate == activeSpec then
			treeTab.activeSpec = index
		end
	end
	-- Put the same-named sets in the same relative order
	for _, kind in ipairs(OTHER_KINDS) do
		local info = SET_KINDS[kind]
		local tab = info.tab(build)
		local rank = { }
		for index, candidate in ipairs(treeTab.specList) do
			rank[candidate.title or "Default"] = index
		end
		local order = tab[info.order]
		local original = { }
		for index, id in ipairs(order) do
			original[id] = index
		end
		table.sort(order, function(a, b)
			local rankA = rank[tab[info.sets][a].title or "Default"] or (count + original[a])
			local rankB = rank[tab[info.sets][b].title or "Default"] or (count + original[b])
			if rankA ~= rankB then
				return rankA < rankB
			end
			return original[a] < original[b]
		end)
		tab.modFlag = true
	end
	treeTab.modFlag = true
	build.modFlag = true
	build:SyncLoadouts()
end

--- The nodes deallocating this node would remove, itself included.
function Adapter.DeallocatePreview(idOrName)
	local node = Adapter.FindNode(idOrName)
	if not node.alloc then
		error(node.dn .. " is not allocated", 0)
	end
	local removed = { }
	for _, depNode in ipairs(node.depends) do
		removed[#removed + 1] = { id = depNode.id, name = depNode.dn, type = depNode.type }
	end
	return removed
end

--- Ids of the nodes allocated in a loadout's tree.
function Adapter.LoadoutNodeIds(name)
	local build = Adapter.GetBuild()
	local spec = build.treeTab.specList[findSet(build, "tree", name)]
	local ids = { }
	for id in pairs(allocatedNodes(spec)) do
		ids[id] = true
	end
	return ids
end

--- Lines of one kind kept in the notes, as loadout name -> value.
function Adapter.ReadStageMarks(prefix)
	local marks = { }
	for line in (Adapter.GetNotes() .. "\n"):gmatch("(.-)\r?\n") do
		if line:sub(1, #prefix) == prefix then
			local name, value = line:sub(#prefix + 1):match("^(.-)%s*|%s*(.*)$")
			if name then
				marks[name] = value
			end
		end
	end
	return marks
end

--- Rewrites one loadout's line of one kind. A nil value removes it; newName renames it.
function Adapter.WriteStageMark(prefix, name, value, newName)
	local kept = { }
	local oldValue
	for line in (Adapter.GetNotes() .. "\n"):gmatch("(.-)\r?\n") do
		local lineName = line:sub(1, #prefix) == prefix and line:sub(#prefix + 1):match("^(.-)%s*|")
		if lineName == name then
			oldValue = line:match("|%s*(.*)$")
		else
			kept[#kept + 1] = line
		end
	end
	while kept[#kept] == "" do
		kept[#kept] = nil
	end
	if newName then
		value = oldValue
		name = newName
	end
	if value then
		kept[#kept + 1] = prefix .. name .. " | " .. tostring(value)
	end
	Adapter.SetNotes(table.concat(kept, "\n"))
end

local LEVEL_PREFIX = "Stage level: "

function Adapter.GetStageLevel(name)
	return tonumber(Adapter.ReadStageMarks(LEVEL_PREFIX)[name])
end

--- Remembers the level a loadout is built for. Without force it only does so once the build
--- has more than one loadout, so a single-stage build's notes stay clean.
function Adapter.RecordStageLevel(name, level, force)
	local build = Adapter.GetBuild()
	name = name or Adapter.GetActiveLoadoutName()
	if force or #build.treeTab.specList > 1 or next(Adapter.ReadStageMarks(LEVEL_PREFIX)) then
		Adapter.WriteStageMark(LEVEL_PREFIX, name, math.floor(tonumber(level) or build.characterLevel))
	end
end

-- Staged allocation -------------------------------------------------------------------------

--- The nodes to allocate, nearest the current tree first, to reach target through nodes the
--- later tree has. Nil if there is no such route.
local function routeWithin(later, target)
	local cameFrom, queue, head, root = { [target.id] = false }, { target }, 1, nil
	while queue[head] and not root do
		local node = queue[head]
		head = head + 1
		for _, other in ipairs(node.linked) do
			-- Stepping toward the tree: a node can hang off an ordinary node or one of its own weapon set
			local otherMode, nodeMode = later[other.id] and (later[other.id].allocMode or 0), later[node.id] and (later[node.id].allocMode or 0) or 0
			if cameFrom[other.id] == nil and later[other.id] and other.type ~= "Mastery" and (otherMode == 0 or otherMode == nodeMode) then
				cameFrom[other.id] = node
				if other.alloc then
					root = other
					break
				end
				queue[#queue + 1] = other
			end
		end
	end
	if not root then
		return nil
	end
	local route = { }
	local step = cameFrom[root.id]
	while step do
		route[#route + 1] = step.id
		step = cameFrom[step.id]
	end
	return route
end

--- Which attribute an attribute node gives in a tree, as an index, or nil.
local function attributeChoice(spec, id)
	local node = spec.allocNodes[id]
	if node and spec.tree.nodes[id] and spec.tree.nodes[id].isAttribute then
		local text = (node.dn .. " " .. table.concat(node.sd or { }, " ")):lower()
		for index, name in ipairs(ATTRIBUTE_NAMES) do
			if text:find(name:lower(), 1, true) then
				return index
			end
		end
	end
	return nil
end

--- Allocates a route's nodes as the later tree has them: same kind of point, same attribute.
local function allocateRoute(spec, laterSpec, route, attributeIndex)
	local added = { }
	local previousMode, previousAttribute = spec.allocMode, spec.attributeIndex
	for _, id in ipairs(route) do
		spec.allocMode = laterSpec.allocNodes[id].allocMode or 0
		local node = spec.nodes[id]
		if node.isAttribute or (spec.tree.nodes[id] and spec.tree.nodes[id].isAttribute) then
			spec.attributeIndex = attributeIndex or attributeChoice(laterSpec, id) or previousAttribute or 1
			spec:SwitchAttributeNode(id, spec.attributeIndex)
			node = spec.nodes[id]
		end
		if not node.path then
			spec.allocMode, spec.attributeIndex = previousMode, previousAttribute
			error("Stopped at " .. node.dn .. ": it cannot be allocated from here", 0)
		end
		spec:AllocNode(node)
		spec:BuildAllDependsAndPaths()
		if not spec.nodes[id].alloc then
			spec.allocMode, spec.attributeIndex = previousMode, previousAttribute
			error("Path of Building would not allocate " .. spec.nodes[id].dn .. " as the later tree has it", 0)
		end
		local entry = describeNode(spec.nodes[id], false)
		entry.pointsToReach, entry.reachable = nil, nil
		added[#added + 1] = entry
	end
	spec.allocMode, spec.attributeIndex = previousMode, previousAttribute
	return added
end

local function laterTree(build, loadoutName)
	local laterSpec = build.treeTab.specList[findSet(build, "tree", loadoutName)]
	if laterSpec == build.spec then
		error("The loadout to follow must be a different one from the active loadout", 0)
	end
	return laterSpec
end

--- Allocates a node by the route a named loadout's tree takes to it, giving each node the kind
--- of point and the attribute it has there, so the result stays inside that later tree.
function Adapter.AllocateWithinLoadout(idOrName, loadoutName, options)
	local build = Adapter.GetBuild()
	local spec = build.spec
	options = options or { }
	local target = Adapter.FindNode(idOrName)
	local laterSpec = laterTree(build, loadoutName)
	if target.alloc then
		error(target.dn .. " is already allocated", 0)
	elseif not laterSpec.allocNodes[target.id] then
		error(target.dn .. " is not in the tree of '" .. tostring(loadoutName) .. "'", 0)
	end
	local route = routeWithin(laterSpec.allocNodes, target)
	if not route then
		error(target.dn .. " cannot be reached from the current tree through nodes that '" .. tostring(loadoutName) .. "' has", 0)
	end
	local attributeIndex
	if options.attribute then
		attributeIndex = ATTRIBUTES[tostring(options.attribute):lower()]
		if not attributeIndex then
			error("attribute must be Strength, Dexterity or Intelligence", 0)
		end
	end
	local added = allocateRoute(spec, laterSpec, route, attributeIndex)
	spec:AddUndoState()
	build.buildFlag = true
	return added
end

--- Fills the active tree from a later loadout's tree: first the nodes named, in order, each by
--- the later tree's route, then the later tree's remaining nodes nearest first, until the
--- passive points run out. Ascendancy nodes are only taken when named.
function Adapter.CopyTreeFromLoadout(loadoutName, options)
	local build = Adapter.GetBuild()
	local spec = build.spec
	options = options or { }
	local laterSpec = laterTree(build, loadoutName)
	local later = laterSpec.allocNodes
	local budget = tonumber(options.points) or Adapter.GetPointBudget().passivePointsLeft
	local taken, skipped, count = { }, { }, 0
	local startUsed = Adapter.CountPoints(spec)
	local modesBefore = { }
	for id, allocNode in pairs(spec.allocNodes) do
		modesBefore[id] = allocNode.allocMode or 0
	end
	local function cost(route)
		local points = 0
		for _, id in ipairs(route) do
			if not spec.nodes[id].ascendancyName then
				points = points + 1
			end
		end
		return points
	end
	local function take(route)
		for _, entry in ipairs(allocateRoute(spec, laterSpec, route)) do
			taken[#taken + 1] = entry.name
		end
		-- Count as the game does: weapon set points in pairs
		count = Adapter.CountPoints(spec) - startUsed
	end
	for _, wanted in ipairs(options.first or { }) do
		local ok, target = pcall(Adapter.FindNode, wanted)
		if not ok then
			skipped[#skipped + 1] = { node = tostring(wanted), reason = tostring(target) }
		elseif target.alloc then
			skipped[#skipped + 1] = { node = target.dn, reason = "already allocated" }
		elseif not later[target.id] then
			skipped[#skipped + 1] = { node = target.dn, reason = "not in the tree of " .. tostring(loadoutName) }
		else
			local route = routeWithin(later, target)
			if not route then
				skipped[#skipped + 1] = { node = target.dn, reason = "no route through the later tree from here" }
			elseif count + cost(route) > budget then
				skipped[#skipped + 1] = { node = target.dn, reason = "needs " .. cost(route) .. " points, " .. (budget - count) .. " left" }
			else
				take(route)
			end
		end
	end
	if options.fill ~= false then
		local setCap = Adapter.QuestPointsAtLevel(build.characterLevel)
		local progressed = true
		while count < budget and progressed do
			progressed = false
			local _, _, used1, used2 = Adapter.CountPoints(spec)
			local setUsed = { used1, used2 }
			local nextId
			for id, node in pairs(later) do
				local mine = spec.nodes[id]
				local mode = node.allocMode or 0
				if mine and not mine.alloc and not mine.ascendancyName and not HIDDEN_NODE_TYPES[mine.type] and (not nextId or id < nextId)
					and (mode == 0 or setUsed[mode] < setCap) then
					for _, other in ipairs(mine.linked) do
						local otherMode = other.allocMode or 0
						if other.alloc and later[other.id] and (otherMode == 0 or otherMode == mode) then
							nextId = id
							break
						end
					end
				end
			end
			if nextId then
				take({ nextId })
				progressed = true
			end
		end
	end
	-- Weapon set points come in pairs: where one set has fewer nodes than the other, its next
	-- nodes cost nothing. Take those from the later tree too, up to what the level has collected.
	if options.fill ~= false then
		local cap = Adapter.QuestPointsAtLevel(build.characterLevel)
		local progressed = true
		while progressed do
			progressed = false
			local _, _, used1, used2 = Adapter.CountPoints(spec)
			local usedBySet = { used1, used2 }
			local nextId
			for id, node in pairs(later) do
				local mode = node.allocMode or 0
				local mine = spec.nodes[id]
				if mode ~= 0 and mine and not mine.alloc and usedBySet[mode] < usedBySet[3 - mode] and usedBySet[mode] < cap and (not nextId or id < nextId) then
					for _, other in ipairs(mine.linked) do
						local otherMode = other.allocMode or 0
						if other.alloc and later[other.id] and (otherMode == 0 or otherMode == mode) then
							nextId = id
							break
						end
					end
				end
			end
			if nextId then
				take({ nextId })
				progressed = true
			end
		end
	end
	local changedKind = { }
	for id, mode in pairs(modesBefore) do
		local allocNode = spec.allocNodes[id]
		if allocNode and (allocNode.allocMode or 0) ~= mode then
			changedKind[#changedKind + 1] = { id = id, name = allocNode.dn }
		end
	end
	spec:AddUndoState()
	build.buildFlag = true
	return { followed = loadoutName, pointsSpent = count, nodesAllocated = #taken, allocated = taken, skipped = #skipped > 0 and skipped or nil, changedKind = #changedKind > 0 and changedKind or nil }
end

--- Nodes both trees have but as different kinds of point (ordinary in one, weapon set in the
--- other). Changing a node's kind means refunding it.
function Adapter.CompareLoadoutNodeKinds(parentName, childName)
	local build = Adapter.GetBuild()
	local parentSpec = build.treeTab.specList[findSet(build, "tree", parentName)]
	local childSpec = build.treeTab.specList[findSet(build, "tree", childName)]
	local names = { [0] = "ordinary", [1] = "weapon set 1", [2] = "weapon set 2" }
	local changed = { }
	for id, node in pairs(allocatedNodes(parentSpec)) do
		local other = childSpec.allocNodes[id]
		if other and (node.allocMode or 0) ~= (other.allocMode or 0) then
			changed[#changed + 1] = { id = id, name = node.dn, was = names[node.allocMode or 0], becomes = names[other.allocMode or 0] }
		end
		local wasAttribute, becomesAttribute = attributeChoice(parentSpec, id), other and attributeChoice(childSpec, id)
		if wasAttribute and becomesAttribute and wasAttribute ~= becomesAttribute then
			changed[#changed + 1] = { id = id, name = "Attribute node", was = ATTRIBUTE_NAMES[wasAttribute], becomes = ATTRIBUTE_NAMES[becomesAttribute] }
		end
	end
	table.sort(changed, function(a, b)
		return a.id < b.id
	end)
	return changed
end

--- The enemy and resistance penalty the active config set uses.
function Adapter.GetStageAssumptions()
	local configTab = Adapter.GetBuild().configTab
	local out = { }
	for _, option in ipairs(Adapter.ListConfigOptions()) do
		if option.name == "enemyIsBoss" then
			out.enemy = option.value
		elseif option.name == "resistancePenalty" then
			out.resistancePenalty = option.value
		end
	end
	out.note = "These are what this stage's numbers are measured against. A copied loadout starts with its source's, and a new build with the hardest of both."
	return out
end

-- Main skill per stage, and stats of any skill group ------------------------------------------

local SKILL_PREFIX = "Stage main skill: "

local function mainGroupLabel(build)
	local group = build.skillsTab.socketGroupList[build.mainSocketGroup or 0]
	if not group then
		return nil
	end
	local label = Adapter.Plain((group.label and group.label:match("%S")) and group.label or group.displayLabel or "")
	return label ~= "" and label or nil
end

--- Remembers which skill a loadout's numbers are about. The main skill is a group number shared by
--- the whole build, and group order can differ between loadouts, so the number alone goes wrong.
function Adapter.RecordStageSkill(name)
	local build = Adapter.GetBuild()
	name = name or Adapter.GetActiveLoadoutName()
	local label = mainGroupLabel(build)
	if name and label and (#build.treeTab.specList > 1 or next(Adapter.ReadStageMarks(SKILL_PREFIX))) then
		if Adapter.ReadStageMarks(SKILL_PREFIX)[name] ~= label then
			Adapter.WriteStageMark(SKILL_PREFIX, name, label)
		end
	end
end

--- Makes the remembered skill of a loadout the main skill again. Returns its label, or nil.
function Adapter.RestoreStageSkill(name)
	local build = Adapter.GetBuild()
	local label = Adapter.ReadStageMarks(SKILL_PREFIX)[name or Adapter.GetActiveLoadoutName()]
	if not label then
		return nil
	end
	local ok, group = pcall(getGroup, build, label)
	if ok then
		build.mainSocketGroup = groupIndex(build, group)
		build.modFlag = true
		build.buildFlag = true
		return label
	end
	return nil
end

function Adapter.RenameStageSkill(name, newName)
	Adapter.WriteStageMark(SKILL_PREFIX, name, nil, newName)
end

local GROUP_STATS = { "TotalDPS", "CombinedDPS", "AverageDamage", "Speed", "HitChance", "CritChance", "CritMultiplier", "ManaCost", "ManaPerSecondCost", "SpiritCost", "Cooldown", "AreaOfEffectRadiusMetres", "TotalDot", "BleedDPS", "IgniteDPS", "PoisonDPS", "WithBleedDPS", "WithIgniteDPS", "WithPoisonDPS", "ManaLeechGainRate", "LifeLeechGainRate" }

--- The numbers of one skill group, worked out as if it were the main skill, without changing
--- which skill is the main one.
function Adapter.GetGroupStats(groupNumber)
	local build = Adapter.GetBuild()
	Adapter.EnsureCalculated()
	local group = getGroup(build, groupNumber)
	local index = groupIndex(build, group)
	local calcFunc = getCalculator(build)
	local output = calcFunc({ mainSocketGroup = index })
	local stats = setmetatable({ }, { __jsontype = "object" })
	for _, name in ipairs(GROUP_STATS) do
		local value = output[name]
		if type(value) == "number" and isFinite(value) and value ~= 0 then
			stats[name] = math.floor(value * 100 + 0.5) / 100
		end
	end
	local out = {
		group = index,
		label = Adapter.Plain((group.label and group.label:match("%S")) and group.label or group.displayLabel or ""),
		weaponSet = Adapter.Plain(build.skillsTab:GetSocketGroupWeaponSetLabel(group)),
		isMainSkill = build.mainSocketGroup == index,
		stats = stats,
	}
	if stats.CombinedDPS and stats.CombinedDPS == stats.AverageDamage then
		out.note = "Path of Building reports this skill per use: CombinedDPS is the damage of one use and does not count speed. Use TotalDPS to compare speed."
	end
	return out
end

-- Gem levels for a character level ---------------------------------------------------------

--- Sets every gem in the active skill set that has levels to the highest level a character of
--- the build's level can use (at most 20). Item-granted skills are left alone.
function Adapter.FitGemLevels(level)
	local build = Adapter.GetBuild()
	level = tonumber(level) or build.characterLevel
	local changed = { }
	for index, group in ipairs(build.skillsTab.socketGroupList) do
		for gemIndex, gemInstance in ipairs(group.gemList) do
			local effect = gemInstance.gemData and gemInstance.gemData.grantedEffect
			if effect and effect.levels and not (gemIndex == 1 and group.source) then
				local best
				for gemLevel = 1, 20 do
					local data = effect.levels[gemLevel]
					if data and (tonumber(data.levelRequirement) or 0) <= level then
						best = gemLevel
					end
				end
				if best and effect.levels[2] and best ~= gemInstance.level then
					changed[#changed + 1] = { group = index, gem = tostring(gemInstance.nameSpec), from = gemInstance.level, to = best }
					gemInstance.level = best
				end
			end
		end
		build.skillsTab:ProcessSocketGroup(group)
	end
	build.skillsTab:AddUndoState()
	build.buildFlag = true
	return { level = level, changed = changed }
end

-- Checking written item text -----------------------------------------------------------------

local function modTemplate(line)
	line = Adapter.Plain(line):lower()
	line = line:gsub("%(%-?[%d%.]+%-%-?[%d%.]+%)", "#"):gsub("[%d%.]+", "#")
	return (line:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function firstRange(line)
	line = Adapter.Plain(line)
	local low, high = line:match("%((%-?[%d%.]+)%-(%-?[%d%.]+)%)")
	local plain = line:match("%-?[%d%.]+")
	local rangeAt, plainAt = line:find("%(%-?[%d%.]+%-%-?[%d%.]+%)"), line:find("%-?[%d%.]+")
	if low and rangeAt and plainAt and rangeAt <= plainAt then
		return tonumber(low), tonumber(high)
	end
	return tonumber(plain), tonumber(plain)
end

--- What looks wrong with an item as written: lines Path of Building could not read, and for
--- magic and rare items, modifiers the base cannot roll, too many of them, or values no tier
--- reaches at the item's level. These are warnings: essences, desecration and corruption can
--- produce lines an ordinary roll cannot.
function Adapter.ItemTextProblems(itemId)
	local build = Adapter.GetBuild()
	local item = getItem(build, itemId)
	local problems = { }
	for _, listName in ipairs(MOD_LINE_LISTS) do
		for _, modLine in ipairs(item[listName] or { }) do
			if modLine.extra and item:CheckModLineVariant(modLine) then
				problems[#problems + 1] = "NOT CALCULATED: '" .. Adapter.Plain(modLine.line) .. "' (Path of Building could not read: " .. Adapter.Plain(modLine.extra):gsub("^%s+", ""):gsub("%s+$", "") .. ")"
			end
		end
	end
	if (item.rarity ~= "RARE" and item.rarity ~= "MAGIC") or not item.affixes or not item.base then
		return problems
	end
	-- Every line the base can roll, by its wording
	local known = { }
	for _, mod in pairs(item.affixes) do
		if (mod.type == "Prefix" or mod.type == "Suffix") and item:GetModSpawnWeight(mod) > 0 then
			for lineIndex, line in ipairs(mod) do
				local template = modTemplate(line)
				local entry = known[template]
				if not entry then
					entry = { types = { }, tiers = { } }
					known[template] = entry
				end
				entry.types[mod.type] = true
				local low, high = firstRange(line)
				if low then
					entry.tiers[#entry.tiers + 1] = { low = math.min(low, high), high = math.max(low, high), level = mod.level or 0, lines = #mod, lineIndex = lineIndex }
				end
			end
		end
	end
	local itemLevel = tonumber(item.itemLevel)
	local prefixes, suffixes, unknownKind, total = 0, 0, 0, 0
	for _, modLine in ipairs(item.explicitModLines or { }) do
		if item:CheckModLineVariant(modLine) and not modLine.crafted and not modLine.desecrated and not modLine.fractured then
			total = total + 1
			local text = Adapter.Plain(modLine.line)
			local entry = known[modTemplate(text)]
			if not entry then
				unknownKind = unknownKind + 1
				problems[#problems + 1] = "NOT A ROLL OF THIS BASE: '" .. text .. "' is not a prefix or suffix " .. tostring(item.baseName) .. " can roll (search_affixes lists what it can). Keep it only if it comes from an essence, desecration or corruption, and say so"
			else
				local isPrefix, isSuffix = entry.types.Prefix, entry.types.Suffix
				if isPrefix and not isSuffix then
					prefixes = prefixes + 1
				elseif isSuffix and not isPrefix then
					suffixes = suffixes + 1
				else
					unknownKind = unknownKind + 1
				end
				local value = firstRange(text)
				if value and #entry.tiers > 0 then
					-- A line can come from a modifier of its own and from hybrid modifiers at once
					local bestSingle, bestHybrid, neededLevel = nil, 0, nil
					for _, tier in ipairs(entry.tiers) do
						if tier.lines > 1 then
							bestHybrid = math.max(bestHybrid, tier.high)
						else
							bestSingle = bestSingle and math.max(bestSingle, tier.high) or tier.high
						end
					end
					for _, tier in ipairs(entry.tiers) do
						if (tier.lines == 1 or not bestSingle) and value <= tier.high and (not neededLevel or tier.level < neededLevel) then
							neededLevel = tier.level
						end
					end
					local best = (bestSingle or 0) + bestHybrid
					if value > best then
						problems[#problems + 1] = "ABOVE THE TOP TIER: '" .. text .. "' is more than this base can roll for that line (" .. tostring(best) .. " at most" .. (bestHybrid > 0 and bestSingle and ", with a hybrid modifier included" or "") .. ")"
					elseif itemLevel and neededLevel and neededLevel > itemLevel and not (bestSingle and value > bestSingle) then
						problems[#problems + 1] = "ITEM LEVEL TOO LOW: '" .. text .. "' needs item level " .. neededLevel .. " but the item says " .. itemLevel
					end
				end
			end
		end
	end
	local most = item.rarity == "RARE" and (item.type == "Jewel" and 2 or 3) or 1
	-- Lines of unknown kind still take a place: too many lines in all is too many of something
	if prefixes <= most and suffixes <= most and prefixes + suffixes + unknownKind > most * 2 then
		problems[#problems + 1] = "TOO MANY MODIFIERS: " .. (prefixes + suffixes + unknownKind) .. " explicit lines; a " .. item.rarity:lower() .. " " .. (item.type == "Jewel" and "jewel" or "item") .. " has at most " .. most .. " prefixes and " .. most .. " suffixes (a hybrid modifier uses two lines)"
	end
	if prefixes > most then
		problems[#problems + 1] = "TOO MANY PREFIXES: " .. prefixes .. " prefix lines; a " .. item.rarity:lower() .. " item has at most " .. most .. " prefixes (hybrid modifiers use two lines for one prefix)"
	end
	if suffixes > most then
		problems[#problems + 1] = "TOO MANY SUFFIXES: " .. suffixes .. " suffix lines; a " .. item.rarity:lower() .. " item has at most " .. most .. " suffixes"
	end
	return problems
end

--- Which custom modifier lines Path of Building could not read.
function Adapter.CustomModifierProblems()
	local problems = { }
	for _, group in ipairs(Adapter.GetCustomModifiers()) do
		for line in (group.text .. "\n"):gmatch("([^\n]*)\n") do
			if line:match("%S") then
				local list, extra = modLib.parseMod(line)
				if not list or extra then
					problems[#problems + 1] = "NOT CALCULATED: custom modifier '" .. line .. "'" .. (extra and list and (" (could not read: " .. Adapter.Plain(extra) .. ")") or " (Path of Building does not understand this line)")
				end
			end
		end
	end
	return problems
end

function Adapter.RemoveCustomModifierGroup(title)
	local build = Adapter.GetBuild()
	local configTab = build.configTab
	local list = configTab.configSets[configTab.activeConfigSetId].customModsList
	for index, block in ipairs(list) do
		if block.title == title then
			if #list == 1 then
				block.text = ""
			else
				table.remove(list, index)
			end
			configTab:UpdateCustomModsControls()
			configTab:AddUndoState()
			configTab:BuildModList()
			build.buildFlag = true
			return Adapter.GetCustomModifiers()
		end
	end
	error("No custom modifier group titled '" .. tostring(title) .. "'", 0)
end

--- What a comparison build's numbers assume, next to the open build's.
function Adapter.GetComparisonSetup(index)
	local entry = getComparison(index)
	local build = Adapter.GetBuild()
	local function setup(source)
		local configTab = source.configTab
		local out = {
			level = source.characterLevel,
			class = source.spec and source.spec.curClassName,
			ascendancy = source.spec and source.spec.curAscendClassName,
			treeVersion = source.spec and source.spec.treeVersion,
			loadout = source.treeTab and source.treeTab.specList[source.treeTab.activeSpec] and source.treeTab.specList[source.treeTab.activeSpec].title or nil,
			enemy = configTab.input.enemyIsBoss or configTab.placeholder.enemyIsBoss,
			resistancePenalty = configTab.input.resistancePenalty or configTab.placeholder.resistancePenalty,
			enemyDistance = configTab.input.enemyDistance or configTab.placeholder.enemyDistance,
		}
		local group = source.skillsTab.socketGroupList[source.mainSocketGroup]
		local gem = group and group.gemList[1]
		out.mainSkill = gem and tostring(gem.nameSpec) or (group and group.label) or nil
		local custom = { }
		for _, block in ipairs(configTab.configSets[configTab.activeConfigSetId].customModsList or { }) do
			if block.enabled and (block.text or ""):match("%S") then
				custom[#custom + 1] = block.text
			end
		end
		out.customModifiers = #custom > 0 and custom or nil
		return out
	end
	local open, compared = setup(build), setup(entry)
	-- Options the two builds have set differently (quest rewards aside)
	local different, seen = { }, { }
	local function collect(from)
		for name in pairs(from) do
			if not seen[name] and not tostring(name):find("^quest") then
				seen[name] = true
				local mine, theirs = build.configTab.input[name], entry.configTab.input[name]
				if (mine or false) ~= (theirs or false) then
					different[#different + 1] = { option = tostring(name), openBuild = mine, comparedBuild = theirs }
				end
			end
		end
	end
	collect(build.configTab.input)
	collect(entry.configTab.input)
	table.sort(different, function(a, b)
		return a.option < b.option
	end)
	local notes = { }
	if tostring(open.enemy) ~= tostring(compared.enemy) or tostring(open.resistancePenalty) ~= tostring(compared.resistancePenalty) then
		notes[#notes + 1] = "The two builds are measured against different enemies or resistance penalties, so their damage and defence numbers are not like for like"
	end
	if open.treeVersion ~= compared.treeVersion then
		notes[#notes + 1] = "The two builds use different passive tree versions; node ids and names may not line up"
	end
	return { openBuild = open, comparedBuild = compared, optionsSetDifferently = different, notes = #notes > 0 and notes or nil }
end

-- Notes layout ---------------------------------------------------------------------------------

local NOTE_WIDTH = 88
local NOTE_HEADING, NOTE_SUBHEADING, NOTE_TEXT = "^xE8B84A", "^x8FC7E8", "^7"
local NOTE_TITLE, NOTE_LABEL = "^xFF9A4D", "^xD8C9A0"
local NOTE_MARKS_CAPTION = "^x707070--- kept by the build tools: leave these lines as they are ---"

local function stripNoteColours(text)
	return (tostring(text):gsub("%^x%x%x%x%x%x%x", ""):gsub("%^%d", ""))
end

-- Laid-out notes back to what was written: coloured headings become '#' and '##' lines again
local function noteSource(text)
	local lines = { }
	for line in (tostring(text):gsub("\r", "") .. "\n"):gmatch("(.-)\n") do
		if line == NOTE_MARKS_CAPTION then
			line = ""
		end
		local heading = line:match("^%^xE8B84A=== (.-) ===")
		local subheading = line:match("^%^x8FC7E8(.-)%^7$")
		lines[#lines + 1] = heading and ("# " .. heading) or subheading and ("## " .. subheading) or line
	end
	return stripNoteColours(table.concat(lines, "\n"))
end

local function wrapNoteLine(line)
	if #line <= NOTE_WIDTH then
		return { line }
	end
	-- Continuation lines sit under the text of a bullet or numbered point
	local lead = line:match("^(%s*[%-%*%+]%s+)") or line:match("^(%s*%d+[%.%)]%s+)") or line:match("^(%s*)") or ""
	local indent = string.rep(" ", #lead)
	local out, current = { }, lead
	for word in line:sub(#lead + 1):gmatch("%S+") do
		if #current + #word + 1 > NOTE_WIDTH and #current > #indent then
			out[#out + 1] = (current:gsub("%s+$", ""))
			current = indent
		end
		current = current .. word .. " "
	end
	out[#out + 1] = (current:gsub("%s+$", ""))
	return out
end

--- Lays notes out for the Notes tab, which has no word wrap and only colour for emphasis.
--- The first line is the title. A heading is a line starting with '#', a short line in
--- capitals, or a numbered line whose title is in capitals; '##' is a smaller heading. Under a
--- heading every point gets its own bullet, a leading "Label:" is coloured, long lines are
--- wrapped, and a paragraph opening with a loadout's name becomes that stage's block.
function Adapter.FormatNotes(text)
	local out, marks = { }, { }
	local loadoutNames = { }
	for _, spec in ipairs(Adapter.GetBuild().treeTab.specList) do
		loadoutNames[#loadoutNames + 1] = tostring(spec.title or "")
	end
	-- Longest first, so a name is not taken for a shorter one it starts with
	table.sort(loadoutNames, function(a, b)
		return #a > #b
	end)
	local function blank()
		if #out > 0 and out[#out] ~= "" then
			out[#out + 1] = ""
		end
	end
	local function isBullet(line)
		return line:match("^%s*[%-%*%+]%s+%S") or line:match("^%s*%d+[%.%)]%s+%S")
	end
	-- One written line, wrapped, with a leading "Label:" picked out
	local function emit(line)
		for index, piece in ipairs(wrapNoteLine(line)) do
			if index == 1 then
				local lead, label, rest = piece:match("^(%s*[%-%*%+]%s+)(%u[^:%.;,%(\"]-:)(%s.*)$")
				if not lead then
					lead, label, rest = piece:match("^(%s*[%-%*%+]%s+)(%u[^:%.;,%(\"]-:)()$")
					rest = lead and "" or nil
				end
				if lead and #label <= 32 then
					piece = lead .. NOTE_LABEL .. label .. NOTE_TEXT .. rest
				end
			end
			out[#out + 1] = piece
		end
	end
	-- A paragraph as separate points
	local function sentences(paragraph)
		paragraph = paragraph:gsub("(%f[%a]e%.g%.)%s", "%1\1"):gsub("(%f[%a]i%.e%.)%s", "%1\1"):gsub("(%f[%a]vs%.)%s", "%1\1")
		paragraph = paragraph:gsub("([%.!%?]%)?)%s+(%u)", "%1\n%2"):gsub("([%.!%?]%)?)%s+(\"%u)", "%1\n%2")
		local list = { }
		for sentence in (paragraph .. "\n"):gmatch("(.-)\n") do
			sentence = sentence:gsub("\1", " "):gsub("^%s+", ""):gsub("%s+$", "")
			if sentence ~= "" then
				list[#list + 1] = sentence
			end
		end
		return list
	end

	-- Join wrapped continuation lines back onto their bullet, and set the tools' own lines aside
	local lines = { }
	for line in (noteSource(text) .. "\n"):gmatch("(.-)\n") do
		line = line:gsub("%s+$", "")
		if isNoteMark(line) then
			marks[#marks + 1] = line
		elseif line ~= NOTE_MARKS_CAPTION then
			local previous = lines[#lines]
			if previous and previous ~= "" and isBullet(previous) and line:match("^%s%s+%S") and not isBullet(line) then
				lines[#lines] = previous .. " " .. line:gsub("^%s+", "")
			else
				lines[#lines + 1] = line
			end
		end
	end

	local inSection, titled = false, false
	for _, line in ipairs(lines) do
		local sub, title = line:match("^(#+)%s*(.-)%s*#*$")
		local under
		if not sub and #line <= 70 and line:match("%u") and not line:match("%l") and select(2, line:gsub("%a", "")) >= 3 then
			sub, title = "#", line
		end
		if not sub then
			-- "6. ASCENDANCY (Shaman)": the capitals are the heading, the rest goes beneath it
			local number, caps, rest = line:match("^(%d+[%.%)]%s+)(%u[%u%s&/,%-]+%u)%s*(.*)$")
			if number and #line <= 110 and not caps:match("%l") and select(2, caps:gsub("%a", "")) >= 3 and (rest == "" or rest:match("^[%(%-:]")) then
				sub, title = "#", number .. caps
				under = rest:gsub("^[%-:]%s*", ""):gsub("^%((.*)%)$", "%1")
			end
		end
		local stageName, stageText
		if not sub then
			for _, name in ipairs(loadoutNames) do
				if #name > 0 and line:sub(1, #name) == name and line:sub(#name + 1):match("^%s*[:%-]%s*%S") then
					stageName, stageText = name, line:sub(#name + 1):gsub("^%s*[:%-]%s*", "")
					break
				end
			end
		end
		if line == "" then
			blank()
		elseif not titled and not sub and #out == 0 and #line <= 90 then
			out[#out + 1] = NOTE_TITLE .. line .. NOTE_TEXT
			titled = true
		elseif sub and title ~= "" then
			blank()
			if #sub == 1 then
				out[#out + 1] = NOTE_HEADING .. "=== " .. title:upper() .. " ===" .. NOTE_TEXT
			else
				out[#out + 1] = NOTE_SUBHEADING .. title .. NOTE_TEXT
			end
			inSection = true
			if under and under ~= "" then
				emit("- " .. under:sub(1, 1):upper() .. under:sub(2))
			end
		elseif stageName then
			blank()
			out[#out + 1] = NOTE_SUBHEADING .. stageName .. NOTE_TEXT
			-- A labelled part ("Tree:", "Gear:") always starts its own point
			stageText = stageText:gsub("([%.;])%s+(%u[%a ]-:%s)", "%1\n%2")
			local first = true
			for part in (stageText .. "\n"):gmatch("(.-)\n") do
				for _, sentence in ipairs(sentences(part)) do
					sentence = sentence:gsub(";$", ".")
					if first and not sentence:match("^%u[%a ]-:%s") then
						sentence = "Skills: " .. sentence
					end
					first = false
					emit("- " .. sentence)
				end
			end
		elseif isBullet(line) then
			-- "1) one 2) two" written on one line is a list
			if line:match("^%s*1%)%s") then
				line = line:gsub("%s+(%d+%)%s)", "\n%1")
			end
			for item in (line .. "\n"):gmatch("(.-)\n") do
				emit(item)
			end
		elseif inSection then
			for _, sentence in ipairs(sentences(line)) do
				emit("- " .. sentence)
			end
		else
			emit(line)
		end
		titled = titled or #out > 0
	end
	while out[#out] == "" do
		out[#out] = nil
	end
	if #marks > 0 then
		out[#out + 1] = ""
		out[#out + 1] = NOTE_MARKS_CAPTION
		for _, mark in ipairs(marks) do
			out[#out + 1] = mark
		end
	end
	return table.concat(out, "\n")
end

function Adapter.GetPlainNotes()
	return noteSource(Adapter.GetNotes())
end

-- One search across everything -----------------------------------------------------------------

local gemTextCache = { }

-- Every line of a gem's tooltip at its usual level, as get_gem shows it. Kept after first use.
local function gemTextLines(build, gemData)
	local cached = gemTextCache[gemData.name]
	if cached then
		return cached
	end
	local lines = { }
	local gemInstance = {
		nameSpec = gemData.name, gemId = gemData.id, gemData = gemData, skillId = gemData.grantedEffectId,
		level = build.skillsTab:ProcessGemLevel(gemData) or 1,
		quality = 0, enabled = true, enableGlobal1 = true, enableGlobal2 = true, count = 1,
	}
	local tooltip = new("Tooltip"):Tooltip()
	local ok = pcall(LoadModule("Classes/GemTooltip").AddGemTooltip, tooltip, build, gemInstance, { })
	if ok then
		-- Tooltip text is wrapped; join the pieces of a sentence back together
		local current
		for _, line in ipairs(tooltip.lines) do
			local text = line.text and Adapter.Plain(line.text):gsub("^%s+", ""):gsub("%s+$", "") or ""
			if text ~= "" then
				if current and not current:match("[%.%)]$") and text:match("^%l") then
					current = current .. " " .. text
				else
					if current then
						lines[#lines + 1] = current
					end
					current = text
				end
			end
		end
		if current then
			lines[#lines + 1] = current
		end
	end
	local effect = gemData.grantedEffect
	if effect and type(effect.description) == "string" then
		lines[#lines + 1] = Adapter.Plain(effect.description)
	end
	gemTextCache[gemData.name] = lines
	return lines
end

local EVERYTHING_KINDS = { "uniques", "skillGems", "supportGems", "passives", "ascendancyPassives", "modifiers", "runes", "configOptions" }

--- Everything in the game data whose text mentions the query: unique items, skill and support
--- gems (their full effect text), passives of the tree and of every ascendancy, the modifiers
--- items can roll, runes and soul cores, and configuration options. Every word of the query
--- must be in the same line, or in the thing's name.
function Adapter.SearchEverything(query, options)
	local build = Adapter.GetBuild()
	options = options or { }
	local words = queryWords(query)
	if #words == 0 then
		error("Give the word or words to look for", 0)
	end
	-- Whole words only (a plural counts), so "power" does not find "powerful" or "empowered"
	local patterns = { }
	for index, word in ipairs(words) do
		patterns[index] = "%f[%w]" .. word:gsub("%p", "%%%0") .. "s?%f[%W]"
	end
	local function hasAllWords(text)
		for _, pattern in ipairs(patterns) do
			if not text:find(pattern) then
				return false
			end
		end
		return true
	end
	local limit = math.max(1, math.min(tonumber(options.limit) or 12, 80))
	local wanted
	if type(options.only) == "table" and #options.only > 0 then
		wanted = { }
		for _, kind in ipairs(options.only) do
			wanted[tostring(kind)] = true
		end
	end
	local exclude = type(options.exclude) == "string" and options.exclude ~= "" and options.exclude:lower() or nil
	local groups = { }
	for _, kind in ipairs(EVERYTHING_KINDS) do
		groups[kind] = { }
	end
	-- Adds a thing to a kind when its name or one of its lines has every word
	local function consider(kind, name, lines, extra)
		if wanted and not wanted[kind] then
			return
		end
		local matched = { }
		for _, line in ipairs(lines) do
			local lower = line:lower()
			if hasAllWords(lower) and not (exclude and lower:find(exclude, 1, true)) then
				matched[#matched + 1] = line
			end
		end
		local label = (tostring(name) .. " " .. tostring(extra and extra.ascendancy or "")):lower()
		if #matched > 0 or (hasAllWords(label) and not (exclude and label:find(exclude, 1, true))) then
			local entry = extra or { }
			entry.name = name
			-- Found by its name alone: show what it does
			entry.lines = #matched > 0 and matched or (#lines > 0 and #lines <= 8 and lines or nil)
			table.insert(groups[kind], entry)
		end
	end

	for _, item in pairs(main.uniqueDB.list) do
		consider("uniques", Adapter.Plain(item.name), modLines(item), { type = item.type })
	end
	for _, gemData in pairs(build.data.gems) do
		local effect = gemData.grantedEffect
		if effect and not effect.hideFromSideBar then
			local kind = effect.support and "supportGems" or "skillGems"
			if not wanted or wanted[kind] then
				consider(kind, gemData.name, gemTextLines(build, gemData), { tags = gemData.tagString })
			end
		end
	end
	local seenNode = { }
	for _, node in pairs(build.spec.nodes) do
		if not HIDDEN_NODE_TYPES[node.type] and node.dn then
			local lines = { }
			for _, line in ipairs(node.sd or { }) do
				lines[#lines + 1] = Adapter.Plain(line)
			end
			-- Small passives repeat all over the tree: list each wording once
			local key = node.dn .. "|" .. table.concat(lines, "|") .. "|" .. tostring(node.ascendancyName)
			if seenNode[key] then
				seenNode[key].count = seenNode[key].count + 1
			else
				local extra = { type = node.isAttribute and "Attribute" or node.type, ascendancy = node.ascendancyName, id = node.id, count = 1 }
				local before = #groups[node.ascendancyName and "ascendancyPassives" or "passives"]
				consider(node.ascendancyName and "ascendancyPassives" or "passives", node.dn, lines, extra)
				if #groups[node.ascendancyName and "ascendancyPassives" or "passives"] > before then
					seenNode[key] = extra
				end
			end
		end
	end
	if not wanted or wanted.modifiers then
		local seenMod = { }
		for _, source in ipairs({ "Item", "Jewel", "Charm", "Flask", "Corruption", "Exclusive", "Desecrated" }) do
			for _, mod in pairs(build.data.itemMods[source] or { }) do
				if type(mod) == "table" then
					for _, line in ipairs(mod) do
						local text = Adapter.Plain(line)
						local template = text:gsub("%(%-?[%d%.]+%-%-?[%d%.]+%)", "#"):gsub("[%d%.]+", "#")
						local seen = seenMod[template]
						if seen then
							-- Keep the strongest tier's wording
							if (mod.level or 0) > seen.level then
								seen.level, seen.entry.name = mod.level or 0, text
							end
							if not seen.sources[source] then
								seen.sources[source] = true
								seen.entry.rolledOn = seen.entry.rolledOn .. ", " .. source
							end
						elseif hasAllWords(text:lower()) and not (exclude and text:lower():find(exclude, 1, true)) then
							local entry = { name = text, type = mod.type, rolledOn = source }
							seenMod[template] = { level = mod.level or 0, entry = entry, sources = { [source] = true } }
							table.insert(groups.modifiers, entry)
						end
					end
				end
			end
		end
	end
	for runeName, bySlot in pairs(build.data.itemMods.Runes or { }) do
		local lines, seenLine = { }, { }
		for slotType, runeMod in pairs(bySlot) do
			for _, line in ipairs(runeMod) do
				local text = Adapter.Plain(line) .. " (" .. tostring(slotType) .. ")"
				if not seenLine[text] then
					seenLine[text] = true
					lines[#lines + 1] = text
				end
			end
		end
		table.sort(lines)
		consider("runes", runeName, lines)
	end
	for _, varData in ipairs(configVars()) do
		if varData.var and varData.label then
			consider("configOptions", (Adapter.Plain(varData.label):gsub(":%s*$", "")), { type(varData.tooltip) == "string" and Adapter.Plain(varData.tooltip) or "" }, { option = varData.var })
		end
	end

	local result, totals = { }, { }
	for _, kind in ipairs(EVERYTHING_KINDS) do
		local found = groups[kind]
		if #found > 0 then
			table.sort(found, function(a, b)
				return tostring(a.name) < tostring(b.name)
			end)
			totals[kind] = #found
			local page = { }
			for index = 1, math.min(#found, limit) do
				page[index] = found[index]
				if page[index].count == 1 then
					page[index].count = nil
				end
			end
			result[kind] = page
		end
	end
	return result, totals, limit
end

return Adapter
