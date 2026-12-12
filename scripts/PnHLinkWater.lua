--
-- PnHLinkWater
-- The pipe mod lets every fill unit of a vehicle it takes over accept water. On the
-- pack's machines that would reach the slurry, diesel and DEF tanks as well, so the
-- fill units are put back the way the pack made them unless links.xml allows water.
--

PnHLinkWater = {}

local function getItem(manager, vehicle)
	if vehicle == nil or vehicle.spec_fillUnit == nil then
		return nil
	end

	local config = manager:findVehicleConfigForVehicle(vehicle)

	return config ~= nil and config.pnhLink or nil
end

function PnHLinkWater.registerVehicle(previous, manager, vehicle, ...)
	local item = getItem(manager, vehicle)
	if item == nil then
		return previous(manager, vehicle, ...)
	end

	local fillUnits = vehicle.spec_fillUnit.fillUnits
	local hadWater = {}
	for index, fillUnit in ipairs(fillUnits) do
		hadWater[index] = fillUnit.supportedFillTypes ~= nil and fillUnit.supportedFillTypes[FillType.WATER] == true
	end

	local result = previous(manager, vehicle, ...)

	local restored = 0
	for index, fillUnit in ipairs(fillUnits) do
		local supported = fillUnit.supportedFillTypes

		if supported ~= nil and supported[FillType.WATER] and not hadWater[index] and not item.water[index] then
			supported[FillType.WATER] = nil
			restored = restored + 1
		end
	end

	for index, fillUnit in ipairs(fillUnits) do
		PnHLink.note("water", "%s fill unit %d: water %s (pack had it: %s, listed in links.xml: %s)", PnHLink.nameOf(vehicle), index,
			fillUnit.supportedFillTypes ~= nil and fillUnit.supportedFillTypes[FillType.WATER] and "allowed" or "not allowed",
			tostring(hadWater[index]), tostring(item.water[index] == true))
	end

	if restored > 0 then
		PnHLink.note("water", "%s: water kept off %d fill unit(s)", PnHLink.nameOf(vehicle), restored)
	end

	return result
end

function PnHLinkWater.install(managerClass)
	PnHLink.wrap(managerClass, "registerVehicle", PnHLinkWater.registerVehicle)
end
