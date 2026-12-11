--!strict
-- 500 simulated Bubble Volley duels through DuelRules, without players:
-- player vs player with random timing, and players against the Guard Bot at
-- the lowest and highest base levels. Every duel must end with a valid result
-- within the time cap, and a tie must go to the defender. Prints the win rates
-- of each matchup.
--
-- Each side is a function that hears a flight as the clients are told it
-- (to, launchedAt, arrivesAt) and returns when it taps, or nil for no tap.
-- The simulation jumps from one moment that matters to the next: a planned
-- tap, a miss being called, a serve or the time cap.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local BaseDefs = require(ReplicatedStorage.Shared.BaseDefs)
local DuelDefs = require(ReplicatedStorage.Shared.DuelDefs)
local DuelRules = require(ServerScriptService.Services.DuelRules)
local GuardBot = require(ServerScriptService.Services.GuardBot)

type Side = DuelDefs.Side
type Volley = GuardBot.Volley
type Player = (volley: Volley) -> number?

type Result = {
	winner: Side,
	reason: DuelDefs.EndReason,
	raiderPoints: number,
	defenderPoints: number,
	endsAt: number, -- the time cap
	endedAt: number,
}

local START = 1000
local EPS = 1e-6

local function normal(rng: Random): number
	local u1 = 1 - rng:NextNumber()
	local u2 = rng:NextNumber()
	return math.sqrt(-2 * math.log(u1)) * math.cos(2 * math.pi * u2)
end

-- A player who aims at arrival with a bias and a spread, and sometimes does not
-- tap at all. Like the duel client, never taps before the flight launched.
local function human(rng: Random, bias: number, spread: number, noTapChance: number): Player
	return function(volley: Volley): number?
		if rng:NextNumber() < noTapChance then
			return nil
		end
		return math.max(volley.launchedAt, volley.arrivesAt + bias + spread * normal(rng))
	end
end

-- A player of random skill: anywhere from sharp to very loose timing.
local function randomPlayer(rng: Random): Player
	return human(rng, rng:NextNumber(-0.15, 0.1), rng:NextNumber(0.06, 0.3), rng:NextNumber(0, 0.08))
end

-- A good player: aims at the middle of the return window, with tight timing.
local function goodPlayer(rng: Random): Player
	local middle = (DuelDefs.RETURN_WINDOW_LATE - DuelDefs.RETURN_WINDOW_EARLY) / 2
	return human(rng, middle, 0.09, 0)
end

local function guardBot(rng: Random, pedestals: number): Player
	local spread = DuelDefs.guardBotSpread(pedestals)
	return function(volley: Volley): number?
		return GuardBot.planTap(volley, spread, rng)
	end
end

-- Runs one duel to its end.
local function simulate(raider: Player, defender: Player): Result
	local state = DuelRules.new(START)
	local now = START
	local pending: { side: Side, at: number }? = nil
	local endedAt: number? = nil

	local function handle(events: { DuelRules.Event })
		for _, event in events do
			if event.kind == "Volley" then
				local to = event.to :: Side
				local volley: Volley = { to = to, launchedAt = event.launchedAt :: number, arrivesAt = event.arrivesAt :: number }
				local player = if to == "Raider" then raider else defender
				local at = player(volley)
				pending = if at then { side = to, at = at } else nil
			elseif event.kind == "Point" then
				pending = nil
			elseif event.kind == "Ended" then
				endedAt = now
			end
		end
	end

	local steps = 0
	while state.phase ~= "Over" do
		steps += 1
		assert(steps < 10_000, "duel did not end")
		handle(DuelRules.step(state, now))
		if state.phase == "Over" then
			break
		end
		-- The next moment the rules act on their own, as the server's per-frame
		-- step would: a miss being called (the cap waits for a flight whose
		-- window closes before it), a serve, or the cap.
		local rulesAt = state.endsAt
		if state.phase == "Flight" then
			local missAt = state.arrivesAt + DuelDefs.RETURN_WINDOW_LATE
			if missAt < state.endsAt then
				rulesAt = missAt + DuelDefs.MAX_LAG_COMPENSATION
			end
		elseif state.nextServeAt < state.endsAt then
			rulesAt = state.nextServeAt
		end
		local tap = pending
		if state.phase == "Flight" and tap and tap.side == state.to and tap.at <= rulesAt then
			pending = nil
			now = math.max(now, tap.at)
			handle(DuelRules.tap(state, tap.side, tap.at))
			continue
		end
		now = math.max(now + EPS, rulesAt)
	end

	return {
		winner = state.winner :: Side,
		reason = state.endReason :: DuelDefs.EndReason,
		raiderPoints = state.raiderPoints,
		defenderPoints = state.defenderPoints,
		endsAt = state.endsAt,
		endedAt = endedAt :: number,
	}
