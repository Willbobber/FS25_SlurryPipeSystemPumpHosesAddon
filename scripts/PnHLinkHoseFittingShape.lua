--
-- PnHLinkHoseFittingShape
-- Vehicle specialization of the hose fitting: hangs the pack's hose end shape on the fitting's connector
-- node as soon as the fitting is loaded (in the shop preview too) and hands it back when the fitting goes.
-- The shape is borrowed from the pack's own shape pool while the game runs; nothing of the pack is shipped.
-- Kept free of the addon's other scripts: specializations are loaded before them.
--

PnHLinkHoseFittingShape = {}

PnHLinkHoseFittingShape.PACK_MOD = "pdlc_pumpsAndHosesPack"
PnHLinkHoseFittingShape.SHAPE_KEY = "connector"

local function getPool()
	local pack = _G[PnHLinkHoseFittingShape.PACK_MOD]
	local main = pack ~= nil and pack.g_pumpsAndHoses or nil
	local pool = main ~= nil and main.umbilicalShapeNodePool or nil

	if pool ~= nil and type(pool.borrowNodeByKeyOrDefault) == "function" then
		return pool
	end

	return nil
end

---Hangs the shape on the fitting (once). Returns true when it is there.
function PnHLinkHoseFittingShape.ensure(vehicle)
	if vehicle.phHoseShape ~= nil then
		return true
	end

	if vehicle.getAttachNode == nil or vehicle.spec_umbilicalHoseConnector == nil then
		return false
	end

	local pool = getPool()
	local node = vehicle:getAttachNode(1)
	if pool == nil or node == nil or node == 0 or not entityExists(node) then
		return false
	end

	local shape = pool:borrowNodeByKeyOrDefault(PnHLinkHoseFittingShape.SHAPE_KEY)
	if shape == nil or shape == 0 or not entityExists(shape) then
		return false
	end

	link(node, shape)
	setTranslation(shape, 0, 0, 0)
	setRotation(shape, 0, 0, 0)
	setVisibility(shape, true)
	vehicle.phHoseShape = shape

	return true
end

---Takes the shape off again and hands it back to the pack's pool
function PnHLinkHoseFittingShape.drop(vehicle)
	local shape = vehicle.phHoseShape
	vehicle.phHoseShape = nil

	if shape ~= nil and shape ~= 0 and entityExists(shape) then
		unlink(shape)

		local pool = getPool()
		if pool ~= nil and type(pool.returnNode) == "function" then
			pool:returnNode(shape)
		else
			delete(shape)
		end
	end
end

function PnHLinkHoseFittingShape.prerequisitesPresent(specializations)
	return true
end

function PnHLinkHoseFittingShape.registerOverwrittenFunctions(vehicleType)
	SpecializationUtil.registerOverwrittenFunction(vehicleType, "spsPlaceEndAt", PnHLinkHoseFittingShape.spsPlaceEndAt)
end

---The fitting's body runs along -Z from its couplerConnectionNode (the pipe mod's own one-body items run along +Z),
---so the fitting is seated the other way round: the node sits on the coupling's in node, the body points out of it.
function PnHLinkHoseFittingShape:spsPlaceEndAt(superFunc, e, target, zSign)
	return superFunc(self, e, target, -(zSign or 1))
end

-- ---------------------------------------------------------------------------------------------
-- The fitting as the far end of a pump's umbilical hose. The pack's pump follows its hose to the
-- object at the other end and fills that object's tank. The fitting has no tank: it answers the
-- pump's tank questions for whatever the pipe coupling it is plugged onto belongs to (a store, a
-- tanker), and hands the litres on through the pipe mod. Liquid only ever goes IN this way.
-- ---------------------------------------------------------------------------------------------

