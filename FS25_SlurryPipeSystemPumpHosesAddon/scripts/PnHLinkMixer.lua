--
-- PnHLinkMixer
-- A tank with its own built-in mixer: a switch point outside the tank where a player on foot
-- turns the mixer on and off. While it runs it stirs the tank the way the pipe mod's own
-- mixers do. Named in links.xml: mixer="<switch node>" mixerLevel="<node>" mixerRate="1.0".
--

PnHLinkMixer = {}

PnHLinkMixer.SAVE_FILE = "pnhLinkMixers.xml"
PnHLinkMixer.RANGE = 2.5
PnHLinkMixer.SCAN_TIME = 1000
PnHLinkMixer.SOUND = "tractorPTO"

PnHLinkMixer.usable = false
PnHLinkMixer.mixers = {}		-- building -> state
PnHLinkMixer.saved = {}			-- building id -> true, read from the savegame and not asked for yet
PnHLinkMixer.timer = 0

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

local function findLinked(entry, name)
	if name == nil or entry.linkedNodes == nil then
		return nil
	end
	for _, node in ipairs(entry.linkedNodes) do
		if node ~= nil and node ~= 0 and entityExists(node) then
			local found = findNode(node, name)
			if found ~= nil then
				return found
			end
		end
	end

	return nil
end

-- running sound, a base-game sound template played at the tank's sound node
local function loadSound(state, node, template)
	if node == nil or g_soundManager == nil or loadXMLFileFromMemory == nil or AudioGroup == nil then
		return
	end

	local xml = loadXMLFileFromMemory("pnhLinkMixerSound", string.format('<sounds><running template="%s" volumeScale="0.7"/></sounds>', template or PnHLinkMixer.SOUND))
	if xml == nil or xml == 0 then
		return
	end
	state.sample = g_soundManager:loadSampleFromXML(xml, "sounds", "running", PnHLink.modDirectory, node, 0, AudioGroup.ENVIRONMENT, nil, nil)
	delete(xml)
end

local function refreshSound(state)
	if state.sample == nil then
		return
	end
	if state.isOn and not state.isPlaying then
		g_soundManager:playSample(state.sample)
		state.isPlaying = true
	elseif not state.isOn and state.isPlaying then
		g_soundManager:stopSample(state.sample)
		state.isPlaying = false
	end
end

-- the switch point a player on foot uses ----------------------------------------------------------

local Switch = {}
local Switch_mt = {__index = Switch}

function Switch.new(state)
	return setmetatable({state = state, activateText = ""}, Switch_mt)
end

function Switch:refreshText()
	self.activateText = g_i18n:getText(self.state.isOn and "pnhLink_mixerOff" or "pnhLink_mixerOn")
end

function Switch:getDistance(x, y, z)
	local node = self.state.switchNode
	if node == nil or not entityExists(node) then
		return math.huge
	end
	local sx, sy, sz = getWorldTranslation(node)

	return MathUtil.vector3Length(x - sx, y - sy, z - sz)
end

function Switch:getIsActivatable()
	local player = g_localPlayer
	if player == nil or player.rootNode == nil then
		return false
	end
	if player.getIsInVehicle ~= nil and player:getIsInVehicle() then
		return false
	end

	local building = self.state.building
	local access = g_currentMission.accessHandler
	if access ~= nil and access.canPlayerAccess ~= nil and not access:canPlayerAccess(building, player) then
		return false
	end

	local x, y, z = getWorldTranslation(player.rootNode)
	if self:getDistance(x, y, z) > PnHLinkMixer.RANGE then
		return false
	end

	self:refreshText()

	return true
end

function Switch:run()
	PnHLinkMixer.setState(self.state.building, not self.state.isOn)
	self:refreshText()
end

-- state --------------------------------------------------------------------------------------------

function PnHLinkMixer.isOn(building)
	local state = PnHLinkMixer.mixers[building]

	return state ~= nil and state.isOn == true
end

function PnHLinkMixer.setState(building, isOn, noEventSend)
	local state = PnHLinkMixer.mixers[building]
	if state == nil then
		return
	end

	isOn = isOn == true
	PnHLinkMixerEvent.sendEvent(building, isOn, noEventSend)

	if state.isOn ~= isOn then
		state.isOn = isOn
		state.stamp = nil
		PnHLink.note("mixer", "%s: mixer switched %s", PnHLink.nameOf(building), isOn and "on" or "off")
	end
	refreshSound(state)
