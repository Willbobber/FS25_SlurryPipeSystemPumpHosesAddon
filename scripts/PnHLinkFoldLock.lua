--
-- PnHLinkFoldLock
-- Some couplings sit on parts that swing when the machine is folded or unfolded. While a
-- pipe is on one of the couplings listed in links.xml (foldLock), folding is refused with
-- a warning; take the pipes off first.
--

PnHLinkFoldLock = {}

-- list of {vehicle = , previous = , replacement = }
PnHLinkFoldLock.locked = {}
PnHLinkFoldLock.usable = false

---True while one of the listed couplings has a pipe on it
local function hasPipe(vehicle, ids)
	local manager = PnHLink.getManager()
	local entry = manager ~= nil and manager:getVehicleEntry(vehicle) or nil

	if entry ~= nil then
		for _, coupling in ipairs(entry.couplingEntries or {}) do
			if ids[coupling.id] and (coupling.isConnected or coupling.physPipe ~= nil) then
				return true
			end
		end
	end

	return false
end

function PnHLinkFoldLock.registerVehicle(previous, manager, vehicle, ...)
	local result = previous(manager, vehicle, ...)

	if vehicle ~= nil and vehicle.spec_foldable ~= nil and type(vehicle.getIsFoldAllowed) == "function" then
		for _, data in ipairs(PnHLinkFoldLock.locked) do
			if data.vehicle == vehicle then
				return result
			end
		end

		local config = manager:findVehicleConfigForVehicle(vehicle)
		local item = config ~= nil and config.pnhLink or nil

		if item ~= nil and item.foldLock ~= nil then
			local ids = item.foldLock
			local previousAllowed = vehicle.getIsFoldAllowed

			local replacement = function(self, ...)
				if hasPipe(self, ids) then
					PnHLink.noteChange("fold", self, "%s: folding refused, pipe on a swinging coupling", PnHLink.nameOf(self))
					return false, PnHLinkFoldLock.warning
				end

				PnHLink.noteChange("fold", self, "%s: folding left to the pack", PnHLink.nameOf(self))
				return previousAllowed(self, ...)
			end

			vehicle.getIsFoldAllowed = replacement
			table.insert(PnHLinkFoldLock.locked, {vehicle = vehicle, previous = previousAllowed, replacement = replacement})
			PnHLink.note("fold", "%s: folding is held while a pipe is on a swinging coupling", PnHLink.nameOf(vehicle))
		end
	end

	return result
end

function PnHLinkFoldLock.reset()
	for _, data in ipairs(PnHLinkFoldLock.locked) do
		if data.vehicle.getIsFoldAllowed == data.replacement then
			data.vehicle.getIsFoldAllowed = data.previous
		end
	end

	PnHLinkFoldLock.locked = {}
	PnHLinkFoldLock.usable = false
end

function PnHLinkFoldLock.install(managerClass)
	PnHLinkFoldLock.reset()

	if type(managerClass.getVehicleEntry) ~= "function" then
		PnHLink.log("fold holding is off: pipe mod function 'getVehicleEntry' not found")
		return
	end

	PnHLinkFoldLock.warning = g_i18n:getText("pnhLink_removePipesFirst")
	PnHLink.wrap(managerClass, "registerVehicle", PnHLinkFoldLock.registerVehicle)
	PnHLinkFoldLock.usable = true
end
