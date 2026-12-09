--
-- PnHLinkBlockageEvent
-- Sends blocked and cleared outlets of an applicator between the players and the server.
-- A player whose game has just found an applicator asks the server for all of its outlets.
--

PnHLinkBlockageEvent = {}

PnHLinkBlockageEvent.ONE = 0
PnHLinkBlockageEvent.QUESTION = 1
PnHLinkBlockageEvent.ALL = 2

local PnHLinkBlockageEvent_mt = Class(PnHLinkBlockageEvent, Event)

InitEventClass(PnHLinkBlockageEvent, "PnHLinkBlockageEvent")

function PnHLinkBlockageEvent.emptyNew()
	return Event.new(PnHLinkBlockageEvent_mt)
end

function PnHLinkBlockageEvent.new(vehicle, mode, index, blocked, all)
	local self = PnHLinkBlockageEvent.emptyNew()

	self.vehicle = vehicle
	self.mode = mode
	self.index = index or 0
	self.blocked = blocked == true
	self.all = all or {}

	return self
end

function PnHLinkBlockageEvent:readStream(streamId, connection)
	self.vehicle = NetworkUtil.readNodeObject(streamId)
	self.mode = streamReadUInt8(streamId)
	self.index = streamReadUInt8(streamId)
	self.blocked = streamReadBool(streamId)
	self.all = {}
	if self.mode == PnHLinkBlockageEvent.ALL then
		local count = streamReadUInt8(streamId)
		for i = 1, count do
			self.all[i] = streamReadBool(streamId)
		end
	end
	self:run(connection)
end

function PnHLinkBlockageEvent:writeStream(streamId, connection)
	NetworkUtil.writeNodeObject(streamId, self.vehicle)
	streamWriteUInt8(streamId, self.mode)
	streamWriteUInt8(streamId, self.index)
	streamWriteBool(streamId, self.blocked)
	if self.mode == PnHLinkBlockageEvent.ALL then
		streamWriteUInt8(streamId, #self.all)
		for i = 1, #self.all do
			streamWriteBool(streamId, self.all[i] == true)
		end
	end
end

function PnHLinkBlockageEvent:run(connection)
	local vehicle = self.vehicle
	if vehicle == nil then
		return
	end

	if not connection:getIsServer() then
		-- on the server, from a player
		if self.mode == PnHLinkBlockageEvent.QUESTION then
			connection:sendEvent(PnHLinkBlockageEvent.new(vehicle, PnHLinkBlockageEvent.ALL, 0, false, PnHLinkBlockage.getAll(vehicle)))
		elseif self.mode == PnHLinkBlockageEvent.ONE and not self.blocked then
			-- a player has cleared an outlet: only if the applicator and the pump really are stopped
			PnHLinkBlockage.clear(vehicle, self.index)
		end
		return
	end

	if self.mode == PnHLinkBlockageEvent.ALL then
		PnHLinkBlockage.setAll(vehicle, self.all)
	elseif self.mode == PnHLinkBlockageEvent.ONE then
		PnHLinkBlockage.setBlocked(vehicle, self.index, self.blocked, true)
	end
end