end

local function drop(building, state)
	if state.sample ~= nil and g_soundManager ~= nil then
		g_soundManager:deleteSample(state.sample)
		state.sample = nil
	end
	if state.switch ~= nil and g_currentMission ~= nil and g_currentMission.activatableObjectsSystem ~= nil then
		g_currentMission.activatableObjectsSystem:removeActivatable(state.switch)
	end
	PnHLinkMixer.mixers[building] = nil
end

---Looks for tanks with a mixer that the pipe mod has set up since the last look
function PnHLinkMixer.scan(manager)
	local present = {}

	for _, entry in ipairs(manager.registeredPlaceables or {}) do
		local building = entry.placeable
		if building ~= nil then
			present[building] = true

			if PnHLinkMixer.mixers[building] == nil and PnHLinkMixer.skipped[building] == nil then
				local config = manager:findPlaceableConfigForPlaceable(building)
				local item = config ~= nil and config.pnhLink or nil

				if item == nil or item.mixer == nil then
					PnHLinkMixer.skipped[building] = true
				else
					local switchNode = findLinked(entry, item.mixer)
					if switchNode == nil then
						PnHLinkMixer.skipped[building] = true
						PnHLink.log("%s: mixer switch node '%s' is not in the node file, no mixer", PnHLink.nameOf(building), tostring(item.mixer))
					else
						local state = {
							building = building,
							entry = entry,
							switchNode = switchNode,
							levelNode = findLinked(entry, item.mixerLevel),
							rate = item.mixerRate or 1,
							isOn = false
						}
						PnHLinkMixer.mixers[building] = state

						if g_currentMission.activatableObjectsSystem ~= nil and (g_dedicatedServer == nil) then
							state.switch = Switch.new(state)
							state.switch:refreshText()
							loadSound(state, findLinked(entry, item.mixerSound), item.mixerSoundTemplate)
							g_currentMission.activatableObjectsSystem:addActivatable(state.switch)
						end

						if g_server ~= nil then
							local id = building.getUniqueId ~= nil and building:getUniqueId() or nil
							if id ~= nil and PnHLinkMixer.saved[id] then
								PnHLinkMixer.saved[id] = nil
								state.isOn = true
							end
						else
							PnHLinkMixerEvent.ask(building)
						end

						refreshSound(state)
						PnHLink.note("mixer", "%s: mixer switch ready (level node %s, sound %s, rate %.2f, %s)", PnHLink.nameOf(building),
							state.levelNode ~= nil and "found" or "none", state.sample ~= nil and "loaded" or "none", state.rate, state.isOn and "on from the savegame" or "off")
					end
				end
			end
		end
	end

	for building, state in pairs(PnHLinkMixer.mixers) do
		if not present[building] then
			drop(building, state)
		end
	end
end

---Server: stirs the tanks whose mixer is on
function PnHLinkMixer.stir(manager)
	local env = PnHLink.getPipeEnv()
	local util = env ~= nil and env.SlurryNodeUtil or nil

	for building, state in pairs(PnHLinkMixer.mixers) do
		if state.isOn then
			local source = state.entry.sourceEntry
			local reason = nil

			if source == nil then
				reason = "the tank is not known to the pipe mod as a store"
			elseif state.levelNode ~= nil and entityExists(state.levelNode) and util ~= nil and util.getSurfaceWorldY ~= nil then
				local x, y, z = getWorldTranslation(state.levelNode)
				local surface = util.getSurfaceWorldY(source, x, z)
				if surface == nil or surface < y then
					reason = "slurry is below the mixer"
				end
			end

			if reason == nil then
				local hours = manager:consumeGameHours(state, "stamp")
				local before = source.settle or 0
				if hours > 0 then
					manager:applyAgitation(source, hours, state.rate)
				end
				PnHLink.noteChange("mixer", building, "%s: mixing, settled crust %.0f %%", PnHLink.nameOf(building), math.floor((source.settle or before) * 20) * 5)
			else
				manager:releaseGameHours(state, "stamp")
				PnHLink.noteChange("mixer", building, "%s: on but not mixing (%s)", PnHLink.nameOf(building), reason)
			end
		end
	end
