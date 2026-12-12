--
-- PnHLinkPanel
-- Adds four rows under the pack's pump box on screen: the chosen route, where the pump takes
-- from, where it sends to, and how thick the slurry is. Drawn with the game's own box and text functions.
--

PnHLinkPanel = {}

PnHLinkPanel.usable = false
PnHLinkPanel.texts = {}

local function getData(hud)
	local vehicle = hud.validVehicle

	if vehicle ~= nil then
		return vehicle, PnHLinkPumpSource.vehicles[vehicle]
	end

	return nil, nil
end

local function getSizes()
	local uiScale = g_gameSettings:getValue(GameSettings.SETTING.UI_SCALE)

	if PnHLinkPanel.sizes == nil or PnHLinkPanel.sizes.uiScale ~= uiScale then
		local sizes = {uiScale = uiScale}
		local _

		_, sizes.height = getNormalizedScreenValues(0, 100 * uiScale)
		_, sizes.row1 = getNormalizedScreenValues(0, 82 * uiScale)
		_, sizes.row2 = getNormalizedScreenValues(0, 58 * uiScale)
		_, sizes.row3 = getNormalizedScreenValues(0, 34 * uiScale)
		_, sizes.row4 = getNormalizedScreenValues(0, 10 * uiScale)
		_, sizes.line1 = getNormalizedScreenValues(0, 72 * uiScale)
		_, sizes.line2 = getNormalizedScreenValues(0, 48 * uiScale)
		_, sizes.line3 = getNormalizedScreenValues(0, 24 * uiScale)
		_, sizes.extra = getNormalizedScreenValues(0, 24 * uiScale)
		PnHLinkPanel.sizes = sizes
	end

	return PnHLinkPanel.sizes
end

local function row(posX, posY, width, spacing, textSize, label, value)
	local labelWidth = math.max(width - getTextWidth(textSize, value) - spacing, 0)

	setTextAlignment(RenderText.ALIGN_LEFT)
	renderText(posX, posY, textSize, Utils.limitTextToWidth(label, textSize, labelWidth, false, "..."))
	setTextAlignment(RenderText.ALIGN_RIGHT)
	renderText(posX + width, posY, textSize, value)
end

local function volume(value)
	if value == nil then
		return "-"
	end

	return g_i18n:formatVolume(value, 0)
end

function PnHLinkPanel.getHeight(previous, hud, ...)
	local height = previous(hud, ...)

	if PnHLinkPanel.usable and height > 0 then
		local _, data = getData(hud)
		if data ~= nil then
			height = height + getSizes().height
			if PnHLinkBlockage.pumpSummary(hud.validVehicle) ~= nil then
				height = height + getSizes().extra
			end
		end
	end

	return height
end

