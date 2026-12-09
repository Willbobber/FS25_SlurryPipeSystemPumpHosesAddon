--
-- PnHLink
-- Shared helpers: finding the two mods, logging, and reversible function wrapping.
--

PnHLink = {}

PnHLink.modName = g_currentModName
PnHLink.modDirectory = g_currentModDirectory

PnHLink.PIPE_MOD = "FS25_SlurryPipeSystem"
PnHLink.PACK_MOD = "pdlc_pumpsAndHosesPack"

-- everything the addon calls or wraps on the pipe mod's manager class
PnHLink.NEEDED = {
	"loadVehicleConfigs",
	"loadPlaceableConfigs",
	"findVehicleConfigForVehicle",
	"findPlaceableConfigForPlaceable",
	"registerVehicle",
	"registerPlaceable"
}

PnHLink.wrapped = {}
PnHLink.active = false

-- Test notes in the log: off unless the console command "pnhLinkNotes" switches
-- them on while a savegame runs. Without them the log only gets the start line
-- and lines about something that is missing or wrong.
PnHLink.notes = false
PnHLink.noteState = {}

function PnHLink.log(text, ...)
	print("[PnH-Link] " .. string.format(text, ...))
end

---A test note, written only while notes are on
function PnHLink.note(part, text, ...)
	if PnHLink.notes then
		print(string.format("[PnH-Link] note %s: ", part) .. string.format(text, ...))
	end
end

---A test note about something that has a state: written only when the text for that key changes
function PnHLink.noteChange(part, key, text, ...)
	if PnHLink.notes then
		local line = string.format(text, ...)
		local id = part .. "|" .. tostring(key)

		if PnHLink.noteState[id] ~= line then
			PnHLink.noteState[id] = line
			print(string.format("[PnH-Link] note %s: %s", part, line))
		end
	end
end

function PnHLink.consoleNotes()
	PnHLink.notes = not PnHLink.notes
	PnHLink.noteState = {}

	return "[PnH-Link] test notes " .. (PnHLink.notes and "on" or "off")
end

---Short name of a vehicle or building for the log
function PnHLink.nameOf(object)
	if object == nil then
		return "nothing"
	end

	if type(object) ~= "table" then
		return tostring(object)
	end

	if object.configFileName ~= nil then
		return tostring(object.configFileName):match("([^/]+)%.xml$") or tostring(object.configFileName)
	end

	-- not a vehicle or building (a trigger, a stand-in ...): say what kind of thing it is
	local kind = nil
	if ClassUtil ~= nil and ClassUtil.getClassNameByObject ~= nil then
		kind = ClassUtil.getClassNameByObject(object)
	end

	local name = nil
	if type(object.getName) == "function" then
		local ok, result = pcall(object.getName, object)
		if ok and result ~= nil then
			name = tostring(result)
		end
	end

	if kind ~= nil and name ~= nil then
		return kind .. " '" .. name .. "'"
	end

	return kind or name or "unnamed object"
end

function PnHLink.isLoaded(name)
	return g_modIsLoaded ~= nil and g_modIsLoaded[name] == true
end

---The pipe mod's script environment, or nil
function PnHLink.getPipeEnv()
	if not PnHLink.isLoaded(PnHLink.PIPE_MOD) then
		return nil
	end

	return _G[PnHLink.PIPE_MOD]
end

---The pipe mod's manager class, or nil plus the reason
function PnHLink.getManagerClass()
	local env = PnHLink.getPipeEnv()
	if env == nil then
		return nil, "mod not loaded"
	end

	local class = env.SlurryPipeManager
	if type(class) ~= "table" then
		return nil, "manager class not found"
	end

	for _, name in ipairs(PnHLink.NEEDED) do
		if type(class[name]) ~= "function" then
			return nil, "manager function '" .. name .. "' not found"
		end
	end

	return class
end

---The live manager object of the running savegame, or nil if it is not created yet
function PnHLink.getManager()
	local env = PnHLink.getPipeEnv()

	return env ~= nil and env.g_slurryPipeManager or nil
end

---Replaces owner[name] with a function that receives the previous function as first argument
function PnHLink.wrap(owner, name, replacement)
	local previous = owner[name]
	local wrapper = function(...)
		return replacement(previous, ...)
	end

	owner[name] = wrapper
	table.insert(PnHLink.wrapped, {owner = owner, name = name, previous = previous, wrapper = wrapper})
end

---Puts every wrapped function back, newest first
function PnHLink.unwrapAll()
	for i = #PnHLink.wrapped, 1, -1 do
		local w = PnHLink.wrapped[i]

		if w.owner[w.name] == w.wrapper then
			w.owner[w.name] = w.previous
		else
			PnHLink.log("'%s' was wrapped again by something else, left as it is", w.name)
		end
	end

	PnHLink.wrapped = {}
end
