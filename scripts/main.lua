--
-- Start and stop of the addon with each savegame.
--

PnHLinkMain = {}

function PnHLinkMain:loadMap()
	PnHLink.active = false
	PnHLinkHoseFitting.setShop(false)    -- only offered while the addon is active

	if not PnHLink.isLoaded(PnHLink.PACK_MOD) then
		PnHLink.log("Pumps N' Hoses pack is not active in this savegame, addon idle")
		return
	end

	local managerClass, reason = PnHLink.getManagerClass()
	if managerClass == nil then
		PnHLink.log("Slurry Pipe System cannot be used (%s), addon idle", tostring(reason))
		return
	end

	PnHLinkSetups.read()

	local manager = PnHLink.getManager()
	if manager ~= nil then
		-- the pipe mod started first: its lists exist, add to them now
		if PnHLinkSetups.apply(manager) and manager.tagSPSStoreItems ~= nil then
			manager:tagSPSStoreItems()
		end
	else
		-- the pipe mod starts after this addon: add right after it has read its own list
		PnHLink.wrap(managerClass, "loadPlaceableConfigs", function(previous, self, ...)
			local result = previous(self, ...)
			PnHLinkSetups.apply(self)

			return result
		end)
	end

	PnHLinkWater.install(managerClass)
	PnHLinkWaterTank.install(managerClass)
	PnHLinkSpill.install(managerClass)
	PnHLinkFoldLock.install(managerClass)
	PnHLinkRoute.install(managerClass)
	PnHLinkPumpSource.install(managerClass)
	PnHLinkPanel.install()
	PnHLinkControls.install(managerClass)
	PnHLinkSeparator.install(managerClass)
	PnHLinkMixer.install(managerClass)
	PnHLinkBlockage.install(managerClass)
	PnHLinkBoard.install()
	PnHLinkStandPipe.install()
	PnHLinkHoseFitting.install(managerClass)
	PnHLinkHoseFitting.setShop(true)

	if addConsoleCommand ~= nil and not PnHLinkMain.hasConsole then
		addConsoleCommand("pnhLinkNotes", "Switches the test notes of the Pumps N' Hoses addon on or off", "consoleNotes", PnHLink)
		PnHLinkMain.hasConsole = true
	end

	PnHLink.active = true
	PnHLink.log("active (addon %s)", tostring(g_modManager:getModByName(PnHLink.modName).version))
end

function PnHLinkMain:update(dt)
	if PnHLink.active then
		PnHLinkWaterTank.update()
		PnHLinkPumpSource.update()
		PnHLinkRoute.update(dt)
		PnHLinkMixer.update(dt)
		PnHLinkBlockage.update(dt)
		PnHLinkStandPipe.update(dt)
		PnHLinkHoseFitting.update(dt)
	end
end

function PnHLinkMain:deleteMap()
	if PnHLinkMain.hasConsole and removeConsoleCommand ~= nil then
		removeConsoleCommand("pnhLinkNotes")
		PnHLinkMain.hasConsole = false
	end
	PnHLink.noteState = {}
	PnHLinkWaterTank.reset()
	PnHLinkFoldLock.reset()
	PnHLinkPumpSource.reset()
	PnHLinkRoute.reset()
	PnHLinkPanel.reset()
	PnHLinkSeparator.reset()
	PnHLinkMixer.reset()
	PnHLinkBlockage.reset()
	PnHLinkStandPipe.reset()
	PnHLinkHoseFitting.reset()
	PnHLink.unwrapAll()
	PnHLink.active = false
end

addModEventListener(PnHLinkMain)