function PnHLinkPanel.draw(previous, hud, inputHelpDisplay, posX, posY, ...)
	local bottom = previous(hud, inputHelpDisplay, posX, posY, ...)

	if not PnHLinkPanel.usable or bottom == posY then
		return bottom
	end

	local vehicle, data = getData(hud)
	local manager = PnHLink.getManager()
	if data == nil or manager == nil then
		return bottom
	end

	local ok, info = pcall(PnHLinkRoute.describe, manager, vehicle, data)
	if not ok or info == nil then
		PnHLink.noteChange("panel", "failed", "could not read the route: %s", tostring(info))
		return bottom
	end

	local sizes = getSizes()

	if PnHLinkPanel.background == nil then
		PnHLinkPanel.background = g_overlayManager:createOverlay("gui.shortcutBox2", 0, 0, 0, 0)
		PnHLinkPanel.background:setColor(unpack(HUD.COLOR.BACKGROUND))
		PnHLinkPanel.separator = g_overlayManager:createOverlay(g_plainColorSliceId, 0, 0, 0, 0)
		PnHLinkPanel.separator:setColor(1, 1, 1, 0.25)
	end

	-- one more row when an applicator with outlet nodes hangs on this pump
	local open, outlets, macerator = PnHLinkBlockage.pumpSummary(vehicle)
	local extra = open ~= nil and sizes.extra or 0

	local width = hud.background.width
	local y = bottom - sizes.height - extra
	local x = posX + hud.textOffsetX

	PnHLinkPanel.background:setDimension(width, sizes.height + extra)
	PnHLinkPanel.background:setPosition(posX, y)
	PnHLinkPanel.background:render()

	local texts = PnHLinkPanel.texts
	setTextColor(1, 1, 1, 1)
	setTextBold(false)
	if open ~= nil then
		PnHLinkPanel.separator:setDimension(width, g_pixelSizeY)
		PnHLinkPanel.separator:setPosition(posX, y + extra)
		PnHLinkPanel.separator:render()
		row(x, y + sizes.row4, hud.contentWidth, hud.labelValueSpacing, hud.textSize,
			macerator and texts.maceratorBlocked or texts.outlets, string.format("%d / %d", open, outlets))
		y = y + extra
	end
	PnHLinkPanel.separator:setDimension(width, g_pixelSizeY)
	PnHLinkPanel.separator:setPosition(posX, y + sizes.line1)
	PnHLinkPanel.separator:render()
	PnHLinkPanel.separator:setPosition(posX, y + sizes.line2)
	PnHLinkPanel.separator:render()
	PnHLinkPanel.separator:setPosition(posX, y + sizes.line3)
	PnHLinkPanel.separator:render()

	if info.route == nil then
		row(x, y + sizes.row1, hud.contentWidth, hud.labelValueSpacing, hud.textSize, texts.route, texts.none)
	else
		row(x, y + sizes.row1, hud.contentWidth, hud.labelValueSpacing, hud.textSize,
			info.why ~= nil and (texts.route .. " - " .. info.why) or texts.route, string.format("%d / %d", info.index, info.count))
		row(x, y + sizes.row2, hud.contentWidth, hud.labelValueSpacing, hud.textSize,
			string.format(texts.from, info.fromName), volume(info.fromLevel))
		row(x, y + sizes.row3, hud.contentWidth, hud.labelValueSpacing, hud.textSize,
			string.format(texts.to, info.toName), info.toFree ~= nil and string.format(texts.free, volume(info.toFree)) or volume(info.toLevel))

		local flow = math.floor((info.flow or 1) * 100 + 0.5)
		row(x, y + sizes.row4, hud.contentWidth, hud.labelValueSpacing, hud.textSize,
			string.format(texts.thick, math.floor((info.thickness or 0) * 100 + 0.5)),
			info.reach ~= nil and string.format(texts.reach, flow, math.floor(info.reach * 100 + 0.5)) or string.format(texts.flow, flow))
	end

	setTextAlignment(RenderText.ALIGN_LEFT)

	return y - extra
end

function PnHLinkPanel.reset()
	PnHLinkPanel.usable = false
	PnHLinkPanel.sizes = nil

	if PnHLinkPanel.background ~= nil then
		PnHLinkPanel.background:delete()
		PnHLinkPanel.separator:delete()
		PnHLinkPanel.background = nil
		PnHLinkPanel.separator = nil
	end
end

function PnHLinkPanel.install()
	PnHLinkPanel.reset()

	if not PnHLinkRoute.usable or g_overlayManager == nil then
		return
	end

	local packEnv = _G[PnHLink.PACK_MOD]
	local hudClass = packEnv ~= nil and packEnv.UmbilicalPumpHUD or nil

	if hudClass == nil or type(hudClass.draw) ~= "function" or type(hudClass.getHeight) ~= "function" then
		PnHLink.log("route rows on screen are off: the pack's pump box was not found")
		return
	end

	PnHLinkPanel.texts = {
		route = g_i18n:getText("pnhLink_panelRoute"),
		none = g_i18n:getText("pnhLink_panelNone"),
		from = g_i18n:getText("pnhLink_panelFrom"),
		to = g_i18n:getText("pnhLink_panelTo"),
		free = g_i18n:getText("pnhLink_panelFree"),
		thick = g_i18n:getText("pnhLink_panelThick"),
		flow = g_i18n:getText("pnhLink_panelFlow"),
		reach = g_i18n:getText("pnhLink_panelReach"),
		outlets = g_i18n:getText("pnhLink_panelOutlets"),
		maceratorBlocked = g_i18n:getText("pnhLink_panelMacerator")
	}

	PnHLink.wrap(hudClass, "draw", PnHLinkPanel.draw)
	PnHLink.wrap(hudClass, "getHeight", PnHLinkPanel.getHeight)
	PnHLinkPanel.usable = true
end
