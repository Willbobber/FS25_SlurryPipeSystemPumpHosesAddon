--
-- PnHLinkSpill
-- The pipe mod only lets pressure tankers run out through an open coupling that has nothing
-- on it. The pack's machines are linked as passive vessels, so for them the pipe mod answers
-- "no flow". This adds the missing case: a linked machine that holds something and has an
-- open coupling with nothing connected runs out onto the ground by gravity.
--

PnHLinkSpill = {}

-- vehicle -> true / false (linked by this addon or not)
PnHLinkSpill.linked = setmetatable({}, {__mode = "k"})

-- start of the pipe mod's global names
local PREFIX = "SPS" .. "_"

local function isLinked(manager, vehicle)
	local known = PnHLinkSpill.linked[vehicle]

	if known == nil then
		local config = manager:findVehicleConfigForVehicle(vehicle)
		known = config ~= nil and config.pnhLink ~= nil
		PnHLinkSpill.linked[vehicle] = known
	end

	return known
end

function PnHLinkSpill.resolveCouplingFlow(previous, manager, vehicle, state, pumpRunning, hasContent, ...)
	local direction, scalar = previous(manager, vehicle, state, pumpRunning, hasContent, ...)

	if direction == nil and hasContent == true and vehicle ~= nil and isLinked(manager, vehicle) then
		local env = PnHLink.getPipeEnv()
		local outside = manager:resolveExternalSource(vehicle)
		-- the pipe mod's own values for "emptying" and "onto the ground"
		local emptying = env ~= nil and env[PREFIX .. "DIRECTION_DISCHARGE"] or nil
		local ground = env ~= nil and env[PREFIX .. "SOURCE_TYPE_GROUND_SPILL"] or nil

		if emptying ~= nil and ground ~= nil and outside ~= nil and outside.type == ground then
			local entry = manager:getVehicleEntry(vehicle)
			local gravity = entry ~= nil and entry.pressure ~= nil and entry.pressure.gravityFlowScalar or nil

			if gravity == nil then
				gravity = manager.DEFAULT_GRAVITY_FLOW_SCALAR or 0.5
			end

			if gravity > 0 then
				PnHLink.noteChange("spill", vehicle, "%s: open coupling with nothing on it, running out at %.0f %% of its rate", PnHLink.nameOf(vehicle), gravity * 100)
				return emptying, gravity
			end
		end
	end

	return direction, scalar
end

function PnHLinkSpill.install(managerClass)
	PnHLinkSpill.linked = setmetatable({}, {__mode = "k"})

	for _, name in ipairs({"resolveCouplingFlow", "resolveExternalSource", "getVehicleEntry"}) do
		if type(managerClass[name]) ~= "function" then
			PnHLink.log("open coupling spill is off: pipe mod function '%s' not found", name)
			return
		end
	end

	PnHLink.wrap(managerClass, "resolveCouplingFlow", PnHLinkSpill.resolveCouplingFlow)
end
