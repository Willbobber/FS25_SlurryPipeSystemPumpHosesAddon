--
-- PnHLinkOneCoupling
-- A building that holds two liquids but has one coupling (the pack's fermenters): what is pushed
-- in through the coupling must be one liquid (the feed), what is drawn out is the other (the product).
-- Named in links.xml: putIn="LIQUIDMANURE" takeOut="DIGESTATE".
--

PnHLinkOneCoupling = {}

PnHLinkOneCoupling.usable = false

local function typeIndex(name)
	if name == nil or g_fillTypeManager == nil then
		return nil
	end

	return g_fillTypeManager:getFillTypeIndexByName(name)
end

local function getItem(manager, building)
	if building == nil or manager.findPlaceableConfigForPlaceable == nil then
		return nil
	end

	local config = manager:findPlaceableConfigForPlaceable(building)
	local item = config ~= nil and config.pnhLink or nil
	if item ~= nil and (item.putIn ~= nil or item.takeOut ~= nil) then
		return item
	end

	return nil
end

function PnHLinkOneCoupling.install(managerClass)
	PnHLinkOneCoupling.usable = false

	for _, name in ipairs({"_restrictSourceToCoupling", "_resolveSourceFillType", "_destAcceptsFillType"}) do
		if type(managerClass[name]) ~= "function" then
			PnHLink.log("one-coupling buildings are off: the pipe mod has no '%s'", name)
			return
		end
	end

	-- the far end of a pipe on such a building: mark which liquid goes which way
	PnHLink.wrap(managerClass, "_restrictSourceToCoupling", function(previous, self, sourceEntry, coupling, ...)
		local result = previous(self, sourceEntry, coupling, ...)

		if result ~= nil and coupling ~= nil and coupling.placeable ~= nil and coupling.fillType == nil then
			local item = getItem(self, coupling.placeable)
			if item ~= nil then
				local marked = {}
				for k, v in pairs(result) do
					marked[k] = v
				end
				marked.pnhPutIn = typeIndex(item.putIn)
				marked.pnhTakeOut = typeIndex(item.takeOut)
				PnHLink.noteChange("oneCoupling", coupling.placeable, "%s: one coupling, in = %s, out = %s", PnHLink.nameOf(coupling.placeable), tostring(item.putIn), tostring(item.takeOut))

				return marked
			end
		end

		return result
	end)

	PnHLink.wrap(managerClass, "_resolveSourceFillType", function(previous, self, sourceEntry, ...)
		if sourceEntry ~= nil and sourceEntry.pnhTakeOut ~= nil and sourceEntry.storage ~= nil then
			local level = sourceEntry.storage:getFillLevel(sourceEntry.pnhTakeOut) or 0

			return level > 0 and sourceEntry.pnhTakeOut or nil
		end

		return previous(self, sourceEntry, ...)
	end)

	PnHLink.wrap(managerClass, "_destAcceptsFillType", function(previous, self, destEntry, fillType, ...)
		if destEntry ~= nil and destEntry.pnhPutIn ~= nil and fillType ~= destEntry.pnhPutIn then
			return false
		end

		return previous(self, destEntry, fillType, ...)
	end)

	PnHLinkOneCoupling.usable = true
end
