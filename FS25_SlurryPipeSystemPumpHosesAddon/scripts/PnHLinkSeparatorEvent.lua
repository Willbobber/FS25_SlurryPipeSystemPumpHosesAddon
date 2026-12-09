--
-- PnHLinkSeparatorEvent
-- Sends a separator's screw setting between the players and the server.
--

PnHLinkSeparatorEvent = {}

local PnHLinkSeparatorEvent_mt = Class(PnHLinkSeparatorEvent, Event)

InitEventClass(PnHLinkSeparatorEvent, "PnHLinkSeparatorEvent")

function PnHLinkSeparatorEvent.emptyNew()
	return Event.new(PnHLinkSeparatorEvent_mt)
end

function PnHLinkSeparatorEvent.new(separator, step)
	local self = PnHLinkSeparatorEvent.emptyNew()

	self.separator = separator
	self.step = step

	return self
end

function PnHLinkSeparatorEvent:readStream(streamId, connection)
	self.separator = NetworkUtil.readNodeObject(streamId)
	self.step = streamReadUInt8(streamId)
	self:run(connection)
end

function PnHLinkSeparatorEvent:writeStream(streamId, connection)
	NetworkUtil.writeNodeObject(streamId, self.separator)
	streamWriteUInt8(streamId, self.step)
end

function PnHLinkSeparatorEvent:run(connection)
	if not connection:getIsServer() then
		g_server:broadcastEvent(self, false, connection, self.separator)
	end

	if self.separator ~= nil then
		PnHLinkSeparator.setStep(self.separator, self.step, true)
	end
end

function PnHLinkSeparatorEvent.sendEvent(separator, step, noEventSend)
	if noEventSend == nil or noEventSend == false then
		if g_server ~= nil then
			g_server:broadcastEvent(PnHLinkSeparatorEvent.new(separator, step), nil, nil, separator)
		elseif g_client ~= nil then
			g_client:getServerConnection():sendEvent(PnHLinkSeparatorEvent.new(separator, step))
		end
	end
end
