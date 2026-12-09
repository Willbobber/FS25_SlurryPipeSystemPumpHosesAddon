--
-- PnHLinkRouteEvent
-- Sends a machine's chosen pump route between the players and the server.
--

PnHLinkRouteEvent = {}

local PnHLinkRouteEvent_mt = Class(PnHLinkRouteEvent, Event)

InitEventClass(PnHLinkRouteEvent, "PnHLinkRouteEvent")

function PnHLinkRouteEvent.emptyNew()
	return Event.new(PnHLinkRouteEvent_mt)
end

function PnHLinkRouteEvent.new(vehicle, from, to)
	local self = PnHLinkRouteEvent.emptyNew()

	self.vehicle = vehicle
	self.from = from
	self.to = to

	return self
end

function PnHLinkRouteEvent:readStream(streamId, connection)
	self.vehicle = NetworkUtil.readNodeObject(streamId)
	self.from = streamReadUInt8(streamId)
	self.to = streamReadUInt8(streamId)
	self:run(connection)
end

function PnHLinkRouteEvent:writeStream(streamId, connection)
	NetworkUtil.writeNodeObject(streamId, self.vehicle)
	streamWriteUInt8(streamId, self.from)
	streamWriteUInt8(streamId, self.to)
end

function PnHLinkRouteEvent:run(connection)
	if not connection:getIsServer() then
		g_server:broadcastEvent(self, false, connection, self.vehicle)
	end

	local vehicle = self.vehicle
	if vehicle ~= nil and (vehicle.getIsSynchronized == nil or vehicle:getIsSynchronized()) then
		PnHLinkRoute.setRoute(vehicle, PnHLinkRoute.decode(self.from, self.to), true)
	end
end

function PnHLinkRouteEvent.sendEvent(vehicle, from, to, noEventSend)
	if noEventSend == nil or noEventSend == false then
		if g_server ~= nil then
			g_server:broadcastEvent(PnHLinkRouteEvent.new(vehicle, from, to), nil, nil, vehicle)
		elseif g_client ~= nil then
			g_client:getServerConnection():sendEvent(PnHLinkRouteEvent.new(vehicle, from, to))
		end
	end
end