end

return function(t: any)
	local expect = t.expect

	-- Checks one result against the rules.
	local function checkResult(result: Result)
		local winnerPoints = if result.winner == "Raider" then result.raiderPoints else result.defenderPoints
		local loserPoints = if result.winner == "Raider" then result.defenderPoints else result.raiderPoints
		expect.truthy(result.raiderPoints <= DuelDefs.POINTS_TO_WIN and result.defenderPoints <= DuelDefs.POINTS_TO_WIN)
		if result.reason == "Points" then
			expect.equal(winnerPoints, DuelDefs.POINTS_TO_WIN)
			expect.truthy(loserPoints < DuelDefs.POINTS_TO_WIN)
		else
			expect.equal(result.reason, "TimeCap")
			expect.truthy(winnerPoints >= loserPoints)
			if result.raiderPoints == result.defenderPoints then
				expect.equal(result.winner, DuelDefs.TIE_WINNER)
			end
		end
		-- Within the cap: the cap only waits for a flight whose window closed
		-- before it, and a miss is called at most the lag allowance later.
		expect.truthy(result.endedAt <= result.endsAt + DuelDefs.MAX_LAG_COMPENSATION + EPS)
	end

	-- Runs `count` duels, checks each, and prints the matchup's rates.
	local function runMatchup(label: string, count: number, makeRaider: () -> Player, makeDefender: () -> Player): number
		local raiderWins, timeCaps, ties, seconds = 0, 0, 0, 0
		for _ = 1, count do
			local result = simulate(makeRaider(), makeDefender())
			checkResult(result)
			if result.winner == "Raider" then
				raiderWins += 1
			end
			if result.reason == "TimeCap" then
				timeCaps += 1
				if result.raiderPoints == result.defenderPoints then
					ties += 1
				end
			end
			seconds += result.endedAt - START
		end
		print(string.format(
			"[DuelSim] %-34s %4d duels | raider %5.1f%% | defender %5.1f%% | time cap %5.1f%% (ties %d) | avg %4.1fs",
			label, count, 100 * raiderWins / count, 100 * (count - raiderWins) / count,
			100 * timeCaps / count, ties, seconds / count
		))
		return raiderWins / count
	end

	t.test("500 simulated duels end with valid results within the cap", function()
		local rng = Random.new(2026)
		local low, high = BaseDefs.STARTING_PEDESTALS, BaseDefs.PEDESTAL_CAP
		runMatchup("player vs player (random timing)", 200, function()
			return randomPlayer(rng)
		end, function()
			return randomPlayer(rng)
		end)
		runMatchup(`player vs Guard Bot ({low} pedestals)`, 150, function()
			return randomPlayer(rng)
		end, function()
			return guardBot(rng, low)
		end)
		runMatchup(`player vs Guard Bot ({high} pedestals)`, 150, function()
			return randomPlayer(rng)
		end, function()
			return guardBot(rng, high)
		end)
	end)

	-- Decision 3: the bot is a bit weaker than a good player, so defending in
	-- person is the better choice, and raiding a bot is not hopeless.
	t.test("a good player beats the Guard Bot more often than not, at every base level", function()
		local rng = Random.new(316)
		for _, pedestals in { BaseDefs.STARTING_PEDESTALS, BaseDefs.PEDESTAL_CAP } do
			local rate = runMatchup(`good player vs Guard Bot ({pedestals} pedestals)`, 200, function()
				return goodPlayer(rng)
			end, function()
				return guardBot(rng, pedestals)
			end)
			expect.truthy(rate > 0.5)
		end
	end)

	t.test("a duel nobody taps in goes to the defender on points", function()
		local result = simulate(function()
			return nil
		end, function()
			return nil
		end)
		checkResult(result)
		-- Both sides miss their serve in turn; the raider misses first.
		expect.equal(result.winner, "Defender")
		expect.equal(result.reason, "Points")
	end)

	t.test("two perfect players rally to the cap, and the tie goes to the defender", function()
		local perfect: Player = function(volley)
			return volley.arrivesAt
		end
		local result = simulate(perfect, perfect)
		checkResult(result)
		expect.equal(result.reason, "TimeCap")
		expect.equal(result.raiderPoints, 0)
		expect.equal(result.defenderPoints, 0)
		expect.equal(result.winner, DuelDefs.TIE_WINNER)
	end)
end
