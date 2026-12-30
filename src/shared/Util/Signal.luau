--!strict
-- A plain event: connect, fire, disconnect. Handlers run in their own threads, so one that errors or yields cannot stop the rest.
export type Connection = { Disconnect: (self: Connection) -> (), Connected: boolean }
export type Signal<T...> = {
	Connect: (self: Signal<T...>, handler: (T...) -> ()) -> Connection,
	Once: (self: Signal<T...>, handler: (T...) -> ()) -> Connection,
	Fire: (self: Signal<T...>, T...) -> (),
	DisconnectAll: (self: Signal<T...>) -> (),
}

local Signal = {}
Signal.__index = Signal

function Signal.new(): any
	return setmetatable({ _handlers = {} }, Signal)
end

function Signal.Connect(self: any, handler: (...any) -> ()): Connection
	local connection = { Connected = true, _handler = handler }
	table.insert(self._handlers, connection)
	function connection.Disconnect(_: any)
		if not connection.Connected then
			return
		end
		connection.Connected = false
		local at = table.find(self._handlers, connection)
		if at then
			table.remove(self._handlers, at)
		end
	end
	return connection :: any
end

function Signal.Once(self: any, handler: (...any) -> ()): Connection
	local connection
	connection = self:Connect(function(...)
		connection:Disconnect()
		handler(...)
	end)
	return connection
end

function Signal.Fire(self: any, ...: any)
	for _, connection in table.clone(self._handlers) do
		if connection.Connected then
			task.spawn(connection._handler, ...)
		end
	end
end

function Signal.DisconnectAll(self: any)
	for _, connection in self._handlers do
		connection.Connected = false
	end
	table.clear(self._handlers)
end

return Signal
