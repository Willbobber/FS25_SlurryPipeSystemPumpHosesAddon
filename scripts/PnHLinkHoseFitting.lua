--
-- PnHLinkHoseFitting
-- The hose fitting (vehicles/hoseFitting/hoseFitting.xml): a carried, one-ended pipe item of the pipe mod
-- that also carries the pack's hose connector.
--
--   * shop: the item is only offered while the addon is active (pack + pipe mod present)
--   * the pack's hose end shape is hung on the fitting's connector node (borrowed from the pack's own
--     shape pool while the savegame runs, nothing of the pack is shipped)
--   * two fittings joined by the pack's hose (any number of hose pieces) are ONE pipe run for the pipe mod:
--     its chain walk goes on from one fitting into the other, so the couplings at both ends connect and
--     flow, valves and thickness are the pipe mod's own
--
-- The pack syncs and saves which hose sits on which fitting; the link is worked out from that on every
-- machine, so nothing extra is sent or saved here.
--

PnHLinkHoseFitting = {}

PnHLinkHoseFitting.ITEM = "vehicles/hoseFitting/hoseFitting.xml"
PnHLinkHoseFitting.SHAPE_KEY = "connector"
PnHLinkHoseFitting.CHECK_MS = 500
PnHLinkHoseFitting.MAX_HOPS = 8
-- The hose is lay-flat: liquid is pushed through it, never sucked. While a hose joins two fittings the pipe
-- coupling at each end of the run carries the pipe mod's own "liquid goes this way only" marking with this value.
PnHLinkHoseFitting.PUSH_ONLY = "DISCHARGE"
PnHLinkHoseFitting.FLOW_HOLD_MS = 1500

local states = {}    -- fitting vehicle -> {partner = fitting or nil, shape = node or nil}
local timer = 0

local function getPack()
	return _G[PnHLink.PACK_MOD]
end

local function valid(node)
	return node ~= nil and node ~= 0 and entityExists(node)
end

