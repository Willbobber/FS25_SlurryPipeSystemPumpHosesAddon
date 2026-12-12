--
-- PnHLinkStandPipe
-- The stand pipe building: its end piece sits on the wall of the nearest fermenter and a pipe runs
-- from the stand to it.
--
-- The placed piece is the stand on its concrete base. The end piece (node "standPipeEnd") is put on
-- the fermenter wall (its holder node "standPipeEndNode" is moved) at a fixed height above the fermenter's ground, on the nearest of a ring of
-- fixed points around the tank. While the stand is moved in the build menu the end piece jumps to
-- the next point as soon as that one is nearer. If the pipe cannot reach, the end piece is hidden
-- and the spot is refused.
--
-- Nothing of this is saved or sent: every machine works the pose out from where the stand and the
-- fermenters are.
--

PnHLinkStandPipe = {}

-- spacing of the fixed points around a fermenter, in degrees
PnHLinkStandPipe.STEP_DEG = 10
-- the pipe drawn between the two pipe nodes (a hose of the pipe mod) and its length if the pipe mod gives none
PnHLinkStandPipe.HOSE = "MM"
PnHLinkStandPipe.HOSE_LENGTH = 4.1
-- pipe colour by what the stand pipe is for: slurry in = green, digestate out = brown (the pipe mod's own Green and Brown)
PnHLinkStandPipe.COLOR_SLURRY = {0, 0.05, 0}
PnHLinkStandPipe.COLOR_DIGESTATE = {0.1, 0.05, 0}
-- wear and dirt shown on the pipe (0..1), the same values as the stand's own materials
PnHLinkStandPipe.HOSE_WEAR = 0.15
PnHLinkStandPipe.HOSE_DIRT = 0.5
-- how often the placed stand pipes look again for their fermenter, in ms
PnHLinkStandPipe.CHECK_TIME = 1000

-- Fermenters whose own size and reference point do not describe their walls: the rings are given here instead,
-- by the end of the building's file name (lower case). radius in m, centres as {x, z} from the building's origin.
PnHLinkStandPipe.RINGS = {
	-- two tanks side by side with a centre piece between them; the building itself only names one point
	["/planet_fermenter2x20m.xml"] = {radius = 10.1, centres = {{11.87, 0.57}, {-11.82, 0.33}}}
}

PnHLinkStandPipe.states = {}
PnHLinkStandPipe.timer = 0
PnHLinkStandPipe.fermenters = nil
PnHLinkStandPipe.fermentersTime = -1

local function valid(node)
	return node ~= nil and node ~= 0 and entityExists(node)
end

function PnHLinkStandPipe.isStandPipe(placeable)
	if placeable == nil or placeable.configFileName == nil or placeable.customEnvironment ~= PnHLink.modName then
		return false
	end

	local path = string.lower(placeable.configFileName):gsub("\\", "/")

	return string.find(path, "/placeables/standpipe/standpipe", 1, true) ~= nil
end

---The pipe mod's hose drawer, or nil
local function getHoseDrawer()
	local env = PnHLink.getPipeEnv()
	local drawer = env ~= nil and env.g_spsHoseVisual or nil

	if drawer == nil or type(drawer.createHose) ~= "function" or type(drawer.destroyHose) ~= "function" then
		return nil
	end

	if type(drawer.isReady) == "function" and not drawer:isReady() then
		return nil
	end

	return drawer
end

local function getReach()
	local drawer = getHoseDrawer()
	local length = nil

	if drawer ~= nil and type(drawer.variantRestLength) == "function" then
		length = drawer:variantRestLength(PnHLinkStandPipe.HOSE)
	end

	if type(length) ~= "number" or length <= 0 then
		length = PnHLinkStandPipe.HOSE_LENGTH
	end

	return length
end

---All fermenters on the map: {placeable, node, radius}. Kept for one second.
local function getFermenters()
	local now = g_time or 0

	if PnHLinkStandPipe.fermenters ~= nil and math.abs(now - PnHLinkStandPipe.fermentersTime) < 1000 then
		return PnHLinkStandPipe.fermenters
	end

	local list = {}
	local system = g_currentMission ~= nil and g_currentMission.placeableSystem or nil

	if system ~= nil and system.placeables ~= nil then
		for _, placeable in ipairs(system.placeables) do
			if placeable.getFeedingPipeParams ~= nil and valid(placeable.rootNode) then
				local node, size = placeable:getFeedingPipeParams()

				local path = string.lower(tostring(placeable.configFileName)):gsub("\\", "/")
				local rings = nil

				for tail, entry in pairs(PnHLinkStandPipe.RINGS) do
					if path:sub(-#tail) == tail then
						rings = entry
					end
				end

				if rings ~= nil then
					for _, centre in ipairs(rings.centres) do
						table.insert(list, {placeable = placeable, node = placeable.rootNode, radius = rings.radius, x = centre[1], z = centre[2]})
					end
				elseif valid(node) and type(size) == "number" and size > 0 then
					table.insert(list, {placeable = placeable, node = node, radius = size * 0.5, x = 0, z = 0})
				end
			end
		end
	end

	PnHLinkStandPipe.fermenters = list
	PnHLinkStandPipe.fermentersTime = now

	return list
end

local function getState(placeable)
	local state = PnHLinkStandPipe.states[placeable]

	if state == nil then
		local startNode = I3DUtil.indexToObject(placeable.components, "pipeNode01", placeable.i3dMappings)
		local endPiece = I3DUtil.indexToObject(placeable.components, "standPipeEndNode", placeable.i3dMappings)
		local endBody = I3DUtil.indexToObject(placeable.components, "standPipeEnd", placeable.i3dMappings)
		local endNode = I3DUtil.indexToObject(placeable.components, "pipeNode02", placeable.i3dMappings)

		if not valid(startNode) or not valid(endPiece) or not valid(endBody) or not valid(endNode) then
			PnHLink.log("stand pipe '%s': pipe nodes not found, end piece stays where it is", PnHLink.nameOf(placeable))
			state = {broken = true}
		else
			local _, height, _ = getTranslation(endPiece)
			local tilt, _, _ = getRotation(endPiece)

			state = {
				startNode = startNode,
				endPiece = endPiece,
				endBody = endBody,
				endNode = endNode,
				height = height,
				tilt = tilt,
				inPhysics = true,
				shown = true
			}
		end

		PnHLinkStandPipe.states[placeable] = state
	end

	return state
end

local function dropHose(state)
	if state.hose ~= nil then
		local drawer = getHoseDrawer()

		if drawer ~= nil then
			drawer:destroyHose(state.hose)
		end

		state.hose = nil
		state.hoseDirty = nil
	end
end

local function setShown(state, shown, isPreview)
	if state.shown ~= shown then
		state.shown = shown
		setVisibility(state.endPiece, shown)
	end

	if not isPreview then
		if shown and not state.inPhysics then
			addToPhysics(state.endBody)
			state.inPhysics = true
		elseif not shown and state.inPhysics then
			removeFromPhysics(state.endBody)
			state.inPhysics = false
		end
	end
end

---Puts the end piece on the nearest fermenter. Returns true if the pipe reaches one.
function PnHLinkStandPipe.resolve(placeable, isPreview)
	local state = getState(placeable)

	if state.broken then
		return true
	end

	state.fermenter = nil

	if not valid(state.startNode) or not valid(state.endPiece) then
		return false
	end

	local farmId = nil
	if isPreview then
		farmId = g_currentMission:getFarmId()
	elseif placeable.getOwnerFarmId ~= nil then
		farmId = placeable:getOwnerFarmId()
	end

	local sx, sy, sz = getWorldTranslation(state.startNode)
	local reach = getReach()
	local step = math.rad(PnHLinkStandPipe.STEP_DEG)
	local parent = getParent(state.endPiece)

	-- nearest fermenter wall first
	local best, bestDistance = nil, math.huge
	for _, fermenter in ipairs(getFermenters()) do
		local owner = fermenter.placeable.getOwnerFarmId ~= nil and fermenter.placeable:getOwnerFarmId() or nil

		if valid(fermenter.node) and (farmId == nil or owner == nil or owner == farmId) then
			local cx, _, cz = localToWorld(fermenter.node, fermenter.x, 0, fermenter.z)
			local distance = math.abs(MathUtil.vector2Length(sx - cx, sz - cz) - fermenter.radius)

			if distance < bestDistance then
				best, bestDistance = fermenter, distance
			end
		end
	end

	-- the wall is further away than the pipe is long (the end piece itself takes a little of that)
	if best == nil or bestDistance > reach + 0.5 then
		dropHose(state)
		setShown(state, false, isPreview)
		PnHLink.noteChange("standPipe", tostring(placeable), "%s: no fermenter in reach", PnHLink.nameOf(placeable))

		return false
	end

	local cx, _, cz = localToWorld(best.node, best.x, 0, best.z)
	local _, groundY, _ = getWorldTranslation(best.placeable.rootNode)
	local fx, _, fz = localDirectionToWorld(best.node, 0, 0, 1)
	local tankYaw = math.atan2(fx, fz)
	local angle = math.atan2(sx - cx, sz - cz)
	local index = math.floor((angle - tankYaw) / step + 0.5)
	local snapped = tankYaw + index * step
	local dx, dz = math.sin(snapped), math.cos(snapped)

	-- "standPipeEndNode" goes on the wall at its own i3d height above the fermenter's ground, its +Z pointing away from the tank
	local wx, wy, wz = cx + dx * best.radius, groundY + state.height, cz + dz * best.radius
	local px, _, pz = localDirectionToWorld(parent, 0, 0, 1)
	local parentYaw = math.atan2(px, pz)
	local lx, ly, lz = worldToLocal(parent, wx, wy, wz)
	local yaw = snapped - parentYaw
	local key = string.format("%.3f %.3f %.3f %.4f", lx, ly, lz, yaw)

	if state.key ~= key then
		if not isPreview and state.inPhysics then
			removeFromPhysics(state.endBody)
		end

		setTranslation(state.endPiece, lx, ly, lz)
		setRotation(state.endPiece, state.tilt, yaw, 0)

		if not isPreview and state.inPhysics then
			addToPhysics(state.endBody)
		end

		state.key = key
	end

	-- the pipe cannot be pulled past its length
	local ex, ey, ez = getWorldTranslation(state.endNode)
	local length = MathUtil.vector3Length(ex - sx, ey - sy, ez - sz)

	if length > reach then
		dropHose(state)
		setShown(state, false, isPreview)
		PnHLink.noteChange("standPipe", tostring(placeable), "%s: wall point %.2f m away, pipe is %.2f m", PnHLink.nameOf(placeable), length, reach)

		return false
	end

	setShown(state, true, isPreview)

	if state.hose == nil then
		local drawer = getHoseDrawer()

		if drawer ~= nil then
			-- leaves the stand along -Z of pipeNode01, arrives in the end piece along +Z of pipeNode02
			state.hose = drawer:createHose(PnHLinkStandPipe.HOSE, state.startNode, state.endNode, {
				mode = "clone",
				physics = not isPreview,
				startSign = -1,
				endSign = 1,
				color = string.find(string.lower(placeable.configFileName), "digestateout", 1, true) ~= nil and PnHLinkStandPipe.COLOR_DIGESTATE or PnHLinkStandPipe.COLOR_SLURRY
			})
		end
	end

	-- the pipe carries the same wear and dirt as the stand it hangs on
	if state.hose ~= nil and not state.hoseDirty and valid(state.hose.shape) then
		setShaderParameter(state.hose.shape, "scratches_dirt_snow_wetness", PnHLinkStandPipe.HOSE_WEAR, PnHLinkStandPipe.HOSE_DIRT, 0, 0, false)
		state.hoseDirty = true
	end

	PnHLink.noteChange("standPipe", tostring(placeable), "%s: on %s at point %d (%d degree steps), pipe %.2f of %.2f m",
		PnHLink.nameOf(placeable), PnHLink.nameOf(best.placeable), index, PnHLinkStandPipe.STEP_DEG, length, reach)

	state.fermenter = best.placeable

	return true
end

---Server: the stand pipe only passes liquid on. Slurry pumped into a slurry-in stand pipe goes into the
---fermenter it is piped to (so the fermenter shows it); a digestate-out stand pipe takes the fermenter's digestate.
function PnHLinkStandPipe.moveLiquid(placeable, state)
	local fermenter = state.fermenter
	local spec = fermenter ~= nil and fermenter.spec_sandboxPlaceableProductionPoint or nil
	local point = spec ~= nil and spec.productionPoint or nil
	local silo = placeable.spec_silo
	local own = silo ~= nil and silo.storages ~= nil and silo.storages[1] or nil

	if point == nil or point.storage == nil or own == nil then
		return
	end

	if state.isOutlet == nil then
		state.isOutlet = string.find(string.lower(placeable.configFileName), "digestateout", 1, true) ~= nil
	end

	local from, to, fillType = own, point.storage, FillType.LIQUIDMANURE
	if state.isOutlet then
		from, to, fillType = point.storage, own, FillType.DIGESTATE
	end

	local have = from:getFillLevel(fillType) or 0
	local amount = math.min(have, to:getFreeCapacity(fillType) or 0)

	if amount > 0.01 then
		local before = to:getFillLevel(fillType) or 0
		to:setFillLevel(before + amount, fillType)

		local moved = (to:getFillLevel(fillType) or 0) - before
		from:setFillLevel(have - moved, fillType)

		if not state.isOutlet then
			if point.updateDynamicInputs ~= nil then
				point:updateDynamicInputs()
			end
			if point.updateDynamicOutputAmounts ~= nil then
				point:updateDynamicOutputAmounts()
			end
		end

		PnHLink.note("standPipe", "%s: %.0f l %s %s", PnHLink.nameOf(placeable), moved,
			state.isOutlet and "taken from" or "passed into", PnHLink.nameOf(fermenter))
	end
end

function PnHLinkStandPipe.forget(placeable)
	local state = PnHLinkStandPipe.states[placeable]

	if state ~= nil then
		if not state.broken then
			dropHose(state)
		end

		PnHLinkStandPipe.states[placeable] = nil
	end
end

function PnHLinkStandPipe.install()
	-- the build menu brushes are read by the game after the mod scripts, so this runs from loadMap
	if ConstructionBrushPlaceable == nil or ConstructionBrushPlaceable.verifyPlacement == nil then
		PnHLink.log("stand pipe: build menu check not found, the stand pipe can be placed anywhere")
	else
		PnHLink.wrap(ConstructionBrushPlaceable, "verifyPlacement", function(previous, brush, x, y, z, rotY)
			local err, message = previous(brush, x, y, z, rotY)
			local placeable = brush.placeable

			if placeable ~= nil and PnHLinkStandPipe.isStandPipe(placeable) then
				local state = getState(placeable)
				state.isPreview = true

				if not PnHLinkStandPipe.resolve(placeable, true) and err == nil then
					return ConstructionBrushPlaceable.ERROR.CANNOT_BE_PLACED_HERE, g_i18n:getText("pnhLink_standPipeNoFermenter")
				end
			end

			return err, message
		end)
	end

	if Placeable == nil or Placeable.finalizePlacement == nil or Placeable.delete == nil then
		PnHLink.log("stand pipe: building functions not found, the end piece stays where it is")

		return
	end

	PnHLink.wrap(Placeable, "finalizePlacement", function(previous, placeable, ...)
		local result = previous(placeable, ...)

		if PnHLinkStandPipe.isStandPipe(placeable) then
			getState(placeable).isPreview = false
			PnHLinkStandPipe.resolve(placeable, false)
		end

		return result
	end)

	PnHLink.wrap(Placeable, "delete", function(previous, placeable, ...)
		if PnHLinkStandPipe.states[placeable] ~= nil then
			PnHLinkStandPipe.forget(placeable)
		end

		PnHLinkStandPipe.fermentersTime = -1

		return previous(placeable, ...)
	end)

	-- stand pipes that are already on the map
	local system = g_currentMission ~= nil and g_currentMission.placeableSystem or nil
	if system ~= nil and system.placeables ~= nil then
		for _, placeable in ipairs(system.placeables) do
			if PnHLinkStandPipe.isStandPipe(placeable) then
				getState(placeable).isPreview = false
				PnHLinkStandPipe.resolve(placeable, false)
			end
		end
	end
end

---Placed stand pipes look again now and then: a fermenter may load after them, or be sold
function PnHLinkStandPipe.update(dt)
	PnHLinkStandPipe.timer = PnHLinkStandPipe.timer + dt

	if PnHLinkStandPipe.timer < PnHLinkStandPipe.CHECK_TIME then
		return
	end

	PnHLinkStandPipe.timer = 0

	for placeable, state in pairs(PnHLinkStandPipe.states) do
		if state.isPreview == false and not state.broken then
			if PnHLinkStandPipe.resolve(placeable, false) and g_currentMission:getIsServer() then
				PnHLinkStandPipe.moveLiquid(placeable, state)
			end
		end
	end
end

function PnHLinkStandPipe.reset()
	for _, state in pairs(PnHLinkStandPipe.states) do
		if not state.broken then
			dropHose(state)
		end
	end

	PnHLinkStandPipe.states = {}
	PnHLinkStandPipe.fermenters = nil
	PnHLinkStandPipe.fermentersTime = -1
	PnHLinkStandPipe.timer = 0
end
