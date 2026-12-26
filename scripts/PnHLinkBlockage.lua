--
-- PnHLinkBlockage
-- Blocked outlets on the pack's applicators, fed with the thickness and crust of what the pump is
-- sending down the hose. An applicator is named in links.xml under <applicators>; its node file
-- An outlet node with workAreaStart / workAreaWidth / workAreaHeight under it spreads its own strip:
-- blocked, that strip stays unspread. The file
-- holds one node per outlet (phOutlet01, phOutlet02, ...) and one per macerator (phMacerator01, ...).
-- An outlet hangs behind the macerator nearest to it. maceratorClear="cab": macerators are cleared with
-- a key from the tractor, outlets always on foot.
-- The chances are the pipe mod's own numbers, read from it while the game runs.
--

PnHLinkBlockage = {}

PnHLinkBlockage.SAVE_FILE = "pnhLinkBlockages.xml"
PnHLinkBlockage.RANGE = 2.0
PnHLinkBlockage.CLEAR_TIME = 5000
PnHLinkBlockage.SCAN_TIME = 1000
-- How often something blocks while spreading, in real minutes, by the crust of what is pumped
-- ({crust, minutes between blockages}, straight lines between).
PnHLinkBlockage.MACERATOR_MINUTES = {{0, 120}, {0.3, 30}, {0.6, 10}, {1, 4}}
PnHLinkBlockage.OUTLET_MINUTES = {{0, 1000}, {0.3, 120}, {0.6, 30}, {1, 10}}

