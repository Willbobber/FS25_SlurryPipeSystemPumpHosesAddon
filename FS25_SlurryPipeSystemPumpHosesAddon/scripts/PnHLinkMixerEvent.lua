--
-- PnHLinkMixerEvent
-- Sends a tank mixer's on/off state between the players and the server.
-- A player whose game has just found a mixer asks the server for its state.
--

PnHLinkMixerEvent = {}

local PnHLinkMixerEvent_mt = Class(PnHLinkMixerEvent, Event)

InitEventClass(PnHLinkMixerEvent, "PnHLinkMixerEvent")

function PnHLinkMixerEvent.emptyNew()
	return Event.new(PnHLinkMixerEvent_mt)
end

function PnHLinkMixerEvent.new(building, isOn, isQuestion)
	local self = PnHLinkMixerEvent.emptyNew()

	self.building = building
	self.isOn = isOn == true
	self.isQuestion = isQuestion == true

	return self
end

function PnHLinkMixerEvent:readStream(streamId, connection)
	self.building = NetworkUtil.readNodeObject(streamId)
	self.isOn = streamReadBool(streamId)
	self.isQuestion = streamReadBool(streamId)
	self:run(connection)
end

function PnHLinkMixerEvent:writeStream(streamId, connection)
	NetworkUtil.writeNodeObject(streamId, self.building)
	streamWriteBool(streamId, self.isOn)
	streamWriteBool(streamId, self.isQuestion)
end

function PnHLinkMixerEvent:run(connection)
	local building = self.building
	if building == nil then
		return
	end

	if not connection:getIsServer() then
		-- on the server, from a player
		if self.isQuestion then
			connection:sendEvent(PnHLinkMixerEvent.new(building, PnHLinkMixer.isOn(building), false))
			return
		end

		g_server:broadcastEvent(self, false, connection, building)
	end

	PnHLinkMixer.setState(building, self.isOn, true)
end

function PnHLinkMixerEvent.sendEvent(building, isOn, noEventSend)
	if noEventSend == nil or noEventSend == false then
		if g_server ~= nil then
			g_server:broadcastEvent(PnHLinkMixerEvent.new(building, isOn, false), nil, nil, building)
		elseif g_client ~= nil then
			g_client:getServerConnection():sendEvent(PnHLinkMixerEvent.new(building, isOn, false))
		end
	end
end

function PnHLinkMixerEvent.ask(building)
	if g_server == nil and g_client ~= nil then
		g_client:getServerConnection():sendEvent(PnHLinkMixerEvent.new(building, false, true))
	end
end
