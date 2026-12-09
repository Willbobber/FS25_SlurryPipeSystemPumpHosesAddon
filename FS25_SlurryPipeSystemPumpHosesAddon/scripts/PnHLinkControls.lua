--
-- PnHLinkControls
-- A linked machine that has the pack's pump keeps the pack's own controls: the pipe mod's cab
-- keys (pump on/off, pump direction, spreader valve) are not added to it, and the pipe mod
-- does not take over its on/off switch. The pipe mod has one question it asks before doing
-- either ("is this machine one I leave the switching to itself?"); for these machines the
-- answer is yes.
--

PnHLinkControls = {}

function PnHLinkControls.leaveSwitching(previous, manager, vehicle, ...)
	if vehicle ~= nil and PnHLinkPumpSource.vehicles[vehicle] ~= nil then
		PnHLink.noteChange("controls", vehicle, "%s: keeps the pack's own keys and on/off switch", PnHLink.nameOf(vehicle))
		return true
	end

	return previous(manager, vehicle, ...)
end

function PnHLinkControls.install(managerClass)
	if type(managerClass.isVehicleAgitatorOnly) == "function" then
		PnHLink.wrap(managerClass, "isVehicleAgitatorOnly", PnHLinkControls.leaveSwitching)
	else
		PnHLink.log("the pipe mod's cab keys stay on the pack's machines: its check for them was not found")
	end
end
