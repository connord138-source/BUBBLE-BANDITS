--!strict
-- The Guard Bot: duels for a defender who is away from the keyboard or does
-- not accept the defend prompt (decision 3).
--
-- Away from the keyboard: Player.Idled fires only in client scripts, so the
-- server judges it on its own. A player is away after
-- GuardBotConfig.AWAY_SECONDS with no movement of their character and no
-- request to the server (RemoteGuard.lastRequestAt). RaidService asks
-- GuardBot.isAway at the grab: an away defender gets no prompt, and the bot
-- defends at once.
--
-- Returns: the bot sees only what a player's client is told. DuelService hands
-- it each VolleyUpdate payload at the moment it fires that payload to the
-- clients, and nothing else. For a flight to the defender the bot plans one tap
-- at arrivesAt plus an error drawn from a normal distribution: mean
-- DuelDefs.GUARD_BOT_MEAN_ERROR, spread DuelDefs.guardBotSpread(base level),
-- where base level is the defender's unlocked pedestal count (decision 2).
-- It never taps before the flight launched. Like a player, it taps once per
-- flight, and the tap is judged by DuelRules like any other.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DuelDefs = require(ReplicatedStorage.Shared.DuelDefs)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local GuardBotConfig = require(script.Parent.GuardBotConfig)
local RemoteGuard = require(script.Parent.RemoteGuard)

-- The flight as the clients are told it (Remotes.VolleyUpdatePayload).
export type Volley = {
	to: DuelDefs.Side,
	launchedAt: number,
	arrivesAt: number,
}

-- One bot, for one duel.
export type Bot = {
	spread: number,
	rng: Random,
	tap: (tapAt: number) -> (), -- sends a Defender tap, dated tapAt, to the duel
	pending: thread?, -- the scheduled tap for the current flight
	stopped: boolean,
}

local GuardBot = {}

local started = false
local lastMoveAt: { [Player]: number } = {}
local lastPosition: { [Player]: Vector3 } = {}

-- Returns --------------------------------------------------------------------

-- One draw from a normal distribution (Box-Muller).
local function normal(rng: Random): number
	local u1 = 1 - rng:NextNumber() -- in (0, 1], so the log is finite
	local u2 = rng:NextNumber()
	return math.sqrt(-2 * math.log(u1)) * math.cos(2 * math.pi * u2)
end

-- The bot's timing error, in seconds, for a tap aimed at arrival.
function GuardBot.sampleError(spread: number, rng: Random): number
	return DuelDefs.GUARD_BOT_MEAN_ERROR + spread * normal(rng)
end

-- When the bot taps for this flight, or nil if the flight is not to the
-- defender. Uses only what the clients are told about the flight. Never
-- before the flight launched.
function GuardBot.planTap(volley: Volley, spread: number, rng: Random): number?
	if volley.to ~= "Defender" then
		return nil
	end
	return math.max(volley.launchedAt, volley.arrivesAt + GuardBot.sampleError(spread, rng))
end

-- A bot for a defender with `pedestalCount` unlocked pedestals. `tap` sends
-- its taps to the duel.
function GuardBot.new(pedestalCount: number, tap: (tapAt: number) -> (), rng: Random?): Bot
	return {
		spread = DuelDefs.guardBotSpread(pedestalCount),
		rng = rng or Random.new(),
		tap = tap,
		pending = nil,
		stopped = false,
	}
end

local function cancelPending(bot: Bot)
	local pending = bot.pending
	bot.pending = nil
	if pending and coroutine.status(pending) == "suspended" then
		task.cancel(pending)
	end
end

-- The bot hears a VolleyUpdate, as a client would. A new flight replaces any
-- tap still planned for the last one.
function GuardBot.onVolley(bot: Bot, volley: Remotes.VolleyUpdatePayload)
	cancelPending(bot)
	if bot.stopped then
		return
	end
	local tapAt = GuardBot.planTap(volley, bot.spread, bot.rng)
	if tapAt == nil then
		return
	end
	local delay = math.max(0, tapAt - workspace:GetServerTimeNow())
	bot.pending = task.delay(delay, function()
		bot.pending = nil
		if not bot.stopped then
			bot.tap(tapAt)
		end
	end)
end

-- The duel is over: no more taps.
function GuardBot.stop(bot: Bot)
	bot.stopped = true
	cancelPending(bot)
end

-- Away from the keyboard ---------------------------------------------------

-- True if the last activity, at `lastActiveAt`, is at least AWAY_SECONDS
-- before `now` (both os.clock() times).
function GuardBot.isIdle(lastActiveAt: number, now: number): boolean
	return now - lastActiveAt >= GuardBotConfig.AWAY_SECONDS
end

-- True if the player has neither moved nor sent a request for AWAY_SECONDS.
function GuardBot.isAway(player: Player): boolean
	local moved = lastMoveAt[player] or os.clock()
	local requested = RemoteGuard.lastRequestAt(player) or -math.huge
	return GuardBot.isIdle(math.max(moved, requested), os.clock())
end

local function sampleMovement()
	local now = os.clock()
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if not (root and root:IsA("BasePart")) then
			continue
		end
		local position = root.Position
		local last = lastPosition[player]
		if last == nil or (position - last).Magnitude >= GuardBotConfig.ACTIVITY_MOVE_STUDS then
			lastPosition[player] = position
			lastMoveAt[player] = now
		end
	end
end

-- Call once at server start, before RaidService.start.
function GuardBot.start()
	assert(not started, "GuardBot.start called twice")
	started = true
	Players.PlayerAdded:Connect(function(player)
		lastMoveAt[player] = os.clock()
	end)
	for _, player in Players:GetPlayers() do
		lastMoveAt[player] = os.clock()
	end
	Players.PlayerRemoving:Connect(function(player)
		lastMoveAt[player] = nil
		lastPosition[player] = nil
	end)
	task.spawn(function()
		while true do
			task.wait(GuardBotConfig.ACTIVITY_CHECK_SECONDS)
			sampleMovement()
		end
	end)
end

return table.freeze(GuardBot)
