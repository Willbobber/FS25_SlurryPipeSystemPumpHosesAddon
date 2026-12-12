--
-- PnHLinkPumpSource
-- The pack's standalone pumps draw from whatever stands in their trigger. With this, a pump
-- also draws from what is connected to one of its pipe couplings, when the player has chosen
-- the route "coupling -> umbilical hose" (PnHLinkRoute): while that coupling is connected,
-- both valves are open and the far end holds something,
-- the pump gets a stand-in source that reads and empties the far end through the pipe mod.
-- The pack's own way of finding a source - anything standing in the pump's trigger, no pipe
-- needed - is switched off for every linked machine: liquid only moves through a pipe.
--

PnHLinkPumpSource = {}

-- vehicle -> {item = , standIn = , far = , previousSet = , replacementSet = }
PnHLinkPumpSource.vehicles = {}
PnHLinkPumpSource.usable = false

local NEEDED = {"getVehicleEntry", "resolveSourceForCouplingPartner", "_resolveSourceFillType", "removeFromSource", "couplingPartnerValveOpen"}

local function farLevel(far, fillType)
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

---What the pack's pump code expects from a loading trigger with a storage behind it
local function createStandIn(pump, data)
	local source = {}

	function source:getFillLevel(fillType)
		return farLevel(data.far, fillType)
	end

	function source:getAllFillLevels()
		local levels = {}
		local manager = PnHLink.getManager()
		local fillType = manager ~= nil and data.far ~= nil and manager:_resolveSourceFillType(data.far) or nil

		if fillType ~= nil then
			levels[fillType] = farLevel(data.far, fillType)
		end

		return levels
	end

	function source:removeFillLevel(fillType, delta)
		local manager = PnHLink.getManager()

		if manager ~= nil and data.far ~= nil and delta ~= nil and delta > 0 then
			manager:removeFromSource(data.far, delta, fillType, pump)
		end

		return 0
	end

	function source:getName()
		local far = data.far
		local object = far ~= nil and (far.vehicle or far.placeable) or nil

		if object ~= nil and object.getName ~= nil then
			return object:getName()
		end

		return ""
	end

	local standIn = {source = source, isDeleted = false, isDeleting = false}

	function standIn:isa(class)
		return LoadTrigger ~= nil and class == LoadTrigger
	end

	return standIn
end

---The far end of the first listed coupling that can deliver right now, plus its fill type.
-- Third value: why nothing can be drawn (for the test notes).
local function findFar(manager, vehicle, entry, ids)
	local why = "no pipe on a pump coupling"

	for _, coupling in ipairs(entry.couplingEntries or {}) do
		if ids[coupling.id] and coupling.isConnected then
			if not coupling.valveOpen then
				why = string.format("coupling %s: its valve is closed", tostring(coupling.id))
			elseif not manager:couplingPartnerValveOpen(coupling.connectedPartnerCoupling) then
				why = string.format("coupling %s: the valve at the far end is closed", tostring(coupling.id))
			else
				local far = manager:resolveSourceForCouplingPartner(coupling)

				if far == nil or far.vehicle == vehicle then
					why = string.format("coupling %s: nothing to draw from at the far end", tostring(coupling.id))
				else
					local fillType = manager:_resolveSourceFillType(far)

					if fillType ~= nil and farLevel(far, fillType) > 0 then
						return far, fillType, nil
					end

					why = string.format("coupling %s: the far end is empty", tostring(coupling.id))
				end
			end
		end
	end

	return nil, nil, why
end

---Only the machine itself and the stand-in may become the pump's source
local function lockSource(vehicle, data)
	local previousSet = vehicle.setPumpFromObject

	local replacementSet = function(self, object, ...)
		if object ~= nil and object ~= self and object ~= data.standIn then
			PnHLink.noteChange("pump", tostring(self) .. "refused" .. tostring(object), "%s: source without a pipe refused (%s)", PnHLink.nameOf(self), PnHLink.nameOf(object))
			return
		end

		return previousSet(self, object, ...)
	end

	vehicle.setPumpFromObject = replacementSet
	data.previousSet = previousSet
	data.replacementSet = replacementSet

	local spec = vehicle.spec_umbilicalPump
	if spec.sourceObject ~= nil and spec.sourceObject ~= vehicle and spec.sourceObject ~= data.standIn then
		previousSet(vehicle, nil, nil)
	end
end

