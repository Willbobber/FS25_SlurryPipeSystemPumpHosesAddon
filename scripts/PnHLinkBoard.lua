--
-- Pumps N' Hoses addon for Slurry Pipe System
--
-- Blocked outlets on screen: the pipe mod's own spreader box is used for the pack's applicators too,
-- so it has the look, the place, the size and the on/off choices the player set for that box.
-- Nothing of the pipe mod is changed on disk: its box is only handed this addon's machine and rows
-- while the player sits in a tractor that pulls one.
--

PnHLinkBoard = {}
PnHLinkBoard.usable = false

local function text(name)
	return g_i18n:getText(name)
end

---The applicator in the player's own train of machines, if any
local function activeMachine()
	for vehicle, state in pairs(PnHLinkBlockage.machines) do
		local root = vehicle.getRootVehicle ~= nil and vehicle:getRootVehicle() or vehicle
		if root ~= nil and root.getIsActiveForInput ~= nil and root:getIsActiveForInput(true) then
			return state
		end
	end

	return nil
end

---What the pipe mod's box reads: one cell per outlet, red when it is blocked or gets no slurry
local function boardEntry(state)
	local board = state.board
	if board == nil then
		board = {vehicle = state.vehicle, blockageEntries = {}, pnhState = state}
		for _, entry in ipairs(state.list) do
			if not entry.isMacerator then
				table.insert(board.blockageEntries, {isMacerator = false, blocked = false, pnhEntry = entry})
			end
		end
		-- cells run left to right like the machine seen from behind: outlet 01 is the left end
		state.board = board
	end
	for _, cell in ipairs(board.blockageEntries) do
		cell.blocked = not PnHLinkBlockage.flows(state, cell.pnhEntry)
	end

	return board
end

function PnHLinkBoard.getActiveSpreader(previous, self, ...)
	local entry = previous(self, ...)
	if entry ~= nil or not PnHLinkBlockage.usable then
		return entry
	end

	local state = activeMachine()

	return state ~= nil and boardEntry(state) or nil
end

function PnHLinkBoard.buildRows(previous, self, controller, blockEntry, ...)
	local state = blockEntry ~= nil and blockEntry.pnhState or nil
	if state == nil then
		return previous(self, controller, blockEntry, ...)
	end

	local rows = {}
	local show = self.fieldVisible or {}
	local manager = PnHLink.getManager()
	local pump = state.vehicle.spec_umbilicalSprayer ~= nil and state.vehicle.spec_umbilicalSprayer.pumpObject or nil
	local data = pump ~= nil and PnHLinkPumpSource.vehicles[pump] or nil

	local crust, thickness = 0, 0
	if manager ~= nil and data ~= nil then
		local _, _, c, shown = PnHLinkRoute.quality(manager, pump, PnHLinkRoute.current(manager, pump, data))
		crust, thickness = c or 0, shown or 0
	end

	if show.crust ~= false then
		table.insert(rows, {l = text("pnhLink_boardCrust"), v = string.format("%d%%", math.floor(crust * 100 + 0.5))})
	end
	if show.thick ~= false then
		table.insert(rows, {l = text("pnhLink_boardThickness"), v = string.format("%d%%", math.floor(thickness * 100 + 0.5))})
	end
	if show.risk ~= false then
		local key = crust >= 0.6 and "pnhLink_boardRiskHigh" or (crust >= 0.3 and "pnhLink_boardRiskMedium" or "pnhLink_boardRiskLow")
		table.insert(rows, {l = text("pnhLink_boardRisk"), v = text(key)})
	end
	if show.pump ~= false and pump ~= nil and pump.getPumpLitersPerSecond ~= nil then
		local running = pump.isPumpActive ~= nil and pump:isPumpActive()
		table.insert(rows, {l = text("pnhLink_boardPump"), v = string.format("%d L/s", running and math.floor((pump:getPumpLitersPerSecond() or 0) + 0.5) or 0)})
	end

	-- no text rows about blockages: the cells say it. The pipe mod's box adds a "blocked" row of
	-- its own after it gets these rows back; this table takes no more rows, so that one is left out too.
	return setmetatable(rows, {__newindex = function() end})
end

function PnHLinkBoard.install()
	local env = PnHLink.getPipeEnv()
	local class = env ~= nil and env.SPSSpreaderHUD or nil

	if type(class) ~= "table" or type(class._getActiveSpreader) ~= "function" or type(class._buildRows) ~= "function" then
		PnHLink.log("blocked outlets are not shown in the pipe mod's spreader box: that box was not found in this version")
		return
	end

	PnHLink.wrap(class, "_getActiveSpreader", PnHLinkBoard.getActiveSpreader)
	PnHLink.wrap(class, "_buildRows", PnHLinkBoard.buildRows)
	PnHLinkBoard.usable = true
	PnHLink.note("blockage", "blocked outlets are shown in the pipe mod's spreader box")
end