end

function PnHLinkMixer.update(dt)
	if not PnHLinkMixer.usable then
		return
	end

	local manager = PnHLink.getManager()
	if manager == nil then
		return
	end

	PnHLinkMixer.timer = PnHLinkMixer.timer - dt
	if PnHLinkMixer.timer <= 0 then
		PnHLinkMixer.timer = PnHLinkMixer.SCAN_TIME
		PnHLinkMixer.scan(manager)
	end

	if g_server ~= nil then
		PnHLinkMixer.stir(manager)
	end
end

-- savegame -----------------------------------------------------------------------------------------

function PnHLinkMixer.readSaved(directory)
	PnHLinkMixer.saved = {}

	if directory == nil then
		return
	end

	local path = directory .. "/" .. PnHLinkMixer.SAVE_FILE
	if not fileExists(path) then
		return
	end

	local id = loadXMLFile("pnhLinkMixers", path)
	if id == nil or id == 0 then
		return
	end

	local count = 0
	while true do
		local key = string.format("pnhLinkMixers.mixer(%d)", count)
		if not hasXMLProperty(id, key) then
			break
		end

		local building = getXMLString(id, key .. "#id")
		if building ~= nil then
			PnHLinkMixer.saved[building] = true
		end
		count = count + 1
	end

	delete(id)
	PnHLink.note("mixer", "%d running mixer(s) read from the savegame", count)
end

function PnHLinkMixer.writeSaved(directory)
	if directory == nil then
		return
	end

	local id = createXMLFile("pnhLinkMixers", directory .. "/" .. PnHLinkMixer.SAVE_FILE, "pnhLinkMixers")
	if id == nil or id == 0 then
		return
	end

	local count = 0
	local function add(building)
		setXMLString(id, string.format("pnhLinkMixers.mixer(%d)#id", count), building)
		count = count + 1
	end

	for building, state in pairs(PnHLinkMixer.mixers) do
		local uniqueId = building.getUniqueId ~= nil and building:getUniqueId() or nil
		if uniqueId ~= nil and state.isOn then
			add(uniqueId)
		end
	end
	for building in pairs(PnHLinkMixer.saved) do
		add(building)
	end

	saveXMLFile(id)
	delete(id)
	PnHLink.note("mixer", "%d running mixer(s) saved", count)
end

function PnHLinkMixer.onSaveGame(previous, missionInfo, ...)
	local result = previous(missionInfo, ...)

	if PnHLinkMixer.usable and g_server ~= nil then
		PnHLinkMixer.writeSaved(missionInfo.savegameDirectory)
	end

	return result
end

-- start and stop -----------------------------------------------------------------------------------

function PnHLinkMixer.reset()
	for building, state in pairs(PnHLinkMixer.mixers) do
		drop(building, state)
	end
	PnHLinkMixer.mixers = {}
	PnHLinkMixer.skipped = setmetatable({}, {__mode = "k"})
	PnHLinkMixer.saved = {}
	PnHLinkMixer.timer = 0
	PnHLinkMixer.usable = false
end

function PnHLinkMixer.install(managerClass)
	PnHLinkMixer.reset()

	for _, name in ipairs({"findPlaceableConfigForPlaceable", "applyAgitation", "consumeGameHours", "releaseGameHours"}) do
		if type(managerClass[name]) ~= "function" then
			PnHLink.log("tank mixers are off: the pipe mod has no '%s'", name)
			return
		end
	end

	PnHLinkMixer.usable = true

	if g_server ~= nil then
		local missionInfo = g_currentMission ~= nil and g_currentMission.missionInfo or nil
		PnHLinkMixer.readSaved(missionInfo ~= nil and missionInfo.savegameDirectory or nil)

		if FSCareerMissionInfo ~= nil and type(FSCareerMissionInfo.saveToXMLFile) == "function" then
			PnHLink.wrap(FSCareerMissionInfo, "saveToXMLFile", PnHLinkMixer.onSaveGame)
		else
			PnHLink.log("tank mixer states are not saved: the game's save function was not found")
		end
	end
end

PnHLinkMixer.skipped = setmetatable({}, {__mode = "k"})
