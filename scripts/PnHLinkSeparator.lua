--
-- PnHLinkSeparator
-- The pack's mobile separator, when it is listed in links.xml with separatorIn / separatorOut:
-- it only works through pipes. Slurry comes in through the inlet coupling, the solids go on the
-- pack's own heap, the thinner liquid goes out through the outlet coupling (which may lead back
-- to the same store or to another one). The pack's own sources - a vehicle standing next to it
-- or the closest store in range, no pipe needed - are switched off for it.
--
-- Runs once a game minute on the server, like the pack's own code; the on/off state is sent to
-- the players by the pack. The pipes are the pipe mod's, the heap and the switch are the pack's.
--
-- Screw setting: a second key at the switch steps the press from loose to tight. Tight = less
-- slurry goes through, but more of its dry matter is pressed out (the pipe mod's own separator
-- works the same way). The setting is sent to every player (PnHLinkSeparatorEvent, and with the
-- separator's own data when a player joins) and saved in its own file in the savegame folder.
--

PnHLinkSeparator = {}

PnHLinkSeparator.usable = false
PnHLinkSeparator.texts = {}

-- screw settings, loose .. tight
PnHLinkSeparator.STEPS = {0, 0.25, 0.5, 0.75, 1}
PnHLinkSeparator.DEFAULT_STEP = 3
-- share of the dry matter that ends up in the solids, loose .. tight
PnHLinkSeparator.CAPTURE_LOOSE = 0.15
PnHLinkSeparator.CAPTURE_TIGHT = 0.40
-- part of the rated throughput that still goes through a fully tight screw
PnHLinkSeparator.TIGHT_THROUGHPUT = 0.5
PnHLinkSeparator.SAVE_FILE = "pnhLinkSeparators.xml"
PnHLinkSeparator.saved = {}          -- machine unique id -> step, read from the savegame

-- separators whose setting is known, for the savegame
local known = setmetatable({}, {__mode = "k"})
-- dry matter assumed when the pipe mod keeps no thickness for the source
PnHLinkSeparator.DM_PLAIN = 0.06

local items = setmetatable({}, {__mode = "k"})

-- separator vehicles whose info box (bottom right, when the player looks at the machine) got rows
-- from this addon: {vehicle = , kept = the vehicle's own entry before, wrapper = }
local boxes = {}

local addInfoRows

local function text(name)
	return PnHLinkSeparator.texts[name] or name
end

---The links.xml item of a separator that is to work through pipes, or nil
local function getItem(separator)
	if not PnHLinkSeparator.usable or separator == nil then
		return nil
	end

	local vehicle = separator.object
	if vehicle == nil or vehicle.configFileName == nil then
		return nil
	end

	local cached = items[vehicle]
	if cached ~= nil then
		return cached or nil
	end

	local manager = PnHLink.getManager()
	if manager == nil then
		return nil
	end

	-- the pack has a separator vehicle and separator buildings; both use the same separator object
	local config
	if vehicle.getRootVehicle ~= nil then
		config = manager:findVehicleConfigForVehicle(vehicle)
	elseif manager.findPlaceableConfigForPlaceable ~= nil then
		config = manager:findPlaceableConfigForPlaceable(vehicle)
	end
	local item = config ~= nil and config.pnhLink or nil
	if item ~= nil and item.separatorIn ~= nil and item.separatorOut ~= nil then
		items[vehicle] = item
		addInfoRows(vehicle, separator)
		PnHLink.note("separator", "%s: separator works through pipes only (inlet coupling %d, outlet coupling %d)", PnHLink.nameOf(vehicle), item.separatorIn, item.separatorOut)
		if (item.separatorLitersPerHour or 0) > 0 then
			PnHLink.note("separator", "%s: rated %d l an hour with a loose screw (links.xml)", PnHLink.nameOf(vehicle), item.separatorLitersPerHour)
		end
		return item
	end

	items[vehicle] = false
	return nil
end

local function clampStep(step)
	step = math.floor(tonumber(step) or PnHLinkSeparator.DEFAULT_STEP)
	return math.max(1, math.min(#PnHLinkSeparator.STEPS, step))
end

---The screw setting of a separator (1 = loose .. 5 = tight)
function PnHLinkSeparator.getStep(separator)
	if separator.pnhLinkScrew == nil then
		local step = PnHLinkSeparator.DEFAULT_STEP
		local object = separator.object
		local id = object ~= nil and object.getUniqueId ~= nil and object:getUniqueId() or nil
		if id ~= nil and PnHLinkSeparator.saved[id] ~= nil then
			step = clampStep(PnHLinkSeparator.saved[id])
			PnHLinkSeparator.saved[id] = nil
			PnHLink.note("separator", "%s: screw setting %d %% taken from the savegame", PnHLink.nameOf(object), PnHLinkSeparator.STEPS[step] * 100)
		end
		separator.pnhLinkScrew = step
		known[separator] = true
	end

	return separator.pnhLinkScrew
end

function PnHLinkSeparator.setStep(separator, step, noEventSend)
	step = clampStep(step)
	separator.pnhLinkScrew = step
	known[separator] = true
	PnHLink.note("separator", "%s: screw setting now %d %%", PnHLink.nameOf(separator.object), PnHLinkSeparator.STEPS[step] * 100)
	PnHLinkSeparatorEvent.sendEvent(separator, step, noEventSend)

	local activatable = separator.activatable
	if activatable ~= nil and activatable.pnhLinkScrewEvent ~= nil and g_inputBinding ~= nil then
		g_inputBinding:setActionEventText(activatable.pnhLinkScrewEvent, PnHLinkSeparator.screwText(separator))
	end
end

---Capture share and throughput factor for a separator's screw setting
function PnHLinkSeparator.screw(separator)
	local tight = PnHLinkSeparator.STEPS[PnHLinkSeparator.getStep(separator)]
	local capture = PnHLinkSeparator.CAPTURE_LOOSE + tight * (PnHLinkSeparator.CAPTURE_TIGHT - PnHLinkSeparator.CAPTURE_LOOSE)
	return capture, 1 - tight * (1 - PnHLinkSeparator.TIGHT_THROUGHPUT), tight
end

function PnHLinkSeparator.screwText(separator)
	local _, _, tight = PnHLinkSeparator.screw(separator)
	return string.format(text("pnhLink_sepScrew"), tight * 100)
end

---The pack shows heap and source in the info box for its separator BUILDINGS only; a linked
---separator vehicle gets the same rows, and the screw setting.
addInfoRows = function(vehicle, separator)
	if vehicle.getRootVehicle == nil or type(vehicle.showInfo) ~= "function" then
		return
	end

	local kept = rawget(vehicle, "showInfo")
	local previous = vehicle.showInfo
	local wrapper = function(self, box, ...)
		previous(self, box, ...)

		if box == nil or box.addLine == nil or separator.isDeleted then
			return
		end

		local ok, why = pcall(function()
			local fillType = g_fillTypeManager ~= nil and g_fillTypeManager:getFillTypeByIndex(separator.fillTypeIndex) or nil
			local level = separator.fillLevels ~= nil and separator.fillLevels[separator.fillTypeIndex] or 0
			box:addLine(fillType ~= nil and fillType.title or text("pnhLink_sepInfoHeap"), string.format("%d l", math.floor(level + 0.5)))
			box:addLine(text("pnhLink_sepInfoSource"), tostring(separator:getSourceDrawName()))
			local _, _, tight = PnHLinkSeparator.screw(separator)
			box:addLine(text("pnhLink_sepInfoScrew"), string.format("%d %%", tight * 100))
		end)
		if not ok then
			PnHLink.noteChange("separator", vehicle, "%s: info box rows failed: %s", PnHLink.nameOf(vehicle), tostring(why))
		end
	end

	vehicle.showInfo = wrapper
	table.insert(boxes, {vehicle = vehicle, kept = kept, wrapper = wrapper})
	PnHLink.note("separator", "%s: heap, source and screw rows added to its info box", PnHLink.nameOf(vehicle))
end

local function isStore(entry)
	return entry.storage ~= nil and entry.vehicle == nil
end

---Dry matter of the source, flow factor (0 = will not move) and "too thick"
local function sourceQuality(manager, src)
	if not PnHLinkRoute.thick or manager.getStoreDM == nil or manager.gaugeToDM == nil or manager.dmToGauge == nil then
		return PnHLinkSeparator.DM_PLAIN, 1, false
	end

	if isStore(src) then
		if not src.thickeningEnabled then
			return PnHLinkSeparator.DM_PLAIN, 1, false
		end

		local dm = manager:getStoreDM(src) or 0
		local factor = manager:getFlowRateMultiplier(src) or 1
		return dm, factor, factor <= 0 or manager:dmToGauge(dm) >= 0.9
	end

	if src.vehicle ~= nil then
		local thickness = manager:getTankerThickness(src.vehicle) or 0
		local factor = manager:thicknessToFlowMultiplier(thickness) or 1
		return manager:gaugeToDM(thickness) or 0, factor, factor <= 0
	end

	return 0, 1, false
end

---What one game minute of work would do right now. Returns a table, or nil and the reason.
function PnHLinkSeparator.plan(separator, item)
	local manager = PnHLink.getManager()
	local vehicle = separator.object
	if manager == nil then
		return nil, text("pnhLink_whyNothing")
	end

	local src, whyIn = PnHLinkRoute.getFar(manager, vehicle, item.separatorIn)
	if src == nil then
		return nil, string.format(text("pnhLink_sepIn"), whyIn)
	end

	local dst, whyOut = PnHLinkRoute.getFar(manager, vehicle, item.separatorOut)
	if dst == nil then
		return nil, string.format(text("pnhLink_sepOut"), whyOut)
	end

	local fillType = manager:_resolveSourceFillType(src)
	local convert = fillType ~= nil and separator.convertSchema ~= nil and separator.convertSchema[fillType] or nil
	if convert == nil then
		return nil, string.format(text("pnhLink_sepIn"), text("pnhLink_sepWrongType"))
	end

	local level = PnHLinkRoute.farLevel(src, fillType)
	if level <= 0 then
		return nil, string.format(text("pnhLink_sepIn"), text("pnhLink_whyEmpty"))
	end

	local heapFree = separator:getFreeCapacity(separator.fillTypeIndex) or 0
	if heapFree <= 0 then
		return nil, text("pnhLink_sepHeapFull")
	end

	local dm, factor, tooThick = sourceQuality(manager, src)
	if tooThick then
		return nil, string.format(text("pnhLink_sepIn"), text("pnhLink_whyThick"))
	end

	local capture, throughput = PnHLinkSeparator.screw(separator)
	local solidDM = convert.solidDryMatter or 0.3
	local share = math.min(0.95, dm * capture / solidDM)      -- part of the intake that becomes solids
	-- rated litres per game minute with a loose screw: the links.xml figure, else the pack's own for the machine
	local rated = (convert.rate or separator.litersPerSecond or 1) * 60
	if (item.separatorLitersPerHour or 0) > 0 then
		rated = item.separatorLitersPerHour / 60
	end
	local intake = math.min(rated * factor * throughput, level)
	if share > 0 then
		intake = math.min(intake, heapFree / share)
	end

	local same = (isStore(src) and isStore(dst) and src.storage == dst.storage)
		or (src.vehicle ~= nil and src.vehicle == dst.vehicle and src.fillUnitIndex == dst.fillUnitIndex)
	if not same then
		local room = PnHLinkRoute.farFree(manager, vehicle, dst, fillType, intake)
		-- a sale is not a place to return liquid to
		if room <= 0 or room > 100000000 then
			return nil, string.format(text("pnhLink_sepOut"), text("pnhLink_whyFull"))
		end
		intake = math.min(intake, room / (1 - share))
	end

	return {manager = manager, src = src, dst = dst, fillType = fillType, intake = intake, dm = dm, share = share, solidDM = solidDM, capture = capture}, nil
end

---Takes whole slurry out of the source: a store loses its dry matter in step, as with the pipe mod's own separator
local function withdraw(manager, src, amount, fillType, vehicle)
	if isStore(src) then
		if manager.canFarmDrawFromStore ~= nil and not manager:canFarmDrawFromStore(src, vehicle) then
			return 0
		end

		local storage = src.storage
		local oldLevel = storage:getFillLevel(fillType) or 0
		local removed = math.min(amount, oldLevel)
		if removed <= 0 then
			return 0
		end

		local pools = src.thickeningEnabled and manager._ensureStorePools ~= nil and manager._getStoreTotalFill ~= nil
		if pools then
			manager:_ensureStorePools(src)
			local total = manager:_getStoreTotalFill(src)
			local solids = src.solids or 0
			local dm = total > 0 and (solids / total) or 0

			src.solids = math.max(0, solids - removed * dm)
			src.settle = solids > 0 and (src.settle or 0) * (src.solids / solids) or 0
		end

		storage:setFillLevel(math.max(0, oldLevel - removed), fillType)
		if pools then
			src._lastTotal = manager:_getStoreTotalFill(src)
		end

		return removed
	end

	local tanker = src.vehicle
	if tanker == nil or src.fillUnitIndex == nil then
		return 0
	end

	local before = tanker:getFillUnitFillLevel(src.fillUnitIndex) or 0
	manager:removeFromSource(src, math.min(amount, before), fillType, vehicle)

	return math.max(0, before - (tanker:getFillUnitFillLevel(src.fillUnitIndex) or 0))
end

---Puts the thinner liquid into the target with the dry matter it still carries
local function deposit(manager, dst, amount, fillType, dm, vehicle)
	if amount <= 0 then
		return 0
	end

	if isStore(dst) then
		local storage = dst.storage
		local depositType = manager.resolveStoreDepositFillType ~= nil and manager:resolveStoreDepositFillType(dst, fillType) or fillType
		local toAdd = math.min(amount, storage:getFreeCapacity(depositType) or 0)
		if toAdd <= 0 then
			return 0
		end

		local pools = dst.thickeningEnabled and manager._ensureStorePools ~= nil and manager._getStoreTotalFill ~= nil
		if pools then
			manager:_ensureStorePools(dst)
			dst.solids = (dst.solids or 0) + toAdd * math.max(0, dm)
			if manager.applyStoreCrustBlend ~= nil then
				manager:applyStoreCrustBlend(dst, manager:_getStoreTotalFill(dst), toAdd, 0)
			end
		end

		storage:setFillLevel((storage:getFillLevel(depositType) or 0) + toAdd, depositType)
		if pools then
			dst._lastTotal = manager:_getStoreTotalFill(dst)
		end

		return toAdd
	end

	local tanker = dst.vehicle
	if tanker == nil or dst.fillUnitIndex == nil then
		return 0
	end

	local oldLevel = tanker:getFillUnitFillLevel(dst.fillUnitIndex) or 0
	manager:addToSource(dst, amount, fillType, vehicle)
	local added = math.max(0, (tanker:getFillUnitFillLevel(dst.fillUnitIndex) or 0) - oldLevel)

	if added > 0 and PnHLinkRoute.thick and manager.dmToGauge ~= nil and manager:getVehicleState(tanker) ~= nil then
		manager:applyFillThicknessBlend(tanker, oldLevel, added, manager:dmToGauge(math.max(0, dm)))
		manager:applyFillCrustBlend(tanker, oldLevel, added, 0)
	end

	return added
end

---------------------------------------------------------------------------------------------
-- the pack's separator functions, each handing back to the pack for a separator that is not linked
---------------------------------------------------------------------------------------------

function PnHLinkSeparator.minuteChanged(previous, separator, ...)
	local item = getItem(separator)
	if item == nil then
		return previous(separator, ...)
	end

	if not separator.isProcessing or not separator.isServer then
		return
	end

	local name = PnHLink.nameOf(separator.object)
	local plan, why = PnHLinkSeparator.plan(separator, item)
	if plan == nil or plan.intake <= 0.001 then
		PnHLink.noteChange("separator", separator, "%s: switched on but idle: %s", name, tostring(why or "nothing to take"))
		separator:setProcessingState(separator.isProcessing, false)
		return
	end

	local manager = plan.manager
	local pulled = withdraw(manager, plan.src, plan.intake, plan.fillType, separator.object)
	if pulled <= 0 then
		PnHLink.noteChange("separator", separator, "%s: switched on but idle: the inlet gave nothing", name)
		separator:setProcessingState(separator.isProcessing, false)
		return
	end

	separator:setProcessingState(separator.isProcessing, true)

	local dmIn = pulled * plan.dm
	local dmOut = dmIn * plan.capture
	local solids = math.min(dmOut / plan.solidDM, pulled * 0.95)
	local liquid = pulled - solids
	local liquidDM = liquid > 0 and math.max(0, (dmIn - dmOut) / liquid) or 0
	local returned = deposit(manager, plan.dst, liquid, plan.fillType, liquidDM, separator.object)

	separator:setFillLevel((separator.fillLevels[separator.fillTypeIndex] or 0) + solids, separator.fillTypeIndex)
	separator:raiseActive()

	PnHLink.noteChange("separator", separator, "%s: working, screw %d %%, per minute about %.0f l in, %.0f l solids, %.0f l back, dry matter %.1f %% -> %.1f %%",
		name, PnHLinkSeparator.STEPS[PnHLinkSeparator.getStep(separator)] * 100, math.floor(pulled / 10 + 0.5) * 10, math.floor(solids + 0.5), math.floor(returned / 10 + 0.5) * 10, plan.dm * 100, liquidDM * 100)
end

function PnHLinkSeparator.canProcessManure(previous, separator, ...)
	local item = getItem(separator)
	if item == nil then
		return previous(separator, ...)
	end

	local ok, plan = pcall(PnHLinkSeparator.plan, separator, item)
	return ok and plan ~= nil
end

---No vehicle standing next to it is ever a source
function PnHLinkSeparator.getSourceVehicle(previous, separator, ...)
	if getItem(separator) == nil then
		return previous(separator, ...)
	end

	return nil, nil, nil
end

---No store in range is ever a source
function PnHLinkSeparator.findClosestStorage(previous, separator, ...)
	if getItem(separator) == nil then
		return previous(separator, ...)
	end

	if separator.sourceStorage ~= nil then
		separator.sourceStorage:removeDeleteListener(separator, "onStorageDeleted")
		separator.sourceStorage = nil
	end
end

function PnHLinkSeparator.getSourceDrawName(previous, separator, ...)
	local item = getItem(separator)
	local manager = PnHLink.getManager()
	if item == nil or manager == nil then
		return previous(separator, ...)
	end

	local ok, src, why = pcall(PnHLinkRoute.getFar, manager, separator.object, item.separatorIn)
	if ok and src ~= nil then
		local object = src.vehicle or src.placeable
		if object ~= nil and object.getName ~= nil then
			return object:getName()
		end
	end

	return string.format(text("pnhLink_sepIn"), ok and why or text("pnhLink_whyNoPipe"))
end

---The switch at the separator: say why it cannot start instead of the pack's "storage is empty"
function PnHLinkSeparator.activatableRun(previous, activatable, ...)
	local separator = activatable.separator
	local item = getItem(separator)
	if item == nil or separator.isProcessing then
		return previous(activatable, ...)
	end

	local ok, plan, why = pcall(PnHLinkSeparator.plan, separator, item)
	if ok and plan == nil then
		g_currentMission:showBlinkingWarning(string.format(text("pnhLink_sepCannot"), tostring(why)), 3000)
		PnHLink.note("separator", "%s: switch used, told the player: %s", PnHLink.nameOf(separator.object), tostring(why))
		return
	end

	return previous(activatable, ...)
end

-- screw key at the switch ---------------------------------------------------------------------------

---Called by the game when the player comes into reach of the switch: add the screw key
function PnHLinkSeparator.registerCustomInput(activatable, inputContext)
	if g_inputBinding == nil then
		return
	end

	-- The game leaves its own on/off key out for a switch that brings keys of its own, so it is put
	-- back here exactly as the game does it - for every separator, linked to pipes or not.
	local system = g_currentMission ~= nil and g_currentMission.activatableObjectsSystem or nil
	if system ~= nil and system.onActivateObjectInput ~= nil and InputAction.ACTIVATE_OBJECT ~= nil then
		local _, activateId = g_inputBinding:registerActionEvent(InputAction.ACTIVATE_OBJECT, system, system.onActivateObjectInput, false, true, false, true, nil, true, false)
		if activateId ~= nil then
			g_inputBinding:setActionEventText(activateId, activatable.activateText)
			g_inputBinding:setActionEventTextPriority(activateId, GS_PRIO_VERY_HIGH)
			g_inputBinding:setActionEventTextVisibility(activateId, true)
		end
		system.actionEventId = activateId
	end

	local separator = activatable.separator
	if separator == nil or getItem(separator) == nil or InputAction.PNHLINK_SCREW == nil then
		return
	end

	local _, eventId = g_inputBinding:registerActionEvent(InputAction.PNHLINK_SCREW, activatable, PnHLinkSeparator.screwPressed, false, true, false, true)
	activatable.pnhLinkScrewEvent = eventId
	if eventId ~= nil then
		g_inputBinding:setActionEventText(eventId, PnHLinkSeparator.screwText(separator))
		g_inputBinding:setActionEventTextPriority(eventId, GS_PRIO_HIGH)
		g_inputBinding:setActionEventTextVisibility(eventId, true)
	end
	PnHLink.noteChange("separator", activatable, "%s: screw key registered (%s)", PnHLink.nameOf(separator.object), tostring(eventId ~= nil))
end

function PnHLinkSeparator.removeCustomInput(activatable)
	if activatable.pnhLinkScrewEvent ~= nil and g_inputBinding ~= nil then
		g_inputBinding:removeActionEvent(activatable.pnhLinkScrewEvent)
	end
	activatable.pnhLinkScrewEvent = nil
end

---The on/off text at the switch of a linked separator vehicle also says how much is on the heap
---(the pack shows that for its separator buildings only)
function PnHLinkSeparator.setActivationText(previous, activatable, ...)
	previous(activatable, ...)

	local separator = activatable.separator
	if separator ~= nil and activatable.activateText ~= nil and getItem(separator) ~= nil
		and separator.object ~= nil and separator.object.getRootVehicle ~= nil then
		local level = separator.fillLevels ~= nil and separator.fillLevels[separator.fillTypeIndex] or 0
		activatable.activateText = string.format(text("pnhLink_sepHeap"), activatable.activateText, math.floor(level + 0.5))
	end
end

---The screw key: one step tighter, after the tightest back to loose
function PnHLinkSeparator.screwPressed(activatable)
	local separator = activatable.separator
	if separator == nil or getItem(separator) == nil then
		return
	end

	local step = PnHLinkSeparator.getStep(separator) + 1
	if step > #PnHLinkSeparator.STEPS then
		step = 1
	end
	PnHLinkSeparator.setStep(separator, step)
end

-- players joining ------------------------------------------------------------------------------------

function PnHLinkSeparator.writeStream(previous, separator, streamId, connection, ...)
	previous(separator, streamId, connection, ...)

	if not connection:getIsServer() then
		streamWriteUInt8(streamId, PnHLinkSeparator.getStep(separator))
	end
end

function PnHLinkSeparator.readStream(previous, separator, streamId, connection, ...)
	previous(separator, streamId, connection, ...)

	if connection:getIsServer() then
		separator.pnhLinkScrew = clampStep(streamReadUInt8(streamId))
		known[separator] = true
	end
end

-- savegame -------------------------------------------------------------------------------------------

function PnHLinkSeparator.readSaved(directory)
	PnHLinkSeparator.saved = {}

	if directory == nil then
		return
	end

	local path = directory .. "/" .. PnHLinkSeparator.SAVE_FILE
	if not fileExists(path) then
		return
	end

	local id = loadXMLFile("pnhLinkSeparators", path)
	if id == nil or id == 0 then
		return
	end

	local count = 0
	while true do
		local key = string.format("pnhLinkSeparators.separator(%d)", count)
		if not hasXMLProperty(id, key) then
			break
		end

		local machine = getXMLString(id, key .. "#id")
		local step = tonumber(getXMLString(id, key .. "#screw"))
		if machine ~= nil and step ~= nil then
			PnHLinkSeparator.saved[machine] = step
		end
		count = count + 1
	end

	delete(id)
	PnHLink.note("separator", "%d screw setting(s) read from the savegame", count)
end

function PnHLinkSeparator.writeSaved(directory)
	if directory == nil then
		return
	end

	local id = createXMLFile("pnhLinkSeparators", directory .. "/" .. PnHLinkSeparator.SAVE_FILE, "pnhLinkSeparators")
	if id == nil or id == 0 then
		return
	end

	local count = 0
	local function add(machine, step)
		local key = string.format("pnhLinkSeparators.separator(%d)", count)
		setXMLString(id, key .. "#id", machine)
		setXMLString(id, key .. "#screw", tostring(step))
		count = count + 1
	end

	for separator in pairs(known) do
		local object = separator.object
		local uniqueId = object ~= nil and object.getUniqueId ~= nil and object:getUniqueId() or nil
		if uniqueId ~= nil and separator.pnhLinkScrew ~= nil and not separator.isDeleted then
			add(uniqueId, separator.pnhLinkScrew)
		end
	end
	-- settings read from the savegame whose machine has not asked for them yet
	for machine, step in pairs(PnHLinkSeparator.saved) do
		add(machine, step)
	end

	saveXMLFile(id)
	delete(id)
	PnHLink.note("separator", "%d screw setting(s) saved", count)
end

function PnHLinkSeparator.onSaveGame(previous, missionInfo, ...)
	local result = previous(missionInfo, ...)

	if PnHLinkSeparator.usable and g_server ~= nil then
		PnHLinkSeparator.writeSaved(missionInfo.savegameDirectory)
	end

	return result
end

-- functions this addon put on the pack's switch (it has none of its own there); taken off again in reset
local added = {}

function PnHLinkSeparator.reset()
	PnHLinkSeparator.usable = false
	items = setmetatable({}, {__mode = "k"})
	known = setmetatable({}, {__mode = "k"})
	PnHLinkSeparator.saved = {}

	for _, b in ipairs(boxes) do
		if rawget(b.vehicle, "showInfo") == b.wrapper then
			b.vehicle.showInfo = b.kept
		end
	end
	boxes = {}

	for _, a in ipairs(added) do
		if a.owner[a.name] == a.func then
			a.owner[a.name] = nil
		end
	end
	added = {}
end

function PnHLinkSeparator.buildFlowSession(previous, self, vehicle, ...)
	-- A pass-through pump (the pipe mod's PTO slurry pump, its tower mixer) has no tank either, but the pipe mod
	-- moves the liquid straight from one coupling to the other for it and never asks it for a tank: let it start.
	local passThrough = false
	if vehicle ~= nil and vehicle.getFillUnitFillType == nil then
		if type(self.isVehicleConduit) == "function" and self:isVehicleConduit(vehicle) then
			passThrough = true
		elseif type(self.getVehicleEntry) == "function" then
			local entry = self:getVehicleEntry(vehicle)
			passThrough = entry ~= nil and entry.pumpMixer == true
		end
	end

	if vehicle ~= nil and vehicle.getFillUnitFillType == nil and not passThrough then
		PnHLink.noteChange("separator", vehicle, "%s: has no tank, the pipe mod's own tanker flow is not started for it", PnHLink.nameOf(vehicle))
		return nil
	end

	return previous(self, vehicle, ...)
end

function PnHLinkSeparator.install(managerClass)
	PnHLinkSeparator.reset()

	if not PnHLinkRoute.usable then
		return
	end

	local packEnv = _G[PnHLink.PACK_MOD]
	local class = packEnv ~= nil and packEnv.ManureSeparator or nil
	local needed = {"minuteChanged", "canProcessManure", "getSourceVehicle", "findClosestStorage", "getSourceDrawName"}

	if class == nil then
		PnHLink.log("separator link is off: the pack's separator script was not found")
		return
	end
	for _, name in ipairs(needed) do
		if type(class[name]) ~= "function" then
			PnHLink.log("separator link is off: the pack's separator function '%s' was not found", name)
			return
		end
	end

	for _, name in ipairs({"pnhLink_sepIn", "pnhLink_sepOut", "pnhLink_sepWrongType", "pnhLink_sepHeapFull", "pnhLink_sepCannot",
		"pnhLink_whyNothing", "pnhLink_whyEmpty", "pnhLink_whyFull", "pnhLink_whyThick", "pnhLink_whyNoPipe", "pnhLink_sepScrew", "pnhLink_sepHeap",
		"pnhLink_sepInfoHeap", "pnhLink_sepInfoSource", "pnhLink_sepInfoScrew"}) do
		PnHLinkSeparator.texts[name] = g_i18n:getText(name)
	end

	-- the pack hands minuteChanged to the game's clock when a separator is made, so this must be in place before
	for _, name in ipairs(needed) do
		PnHLink.wrap(class, name, PnHLinkSeparator[name])
	end

	-- The separator has no tank of its own. The pipe mod starts a tanker's flow for any machine whose
	-- coupling is piped up with the valves open and then asks that machine for its tank: on the separator
	-- that failed every frame. A machine without a tank gets no such flow; this addon moves the liquid itself.
	if type(managerClass.buildFlowSession) == "function" then
		PnHLink.wrap(managerClass, "buildFlowSession", PnHLinkSeparator.buildFlowSession)
	else
		PnHLink.log("separator: the pipe mod's flow start was not found, a piped-up separator may raise errors")
	end

	local activatable = packEnv.ManureSeparatorActivatable
	if activatable ~= nil and type(activatable.run) == "function" then
		PnHLink.wrap(activatable, "run", PnHLinkSeparator.activatableRun)
	end

	if activatable ~= nil and type(activatable.setActivationText) == "function" then
		PnHLink.wrap(activatable, "setActivationText", PnHLinkSeparator.setActivationText)
	end

	-- screw key at the switch
	if activatable ~= nil and activatable.registerCustomInput == nil and activatable.removeCustomInput == nil then
		activatable.registerCustomInput = PnHLinkSeparator.registerCustomInput
		activatable.removeCustomInput = PnHLinkSeparator.removeCustomInput
		table.insert(added, {owner = activatable, name = "registerCustomInput", func = PnHLinkSeparator.registerCustomInput})
		table.insert(added, {owner = activatable, name = "removeCustomInput", func = PnHLinkSeparator.removeCustomInput})
	else
		PnHLink.log("separator: no screw key at the switch (the pack's switch was not found or has keys of its own); the screw stays at 50 %%")
	end

	-- players joining get the setting with the separator's own data
	if type(class.writeStream) == "function" and type(class.readStream) == "function" then
		PnHLink.wrap(class, "writeStream", PnHLinkSeparator.writeStream)
		PnHLink.wrap(class, "readStream", PnHLinkSeparator.readStream)
	else
		PnHLink.log("separator: the screw setting is not sent to joining players (the pack's separator has no stream functions)")
	end

	PnHLinkSeparator.usable = true

	if g_server ~= nil then
		local missionInfo = g_currentMission ~= nil and g_currentMission.missionInfo or nil
		PnHLinkSeparator.readSaved(missionInfo ~= nil and missionInfo.savegameDirectory or nil)

		if FSCareerMissionInfo ~= nil and type(FSCareerMissionInfo.saveToXMLFile) == "function" then
			PnHLink.wrap(FSCareerMissionInfo, "saveToXMLFile", PnHLinkSeparator.onSaveGame)
		else
			PnHLink.log("screw settings are not saved: the game's save function was not found")
		end
	end
end