function PnHLinkHoseFitting.isFitting(vehicle)
	if type(vehicle) ~= "table" or vehicle.configFileName == nil then
		return false
	end

	local path = string.lower(tostring(vehicle.configFileName)):gsub("\\", "/")
	local item = string.lower(PnHLinkHoseFitting.ITEM)

	return path:sub(-#item) == item and vehicle.spsGetEnd ~= nil
end

---Shows or hides the fitting in the shop
function PnHLinkHoseFitting.setShop(show)
	if g_storeManager == nil then
		return
	end

	local item = g_storeManager:getItemByXMLFilename(PnHLink.modDirectory .. PnHLinkHoseFitting.ITEM)
	if item ~= nil then
		item.showInStore = show == true
	end
end

---The fitting at the far end of the hose on this fitting, or nil
local function findPartner(fitting)
	if fitting.getUmbilicalHose == nil or fitting.spec_umbilicalHoseConnector == nil then
		return nil
	end

	local hose = fitting:getUmbilicalHose(1)
	if hose == nil or type(hose.searchObject) ~= "function" then
		return nil
	end

	local ok, object = pcall(hose.searchObject, hose, fitting, function(candidate)
		return candidate ~= fitting and PnHLinkHoseFitting.isFitting(candidate)
	end)

	if ok and object ~= nil and object ~= fitting and not object.isDeleted and PnHLinkHoseFitting.isFitting(object) then
		return object
	end

	return nil
end

---The pack's hose end shape on the fitting: the fitting's own specialization hangs it on load
---(PnHLinkHoseFittingShape); tried again here in case the pack's shapes were not ready then
local function ensureShape(fitting, state)
	if PnHLinkHoseFittingShape ~= nil and not PnHLinkHoseFittingShape.ensure(fitting) and not state.shapeNoted then
		state.shapeNoted = true
		PnHLink.note("hoseFitting", "%s: the pack's hose end shape is not there yet", PnHLink.nameOf(fitting))
	end
end

---Takes the push-only marking off the coupling this fitting's side of the run ended on
local function unmark(state)
	if state.marked ~= nil then
		state.marked.flowDirection = state.markedOld
		PnHLink.note("hoseFitting", "coupling %s: no hose behind it any more, both ways again", tostring(state.marked.id))
	end
	state.marked, state.markedOld, state.owner = nil, nil, nil
end

---Marks the pipe coupling at this fitting's end of a hose run as push-only (the pipe mod's own marking, which its
---pumps, tankers and the pack's linked pumps all follow): nothing is drawn through the hose from either end.
local function mark(manager, fitting, state)
	local want = nil
	if state.partner ~= nil then
		want = manager:_physWalkChain(fitting, 1)
		if want ~= nil and want.physPipe == nil then
			want = nil
		end
	end

	if want == state.marked then
		return
	end

	unmark(state)

	if want ~= nil then
		state.marked, state.markedOld = want, want.flowDirection
		if type(manager._physCouplingOwner) == "function" then
			local vehicle, building = manager:_physCouplingOwner(want)
			state.owner = vehicle or building
		end

		if want.flowDirection == "FILL" then
			PnHLink.note("hoseFitting", "coupling %s is an outlet-only coupling, left as it is", tostring(want.id))
		else
			want.flowDirection = PnHLinkHoseFitting.PUSH_ONLY
			PnHLink.note("hoseFitting", "coupling %s: hose behind it, liquid may only be pushed through", tostring(want.id))
		end
	end
end

---The hose swells from the pushing end while liquid moves through the run and stays full after, as with the pack's pumps
local function showFlow(fitting, state)
	local flowing = state.flowAt ~= nil and (g_time or 0) - state.flowAt < PnHLinkHoseFitting.FLOW_HOLD_MS
	if flowing == (state.flowing == true) then
		return
	end
	state.flowing = flowing

	local hose = fitting.getUmbilicalHose ~= nil and fitting:getUmbilicalHose(1) or nil
	if hose == nil or hose.isDeleted then
		return
	end

	if flowing then
		if type(hose.startLiquidFilling) == "function" and type(hose.getConnectorTypeOfObject) == "function" then
			local ok, from = pcall(hose.getConnectorTypeOfObject, hose, fitting, 1)
			if ok and from ~= nil then
				pcall(hose.startLiquidFilling, hose, from)
				PnHLink.note("hoseFitting", "%s: liquid going into the hose", PnHLink.nameOf(fitting))
			end
		end
	elseif type(hose.stopLiquidFilling) == "function" then
		pcall(hose.stopLiquidFilling, hose)
	end
end

---A pump at the other end of this fitting's hose only looks for something to pump into when its hose goes on.
---A fitting plugged onto a coupling after that is offered to the pump here.
local function offerToPump(fitting, state)
	if not fitting.isServer or fitting.phGetFar == nil or fitting.getUmbilicalHose == nil then
		return
	end

	local hose = fitting:getUmbilicalHose(1)
	if hose == nil or hose.isDeleted or type(hose.searchObject) ~= "function" then
		return
	end

	local ok, pump = pcall(hose.searchObject, hose, fitting, function(candidate)
		return candidate ~= fitting and candidate.spec_umbilicalPump ~= nil
	end)
	if not ok or pump == nil or pump.isDeleted or pump.spec_umbilicalPump == nil or pump.setPumpToObject == nil then
		return
	end

	if pump.spec_umbilicalPump.targetObject == nil and fitting:phGetFar() ~= nil then
		pump:setPumpToObject(fitting)
		PnHLink.note("hoseFitting", "%s: offered to %s as the end of its hose (%s)", PnHLink.nameOf(fitting), PnHLink.nameOf(pump),
			pump.spec_umbilicalPump.targetObject == fitting and "taken" or "not taken")
	end
end

local function check(manager, fitting, state)
	ensureShape(fitting, state)

	local partner = findPartner(fitting)
	if partner == nil then
		offerToPump(fitting, state)
	end
	if partner == state.partner then
		mark(manager, fitting, state)
		showFlow(fitting, state)
		return
	end

	-- the old link goes first, while the chain walk still sees it
	if state.partner ~= nil then
		if type(manager._physBreakChainFlow) == "function" and not state.partner.isDeleted then
			manager:_physBreakChainFlow(fitting)
		end
		PnHLink.note("hoseFitting", "%s: hose link gone", PnHLink.nameOf(fitting))

		local other = states[state.partner]
		if other ~= nil and other.partner == fitting then
			other.partner = nil
		end
		state.partner = nil
		state.flowAt = nil
		unmark(state)
	end

	if partner ~= nil then
		state.partner = partner
		states[partner] = states[partner] or {}
		states[partner].partner = fitting

		local linked = false
		if type(manager._physEvaluateChain) == "function" then
			linked = manager:_physEvaluateChain(fitting) == true
		end
		PnHLink.note("hoseFitting", "hose joins two fittings, pipe run %s", linked and "connected" or "not complete yet")
	end

	mark(manager, fitting, state)
end

---A machine has just delivered liquid: when it went out through a coupling with a hose run behind it, that hose shows it
local function onDelivered(manager, target, amount, machine)
	if machine == nil or target == nil or (amount or 0) <= 0 then
		return
	end

	for _, state in pairs(states) do
		if state.owner == machine and state.marked ~= nil and state.partner ~= nil
			and manager:resolveSourceForCouplingPartner(state.marked) == target then
			state.flowAt = g_time or 0
		end
	end
end

function PnHLinkHoseFitting.install(managerClass)
	if type(managerClass._physWalkChain) ~= "function" then
		PnHLink.log("hose fitting: the pipe mod has no pipe chain walk, fittings will not pass liquid")
		return
	end

	-- a walk that ends on a fitting's hose side goes on from the fitting at the other end of the hose
	PnHLink.wrap(managerClass, "_physWalkChain", function(previous, self, pipe, idx)
		local coupling, lastPipe, lastIdx = previous(self, pipe, idx)
		local hops = 0

		while coupling == nil and lastPipe ~= nil and lastIdx == 2 and hops < PnHLinkHoseFitting.MAX_HOPS do
			local state = states[lastPipe]
			local partner = state ~= nil and state.partner or nil

			if partner == nil or partner == pipe or partner.isDeleted or partner.spsGetEnd == nil then
				break
			end

			hops = hops + 1
			coupling, lastPipe, lastIdx = previous(self, partner, 1)
		end

		return coupling, lastPipe, lastIdx
	end)

	-- After a load the pipe mod opens a coupling's valve again once a pipe run is connected on it, and gives up
	-- after a while. A coupling with only a fitting on it (the pump's own hose ends there) never counts as
	-- connected, so its valve stayed shut. Such a valve is opened here, the way the pipe mod opens the others.
	if type(managerClass._physTryRestoreValves) == "function" and type(managerClass._physFindCouplingById) == "function"
		and type(managerClass.applyValveState) == "function" then
		PnHLink.wrap(managerClass, "_physTryRestoreValves", function(previous, self, ...)
			local list = self._physValveRestores
			if type(list) == "table" and g_server ~= nil then
				for _, entry in ipairs(list) do
					if entry.owner ~= nil and not entry.noPipe and not entry.isLane and not entry.isSprayer then
						local coupling = self:_physFindCouplingById(entry.owner, entry.couplingId, entry.isPlaceable, entry.isLane, entry.isSprayer)
						if coupling ~= nil and not coupling.valveOpen and coupling.physPipe ~= nil and PnHLinkHoseFitting.isFitting(coupling.physPipe) then
							self:applyValveState(not entry.isPlaceable and entry.owner or nil, coupling.id, true, coupling)
							PnHLink.note("hoseFitting", "coupling %s: valve open again as saved (fitting on it)", tostring(coupling.id))
						end
					end
				end
			end

			return previous(self, ...)
		end)
	end

	if type(managerClass.addToSource) == "function" and type(managerClass.resolveSourceForCouplingPartner) == "function" then
		PnHLink.wrap(managerClass, "addToSource", function(previous, self, target, amount, fillType, machine, ...)
			onDelivered(self, target, amount, machine)
			return previous(self, target, amount, fillType, machine, ...)
		end)
	end
end

function PnHLinkHoseFitting.update(dt)
	timer = timer + dt
	if timer < PnHLinkHoseFitting.CHECK_MS then
		return
	end
	timer = 0

	local manager = PnHLink.getManager()
	if manager == nil or type(manager.physPipes) ~= "table" then
		return
	end

	for fitting in pairs(states) do
		if fitting.isDeleted or manager.physPipes[fitting] == nil then
			local state = states[fitting]
			if state.partner ~= nil and states[state.partner] ~= nil then
				states[state.partner].partner = nil
			end
			unmark(state)
			states[fitting] = nil
		end
	end

	for pipe in pairs(manager.physPipes) do
		if PnHLinkHoseFitting.isFitting(pipe) and not pipe.isDeleted then
			states[pipe] = states[pipe] or {}
			check(manager, pipe, states[pipe])
		end
	end
end

function PnHLinkHoseFitting.reset()
	for _, state in pairs(states) do
		unmark(state)
	end
	states = {}
	timer = 0
end
