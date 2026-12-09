--
-- PnHLinkWaterTank
-- The pipe mod works with one tank per vehicle. Some of the pack's machines carry a
-- separate water tank next to the slurry tank. While the coupling named in links.xml
-- (waterCoupler) is connected to something that offers water, the pipe mod is pointed at
-- the water tank (waterUnit); at all other times it sees the slurry tank, which does not
-- take water. So water can only come in through that one coupling.
--

PnHLinkWaterTank = {}

-- vehicle -> {item = links.xml item, slurryUnit = number}
PnHLinkWaterTank.vehicles = {}
PnHLinkWaterTank.usable = false

local NEEDED = {"getVehicleEntry", "resolveSourceForCouplingPartner", "_resolveSourceFillType"}

function PnHLinkWaterTank.registerVehicle(previous, manager, vehicle, ...)
	local result = previous(manager, vehicle, ...)

	if vehicle ~= nil and PnHLinkWaterTank.vehicles[vehicle] == nil and vehicle.spec_fillUnit ~= nil then
		local config = manager:findVehicleConfigForVehicle(vehicle)
		local item = config ~= nil and config.pnhLink or nil

		if item ~= nil and item.waterUnit ~= nil and item.waterCoupler ~= nil then
			local fillUnit = vehicle.spec_fillUnit.fillUnits[item.waterUnit]

			if fillUnit == nil then
				-- bought without a water section
				PnHLink.note("water tank", "%s: no water tank in this configuration (fill unit %d), all couplings slurry only", PnHLink.nameOf(vehicle), item.waterUnit)
			else
				-- the pipe mod fills with this tool type
				if fillUnit.supportedToolTypes ~= nil and ToolType ~= nil and ToolType.TRIGGER ~= nil then
					fillUnit.supportedToolTypes[ToolType.TRIGGER] = true
				end

				PnHLinkWaterTank.vehicles[vehicle] = {item = item}
				local ids = {}
				for id in pairs(item.waterCoupler) do
					table.insert(ids, id)
				end
				table.sort(ids)
				PnHLink.note("water tank", "%s: water tank (fill unit %d) linked to coupling %s", PnHLink.nameOf(vehicle), item.waterUnit, table.concat(ids, " / "))
			end
		end
	end

	return result
end

---True while the water coupling is connected to something that currently offers water
local function isWaterOffered(manager, vehicle, entry, item)
	for _, coupling in ipairs(entry.couplingEntries or {}) do
		if item.waterCoupler[coupling.id] and coupling.isConnected then
			local other = manager:resolveSourceForCouplingPartner(coupling)

			if other ~= nil and other.vehicle ~= vehicle and manager:_resolveSourceFillType(other) == FillType.WATER then
				return true
			end
		end
	end

	return false
end

function PnHLinkWaterTank.update()
	if not PnHLinkWaterTank.usable or g_server == nil or next(PnHLinkWaterTank.vehicles) == nil then
		return
	end

	local manager = PnHLink.getManager()
	if manager == nil then
		return
	end

	for vehicle, data in pairs(PnHLinkWaterTank.vehicles) do
		local entry = manager:getVehicleEntry(vehicle)

		if entry == nil then
			-- sold or removed
			PnHLinkWaterTank.vehicles[vehicle] = nil
		elseif entry.sourceEntry ~= nil then
			local source = entry.sourceEntry

			if data.slurryUnit == nil then
				data.slurryUnit = source.fillUnitIndex
			end

			local wanted = isWaterOffered(manager, vehicle, entry, data.item) and data.item.waterUnit or data.slurryUnit
			PnHLink.noteChange("water tank", vehicle, "%s: pipes point at fill unit %s", PnHLink.nameOf(vehicle), tostring(wanted))
			if source.fillUnitIndex ~= wanted then
				source.fillUnitIndex = wanted
				PnHLink.note("water tank", "%s: pipes now go to fill unit %d (%s)", PnHLink.nameOf(vehicle), wanted,
					wanted == data.item.waterUnit and "water tank" or "slurry tank")
			end
		end
	end
end

function PnHLinkWaterTank.reset()
	PnHLinkWaterTank.vehicles = {}
	PnHLinkWaterTank.usable = false
end

function PnHLinkWaterTank.install(managerClass)
	PnHLinkWaterTank.reset()

	for _, name in ipairs(NEEDED) do
		if type(managerClass[name]) ~= "function" then
			PnHLink.log("water tank linking is off: pipe mod function '%s' not found", name)
			return
		end
	end

	PnHLink.wrap(managerClass, "registerVehicle", PnHLinkWaterTank.registerVehicle)
	PnHLinkWaterTank.usable = true
end
