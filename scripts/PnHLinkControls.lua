--
-- PnHLinkControls
-- A linked machine that has the pack's pump keeps the pack's own controls: the pipe mod's cab
-- keys (pump on/off, pump direction, spreader valve) are not added to it, and the pipe mod
-- does not take over its on/off switch. The pipe mod has one question it asks before doing
-- either ("is this machine one I leave the switching to itself?"); for these machines the
-- answer is yes.
--
-- A machine with the pack's hose cleaner (compressor) uses its on/off switch for the compressor.
-- The pack's pump trailers are built on the slurry tanker type, so the pipe mod counts them as
-- tankers with a spreader - and for those it only lets the machine be on while its own pump key
-- is on, switching it off again otherwise. Its pump key is not on these machines, so the
-- compressor could never be started. For a linked machine with a compressor the pipe mod's
-- question "has this a spreader?" is answered no, and the switch is the machine's own again.
-- With the switch free, the pipe mod would read "switched on" as "its pump runs" and start
-- filling the machine's tank through an open coupling whenever the compressor is on. Its second
-- question "has this its own power, pump state kept by me?" is therefore answered yes: the pipe
-- mod then goes by its own pump state, which is never on for these machines.
--

PnHLinkControls = {}

function PnHLinkControls.leaveSwitching(previous, manager, vehicle, ...)
	if vehicle ~= nil and PnHLinkPumpSource.vehicles[vehicle] ~= nil then
		PnHLink.noteChange("controls", vehicle, "%s: keeps the pack's own keys and on/off switch", PnHLink.nameOf(vehicle))
		return true
	end

	return previous(manager, vehicle, ...)
end

function PnHLinkControls.noSpreader(previous, manager, vehicle, ...)
	if vehicle ~= nil and vehicle.spec_umbilicalCleaner ~= nil and PnHLinkPumpSource.vehicles[vehicle] ~= nil then
		PnHLink.noteChange("controls", tostring(vehicle) .. "cleaner", "%s: on/off switch left to its compressor", PnHLink.nameOf(vehicle))
		return false
	end

	return previous(manager, vehicle, ...)
end

function PnHLinkControls.ownPumpState(previous, manager, vehicle, ...)
	if vehicle ~= nil and vehicle.spec_umbilicalCleaner ~= nil and PnHLinkPumpSource.vehicles[vehicle] ~= nil then
		return true
	end

	return previous(manager, vehicle, ...)
end

function PnHLinkControls.install(managerClass)
	if type(managerClass.isVehicleSelfPowered) == "function" then
		PnHLink.wrap(managerClass, "isVehicleSelfPowered", PnHLinkControls.ownPumpState)
	else
		PnHLink.log("a running compressor may start the pipe mod's pump on the pack's pump trailers: its power check was not found")
	end

	if type(managerClass.vehicleHasSpreader) == "function" then
		PnHLink.wrap(managerClass, "vehicleHasSpreader", PnHLinkControls.noSpreader)
	else
		PnHLink.log("compressors on the pack's pump trailers may not start: the pipe mod's spreader check was not found")
	end


	if type(managerClass.isVehicleAgitatorOnly) == "function" then
		PnHLink.wrap(managerClass, "isVehicleAgitatorOnly", PnHLinkControls.leaveSwitching)
	else
		PnHLink.log("the pipe mod's cab keys stay on the pack's machines: its check for them was not found")
	end
end