---Chance per roll for one blockage every so many minutes at this crust (the rate is what runs straight between the points)
function PnHLinkBlockage.chance(points, crust, interval)
	crust = math.min(1, math.max(0, crust or 0))

	local perMinute = 1 / points[#points][2]
	for i = 1, #points - 1 do
		local a, b = points[i], points[i + 1]
		if crust <= b[1] then
			local share = (crust - a[1]) / (b[1] - a[1])
			perMinute = 1 / a[2] + (1 / b[2] - 1 / a[2]) * share
			break
		end
	end

	return math.min(1, perMinute * interval / 60000)
end

PnHLinkBlockage.usable = false
PnHLinkBlockage.machines = {}		-- applicator -> state
PnHLinkBlockage.skipped = setmetatable({}, {__mode = "k"})
PnHLinkBlockage.saved = {}			-- applicator id -> {index = true}
PnHLinkBlockage.timer = 0

local function number(class, name, fallback)
	local value = class ~= nil and class[name] or nil

	return type(value) == "number" and value or fallback
end

local function findNode(node, name)
	if getName(node) == name then
		return node
	end
	for i = 0, getNumOfChildren(node) - 1 do
		local found = findNode(getChildAt(node, i), name)
		if found ~= nil then
			return found
		end
	end

	return nil
end

local function findInVehicle(vehicle, name)
	for _, component in ipairs(vehicle.components or {}) do
		local found = findNode(component.node, name)
		if found ~= nil then
			return found
		end
	end

	return nil
end

---The machine's area that puts slurry on the ground: a spreading area, or on a cultivator that
---injects while it works, its cultivating area. Returns every such area and whether it cultivates.
local function spreadingAreas(vehicle)
	local spec = vehicle.spec_workArea
	local found = {}
	for _, area in ipairs(spec ~= nil and spec.workAreas or {}) do
		if area.functionName == "processSprayerArea" then
			table.insert(found, area)
		end
	end
	if #found > 0 then
		return found, false
	end
	if vehicle.spec_fertilizingCultivator ~= nil then
		for _, area in ipairs(spec ~= nil and spec.workAreas or {}) do
			if area.functionName == "processCultivatorArea" then
				table.insert(found, area)
			end
		end
	end

	return found, true
end

local function collect(node, list)
	local name = getName(node)
	if name:match("^phMacerator%d*$") then
		table.insert(list, {node = node, name = name, isMacerator = true, blocked = false})
	elseif name:match("^phOutlet%d+$") then
		local entry = {node = node, name = name, isMacerator = false, blocked = false}
		-- an outlet with these three nodes under it spreads its own strip
		local area = {}
		for i = 0, getNumOfChildren(node) - 1 do
			local child = getChildAt(node, i)
			area[getName(child)] = child
		end
		if area.workAreaStart ~= nil and area.workAreaWidth ~= nil and area.workAreaHeight ~= nil then
			entry.area = area
		end
		table.insert(list, entry)
	end
	for i = 0, getNumOfChildren(node) - 1 do
		collect(getChildAt(node, i), list)
	end
end

---Loads the applicator's node file and hangs its nodes on the machine. Layout of the file:
---root > group > container (named like a node of the machine) > the nodes to hang there.
local function loadNodes(vehicle, filename)
	local list = {}
	local root = loadI3DFile(filename, false, false, false)
	if root == nil or root == 0 then
		return list, "the node file could not be read"
	end

	local top = getNumOfChildren(root) > 0 and getChildAt(root, 0) or nil
	local lost = nil
	local areas = {}

	if top ~= nil then
		for g = 0, getNumOfChildren(top) - 1 do
			local group = getChildAt(top, g)
			for c = 0, getNumOfChildren(group) - 1 do
				local container = getChildAt(group, c)
				local live = findInVehicle(vehicle, getName(container))

				local areaNumber = getName(container):match("^workArea(%d+)$")
				if live == nil and areaNumber ~= nil then
					-- a strip for the outlet with this number: hangs where the machine's own spreading area hangs
					table.insert(areas, {number = tonumber(areaNumber), node = container})
				elseif live ~= nil then
					local children = {}
					for i = 0, getNumOfChildren(container) - 1 do
						table.insert(children, getChildAt(container, i))
					end
					for _, child in ipairs(children) do
						link(live, child)
						collect(child, list)
					end
				else
					lost = getName(container)
				end
			end
		end
	end

	if #areas > 0 then
		local frame = nil
		for _, area in ipairs((spreadingAreas(vehicle))) do
			if area.start ~= nil then
				frame = getParent(area.start)
				break
			end
		end
		for _, area in ipairs(areas) do
			local parts = {}
			for i = 0, getNumOfChildren(area.node) - 1 do
				local child = getChildAt(area.node, i)
				parts[getName(child)] = child
			end
			local complete = parts.workAreaStart ~= nil and parts.workAreaWidth ~= nil and parts.workAreaHeight ~= nil
			if frame ~= nil and frame ~= 0 and complete then
				link(frame, area.node)
				for _, entry in ipairs(list) do
					if not entry.isMacerator and tonumber(entry.name:match("%d+$")) == area.number then
						entry.area = parts
					end
				end
			else
				lost = string.format("workArea%02d (%s)", area.number, complete and "the machine has no spreading area" or "start, width or height node missing")
			end
		end
	end

	delete(root)
	table.sort(list, function(a, b)
		if a.isMacerator ~= b.isMacerator then
			return a.isMacerator
		end
		return a.name < b.name
	end)

	return list, lost ~= nil and string.format("the machine has no node '%s'", lost) or nil
end

local function getItem(vehicle)
	local config = vehicle.configFileName ~= nil and vehicle.configFileName:lower() or nil
	if config == nil then
		return nil
	end
	for _, item in ipairs(PnHLinkSetups.applicators or {}) do
		local match = item.match:lower()
		if config:sub(-#match) == match then
			return item
		end
	end

	return nil
end

local function getPump(state)
	local spec = state.vehicle.spec_umbilicalSprayer

	return spec ~= nil and spec.pumpObject or nil
end

local function pumpRuns(pump)
	return pump ~= nil and pump.isPumpActive ~= nil and pump:isPumpActive()
		and not (pump.isPumpCirculating ~= nil and pump:isPumpCirculating())
end

local function isSpreading(state)
	local vehicle = state.vehicle

	return vehicle.getIsTurnedOn ~= nil and vehicle:getIsTurnedOn() and pumpRuns(getPump(state))
end

---The tractor driver turns the applicator off, the pack then stops the pump: only then may a
---blockage be cleared.
local function canClear(state)
	local vehicle = state.vehicle
	if vehicle.getIsTurnedOn ~= nil and vehicle:getIsTurnedOn() then
		return false
	end

	return not pumpRuns(getPump(state))
end

local function isOn(manager)
	return manager ~= nil and (manager.isFeatureEnabled == nil or manager:isFeatureEnabled("blockages") ~= false)
end

---Does slurry reach this outlet? Not when every macerator that feeds it is blocked.
local function fed(state, entry)
	if entry.feeders == nil or #entry.feeders == 0 then
		return true
	end
	for _, index in ipairs(entry.feeders) do
		if not state.list[index].blocked then
			return true
		end
	end

	return false
end

---Share of the flow that still gets through, outlets flowing, all outlets, blocked macerators.
---An outlet behind a blocked macerator does not flow.
local function fraction(state)
	local outlets, open, macerators, blockedMacerators = 0, 0, 0, 0
	for _, entry in ipairs(state.list) do
		if entry.isMacerator then
			macerators = macerators + 1
			if entry.blocked then
				blockedMacerators = blockedMacerators + 1
			end
		else
			outlets = outlets + 1
			if not entry.blocked and fed(state, entry) then
				open = open + 1
			end
		end
	end
	if outlets == 0 then
		return macerators > 0 and (macerators - blockedMacerators) / macerators or 1, 0, 0, blockedMacerators
	end

	return open / outlets, open, outlets, blockedMacerators
end

---Each outlet hangs behind the macerators the item names for it ("1 2 3, 3 4 5": one group of outlet
---numbers per macerator, in the macerators' order), else behind the one nearest to it
local function assignMacerators(list, item)
	if item ~= nil and item.maceratorFeeds ~= nil then
		local macerators, byNumber = {}, {}
		for index, entry in ipairs(list) do
			if entry.isMacerator then
				table.insert(macerators, index)
			else
				byNumber[tonumber(entry.name:match("%d+$"))] = entry
			end
		end

		local group = 0
		for part in (item.maceratorFeeds .. ","):gmatch("([^,]*),") do
			group = group + 1
			for text in part:gmatch("%d+") do
				local entry = byNumber[tonumber(text)]
				if entry ~= nil and macerators[group] ~= nil then
					entry.feeders = entry.feeders or {}
					table.insert(entry.feeders, macerators[group])
				end
			end
		end

		return
	end

	for _, entry in ipairs(list) do
		if not entry.isMacerator then
			local x, y, z = getWorldTranslation(entry.node)
			local best, bestDistance = nil, math.huge
			for index, other in ipairs(list) do
				if other.isMacerator then
					local ox, oy, oz = getWorldTranslation(other.node)
					local distance = MathUtil.vector3Length(x - ox, y - oy, z - oz)
					if distance < bestDistance then
						best, bestDistance = index, distance
					end
				end
			end
			entry.feeders = best ~= nil and {best} or nil
		end
	end
end

local function anyMaceratorBlocked(state)
	for _, entry in ipairs(state.list) do
		if entry.isMacerator and entry.blocked then
			return true
		end
	end

	return false
end

---The key in the tractor: shown only while a macerator is blocked
local function refreshAction(state)
	if state.actionEventId == nil or g_inputBinding == nil then
		return
	end

	local show = state.cab and anyMaceratorBlocked(state)
	g_inputBinding:setActionEventTextVisibility(state.actionEventId, show)
	g_inputBinding:setActionEventActive(state.actionEventId, show)
	if show then
		local text = g_i18n:getText("pnhLink_blockClearMacerator")
		if state.cabClearing ~= nil then
			text = string.format(g_i18n:getText("pnhLink_blockClearing"), math.floor(state.cabClearing.time / PnHLinkBlockage.CLEAR_TIME * 100))
		end
		g_inputBinding:setActionEventText(state.actionEventId, text)
	end
end

-- the clearing point a player on foot uses ----------------------------------------------------------

local Clearer = {}
local Clearer_mt = {__index = Clearer}

function Clearer.new(state)
	return setmetatable({state = state, activateText = ""}, Clearer_mt)
end

function Clearer:nearest(x, y, z)
	local best, bestDistance = nil, math.huge
	for index, entry in ipairs(self.state.list) do
		-- macerators that are cleared from the tractor have no point to walk to
		if entry.blocked and entityExists(entry.node) and not (entry.isMacerator and self.state.cab) then
			local nx, ny, nz = getWorldTranslation(entry.node)
			local distance = MathUtil.vector3Length(x - nx, y - ny, z - nz)
			if distance < bestDistance then
				best, bestDistance = index, distance
			end
		end
	end

	return best, bestDistance
end

function Clearer:getDistance(x, y, z)
	local _, distance = self:nearest(x, y, z)

	return distance
end

function Clearer:playerSpot()
	local player = g_localPlayer
	if player == nil or player.rootNode == nil or (player.getIsInVehicle ~= nil and player:getIsInVehicle()) then
		return nil
	end

	return getWorldTranslation(player.rootNode)
end

function Clearer:getIsActivatable()
	local x, y, z = self:playerSpot()
	if x == nil then
		return false
	end

	local access = g_currentMission.accessHandler
	if access ~= nil and access.canPlayerAccess ~= nil and not access:canPlayerAccess(self.state.vehicle, g_localPlayer) then
		return false
	end

	local index, distance = self:nearest(x, y, z)
	if index == nil or distance > PnHLinkBlockage.RANGE then
		return false
	end

	self.index = index
	self:refreshText()

	return true
end

function Clearer:refreshText()
	local state = self.state
	local entry = state.list[self.index or 0]

	if state.clearing ~= nil then
		self.activateText = string.format(g_i18n:getText("pnhLink_blockClearing"), math.floor(state.clearing.time / PnHLinkBlockage.CLEAR_TIME * 100))
	elseif entry ~= nil and entry.isMacerator then
		self.activateText = g_i18n:getText("pnhLink_blockClearMacerator")
	elseif entry ~= nil then
		self.activateText = string.format(g_i18n:getText("pnhLink_blockClearOutlet"), tonumber(entry.name:match("%d+")) or self.index)
	end
end

function Clearer:run()
	local state = self.state
	if state.clearing ~= nil or self.index == nil then
		return
	end

	if not canClear(state) then
		g_currentMission:showBlinkingWarning(g_i18n:getText("pnhLink_blockStopFirst"), 3000)
		PnHLink.note("blockage", "%s: clearing refused, still spreading or pumping", PnHLink.nameOf(state.vehicle))
		return
	end

	state.clearing = {index = self.index, time = 0}
	self:refreshText()
end

-- state --------------------------------------------------------------------------------------------

function PnHLinkBlockage.getAll(vehicle)
	local all = {}
	local state = PnHLinkBlockage.machines[vehicle]
	for index, entry in ipairs(state ~= nil and state.list or {}) do
		all[index] = entry.blocked
	end

	return all
end

function PnHLinkBlockage.setAll(vehicle, all)
	local state = PnHLinkBlockage.machines[vehicle]
	for index, entry in ipairs(state ~= nil and state.list or {}) do
		entry.blocked = all[index] == true
	end
	if state ~= nil then
		refreshAction(state)
	end
end

function PnHLinkBlockage.setBlocked(vehicle, index, blocked, noEventSend)
	local state = PnHLinkBlockage.machines[vehicle]
	local entry = state ~= nil and state.list[index] or nil
	if entry == nil then
		return
	end

	blocked = blocked == true
	if entry.blocked == blocked then
		return
	end
	entry.blocked = blocked

	if (noEventSend == nil or noEventSend == false) and g_server ~= nil then
		g_server:broadcastEvent(PnHLinkBlockageEvent.new(vehicle, PnHLinkBlockageEvent.ONE, index, blocked), nil, nil, vehicle)
	end

	refreshAction(state)

	local share, open, outlets, macerators = fraction(state)
	PnHLink.note("blockage", "%s: %s %s, now %d of %d outlets flowing, %d macerator(s) blocked, flow %d %%", PnHLink.nameOf(vehicle), entry.name,
		blocked and "BLOCKED" or "cleared", open, outlets, macerators, math.floor(share * 100 + 0.5))
end

---Clears one blockage. On the server it is checked first; a player's game asks the server.
function PnHLinkBlockage.clear(vehicle, index)
	local state = PnHLinkBlockage.machines[vehicle]
	if state == nil then
		return
	end

	if g_server ~= nil then
		if canClear(state) then
			PnHLinkBlockage.setBlocked(vehicle, index, false)
		else
			PnHLink.note("blockage", "%s: clearing refused on the server, still spreading or pumping", PnHLink.nameOf(vehicle))
		end
	elseif g_client ~= nil then
		g_client:getServerConnection():sendEvent(PnHLinkBlockageEvent.new(vehicle, PnHLinkBlockageEvent.ONE, index, false))
	end
end

---How much of the pump's flow the applicators on this pump still let through (1 = all)
function PnHLinkBlockage.pumpFraction(pump)
	if not PnHLinkBlockage.usable or next(PnHLinkBlockage.machines) == nil or not isOn(PnHLink.getManager()) then
		return 1
	end

	local result = 1
	for _, state in pairs(PnHLinkBlockage.machines) do
		if getPump(state) == pump then
			result = math.min(result, (fraction(state)))
		end
	end

	return result
end

---For the row on screen: open outlets, all outlets, macerator blocked. nil = nothing to show.
function PnHLinkBlockage.pumpSummary(pump)
	if not PnHLinkBlockage.usable then
		return nil
	end

	local open, outlets, macerator, found = 0, 0, false, false
	for _, state in pairs(PnHLinkBlockage.machines) do
		if getPump(state) == pump then
			local _, o, n, m = fraction(state)
			open, outlets, macerator, found = open + o, outlets + n, macerator or m > 0, true
		end
	end

	if not found then
		return nil
	end

	return open, outlets, macerator
end

---Is this outlet getting slurry and letting it out?
local function flows(state, entry)
	return not entry.blocked and fed(state, entry)
end

PnHLinkBlockage.flows = flows

---Gives every outlet that has its own area nodes a spreading strip of its own, made as a copy of the
---machine's spreading area with the three nodes swapped. The machine's full-width area is switched
---off while strips exist, so a blocked outlet leaves its strip unspread.
local function buildSections(state)
	local vehicle = state.vehicle
	local spec = vehicle.spec_workArea
	if spec == nil or spec.workAreas == nil then
		return 0
	end

	local found, cultivates = spreadingAreas(vehicle)
	local template, originals = found[1], {}
	for _, area in ipairs(found) do
		originals[area] = true
	end
	if template == nil then
		return 0
	end

	local sections, count = {}, 0
	for _, entry in ipairs(state.list) do
		if entry.area ~= nil then
			local strip = {}
			for key, value in pairs(template) do
				strip[key] = value
			end
			strip.start = entry.area.workAreaStart
			strip.width = entry.area.workAreaWidth
			strip.height = entry.area.workAreaHeight
			strip.workWidth = -1
			strip.lastProcessingTime = 0
			strip.lastWorkedHectares = 0

			if cultivates and template.processingFunction ~= nil then
				-- a blocked strip still cultivates, it only puts no slurry in: for that one strip the
				-- machine is told it has nothing to spread (the pack does the same when its pump falls short)
				local previous = template.processingFunction
				strip.processingFunction = function(self, workArea, dt, ...)
					local current = PnHLinkBlockage.machines[self]
					local parameters = self.spec_sprayer ~= nil and self.spec_sprayer.workAreaParameters or nil
					if current == nil or parameters == nil or flows(current, entry) then
						return previous(self, workArea, dt, ...)
					end

					local level = parameters.sprayFillLevel
					parameters.sprayFillLevel = 0
					local changed, total = previous(self, workArea, dt, ...)
					parameters.sprayFillLevel = level

					return changed, total
				end
			end

			table.insert(spec.workAreas, strip)
			strip.index = #spec.workAreas
			if vehicle.updateWorkAreaWidth ~= nil then
				vehicle:updateWorkAreaWidth(strip.index)
			end
			if spec.workAreaByType ~= nil and strip.type ~= nil then
				spec.workAreaByType[strip.type] = spec.workAreaByType[strip.type] or {}
				table.insert(spec.workAreaByType[strip.type], strip)
			end

			sections[strip] = entry
			count = count + 1
		end
	end
	if count == 0 then
		return 0
	end

	state.sections, state.originals, state.cultivates = sections, originals, cultivates

	-- only this one machine: the functions are swapped on the machine itself and put back in drop
	state.keptActive = rawget(vehicle, "getIsWorkAreaActive")
	local previousActive = vehicle.getIsWorkAreaActive
	vehicle.getIsWorkAreaActive = function(self, workArea, ...)
		local current = PnHLinkBlockage.machines[self]
		if current ~= nil and current.sections ~= nil then
			if current.originals[workArea] then
				return false
			end
			local entry = current.sections[workArea]
			if entry ~= nil and not current.cultivates and not flows(current, entry) then
				return false
			end
		end

		return previousActive(self, workArea, ...)
	end

	-- strips that do not spread do not use slurry either
	if vehicle.getSprayerUsage ~= nil then
		state.keptUsage = rawget(vehicle, "getSprayerUsage")
		local previousUsage = vehicle.getSprayerUsage
		vehicle.getSprayerUsage = function(self, ...)
			local usage = previousUsage(self, ...)
			local current = PnHLinkBlockage.machines[self]
			if current ~= nil and current.sections ~= nil then
				usage = usage * (fraction(current))
			end

			return usage
		end
		state.usageSwapped = true
	end

	return count
end

---How much of the pump's full rate reaches this applicator because of thick slurry (1 = all).
-- 0 (will not move at all) counts as 1 here: nothing spreads then, and the tractor must not be
-- pinned to a standstill - the pipe mod does the same on its own tankers
local function thickFlow(state)
	local pump = getPump(state)
	if pump == nil or PnHLinkRoute == nil or PnHLinkRoute.flowOf == nil then
		return 1
	end

	local flow = PnHLinkRoute.flowOf(pump)
	if type(flow) ~= "number" or flow <= 0 or flow >= 1 then
		return 1
	end

	return flow
end

---Thick slurry comes down the hose slower, so the applicator works slower by the same share -
-- the pipe mod's own rule for its tankers - or it would use more than the pump delivers and a
-- helper would stop with "empty" after every few metres. Whoever drives.
-- Without a rate controller the game uses a fixed amount per second whatever the speed, so that
-- amount is cut by the same share and the amount per hectare stays what it was
local function slowForThickness(vehicle, state)
	if vehicle.getRawSpeedLimit == nil then
		return
	end

	state.keptSpeed = rawget(vehicle, "getRawSpeedLimit")
	local previousSpeed = vehicle.getRawSpeedLimit
	vehicle.getRawSpeedLimit = function(self, ...)
		local limit = previousSpeed(self, ...)
		local current = PnHLinkBlockage.machines[self]
		-- only while it spreads: lifted or switched off it uses nothing
		if current ~= nil and type(limit) == "number" and self.getIsTurnedOn ~= nil and self:getIsTurnedOn() then
			local flow = thickFlow(current)
			PnHLink.noteChange("blockage", tostring(self) .. "speed", "%s: thick slurry flow %d %%, working speed limit %.1f of %.1f km/h",
				PnHLink.nameOf(self), flow * 100 + 0.5, limit * flow, limit)
			limit = limit * flow
		end

		return limit
	end

	if vehicle.getSprayerUsage ~= nil then
		state.keptThickUsage = rawget(vehicle, "getSprayerUsage")
		local previousUsage = vehicle.getSprayerUsage
		vehicle.getSprayerUsage = function(self, ...)
			local usage = previousUsage(self, ...)
			local current = PnHLinkBlockage.machines[self]
			if current ~= nil and self.spec_extendedSprayer == nil and type(usage) == "number" then
				usage = usage * thickFlow(current)
			end

			return usage
		end
		state.thickUsageSwapped = true
	end
	state.speedSwapped = true
end

local function removeSections(vehicle, state)
	if state.sections == nil then
		return
	end

	local spec = vehicle.spec_workArea
	if spec ~= nil and spec.workAreas ~= nil then
		for i = #spec.workAreas, 1, -1 do
			if state.sections[spec.workAreas[i]] ~= nil then
				table.remove(spec.workAreas, i)
			end
		end
		for _, areas in pairs(spec.workAreaByType or {}) do
			for i = #areas, 1, -1 do
				if state.sections[areas[i]] ~= nil then
					table.remove(areas, i)
				end
			end
		end
	end

	vehicle.getIsWorkAreaActive = state.keptActive
	if state.usageSwapped then
		vehicle.getSprayerUsage = state.keptUsage
	end
	state.sections, state.originals = nil, nil
end

local function drop(vehicle, state)
	-- put back in the reverse order of the swaps
	if state.speedSwapped then
		vehicle.getRawSpeedLimit = state.keptSpeed
		if state.thickUsageSwapped then
			vehicle.getSprayerUsage = state.keptThickUsage
		end
		state.speedSwapped, state.thickUsageSwapped = nil, nil
	end
	removeSections(vehicle, state)
	if state.clearer ~= nil and g_currentMission ~= nil and g_currentMission.activatableObjectsSystem ~= nil then
		g_currentMission.activatableObjectsSystem:removeActivatable(state.clearer)
	end
	PnHLinkBlockage.machines[vehicle] = nil
end

function PnHLinkBlockage.scan()
	local system = g_currentMission ~= nil and g_currentMission.vehicleSystem or nil
	local present = {}

	for _, vehicle in ipairs(system ~= nil and system.vehicles or {}) do
		present[vehicle] = true

		if vehicle.spec_umbilicalSprayer ~= nil and PnHLinkBlockage.machines[vehicle] == nil and PnHLinkBlockage.skipped[vehicle] == nil
			and (vehicle.getIsSynchronized == nil or vehicle:getIsSynchronized()) then
			local item = getItem(vehicle)

			if item == nil then
				PnHLinkBlockage.skipped[vehicle] = true
			else
				local list, problem = loadNodes(vehicle, item.filename)
				if problem ~= nil then
					PnHLink.log("%s: %s", PnHLink.nameOf(vehicle), problem)
				end

				if #list == 0 then
					PnHLinkBlockage.skipped[vehicle] = true
					PnHLink.log("%s: no outlet nodes found, no blockages on it", PnHLink.nameOf(vehicle))
				else
					assignMacerators(list, item)

					local state = {vehicle = vehicle, item = item, list = list, rollTimer = 0, cab = item.maceratorClear == "cab"}
					PnHLinkBlockage.machines[vehicle] = state
					local strips = buildSections(state)
					slowForThickness(vehicle, state)
					if state.cab and vehicle.requestActionEventUpdate ~= nil then
						vehicle:requestActionEventUpdate()
					end

					if g_currentMission.activatableObjectsSystem ~= nil and g_dedicatedServer == nil then
						state.clearer = Clearer.new(state)
						g_currentMission.activatableObjectsSystem:addActivatable(state.clearer)
					end

					local restored = 0
					if g_server ~= nil then
						local id = vehicle.getUniqueId ~= nil and vehicle:getUniqueId() or nil
						local saved = id ~= nil and PnHLinkBlockage.saved[id] or nil
						if saved ~= nil then
							PnHLinkBlockage.saved[id] = nil
							for index, entry in ipairs(list) do
								if saved[index] then
									entry.blocked = true
									restored = restored + 1
								end
							end
						end
					elseif g_client ~= nil then
						g_client:getServerConnection():sendEvent(PnHLinkBlockageEvent.new(vehicle, PnHLinkBlockageEvent.QUESTION))
					end

					local _, _, outlets = fraction(state)
					local macerators = 0
					for _, entry in ipairs(list) do
						macerators = macerators + (entry.isMacerator and 1 or 0)
					end
					PnHLink.note("blockage", "%s: %d outlet node(s), %d with a spreading strip of its own, %d macerator(s) cleared %s, %d blocked from the savegame",
						PnHLink.nameOf(vehicle), outlets, strips, macerators, state.cab and "from the tractor" or "on foot", restored)
				end
			end
		end
	end

	for vehicle, state in pairs(PnHLinkBlockage.machines) do
		if not present[vehicle] then
			drop(vehicle, state)
		end
	end
end

---Server: while an applicator spreads, now and then an outlet (or the macerator) blocks
function PnHLinkBlockage.roll(manager, managerClass, dt)
	local interval = number(managerClass, "BLOCKAGE_ROLL_INTERVAL", 5000)

	for vehicle, state in pairs(PnHLinkBlockage.machines) do
		local pump = getPump(state)
		local data = pump ~= nil and PnHLinkPumpSource.vehicles[pump] or nil

		if data ~= nil and isSpreading(state) then
			state.rollTimer = state.rollTimer + dt

			if state.rollTimer >= interval then
				state.rollTimer = 0

				-- the thickness the player is shown (a store's settled layer counts), not only what is mixed in
				local _, _, crust, thickness = PnHLinkRoute.quality(manager, pump, PnHLinkRoute.current(manager, pump, data))
				local hasMacerator = state.list[1].isMacerator
				local macerators = 0
				for _, entry in ipairs(state.list) do
					macerators = macerators + (entry.isMacerator and 1 or 0)
				end

				-- this addon's own rates (the pipe mod's are made for a tanker that is empty in minutes)
				local item = state.item
				local scale = item.chanceScale or 1
				local outletChance = PnHLinkBlockage.chance(PnHLinkBlockage.OUTLET_MINUTES, crust, interval) * scale
				-- every macerator takes its own chance: shared out, so a machine with two blocks as often as one with one
				local maceratorChance = hasMacerator and PnHLinkBlockage.chance(PnHLinkBlockage.MACERATOR_MINUTES, crust, interval) * scale / macerators or 0

				PnHLink.noteChange("blockage", vehicle, "%s: spreading at thickness %.0f %%, crust %.0f %%: chance per roll outlet %.3f, macerator %.3f",
					PnHLink.nameOf(vehicle), math.floor(thickness * 20) * 5, math.floor(crust * 20) * 5, outletChance, maceratorChance)

				-- every macerator that still runs takes its own chance
				for index, entry in ipairs(state.list) do
					if entry.isMacerator and not entry.blocked and math.random() < maceratorChance then
						PnHLinkBlockage.setBlocked(vehicle, index, true)
					end
				end

				-- one outlet among those that still get slurry
				local open = {}
				for index, entry in ipairs(state.list) do
					if not entry.isMacerator and not entry.blocked and fed(state, entry) then
						table.insert(open, index)
					end
				end
				if #open > 0 and math.random() < outletChance then
					PnHLinkBlockage.setBlocked(vehicle, open[math.random(#open)], true)
				end
			end
		else
			state.rollTimer = 0
		end
	end
end

---The local player's clearing work in progress
local function work(dt)
	for vehicle, state in pairs(PnHLinkBlockage.machines) do
		-- a helper does not see that nothing comes out any more: with every outlet shut by
		-- blockages its job ends, the way the pack ends it when the pump stops
		if g_server ~= nil and AIMessageErrorOutOfFill ~= nil and (fraction(state)) <= 0
			and vehicle.getIsAIActive ~= nil and vehicle:getIsAIActive()
			and vehicle.getIsTurnedOn ~= nil and vehicle:getIsTurnedOn() then
			local root = vehicle.rootVehicle
			if root ~= nil and root.stopCurrentAIJob ~= nil then
				PnHLink.note("blockage", "%s: every outlet blocked, helper stopped", PnHLink.nameOf(vehicle))
				root:stopCurrentAIJob(AIMessageErrorOutOfFill.new())
			end
		end

		-- from the tractor: every blocked macerator at once
		local cabClearing = state.cabClearing
		if cabClearing ~= nil then
			if not canClear(state) or not anyMaceratorBlocked(state) then
				state.cabClearing = nil
				PnHLink.note("blockage", "%s: macerator clearing from the tractor given up", PnHLink.nameOf(vehicle))
			else
				cabClearing.time = cabClearing.time + dt
				if cabClearing.time >= PnHLinkBlockage.CLEAR_TIME then
					state.cabClearing = nil
					for index, entry in ipairs(state.list) do
						if entry.isMacerator and entry.blocked then
							PnHLinkBlockage.clear(vehicle, index)
						end
					end
				end
			end
			refreshAction(state)
		end

		local clearing = state.clearing
		if clearing ~= nil and state.clearer ~= nil then
			local x, y, z = state.clearer:playerSpot()
			local entry = state.list[clearing.index]
			local near = false
			if x ~= nil and entry ~= nil and entry.blocked and entityExists(entry.node) then
				local nx, ny, nz = getWorldTranslation(entry.node)
				near = MathUtil.vector3Length(x - nx, y - ny, z - nz) <= PnHLinkBlockage.RANGE
			end

			if not near or not canClear(state) then
				state.clearing = nil
				PnHLink.note("blockage", "%s: clearing given up (walked away, or it was started again)", PnHLink.nameOf(vehicle))
			else
				clearing.time = clearing.time + dt
				if clearing.time >= PnHLinkBlockage.CLEAR_TIME then
					state.clearing = nil
					PnHLinkBlockage.clear(vehicle, clearing.index)
				end
			end
			state.clearer:refreshText()
		end
	end
end

function PnHLinkBlockage.update(dt)
	if not PnHLinkBlockage.usable then
		return
	end

	PnHLinkBlockage.timer = PnHLinkBlockage.timer - dt
	if PnHLinkBlockage.timer <= 0 then
		PnHLinkBlockage.timer = PnHLinkBlockage.SCAN_TIME
		PnHLinkBlockage.scan()
	end

	if next(PnHLinkBlockage.machines) == nil then
		return
	end

	work(dt)

	local manager = PnHLink.getManager()
	if g_server ~= nil and isOn(manager) then
		PnHLinkBlockage.roll(manager, PnHLinkBlockage.managerClass, dt)
	end
end

-- the key in the tractor ---------------------------------------------------------------------------

function PnHLinkBlockage.actionClear(vehicle)
	local state = PnHLinkBlockage.machines[vehicle]
	if state == nil or state.cabClearing ~= nil or not anyMaceratorBlocked(state) then
		return
	end

	if not canClear(state) then
		g_currentMission:showBlinkingWarning(g_i18n:getText("pnhLink_blockStopFirst"), 3000)
		PnHLink.note("blockage", "%s: clearing from the tractor refused, still spreading or pumping", PnHLink.nameOf(vehicle))
		return
	end

	state.cabClearing = {time = 0}
	refreshAction(state)
end

function PnHLinkBlockage.onRegisterActionEvents(previous, vehicle, isActiveForInput, isActiveForInputIgnoreSelection, ...)
	previous(vehicle, isActiveForInput, isActiveForInputIgnoreSelection, ...)

	local state = PnHLinkBlockage.machines[vehicle]
	local spec = vehicle.spec_sprayer
	if state == nil or not state.cab or spec == nil or not vehicle.isClient then
		return
	end

	state.actionEventId = nil
	if isActiveForInputIgnoreSelection and InputAction.PNHLINK_CLEAR ~= nil then
		local _, id = vehicle:addActionEvent(spec.actionEvents, InputAction.PNHLINK_CLEAR, vehicle, PnHLinkBlockage.actionClear, false, true, false, true, nil)
		if id ~= nil then
			g_inputBinding:setActionEventTextPriority(id, GS_PRIO_HIGH)
			state.actionEventId = id
			refreshAction(state)
		end
		PnHLink.note("blockage", "%s: macerator key registered (%s)", PnHLink.nameOf(vehicle), tostring(id ~= nil))
	end
end

-- savegame -----------------------------------------------------------------------------------------

function PnHLinkBlockage.readSaved(directory)
	PnHLinkBlockage.saved = {}

	if directory == nil then
		return
	end

	local path = directory .. "/" .. PnHLinkBlockage.SAVE_FILE
	if not fileExists(path) then
		return
	end

	local id = loadXMLFile("pnhLinkBlockages", path)
	if id == nil or id == 0 then
		return
	end

	local count = 0
	while true do
		local key = string.format("pnhLinkBlockages.machine(%d)", count)
		if not hasXMLProperty(id, key) then
			break
		end

		local machine = getXMLString(id, key .. "#id")
		local blocked = getXMLString(id, key .. "#blocked")
		if machine ~= nil and blocked ~= nil then
			local set = {}
			for index in blocked:gmatch("%d+") do
				set[tonumber(index)] = true
			end
			PnHLinkBlockage.saved[machine] = set
		end
		count = count + 1
	end

	delete(id)
	PnHLink.note("blockage", "%d applicator(s) with blockages read from the savegame", count)
end

function PnHLinkBlockage.writeSaved(directory)
	if directory == nil then
		return
	end

	local id = createXMLFile("pnhLinkBlockages", directory .. "/" .. PnHLinkBlockage.SAVE_FILE, "pnhLinkBlockages")
	if id == nil or id == 0 then
		return
	end

	local count = 0
	local function add(machine, indices)
		if #indices > 0 then
			local key = string.format("pnhLinkBlockages.machine(%d)", count)
			setXMLString(id, key .. "#id", machine)
			setXMLString(id, key .. "#blocked", table.concat(indices, " "))
			count = count + 1
		end
	end

	for vehicle, state in pairs(PnHLinkBlockage.machines) do
		local machine = vehicle.getUniqueId ~= nil and vehicle:getUniqueId() or nil
		if machine ~= nil then
			local indices = {}
			for index, entry in ipairs(state.list) do
				if entry.blocked then
					table.insert(indices, index)
				end
			end
			add(machine, indices)
		end
	end
	for machine, set in pairs(PnHLinkBlockage.saved) do
		local indices = {}
		for index in pairs(set) do
			table.insert(indices, index)
		end
		table.sort(indices)
		add(machine, indices)
	end

	saveXMLFile(id)
	delete(id)
	PnHLink.note("blockage", "%d applicator(s) with blockages saved", count)
end

function PnHLinkBlockage.onSaveGame(previous, missionInfo, ...)
	local result = previous(missionInfo, ...)

	if PnHLinkBlockage.usable and g_server ~= nil then
		PnHLinkBlockage.writeSaved(missionInfo.savegameDirectory)
	end

	return result
end

-- start and stop -----------------------------------------------------------------------------------

function PnHLinkBlockage.reset()
	for vehicle, state in pairs(PnHLinkBlockage.machines) do
		drop(vehicle, state)
	end
	PnHLinkBlockage.machines = {}
	PnHLinkBlockage.skipped = setmetatable({}, {__mode = "k"})
	PnHLinkBlockage.saved = {}
	PnHLinkBlockage.timer = 0
	PnHLinkBlockage.managerClass = nil
	PnHLinkBlockage.usable = false
end

function PnHLinkBlockage.install(managerClass)
	PnHLinkBlockage.reset()

	if not PnHLinkRoute.usable then
		PnHLink.log("applicator blockages are off: the pump routes are off")
		return
	end
	if #(PnHLinkSetups.applicators or {}) == 0 then
		return
	end

	PnHLinkBlockage.managerClass = managerClass
	PnHLinkBlockage.usable = true

	-- the game's sprayer part registers its keys when the driver gets in: add ours for machines whose
	-- macerators are cleared from the tractor
	if Sprayer ~= nil and type(Sprayer.onRegisterActionEvents) == "function" then
		PnHLink.wrap(Sprayer, "onRegisterActionEvents", PnHLinkBlockage.onRegisterActionEvents)
	else
		PnHLink.log("macerators cannot be cleared from the tractor: the game's sprayer key function was not found")
	end

	if g_server ~= nil then
		local missionInfo = g_currentMission ~= nil and g_currentMission.missionInfo or nil
		PnHLinkBlockage.readSaved(missionInfo ~= nil and missionInfo.savegameDirectory or nil)

		if FSCareerMissionInfo ~= nil and type(FSCareerMissionInfo.saveToXMLFile) == "function" then
			PnHLink.wrap(FSCareerMissionInfo, "saveToXMLFile", PnHLinkBlockage.onSaveGame)
		else
			PnHLink.log("blocked outlets are not saved: the game's save function was not found")
		end
	end
end