function PnHLinkPumpSource.registerVehicle(previous, manager, vehicle, ...)
	local result = previous(manager, vehicle, ...)

	if vehicle ~= nil and PnHLinkPumpSource.vehicles[vehicle] == nil
		and vehicle.spec_umbilicalPump ~= nil and type(vehicle.setPumpFromObject) == "function" then
		local config = manager:findVehicleConfigForVehicle(vehicle)
		local item = config ~= nil and config.pnhLink or nil

		if item ~= nil then
			local data = {item = item}
			data.standIn = createStandIn(vehicle, data)

			lockSource(vehicle, data)
			PnHLinkPumpSource.vehicles[vehicle] = data
			if PnHLinkRoute ~= nil then
				PnHLinkRoute.attach(vehicle, data)
			end
			PnHLink.note("pump", "%s: pump draws through pipes only, route can be chosen", PnHLink.nameOf(vehicle))
		end
	end

	return result
end

function PnHLinkPumpSource.update()
	if not PnHLinkPumpSource.usable or g_server == nil or next(PnHLinkPumpSource.vehicles) == nil then
		return
	end

	local manager = PnHLink.getManager()
	if manager == nil then
		return
	end

	for vehicle, data in pairs(PnHLinkPumpSource.vehicles) do
		local entry = manager:getVehicleEntry(vehicle)
		local spec = vehicle.spec_umbilicalPump

		if entry == nil or spec == nil then
			PnHLinkPumpSource.vehicles[vehicle] = nil
		elseif data.standIn ~= nil then
			-- the coupling the chosen route draws through, if any
			local ids = PnHLinkRoute ~= nil and PnHLinkRoute.usable and PnHLinkRoute.pipeSource(manager, vehicle, data) or nil
			local far, fillType, why = nil, nil, "chosen route does not draw through a pipe"
			if ids ~= nil then
				far, fillType, why = findFar(manager, vehicle, entry, ids)
			end
			PnHLink.noteChange("pump", vehicle, "%s: %s; pump on: %s", PnHLink.nameOf(vehicle),
				far ~= nil and string.format("can draw %s from %s", tostring(g_fillTypeManager ~= nil and g_fillTypeManager:getFillTypeNameByIndex(fillType) or fillType), PnHLink.nameOf(far.vehicle or far.placeable)) or why,
				tostring(vehicle.isPumpActive ~= nil and vehicle:isPumpActive()))
			local isOurs = spec.sourceObject == data.standIn

			if far ~= nil then
				data.far = far

				if spec.sourceObject == nil or (isOurs and spec.sourceFillUnitIndex ~= fillType) then
					vehicle:setPumpFromObject(data.standIn, fillType, true)
					PnHLink.note("pump", "%s: pump source = pipe coupling (%s)", PnHLink.nameOf(vehicle),
						tostring(g_fillTypeManager ~= nil and g_fillTypeManager:getFillTypeNameByIndex(fillType) or fillType))
				end
			elseif isOurs then
				data.far = nil
				vehicle:setPumpFromObject(nil, nil)
				PnHLink.note("pump", "%s: pump source through the pipe coupling ended", PnHLink.nameOf(vehicle))
			end
		end
	end
end

function PnHLinkPumpSource.reset()
	for vehicle, data in pairs(PnHLinkPumpSource.vehicles) do
		local spec = vehicle.spec_umbilicalPump
		if PnHLinkRoute ~= nil then
			PnHLinkRoute.detach(vehicle, data)
		end
		if data.replacementSet ~= nil and vehicle.setPumpFromObject == data.replacementSet then
			vehicle.setPumpFromObject = data.previousSet
		end
		if spec ~= nil and data.standIn ~= nil and spec.sourceObject == data.standIn and vehicle.setPumpFromObject ~= nil then
			vehicle:setPumpFromObject(nil, nil)
		end
	end

	PnHLinkPumpSource.vehicles = {}
	PnHLinkPumpSource.usable = false
end

function PnHLinkPumpSource.install(managerClass)
	PnHLinkPumpSource.reset()

	for _, name in ipairs(NEEDED) do
		if type(managerClass[name]) ~= "function" then
			PnHLink.log("pump drawing through couplings is off: pipe mod function '%s' not found", name)
			return
		end
	end

	PnHLink.wrap(managerClass, "registerVehicle", PnHLinkPumpSource.registerVehicle)
	PnHLinkPumpSource.usable = true
end
