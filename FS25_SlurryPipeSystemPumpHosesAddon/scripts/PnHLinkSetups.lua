--
-- PnHLinkSetups
-- Reads links.xml and hands the setup files of this addon to the pipe mod's manager.
--

PnHLinkSetups = {}

PnHLinkSetups.vehicles = {}
PnHLinkSetups.placeables = {}
PnHLinkSetups.applicators = {}		-- not given to the pipe mod: used by this addon's own blockages

local function readGroup(xmlFile, groupKey, target, readWater)
	local missing = 0
	local i = 0

	while true do
		local key = string.format("%s.item(%d)", groupKey, i)
		if not xmlFile:hasProperty(key) then
			break
		end

		local match = xmlFile:getString(key .. "#match")
		local setup = xmlFile:getString(key .. "#setup")

		if match ~= nil and match ~= "" and setup ~= nil and setup ~= "" then
			local filename = PnHLink.modDirectory .. setup

			if fileExists(filename) then
				local item = {match = match, filename = filename, water = {}}

				-- a tank's own mixer: the switch node, the node the slurry must reach, the mixing speed
				item.mixer = xmlFile:getString(key .. "#mixer")
				item.mixerLevel = xmlFile:getString(key .. "#mixerLevel")
				item.mixerRate = xmlFile:getFloat(key .. "#mixerRate")
				item.mixerSound = xmlFile:getString(key .. "#mixerSound")
				item.mixerSoundTemplate = xmlFile:getString(key .. "#mixerSoundTemplate")

				-- an applicator: how quickly its outlets and its macerator block
				item.chanceScale = xmlFile:getFloat(key .. "#chanceScale")
				item.maceratorClear = xmlFile:getString(key .. "#maceratorClear")
				item.maceratorFeeds = xmlFile:getString(key .. "#maceratorFeeds")

				-- one coupling for two liquids: what may be pushed in and what is drawn out
				item.putIn = xmlFile:getString(key .. "#putIn")
				item.takeOut = xmlFile:getString(key .. "#takeOut")

				-- a separator: which coupling takes slurry in and which sends the liquid out
				item.separatorIn = xmlFile:getInt(key .. "#separatorIn")
				item.separatorOut = xmlFile:getInt(key .. "#separatorOut")
				item.separatorLitersPerHour = xmlFile:getFloat(key .. "#separatorLitersPerHour")

				if readWater then
					item.waterUnit = xmlFile:getInt(key .. "#waterUnit")

					local foldLock = xmlFile:getString(key .. "#foldLock")
					if foldLock ~= nil then
						item.foldLock = {}
						for id in tostring(foldLock):gmatch("%d+") do
							item.foldLock[tonumber(id)] = true
						end
						if next(item.foldLock) == nil then
							item.foldLock = nil
						end
					end

					local waterCoupler = xmlFile:getString(key .. "#waterCoupler")
					if waterCoupler ~= nil then
						item.waterCoupler = {}
						for id in tostring(waterCoupler):gmatch("%d+") do
							item.waterCoupler[tonumber(id)] = true
						end
						if next(item.waterCoupler) == nil then
							item.waterCoupler = nil
						end
					end

					local water = xmlFile:getString(key .. "#water")
					if water ~= nil then
						for index in water:gmatch("%d+") do
							item.water[tonumber(index)] = true
						end
					end
				end

				table.insert(target, item)
			else
				missing = missing + 1
			end
		end

		i = i + 1
	end

	return missing
end

---Reads links.xml. Items without a setup file are counted and skipped.
function PnHLinkSetups.read()
	PnHLinkSetups.vehicles = {}
	PnHLinkSetups.placeables = {}
	PnHLinkSetups.applicators = {}

	local xmlFile = XMLFile.load("pnhLinks", PnHLink.modDirectory .. "links.xml")
	if xmlFile == nil then
		PnHLink.log("links.xml could not be read")
		return
	end

	local missingVehicles = readGroup(xmlFile, "pnhLinks.vehicles", PnHLinkSetups.vehicles, true)
	local missingPlaceables = readGroup(xmlFile, "pnhLinks.placeables", PnHLinkSetups.placeables, false)
	readGroup(xmlFile, "pnhLinks.applicators", PnHLinkSetups.applicators, false)
	xmlFile:delete()

	PnHLink.note("setups", "setups ready: %d vehicle(s), %d building(s); not made yet: %d vehicle(s), %d building(s)",
		#PnHLinkSetups.vehicles, #PnHLinkSetups.placeables, missingVehicles, missingPlaceables)
end

---Adds the setups to a manager object
function PnHLinkSetups.apply(manager)
	if type(manager.vehicleConfigMap) ~= "table" or type(manager.placeableConfigMap) ~= "table" then
		PnHLink.log("the manager has no setup lists, nothing added")
		return false
	end

	for _, item in ipairs(PnHLinkSetups.vehicles) do
		manager.vehicleConfigMap[item.match:lower()] = {
			xmlFilePath = item.filename,
			matchPath = item.match,
			pnhLink = item
		}
	end

	for _, item in ipairs(PnHLinkSetups.placeables) do
		manager.placeableConfigMap[item.match:lower()] = {
			xmlFilePath = item.filename,
			matchPath = item.match,
			pnhLink = item
		}
	end

	-- answers remembered before the setups were added are out of date
	manager._vehicleCfgCache = nil

	PnHLink.note("setups", "added %d vehicle and %d building setup(s)", #PnHLinkSetups.vehicles, #PnHLinkSetups.placeables)

	return true
end
