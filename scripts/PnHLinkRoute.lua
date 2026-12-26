--
-- PnHLinkRoute
-- Lets the player choose where a linked machine's pump takes from and where it sends to.
-- Ends of a route: "tank" (the machine's own slurry tank), "line" (the umbilical hose) and
-- every pipe coupling that has a pipe on it. Routes that end in the umbilical hose are run
-- by the pack's own pump code; every other route is run here, at the pump's own rate,
-- through the pipe mod.
--
-- The chosen route is kept on the vehicle (vehicle.pnhLinkRoute, "from>to"), sent to every
-- player (PnHLinkRouteEvent, and with the pack's pump data when a player joins) and saved in
-- its own file in the savegame folder, so the savegame's own files stay as they are.
--

PnHLinkRoute = {}

PnHLinkRoute.usable = false
PnHLinkRoute.texts = {}
PnHLinkRoute.timer = 0
PnHLinkRoute.saved = {}          -- vehicle unique id -> route, read from the savegame

PnHLinkRoute.SAVE_FILE = "pnhLinkRoutes.xml"
PnHLinkRoute.END_TANK = 0
PnHLinkRoute.END_LINE = 255

-- Thick slurry (the pipe mod's thickness, 0..1) on a route into the umbilical hose:
-- the pump's reach shrinks by REACH_LOSS x thickness and the hose wears (1 + WEAR_EXTRA x thickness)
-- times as fast. Booster pumps in the line add their metres on top, as the pack always does.
PnHLinkRoute.REACH_LOSS = 0.5
PnHLinkRoute.WEAR_EXTRA = 2
PnHLinkRoute.thick = false       -- the pipe mod offers its thickness functions

local THICK_NEEDED = {"getSourceThickness", "getSourceCrust", "getFlowRateMultiplier", "thicknessToFlowMultiplier",
	"getTankerThickness", "getTankerCrust", "applyFillThicknessBlend", "applyFillCrustBlend", "getVehicleState"}

local NEEDED = {"getVehicleEntry", "resolveSourceForCouplingPartner", "_resolveSourceFillType", "_destAcceptsFillType",
	"removeFromSource", "addToSource", "couplingPartnerValveOpen"}

local function text(name)
	return PnHLinkRoute.texts[name] or name
end

local function getCoupling(manager, vehicle, id)
	local entry = manager:getVehicleEntry(vehicle)
	local couplings = entry ~= nil and entry.couplingEntries or nil

	if couplings == nil and manager.getPlaceableEntry ~= nil then
		-- a building: its couplings are kept in another list
		local building = manager:getPlaceableEntry(vehicle)
		couplings = building ~= nil and building.storeCouplings or nil
	end

	for _, coupling in ipairs(couplings or {}) do
		if coupling.id == id then
			return coupling
		end
	end

	return nil
end

---The far end of a coupling when liquid can pass, else nil and the reason
function PnHLinkRoute.getFar(manager, vehicle, id)
	local coupling = getCoupling(manager, vehicle, id)

	if coupling == nil or not coupling.isConnected then
		return nil, text("pnhLink_whyNoPipe")
	elseif not coupling.valveOpen then
		return nil, text("pnhLink_whyOwnValve")
	elseif not manager:couplingPartnerValveOpen(coupling.connectedPartnerCoupling) then
		return nil, text("pnhLink_whyFarValve")
	end

	local far = manager:resolveSourceForCouplingPartner(coupling)
	if far == nil or far.vehicle == vehicle then
		return nil, text("pnhLink_whyNothing")
	end

	return far, nil
end

---How the coupling at the far end of a pipe may be used, by the pipe mod's own marking: "DISCHARGE" =
-- liquid goes in there only, "FILL" = liquid comes out there only, anything else = both ways.
-- Behind a laid pipe chain it is the coupling the chain starts from that counts.
function PnHLinkRoute.farDirection(manager, vehicle, id)
	local coupling = getCoupling(manager, vehicle, id)
	local partner = coupling ~= nil and coupling.connectedPartnerCoupling or nil

	if partner ~= nil and partner.isChainTerminus and partner.chain ~= nil and partner.chain.anchorCoupling ~= nil then
		partner = partner.chain.anchorCoupling
	end

	return partner ~= nil and partner.flowDirection or nil
end

function PnHLinkRoute.farLevel(far, fillType)
	if far == nil or fillType == nil then
		return 0
	end

	if far.storage ~= nil and far.storage.getFillLevel ~= nil then
		return far.storage:getFillLevel(fillType) or 0
	end

	local vehicle = far.vehicle
	if vehicle ~= nil and far.fillUnitIndex ~= nil and vehicle.getFillUnitFillLevel ~= nil then
		if vehicle:getFillUnitFillType(far.fillUnitIndex) == fillType then
			return vehicle:getFillUnitFillLevel(far.fillUnitIndex) or 0
		end
	end

	return 0
end

local function farFree(manager, pump, far, fillType, wanted)
	if not manager:_destAcceptsFillType(far, fillType, pump) then
		return 0
	end

	local vehicle = far.vehicle
	if vehicle ~= nil and far.fillUnitIndex ~= nil and vehicle.getFillUnitFreeCapacity ~= nil then
		return vehicle:getFillUnitFreeCapacity(far.fillUnitIndex) or 0
	end

	-- a store: no access = 0, a sale takes any amount, else the room left in it
	if manager.getStoreAccessCapacityOverride ~= nil then
		local override = manager:getStoreAccessCapacityOverride(far, fillType, pump)
		if override ~= nil then
			return override
		end
	end

	local storage = far.storage
	if storage ~= nil and storage.getFreeCapacity ~= nil then
		local depositType = fillType
		if manager.resolveStoreDepositFillType ~= nil then
			depositType = manager:resolveStoreDepositFillType(far, fillType) or fillType
		end

		return storage:getFreeCapacity(depositType) or 0
	end

	return wanted
end

local function farName(far)
	local object = far ~= nil and (far.vehicle or far.placeable) or nil

	if object ~= nil and object.getName ~= nil then
		return object:getName()
	end

	return nil
end

---How thick the liquid of a route is at its source: flow factor (1 = full rate, 0 = will not
-- move), thickness and crust, by the pipe mod's own rules. Fourth value: the thickness to show
-- the player - for a store that is thickness plus what has settled on top, the figure the
-- pipe mod itself shows and slows the flow by
function PnHLinkRoute.quality(manager, vehicle, route)
	if not PnHLinkRoute.thick or route == nil then
		return 1, 0, 0, 0
	end

	if route.from == "tank" then
		local thickness = manager:getTankerThickness(vehicle) or 0
		return manager:thicknessToFlowMultiplier(thickness), thickness, manager:getTankerCrust(vehicle) or 0, thickness
	end

	local coupling = getCoupling(manager, vehicle, route.from)
	local far = coupling ~= nil and coupling.isConnected and manager:resolveSourceForCouplingPartner(coupling) or nil
	if far == nil or far.vehicle == vehicle then
		return 1, 0, 0, 0
	end

	local thickness = manager:getSourceThickness(far) or 0
	-- a store also counts what has settled on top; a tanker counts what it carries
	local factor = math.min(manager:getFlowRateMultiplier(far) or 1, manager:thicknessToFlowMultiplier(thickness) or 1)

	local shown = thickness
	if manager.getApparentThickness ~= nil then
		shown = math.max(shown, manager:getApparentThickness(far) or 0)
	end

	return factor, thickness, manager:getSourceCrust(far) or 0, shown
end

---How much of its full rate a linked pump moves on its chosen route because of thick slurry
-- (1 = full rate, also for a pump the bridge does not know)
function PnHLinkRoute.flowOf(pump)
	local data = pump ~= nil and PnHLinkPumpSource ~= nil and PnHLinkPumpSource.vehicles[pump] or nil
	local manager = PnHLink.getManager()
	if data == nil or manager == nil or not PnHLinkRoute.usable then
		return 1
	end

	local route = PnHLinkRoute.current(manager, pump, data)
	if route == nil then
		return 1
	end

	return (PnHLinkRoute.quality(manager, pump, route)) or 1
end

---Hands thickness and crust on to a tanker that just received liquid
local function inherit(manager, target, oldLevel, amount, thickness, crust)
	if PnHLinkRoute.thick and target ~= nil and amount > 0 and manager:getVehicleState(target) ~= nil then
		manager:applyFillThicknessBlend(target, oldLevel or 0, amount, thickness)
		manager:applyFillCrustBlend(target, oldLevel or 0, amount, crust)
	end
end

PnHLinkRoute.farFree = farFree

---The machine's own slurry fill unit, or nil for a pump without a tank
local function getTankUnit(vehicle, data)
	local spec = vehicle.spec_umbilicalPump

	if spec == nil or spec.isStandalone or vehicle.spec_fillUnit == nil then
		return nil
	end

	local unit = spec.manureFillUnitIndex or 1
	if unit == data.item.waterUnit or vehicle.spec_fillUnit.fillUnits[unit] == nil then
		return nil
	end

	return unit
end

local function encodeEnd(value)
	if value == "tank" then
		return PnHLinkRoute.END_TANK
	elseif value == "line" then
		return PnHLinkRoute.END_LINE
	end

	return tonumber(value)
end

local function decodeEnd(value)
	if value == PnHLinkRoute.END_TANK then
		return "tank"
	elseif value == PnHLinkRoute.END_LINE then
		return "line"
	end

	return value
end

---"from>to" -> two numbers for the network, or nil
function PnHLinkRoute.encode(key)
	if key == nil then
		return nil, nil
	end

	local from, to = tostring(key):match("^(%w+)>(%w+)$")
	from, to = encodeEnd(from), encodeEnd(to)
	if from == nil or to == nil or from < 0 or from > 255 or to < 0 or to > 255 then
		return nil, nil
	end

	return from, to
end

function PnHLinkRoute.decode(from, to)
	return tostring(decodeEnd(from)) .. ">" .. tostring(decodeEnd(to))
end

---Sets the route of a machine on this computer and tells the others
function PnHLinkRoute.setRoute(vehicle, key, noEventSend)
	local from, to = PnHLinkRoute.encode(key)
	if from == nil or vehicle.pnhLinkRoute == key then
		return
	end

	vehicle.pnhLinkRoute = key
	PnHLinkRouteEvent.sendEvent(vehicle, from, to, noEventSend)

	-- the pump never keeps running into a different route
	if vehicle.isServer and vehicle.isPumpActive ~= nil and vehicle:isPumpActive() and vehicle.setIsPumpActive ~= nil then
		vehicle:setIsPumpActive(false)
	end

	PnHLink.note("route", "%s: route is now %s", PnHLink.nameOf(vehicle), key)

	local data = PnHLinkPumpSource.vehicles[vehicle]
	if data ~= nil then
		PnHLinkRoute.refreshText(vehicle, data)
	end
end

---Every route that is possible right now, in a fixed order
function PnHLinkRoute.list(manager, vehicle, data)
	local routes = {}
	local tank = getTankUnit(vehicle, data)
	local ids = {}
	local entry = manager:getVehicleEntry(vehicle)

	for _, coupling in ipairs(entry ~= nil and entry.couplingEntries or {}) do
		if coupling.isConnected then
			table.insert(ids, coupling.id)
		end
	end
	table.sort(ids)

	local function add(from, to)
		table.insert(routes, {from = from, to = to, key = tostring(from) .. ">" .. tostring(to)})
	end

	if tank ~= nil then
		add("tank", "line")
	end
	for _, id in ipairs(ids) do
		add(id, "line")
	end
	if tank ~= nil then
		for _, id in ipairs(ids) do
			add("tank", id)
			add(id, "tank")
		end
	end
	for _, a in ipairs(ids) do
		for _, b in ipairs(ids) do
			if a ~= b then
				add(a, b)
			end
		end
	end

	return routes
end

---The chosen route (or the first possible one), its position and the whole list
function PnHLinkRoute.current(manager, vehicle, data)
	local routes = PnHLinkRoute.list(manager, vehicle, data)

	if vehicle.pnhLinkRoute == nil and next(PnHLinkRoute.saved) ~= nil and vehicle.getUniqueId ~= nil then
		local id = vehicle:getUniqueId()
		if id ~= nil and PnHLinkRoute.saved[id] ~= nil then
			vehicle.pnhLinkRoute = PnHLinkRoute.saved[id]
			PnHLinkRoute.saved[id] = nil
			PnHLink.note("route", "%s: route %s taken from the savegame", PnHLink.nameOf(vehicle), vehicle.pnhLinkRoute)
		end
	end

	for index, route in ipairs(routes) do
		if route.key == vehicle.pnhLinkRoute then
			return route, index, routes
		end
	end

	-- Nothing chosen (or the chosen route is not possible now). The list starts with the routes into the
	-- umbilical hose; with no umbilical hose on the pump those cannot run and the pack only says "attach
	-- an umbilical hose". So without a hose the first route this addon runs itself is the one in use.
	local spec = vehicle.spec_umbilicalPump
	local hasHose = spec == nil or vehicle.hasUmbilicalHose == nil or vehicle:hasUmbilicalHose(spec.connectorIndex) == true
	if not hasHose then
		for index, route in ipairs(routes) do
			if PnHLinkRoute.isOwn(route) then
				PnHLink.noteChange("route", tostring(vehicle) .. "default", "%s: no route chosen and no umbilical hose, using %s", PnHLink.nameOf(vehicle), route.key)
				return route, index, routes
			end
		end
	end

	return routes[1], 1, routes
end

function PnHLinkRoute.step(vehicle, direction)
	local data = PnHLinkPumpSource.vehicles[vehicle]
	local manager = PnHLink.getManager()
	if data == nil or manager == nil then
		return
	end

	local _, index, routes = PnHLinkRoute.current(manager, vehicle, data)
	if #routes == 0 then
		return
	end

	index = index + direction
	if index > #routes then
		index = 1
	elseif index < 1 then
		index = #routes
	end

	PnHLink.note("route", "%s: route %d of %d chosen", PnHLink.nameOf(vehicle), index, #routes)
	PnHLinkRoute.setRoute(vehicle, routes[index].key, false)
end

local function endName(manager, vehicle, where)
	if where == "tank" then
		return text("pnhLink_endTank")
	elseif where == "line" then
		return text("pnhLink_endLine")
	end

	local coupling = getCoupling(manager, vehicle, where)
	local far = coupling ~= nil and coupling.isConnected and manager:resolveSourceForCouplingPartner(coupling) or nil
	local name = farName(far)

	return string.format(text("pnhLink_endCoupling"), tostring(where)) .. (name ~= nil and (" (" .. name .. ")") or "")
end

---True for a route this addon runs itself (everything that does not end in the umbilical hose)
function PnHLinkRoute.isOwn(route)
	return route ~= nil and route.to ~= "line"
end

---What the screen rows show: route, position, both ends with name, level and room
function PnHLinkRoute.describe(manager, vehicle, data)
	local route, index, routes = PnHLinkRoute.current(manager, vehicle, data)
	local info = {route = route, index = index, count = #routes}
	if route == nil then
		return info
	end

	local tank = getTankUnit(vehicle, data)
	local spec = vehicle.spec_umbilicalPump
	local fillType

	local function farOf(id)
		local coupling = getCoupling(manager, vehicle, id)
		if coupling ~= nil and coupling.isConnected then
			local far = manager:resolveSourceForCouplingPartner(coupling)
			if far ~= nil and far.vehicle ~= vehicle then
				return far
			end
		end

		return nil
	end

	if route.from == "tank" then
		info.fromName = text("pnhLink_endTank")
		info.fromLevel = vehicle:getFillUnitFillLevel(tank)
		fillType = vehicle:getFillUnitFillType(tank)
	else
		local far = farOf(route.from)
		fillType = far ~= nil and manager:_resolveSourceFillType(far) or nil
		info.fromName = farName(far) or string.format(text("pnhLink_endCoupling"), tostring(route.from))
		info.fromLevel = far ~= nil and PnHLinkRoute.farLevel(far, fillType) or nil
	end

	if route.to == "tank" then
		info.toName = text("pnhLink_endTank")
		info.toLevel = vehicle:getFillUnitFillLevel(tank)
	elseif route.to == "line" then
		local target = spec ~= nil and spec.targetObject or nil
		info.toName = text("pnhLink_endLine")
		if target ~= nil and target.getFillUnitFillLevel ~= nil and spec.targetFillUnitIndex ~= nil then
			info.toName = info.toName .. " (" .. (target.getName ~= nil and target:getName() or "?") .. ")"
			info.toLevel = target:getFillUnitFillLevel(spec.targetFillUnitIndex)
		end
	else
		local far = farOf(route.to)
		info.toName = farName(far) or string.format(text("pnhLink_endCoupling"), tostring(route.to))
		if far ~= nil then
			if far.vehicle ~= nil and far.fillUnitIndex ~= nil and far.vehicle.getFillUnitFillLevel ~= nil then
				info.toLevel = far.vehicle:getFillUnitFillLevel(far.fillUnitIndex)
			elseif fillType ~= nil and fillType ~= FillType.UNKNOWN then
				local free = farFree(manager, vehicle, far, fillType, nil)
				if free ~= nil and free < 100000000 then
					info.toFree = free
				end
			end
		end
	end

	local carried, _
	info.flow, carried, _, info.thickness = PnHLinkRoute.quality(manager, vehicle, route)
	if route.to == "line" and carried > 0 then
		info.reach = 1 - PnHLinkRoute.REACH_LOSS * math.min(carried, 0.8)
	end
	PnHLink.noteChange("route", tostring(vehicle) .. "quality", "%s: route %s source thickness %d %% (shown %d %%), flow %d %%", PnHLink.nameOf(vehicle), route.key,
		math.floor(carried * 100 + 0.5), math.floor(info.thickness * 100 + 0.5), math.floor(info.flow * 100 + 0.5))

	if PnHLinkRoute.isOwn(route) then
		local _, why = PnHLinkRoute.resolve(manager, vehicle, data, route)
		info.why = why
	elseif info.flow <= 0 then
		info.why = text("pnhLink_whyThick")
	end

	return info
end

---Resolves both ends of an own route. Returns a table {fillType, available, free, take, give} or nil, reason
function PnHLinkRoute.resolve(manager, vehicle, data, route, wanted)
	local tank = getTankUnit(vehicle, data)
	local farmId = vehicle.getOwnerFarmId ~= nil and vehicle:getOwnerFarmId() or nil
	local result = {}

	result.flow, result.thickness, result.crust = PnHLinkRoute.quality(manager, vehicle, route)

	if route.from == "tank" then
		result.fillType = vehicle:getFillUnitFillType(tank)
		result.available = vehicle:getFillUnitFillLevel(tank) or 0
		result.take = function(amount, fillType)
			vehicle:addFillUnitFillLevel(farmId, tank, -amount, fillType, ToolType.UNDEFINED, nil)
		end
	else
		local far, why = PnHLinkRoute.getFar(manager, vehicle, route.from)
		if far == nil then
			return nil, why
		end
		-- an inlet-only coupling is never drawn from, as with the pipe mod's own pumps
		if PnHLinkRoute.farDirection(manager, vehicle, route.from) == "DISCHARGE" then
			return nil, text("pnhLink_whyInOnly")
		end

		result.fillType = manager:_resolveSourceFillType(far)
		result.available = PnHLinkRoute.farLevel(far, result.fillType)
		result.take = function(amount, fillType)
			manager:removeFromSource(far, amount, fillType, vehicle)
		end
	end

	if result.fillType == nil or result.fillType == FillType.UNKNOWN or result.available <= 0 then
		return nil, text("pnhLink_whyEmpty")
	end

	if result.flow <= 0 then
		return nil, text("pnhLink_whyThick")
	end

	if route.to == "tank" then
		result.free = vehicle:getFillUnitAllowsFillType(tank, result.fillType) and (vehicle:getFillUnitFreeCapacity(tank) or 0) or 0
		result.give = function(amount, fillType)
			local oldLevel = vehicle:getFillUnitFillLevel(tank)
			vehicle:addFillUnitFillLevel(farmId, tank, amount, fillType, ToolType.UNDEFINED, nil)
			inherit(manager, vehicle, oldLevel, amount, result.thickness, result.crust)
		end
	else
		local far, why = PnHLinkRoute.getFar(manager, vehicle, route.to)
		if far == nil then
			return nil, why
		end
		-- an outlet-only coupling is never pumped into
		if PnHLinkRoute.farDirection(manager, vehicle, route.to) == "FILL" then
			return nil, text("pnhLink_whyOutOnly")
		end

		result.free = farFree(manager, vehicle, far, result.fillType, wanted or 1)
		result.give = function(amount, fillType)
			local target = far.vehicle
			if target ~= nil and far.fillUnitIndex ~= nil and target.getFillUnitFillLevel ~= nil then
				local oldLevel = target:getFillUnitFillLevel(far.fillUnitIndex)
				manager:addToSource(far, amount, fillType, vehicle)
				inherit(manager, target, oldLevel, amount, result.thickness, result.crust)
				return
			end

			-- A store takes its solids and crust from what the delivering machine carries. For the
			-- length of this call the pump carries what it is pumping; its own tank's values come back after.
			local state = PnHLinkRoute.thick and manager:getVehicleState(vehicle) or nil
			if state == nil then
				manager:addToSource(far, amount, fillType, vehicle)
				return
			end

			local keptThickness, keptCrust = state.thickness, state.crust
			state.thickness, state.crust = result.thickness, result.crust
			manager:addToSource(far, amount, fillType, vehicle)
			state.thickness, state.crust = keptThickness, keptCrust
		end
	end

	if result.free <= 0 then
		return nil, text("pnhLink_whyFull")
	end

	return result, nil
end

---Replaces three of the pack's pump functions on this one vehicle; each hands back to the
-- pack unless an own route is chosen
function PnHLinkRoute.attach(vehicle, data)
	if not PnHLinkRoute.usable or data.routePrevious ~= nil then
		return
	end

	local previous = {isPumpAllowed = vehicle.isPumpAllowed, getPumpWarning = vehicle.getPumpWarning, runPump = vehicle.runPump,
		calculateCharacteristics = vehicle.calculateCharacteristics, getPumpLitersPerSecond = vehicle.getPumpLitersPerSecond, doPump = vehicle.doPump}
	if previous.isPumpAllowed == nil or previous.getPumpWarning == nil or previous.runPump == nil or previous.calculateCharacteristics == nil
		or previous.getPumpLitersPerSecond == nil or previous.doPump == nil then
		return
	end

	-- shown to the pack's load and speed maths as "there is something to pump into"
	data.standInTarget = {}

	local function ownRoute(self)
		local manager = PnHLink.getManager()
		if manager == nil then
			return nil, nil
		end

		local route = PnHLinkRoute.current(manager, self, data)
		if PnHLinkRoute.isOwn(route) then
			return route, manager
		end

		return nil, manager
	end

	local replacement = {}

	---The chosen route whoever runs it, and the manager
	local function anyRoute(self)
		local manager = PnHLink.getManager()
		if manager == nil then
			return nil, nil
		end

		return (PnHLinkRoute.current(manager, self, data)), manager
	end

	-- thick slurry is slower on every route, at the pipe mod's own rate
	replacement.getPumpLitersPerSecond = function(self, ...)
		local route, manager = anyRoute(self)
		local rate = previous.getPumpLitersPerSecond(self, ...)
		if route == nil then
			return rate
		end

		-- blocked outlets on the applicator at the end of the hose let less through
		if PnHLinkBlockage ~= nil and route.to == "line" then
			rate = rate * PnHLinkBlockage.pumpFraction(self)
		end

		return rate * PnHLinkRoute.quality(manager, self, route)
	end

	-- route into the umbilical hose: a tanker at the far end that the pipe mod knows inherits
	-- thickness and crust like on any other fill
	replacement.doPump = function(self, from, to, fromFillUnitIndex, toFillUnitIndex, ...)
		local oldLevel = nil
		if to ~= nil and to ~= self and toFillUnitIndex ~= nil and to.getFillUnitFillLevel ~= nil then
			oldLevel = to:getFillUnitFillLevel(toFillUnitIndex)
		end

		-- a hose fitting at the far end of the line hands the litres on to a store or tanker:
		-- it is told what is coming, so thickness and crust go with them
		if to ~= nil and to ~= self and to.phSetIncoming ~= nil then
			local route, manager = anyRoute(self)
			if route ~= nil then
				local _, thickness, crust = PnHLinkRoute.quality(manager, self, route)
				to:phSetIncoming(self, thickness, crust)
			end
		end

		local moved = previous.doPump(self, from, to, fromFillUnitIndex, toFillUnitIndex, ...)

		if oldLevel ~= nil and type(moved) == "number" and moved > 0 then
			local route, manager = anyRoute(self)
			if route ~= nil then
				local _, thickness, crust = PnHLinkRoute.quality(manager, self, route)
				inherit(manager, to, oldLevel, moved, thickness, crust)
			end
		end

		return moved
	end

	replacement.isPumpAllowed = function(self, ...)
		local route, manager = ownRoute(self)
		if route == nil then
			if manager ~= nil then
				local lineRoute = PnHLinkRoute.current(manager, self, data)
				if lineRoute ~= nil and PnHLinkRoute.quality(manager, self, lineRoute) <= 0 then
					PnHLink.noteChange("route", self, "%s: route %s cannot run: too thick", PnHLink.nameOf(self), lineRoute.key)
					return false
				end
			end

			return previous.isPumpAllowed(self, ...)
		end

		if self.getIsPowered ~= nil and not self:getIsPowered() then
			return false
		end

		local ends, why = PnHLinkRoute.resolve(manager, self, data, route)
		PnHLink.noteChange("route", self, "%s: route %s %s", PnHLink.nameOf(self), route.key, ends ~= nil and "can run" or ("cannot run: " .. tostring(why)))

		return ends ~= nil
	end

	replacement.getPumpWarning = function(self, ...)
		local route = ownRoute(self)
		if route == nil then
			return previous.getPumpWarning(self, ...)
		end

		-- the reason is shown in the route line of the help window
		return nil
	end

	-- The pack ramps the pump up, loads the engine and tells the players "pump can be used"
	-- only while it knows a target. On an own route the stand-in is that target, for this call only.
	replacement.calculateCharacteristics = function(self, ...)
		local spec = self.spec_umbilicalPump
		if spec == nil then
			return previous.calculateCharacteristics(self, ...)
		end

		if ownRoute(self) == nil then
			-- into the umbilical hose: thick slurry shortens the reach and wears the hose faster
			local route, manager = anyRoute(self)
			local thickness = 0
			if route ~= nil then
				local _
				_, thickness = PnHLinkRoute.quality(manager, self, route)
			end

			local values = spec.characteristics
			if thickness <= 0 or values == nil or values.maxDistance == nil then
				return previous.calculateCharacteristics(self, ...)
			end

			local hose = self.getUmbilicalHose ~= nil and self:getUmbilicalHose(spec.connectorIndex) or nil
			-- hose.damage is the pack's own running figure (0..1), the one its pump adds to. getDamageAmount()
			-- is what is SHOWN: nothing for the first fifth, then stretched - writing that back threw the
			-- clog away every time it passed one fifth, so a hose never clogged on thick slurry.
			local wearBefore = hose ~= nil and type(hose.damage) == "number" and hose.damage or nil
			local keptDistance = values.maxDistance

			values.maxDistance = keptDistance * (1 - PnHLinkRoute.REACH_LOSS * math.min(thickness, 0.8))
			previous.calculateCharacteristics(self, ...)
			values.maxDistance = keptDistance

			if wearBefore ~= nil and hose.setDamageAmount ~= nil then
				local wearAfter = type(hose.damage) == "number" and hose.damage or wearBefore
				if wearAfter > wearBefore then
					hose:setDamageAmount(wearAfter + (wearAfter - wearBefore) * PnHLinkRoute.WEAR_EXTRA * thickness)
				end
			end

			-- the note counts in tenths; under one tenth there is nothing worth saying
			local tenths = math.floor(thickness * 10) / 10
			if tenths > 0 then
				PnHLink.noteChange("route", tostring(self) .. "thick", "%s: thick slurry in the umbilical hose, reach x %.2f, hose wear x %.1f",
					PnHLink.nameOf(self), 1 - PnHLinkRoute.REACH_LOSS * math.min(tenths, 0.8), 1 + PnHLinkRoute.WEAR_EXTRA * tenths)
			end
			return
		end

		local keptObject, keptUnit = spec.targetObject, spec.targetFillUnitIndex
		spec.targetObject, spec.targetFillUnitIndex = data.standInTarget, 1
		previous.calculateCharacteristics(self, ...)
		spec.targetObject, spec.targetFillUnitIndex = keptObject, keptUnit
	end

	replacement.runPump = function(self, dt, ...)
		local route, manager = ownRoute(self)
		if route == nil then
			return previous.runPump(self, dt, ...)
		end

		local spec = self.spec_umbilicalPump
		local wanted = (self.getPumpLitersPerSecond ~= nil and self:getPumpLitersPerSecond() or 84) * 0.001 * dt
		local ends = PnHLinkRoute.resolve(manager, self, data, route, wanted)

		if ends == nil then
			self:setIsPumpActive(false)
			return
		end

		local amount = math.min(wanted, ends.available, ends.free)
		if amount > 0 then
			ends.take(amount, ends.fillType)
			ends.give(amount, ends.fillType)

			-- The pipe mod shows a store's inlet stream only for movers it knows. Stamp the store coupling this
			-- route pours into (behind a laid pipe chain: the coupling the chain starts from); the pipe mod
			-- shows the stream while the stamp is fresh. A pipe mod without that check just ignores the stamp.
			local outlet = type(route.to) == "number" and getCoupling(manager, self, route.to) or nil
			local inlet = outlet ~= nil and outlet.connectedPartnerCoupling or nil
			if inlet ~= nil and inlet.isChainTerminus and inlet.chain ~= nil and inlet.chain.anchorCoupling ~= nil then
				inlet = inlet.chain.anchorCoupling
			end
			if inlet ~= nil then
				inlet.inflowMarkTime = g_time or 0
			end
		end

		if spec ~= nil and spec.characteristics ~= nil then
			spec.characteristics.hasThroughput = amount > 0
		end
	end

	for name, fn in pairs(replacement) do
		vehicle[name] = fn
	end

	data.routePrevious = previous
	data.routeReplacement = replacement
end

function PnHLinkRoute.detach(vehicle, data)
	if data.routePrevious ~= nil then
		for name, fn in pairs(data.routeReplacement) do
			if vehicle[name] == fn then
				vehicle[name] = data.routePrevious[name]
			end
		end

		data.routePrevious = nil
		data.routeReplacement = nil
	end
end

---The coupling the chosen route draws through, as an id set, or nil. The pack's pump gets the
-- stand-in source for it: it pumps from it on a route into the umbilical hose, and shows its
-- name and level in the pump box on every route.
function PnHLinkRoute.pipeSource(manager, vehicle, data)
	local route = PnHLinkRoute.current(manager, vehicle, data)

	if route ~= nil and route.from ~= "tank" then
		return {[route.from] = true}
	end

	return nil
end

---------------------------------------------------------------------------------------------
-- players joining, savegame
---------------------------------------------------------------------------------------------

function PnHLinkRoute.onWriteStream(previous, vehicle, streamId, connection, ...)
	previous(vehicle, streamId, connection, ...)

	local from, to = PnHLinkRoute.encode(vehicle.pnhLinkRoute)
	if streamWriteBool(streamId, from ~= nil) then
		streamWriteUInt8(streamId, from)
		streamWriteUInt8(streamId, to)
	end
end

function PnHLinkRoute.onReadStream(previous, vehicle, streamId, connection, ...)
	previous(vehicle, streamId, connection, ...)

	if streamReadBool(streamId) then
		local from = streamReadUInt8(streamId)
		local to = streamReadUInt8(streamId)
		vehicle.pnhLinkRoute = PnHLinkRoute.decode(from, to)
	end
end

function PnHLinkRoute.readSaved(directory)
	PnHLinkRoute.saved = {}

	if directory == nil then
		return
	end

	local path = directory .. "/" .. PnHLinkRoute.SAVE_FILE
	if not fileExists(path) then
		return
	end

	local id = loadXMLFile("pnhLinkRoutes", path)
	if id == nil or id == 0 then
		return
	end

	local count = 0
	while true do
		local key = string.format("pnhLinkRoutes.machine(%d)", count)
		if not hasXMLProperty(id, key) then
			break
		end

		local machine = getXMLString(id, key .. "#id")
		local route = getXMLString(id, key .. "#route")
		if machine ~= nil and PnHLinkRoute.encode(route) ~= nil then
			PnHLinkRoute.saved[machine] = route
		end
		count = count + 1
	end

	delete(id)
	PnHLink.note("route", "%d saved route(s) read", count)
end

function PnHLinkRoute.writeSaved(directory)
	if directory == nil then
		return
	end

	local id = createXMLFile("pnhLinkRoutes", directory .. "/" .. PnHLinkRoute.SAVE_FILE, "pnhLinkRoutes")
	if id == nil or id == 0 then
		return
	end

	local count = 0
	local function add(machine, route)
		local key = string.format("pnhLinkRoutes.machine(%d)", count)
		setXMLString(id, key .. "#id", machine)
		setXMLString(id, key .. "#route", route)
		count = count + 1
	end

	for vehicle in pairs(PnHLinkPumpSource.vehicles) do
		local machine = vehicle.getUniqueId ~= nil and vehicle:getUniqueId() or nil
		if machine ~= nil and vehicle.pnhLinkRoute ~= nil then
			add(machine, vehicle.pnhLinkRoute)
		end
	end
	-- routes read from the savegame whose machine has not asked for them yet
	for machine, route in pairs(PnHLinkRoute.saved) do
		add(machine, route)
	end

	saveXMLFile(id)
	delete(id)
	PnHLink.note("route", "%d route(s) saved", count)
end

function PnHLinkRoute.onSaveGame(previous, missionInfo, ...)
	local result = previous(missionInfo, ...)

	if PnHLinkRoute.usable and g_server ~= nil then
		PnHLinkRoute.writeSaved(missionInfo.savegameDirectory)
	end

	return result
end

---------------------------------------------------------------------------------------------
-- key and help text
---------------------------------------------------------------------------------------------

function PnHLinkRoute.refreshText(vehicle, data)
	if data.actionEventId == nil or g_inputBinding == nil then
		return
	end

	local manager = PnHLink.getManager()
	if manager == nil then
		return
	end

	local ok, route, index, routes = pcall(PnHLinkRoute.current, manager, vehicle, data)
	if not ok then
		PnHLink.noteChange("route", "textFailed", "could not read the routes: %s", tostring(route))
		return
	end

	local line

	if route == nil then
		line = text("pnhLink_routeNone")
	else
		line = string.format(text("pnhLink_route"), endName(manager, vehicle, route.from), endName(manager, vehicle, route.to), index, #routes)

		if PnHLinkRoute.isOwn(route) then
			local _, why = PnHLinkRoute.resolve(manager, vehicle, data, route)
			if why ~= nil then
				line = line .. " - " .. why
			end
		end
	end

	if data.actionText ~= line then
		data.actionText = line
		g_inputBinding:setActionEventText(data.actionEventId, line)
	end
end

function PnHLinkRoute.actionNext(vehicle)
	PnHLinkRoute.step(vehicle, 1)
end

function PnHLinkRoute.actionPrevious(vehicle)
	PnHLinkRoute.step(vehicle, -1)
end

---The pack's pump key: when the pump may not start for a reason only this addon knows (valve,
-- nothing to pump, no room, too thick), say so on screen; the pack only knows its own reasons
function PnHLinkRoute.actionEventTogglePump(previous, vehicle, ...)
	local data = PnHLinkPumpSource.vehicles[vehicle]
	local spec = vehicle.spec_umbilicalPump
	local manager = PnHLink.getManager()

	if data ~= nil and spec ~= nil and manager ~= nil and vehicle.isClient and not spec.pumpAllowed and not spec.pumpIsActive then
		local ok, info = pcall(PnHLinkRoute.describe, manager, vehicle, data)

		if ok and info ~= nil and info.why ~= nil then
			g_currentMission:showBlinkingWarning(string.format(text("pnhLink_cannotPump"), info.why), 3000)
			PnHLink.note("route", "%s: pump key pressed, told the player: %s", PnHLink.nameOf(vehicle), info.why)
			return
		end
	end

	return previous(vehicle, ...)
end

---Runs after the pack's pump has registered its own keys
function PnHLinkRoute.onRegisterActionEvents(previous, vehicle, isActiveForInput, isActiveForInputIgnoreSelection, ...)
	previous(vehicle, isActiveForInput, isActiveForInputIgnoreSelection, ...)

	local data = PnHLinkPumpSource.vehicles[vehicle]
	local spec = vehicle.spec_umbilicalPump

	if data == nil or spec == nil or not vehicle.isClient then
		return
	end

	data.actionEventId = nil
	data.actionText = nil

	if isActiveForInputIgnoreSelection and InputAction.PNHLINK_ROUTE_NEXT ~= nil then
		local _, nextId = vehicle:addActionEvent(spec.actionEvents, InputAction.PNHLINK_ROUTE_NEXT, vehicle, PnHLinkRoute.actionNext, false, true, false, true, nil)
		local _, previousId = vehicle:addActionEvent(spec.actionEvents, InputAction.PNHLINK_ROUTE_PREVIOUS, vehicle, PnHLinkRoute.actionPrevious, false, true, false, true, nil)

		if nextId ~= nil then
			g_inputBinding:setActionEventTextVisibility(nextId, true)
			g_inputBinding:setActionEventTextPriority(nextId, GS_PRIO_HIGH)
			data.actionEventId = nextId
		end
		if previousId ~= nil then
			g_inputBinding:setActionEventTextVisibility(previousId, false)
		end

		PnHLink.note("route", "%s: route keys registered (%s)", PnHLink.nameOf(vehicle), tostring(nextId ~= nil))
		PnHLinkRoute.refreshText(vehicle, data)
	end
end

function PnHLinkRoute.update(dt)
	if not PnHLinkRoute.usable then
		return
	end

	PnHLinkRoute.timer = PnHLinkRoute.timer + dt
	if PnHLinkRoute.timer < 400 then
		return
	end
	PnHLinkRoute.timer = 0

	for vehicle, data in pairs(PnHLinkPumpSource.vehicles) do
		if data.actionEventId ~= nil then
			PnHLinkRoute.refreshText(vehicle, data)
		end
	end
end

function PnHLinkRoute.reset()
	PnHLinkRoute.usable = false
	PnHLinkRoute.thick = false
	PnHLinkRoute.saved = {}
end

function PnHLinkRoute.install(managerClass)
	PnHLinkRoute.reset()

	for _, name in ipairs(NEEDED) do
		if type(managerClass[name]) ~= "function" then
			PnHLink.log("pump routes are off: pipe mod function '%s' not found", name)
			return
		end
	end

	for _, name in ipairs({"pnhLink_route", "pnhLink_routeNone", "pnhLink_endTank", "pnhLink_endLine", "pnhLink_endCoupling",
		"pnhLink_whyNoPipe", "pnhLink_whyOwnValve", "pnhLink_whyFarValve", "pnhLink_whyNothing", "pnhLink_whyEmpty", "pnhLink_whyFull", "pnhLink_whyThick", "pnhLink_whyInOnly", "pnhLink_whyOutOnly", "pnhLink_cannotPump"}) do
		PnHLinkRoute.texts[name] = g_i18n:getText(name)
	end

	PnHLinkRoute.thick = true
	for _, name in ipairs(THICK_NEEDED) do
		if type(managerClass[name]) ~= "function" then
			PnHLinkRoute.thick = false
			PnHLink.log("slurry thickness is not applied to the pump routes: pipe mod function '%s' not found", name)
			break
		end
	end

	local packEnv = _G[PnHLink.PACK_MOD]
	local pumpClass = packEnv ~= nil and packEnv.UmbilicalPump or nil

	if pumpClass ~= nil and type(pumpClass.actionEventTogglePump) == "function" then
		-- the pack hands this function to the game each time it registers its keys
		PnHLink.wrap(pumpClass, "actionEventTogglePump", PnHLinkRoute.actionEventTogglePump)
	end

	if pumpClass ~= nil and type(pumpClass.onRegisterActionEvents) == "function" then
		PnHLink.wrap(pumpClass, "onRegisterActionEvents", PnHLinkRoute.onRegisterActionEvents)
	else
		PnHLink.log("pump route keys are off: the pack's pump script was not found")
	end

	-- a joining player gets each machine's route together with the pack's own pump data
	if pumpClass ~= nil and type(pumpClass.onWriteStream) == "function" and type(pumpClass.onReadStream) == "function" then
		PnHLink.wrap(pumpClass, "onWriteStream", PnHLinkRoute.onWriteStream)
		PnHLink.wrap(pumpClass, "onReadStream", PnHLinkRoute.onReadStream)
	end

	if g_server ~= nil then
		local missionInfo = g_currentMission ~= nil and g_currentMission.missionInfo or nil
		PnHLinkRoute.readSaved(missionInfo ~= nil and missionInfo.savegameDirectory or nil)

		if FSCareerMissionInfo ~= nil and type(FSCareerMissionInfo.saveToXMLFile) == "function" then
			PnHLink.wrap(FSCareerMissionInfo, "saveToXMLFile", PnHLinkRoute.onSaveGame)
		else
			PnHLink.log("pump routes are not saved: the game's save function was not found")
		end
	end

	PnHLinkRoute.usable = true
end
