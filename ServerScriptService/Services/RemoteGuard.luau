--!strict
-- The only way services listen to client remotes. Every ToServer remote gets
-- its per-player rate limit and payload check from Remotes.Definitions before
-- the handler runs. Also sends ToClient remotes and notices, and records when
-- each player last sent an accepted request (GuardBot uses it to tell who is
-- away from the keyboard).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Shared.Remotes)

local RemoteGuard = {}

-- Allows at most `count` calls per key within any `window` seconds.
export type RateLimiter = {
	allow: (self: RateLimiter, key: any) -> boolean,
	forget: (self: RateLimiter, key: any) -> (),
}

function RemoteGuard.newRateLimiter(count: number, window: number, clock: (() -> number)?): RateLimiter
	local now = clock or os.clock
	local calls: { [any]: { number } } = {}
	local limiter = {}

	function limiter.allow(_self: RateLimiter, key: any): boolean
		local t = now()
		local list = calls[key]
		if list == nil then
			list = {}
			calls[key] = list
		end
		-- Drop calls that have left the window.
		while #list > 0 and t - list[1] >= window do
			table.remove(list, 1)
		end
		if #list >= count then
			return false
		end
		table.insert(list, t)
		return true
	end

	function limiter.forget(_self: RateLimiter, key: any)
		calls[key] = nil
	end

	return (limiter :: any) :: RateLimiter
end

local limiters: { RateLimiter } = {}
local tooFastLimiter = RemoteGuard.newRateLimiter(1, 2)
local lastRequestAt: { [Player]: number } = {}

Players.PlayerRemoving:Connect(function(player)
	for _, limiter in limiters do
		limiter:forget(player)
	end
	tooFastLimiter:forget(player)
	lastRequestAt[player] = nil
end)

-- os.clock() time of the player's last request that passed its checks, or nil
-- if they have sent none.
function RemoteGuard.lastRequestAt(player: Player): number?
	return lastRequestAt[player]
end

-- Sends a ToClient remote to one player.
function RemoteGuard.fire(player: Player, name: Remotes.RemoteName, payload: { [string]: any })
	assert(Remotes.Definitions[name].direction == "ToClient", `RemoteGuard.fire: "{name}" is not ToClient`)
	Remotes.get(name):FireClient(player, payload)
end

-- Shows a player a short message. `key` is a path into Strings, e.g. "Capture.OutOfRange".
function RemoteGuard.notify(player: Player, key: string, values: { [string]: string | number }?)
	RemoteGuard.fire(player, "Notice", { key = key, values = values })
end

-- Runs `handler` for each call of a ToServer remote that passes the remote's
-- rate limit and payload check. Other calls are dropped.
function RemoteGuard.connect(name: Remotes.RemoteName, handler: (player: Player, payload: any) -> ())
	local definition = Remotes.Definitions[name]
	assert(definition.direction == "ToServer", `RemoteGuard.connect: "{name}" is not ToServer`)
	local rateLimit = definition.rateLimit :: Remotes.RateLimit
	local validate = definition.validate :: (any) -> boolean
	local limiter = RemoteGuard.newRateLimiter(rateLimit.count, rateLimit.window)
	table.insert(limiters, limiter)

	Remotes.get(name).OnServerEvent:Connect(function(player: Player, payload: any)
		if not limiter:allow(player) then
			if tooFastLimiter:allow(player) then
				RemoteGuard.notify(player, "Notices.TooFast")
			end
			return
		end
		if not validate(payload) then
			return
		end
		lastRequestAt[player] = os.clock()
		handler(player, payload)
	end)
end

return table.freeze(RemoteGuard)
