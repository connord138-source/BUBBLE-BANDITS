--!strict
-- The Guard Bot: its tap plan (from a flight as the clients are told it), its
-- timing by base level, whole duels against it through DuelRules, its
-- scheduled taps, and the away-from-the-keyboard threshold.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local BaseDefs = require(ReplicatedStorage.Shared.BaseDefs)
local DuelDefs = require(ReplicatedStorage.Shared.DuelDefs)
local DuelRules = require(ServerScriptService.Services.DuelRules)
local GuardBot = require(ServerScriptService.Services.GuardBot)
local GuardBotConfig = require(ServerScriptService.Services.GuardBotConfig)

local START = 1000

return function(t: any)
	local expect = t.expect

	-- A duel where the raider has just returned the serve: the bubble flies
	-- to the defender. Returns the state and the Volley event the clients get.
	local function flightToDefender(): (DuelRules.State, DuelRules.Event)
		local state = DuelRules.new(START)
		DuelRules.step(state, START)
		local events = DuelRules.tap(state, "Raider", state.arrivesAt)
		return state, events[1]
	end

	local function volleyOf(event: DuelRules.Event): GuardBot.Volley
		return { to = event.to :: DuelDefs.Side, launchedAt = event.launchedAt :: number, arrivesAt = event.arrivesAt :: number }
	end

	-- Share of flights to the defender that a bot at this base level returns.
	local function returnRate(pedestals: number, flights: number, rng: Random): number
		local spread = DuelDefs.guardBotSpread(pedestals)
		local returned = 0
		for _ = 1, flights do
			local state, event = flightToDefender()
			local tapAt = GuardBot.planTap(volleyOf(event), spread, rng) :: number
			local result = DuelRules.tap(state, "Defender", tapAt)
			if result[1] and result[1].kind == "Volley" then
				returned += 1
			end
		end
		return returned / flights
	end

	t.test("the bot ignores flights to the raider", function()
		local volley: GuardBot.Volley = { to = "Raider", launchedAt = START, arrivesAt = START + 1 }
		expect.equal(GuardBot.planTap(volley, 0.2, Random.new(1)), nil)
	end)

	t.test("the bot never taps before the flight launched", function()
		local rng = Random.new(2)
		local volley: GuardBot.Volley = { to = "Defender", launchedAt = START, arrivesAt = START + DuelDefs.MIN_FLIGHT_SECONDS }
		for _ = 1, 2000 do
			local tapAt = GuardBot.planTap(volley, 5, rng) :: number
			expect.truthy(tapAt >= volley.launchedAt)
		end
	end)

	t.test("the bot's timing error has the mean and spread from DuelDefs", function()
		local rng = Random.new(3)
		local spread = DuelDefs.guardBotSpread(BaseDefs.STARTING_PEDESTALS)
		local n, sum, sumSquares = 20000, 0, 0
		for _ = 1, n do
			local e = GuardBot.sampleError(spread, rng)
			sum += e
			sumSquares += e * e
		end
		local mean = sum / n
		local deviation = math.sqrt(sumSquares / n - mean * mean)
		expect.truthy(math.abs(mean - DuelDefs.GUARD_BOT_MEAN_ERROR) < 0.01)
		expect.truthy(math.abs(deviation - spread) / spread < 0.05)
	end)

	t.test("a bigger base gets a bot that returns more often, but not always", function()
		local rng = Random.new(4)
		local low = returnRate(BaseDefs.STARTING_PEDESTALS, 4000, rng)
		local high = returnRate(BaseDefs.PEDESTAL_CAP, 4000, rng)
		print(string.format("[GuardBot] return rate: %.1f%% at %d pedestals, %.1f%% at %d pedestals",
			low * 100, BaseDefs.STARTING_PEDESTALS, high * 100, BaseDefs.PEDESTAL_CAP))
		expect.truthy(high > low)
		expect.truthy(low > 0.5)
		expect.truthy(high < 0.95)
	end)

	t.test("whole duels against the bot always end with a valid result", function()
		local rng = Random.new(5)
		for duelIndex = 1, 200 do
			local pedestals = if duelIndex % 2 == 0 then BaseDefs.STARTING_PEDESTALS else BaseDefs.PEDESTAL_CAP
			local spread = DuelDefs.guardBotSpread(pedestals)
			local state = DuelRules.new(START)
			local now = START
			local guard = 0
			while state.phase ~= "Over" do
				guard += 1
				assert(guard < 10_000, "duel did not end")
				for _, event in DuelRules.step(state, now) do
					if event.kind == "Volley" and event.to == "Defender" then
						local tapAt = GuardBot.planTap(volleyOf(event), spread, rng) :: number
						DuelRules.tap(state, "Defender", math.max(tapAt, now))
					end
				end
				if state.phase == "Flight" and state.to == "Raider" then
					-- A fair raider: aims at arrival, with a timing error.
					local tapAt = state.arrivesAt + rng:NextNumber(-0.35, 0.25)
					now = math.max(now, tapAt)
					for _, event in DuelRules.tap(state, "Raider", tapAt) do
						if event.kind == "Volley" and event.to == "Defender" then
							local botAt = GuardBot.planTap(volleyOf(event), spread, rng) :: number
							now = math.max(now, botAt)
							DuelRules.tap(state, "Defender", botAt)
						end
					end
				else
					now += 0.05
				end
			end
			local winner = state.winner :: DuelDefs.Side
			local points = if winner == "Raider" then state.raiderPoints else state.defenderPoints
			if state.endReason == "Points" then
				expect.equal(points, DuelDefs.POINTS_TO_WIN)
			else
				expect.equal(state.endReason, "TimeCap")
				if state.raiderPoints == state.defenderPoints then
					expect.equal(winner, DuelDefs.TIE_WINNER)
				end
			end
			expect.truthy(state.raiderPoints <= DuelDefs.POINTS_TO_WIN and state.defenderPoints <= DuelDefs.POINTS_TO_WIN)
		end
	end)

	t.test("a scheduled bot taps once, at its planned time", function()
		local taps: { number } = {}
		local bot = GuardBot.new(BaseDefs.STARTING_PEDESTALS, function(tapAt)
			table.insert(taps, tapAt)
		end, Random.new(6))
		bot.spread = 0
		local now = workspace:GetServerTimeNow()
		GuardBot.onVolley(bot, { duelId = "test", to = "Raider", launchedAt = now, arrivesAt = now + 0.05 })
		expect.equal(bot.pending, nil)
		GuardBot.onVolley(bot, { duelId = "test", to = "Defender", launchedAt = now, arrivesAt = now + 0.1 })
		task.wait(0.3)
		expect.equal(#taps, 1)
		expect.truthy(math.abs(taps[1] - (now + 0.1 + DuelDefs.GUARD_BOT_MEAN_ERROR)) < 1e-6)
	end)

	t.test("a new flight replaces the planned tap, and a stopped bot never taps", function()
		local taps: { number } = {}
		local bot = GuardBot.new(BaseDefs.STARTING_PEDESTALS, function(tapAt)
			table.insert(taps, tapAt)
		end, Random.new(7))
		bot.spread = 0
		local now = workspace:GetServerTimeNow()
		GuardBot.onVolley(bot, { duelId = "test", to = "Defender", launchedAt = now, arrivesAt = now + 0.15 })
		GuardBot.onVolley(bot, { duelId = "test", to = "Defender", launchedAt = now, arrivesAt = now + 0.05 })
		task.wait(0.3)
		expect.equal(#taps, 1)
		expect.truthy(math.abs(taps[1] - (now + 0.05)) < 1e-6)

		GuardBot.onVolley(bot, { duelId = "test", to = "Defender", launchedAt = now, arrivesAt = now + 0.4 })
		GuardBot.stop(bot)
		GuardBot.onVolley(bot, { duelId = "test", to = "Defender", launchedAt = now, arrivesAt = now + 0.4 })
		task.wait(0.6)
		expect.equal(#taps, 1)
	end)

	t.test("a player is away only after the full idle time", function()
		expect.falsy(GuardBot.isIdle(100, 100))
		expect.falsy(GuardBot.isIdle(100, 100 + GuardBotConfig.AWAY_SECONDS - 0.01))
		expect.truthy(GuardBot.isIdle(100, 100 + GuardBotConfig.AWAY_SECONDS))
	end)
end