---What is behind the pipe coupling this fitting sits on: far end (the pipe mod's own record), manager, coupling
function PnHLinkHoseFittingShape:phGetFar()
	local manager = PnHLink ~= nil and PnHLink.getManager() or nil
	if manager == nil or self.spsGetEnd == nil or type(manager.resolveSourceForCouplingPartner) ~= "function" then
		return nil, nil, nil
	end

	local coupling = nil
	if type(manager._physWalkChain) == "function" then
		coupling = manager:_physWalkChain(self, 1)
	else
		local own = self:spsGetEnd(1)
		coupling = own ~= nil and own.coupling or nil
	end

	-- nothing plugged, an outlet-only coupling, or its valve shut: nothing to pump into
	if coupling == nil or coupling.flowDirection == "FILL" then
		return nil, manager, coupling
	end
	if type(manager.couplingPartnerValveOpen) == "function" and not manager:couplingPartnerValveOpen(coupling) then
		return nil, manager, coupling
	end

	local owner = nil
	if type(manager._physCouplingOwner) == "function" then
		owner = manager:_physCouplingOwner(coupling)
	end

	-- asked the way the pipe mod asks for "what is on the other side of my coupling"
	local far = manager:resolveSourceForCouplingPartner({isConnected = true, connectedPartnerCoupling = coupling, connectedTarget = owner})

	return far, manager, coupling
end

local function liquidOf(self, fillType)
	if fillType ~= nil and fillType ~= FillType.UNKNOWN then
		self.phLiquid = fillType
	end

	return self.phLiquid or FillType.LIQUIDMANURE
end

local function accepts(self, far, manager, fillType)
	return far ~= nil and type(manager._destAcceptsFillType) == "function" and manager:_destAcceptsFillType(far, fillType, self) == true
end

function PnHLinkHoseFittingShape:getFirstValidFillUnitToFill(fillType, ignoreCapacity)
	local far, manager = self:phGetFar()
	if accepts(self, far, manager, fillType) then
		liquidOf(self, fillType)
		return 1
	end

	return nil
end

function PnHLinkHoseFittingShape:getFillUnitAllowsFillType(fillUnitIndex, fillType)
	local far, manager = self:phGetFar()
	return accepts(self, far, manager, fillType)
end

function PnHLinkHoseFittingShape:getFillUnitFreeCapacity(fillUnitIndex, fillType)
	local far, manager = self:phGetFar()
	if far == nil or PnHLinkRoute == nil or PnHLinkRoute.farFree == nil then
		return 0
	end

	return PnHLinkRoute.farFree(manager, self, far, liquidOf(self, fillType), 1000000) or 0
end

function PnHLinkHoseFittingShape:getFillUnitFillLevel(fillUnitIndex)
	local far = self:phGetFar()
	if far == nil or PnHLinkRoute == nil then
		return 0
	end

	return PnHLinkRoute.farLevel(far, liquidOf(self)) or 0
end

function PnHLinkHoseFittingShape:getFillUnitFillType(fillUnitIndex)
	return liquidOf(self)
end

---The pump at the other end of this fitting's hose tells what it is sending (PnHLinkRoute's pump step)
function PnHLinkHoseFittingShape:phSetIncoming(pump, thickness, crust)
	self.phIncoming = {pump = pump, thickness = thickness or 0, crust = crust or 0}
end

function PnHLinkHoseFittingShape:addFillUnitFillLevel(farmId, fillUnitIndex, delta, fillType, toolType, ...)
	if not self.isServer or delta == nil or delta <= 0 then
		return 0
	end

	local far, manager = self:phGetFar()
	fillType = liquidOf(self, fillType)
	if not accepts(self, far, manager, fillType) or type(manager.addToSource) ~= "function" then
		return 0
	end

	local amount = math.min(delta, PnHLinkRoute.farFree(manager, self, far, fillType, delta) or 0)
	if amount <= 0 then
		return 0
	end

	local incoming = self.phIncoming
	self.phIncoming = nil
	local pump = incoming ~= nil and incoming.pump or self
	local carries = incoming ~= nil and PnHLinkRoute.thick == true

	local target = far.vehicle
	if target ~= nil and far.fillUnitIndex ~= nil and target.getFillUnitFillLevel ~= nil then
		-- a tanker: it blends what arrives into what it holds
		local oldLevel = target:getFillUnitFillLevel(far.fillUnitIndex)
		manager:addToSource(far, amount, fillType, pump)
		if carries and manager:getVehicleState(target) ~= nil then
			manager:applyFillThicknessBlend(target, oldLevel or 0, amount, incoming.thickness)
			manager:applyFillCrustBlend(target, oldLevel or 0, amount, incoming.crust)
		end
	else
		-- a store takes thickness and crust from what the delivering machine carries: for the length
		-- of this call the pump carries what it is pumping, its own values come back after
		local state = carries and manager:getVehicleState(pump) or nil
		if state == nil then
			manager:addToSource(far, amount, fillType, pump)
		else
			local keptThickness, keptCrust = state.thickness, state.crust
			state.thickness, state.crust = incoming.thickness, incoming.crust
			manager:addToSource(far, amount, fillType, pump)
			state.thickness, state.crust = keptThickness, keptCrust
		end
	end

	return amount
end

function PnHLinkHoseFittingShape.registerFunctions(vehicleType)
	for _, name in ipairs({"phGetFar", "phSetIncoming", "getFirstValidFillUnitToFill", "getFillUnitAllowsFillType",
		"getFillUnitFreeCapacity", "getFillUnitFillLevel", "getFillUnitFillType", "addFillUnitFillLevel"}) do
		SpecializationUtil.registerFunction(vehicleType, name, PnHLinkHoseFittingShape[name])
	end
end

function PnHLinkHoseFittingShape.registerEventListeners(vehicleType)
	SpecializationUtil.registerEventListener(vehicleType, "onPostLoad", PnHLinkHoseFittingShape)
	SpecializationUtil.registerEventListener(vehicleType, "onPreDelete", PnHLinkHoseFittingShape)
end

function PnHLinkHoseFittingShape:onPostLoad(savegame)
	PnHLinkHoseFittingShape.ensure(self)
end

function PnHLinkHoseFittingShape:onPreDelete()
	PnHLinkHoseFittingShape.drop(self)
end
