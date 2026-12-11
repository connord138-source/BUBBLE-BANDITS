--!strict
-- The Bubble Volley state machine (DuelRules), without players: serves,
-- returns, the return window, speed-up, points, the time cap and early ends.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local DuelDefs = require(ReplicatedStorage.Shared.DuelDefs)
local DuelRules = require(ServerScriptService.Services.DuelRules)

local START = 1000 -- server time of the first serve
local EPS = 1e-6

type Event = DuelRules.Event

return function(t: any)
	local expect = t.expect

	local function served(): DuelRules.State
		local state = DuelRules.new(START)
		DuelRules.step(state, START)
		return state
	end

	local function only(events: { Event }, kind: string): Event
		expect.equal(#events, 1)
		expect.equal(events[1].kind, kind)
		return events[1]
	end

	-- Returns the bubble perfectly (at arrival) n times.
	local function rally(state: DuelRules.State, n: number)
		for _ = 1, n do
			DuelRules.tap(state, state.to, state.arrivesAt)
		end
	end

	t.test("a new duel counts down from 0-0 with the cap after the first serve", function()
		local state = DuelRules.new(START)
		expect.equal(state.phase, "Countdown")
		expect.equal(state.raiderPoints, 0)
		expect.equal(state.defenderPoints, 0)
		expect.equal(state.endsAt, START + DuelDefs.TIME_CAP_SECONDS)
		expect.equal(#DuelRules.step(state, START - 0.01), 0)
	end)

	t.test("the first serve flies to the raider at the start time", function()
		local state = DuelRules.new(START)
		local event = only(DuelRules.step(state, START + 0.2), "Volley")
		expect.equal(event.to, DuelDefs.FIRST_SERVE_TO)
		expect.equal(event.launchedAt, START)
		expect.equal(event.arrivesAt, START + DuelDefs.SERVE_FLIGHT_SECONDS)
		expect.equal(state.phase, "Flight")
	end)

	t.test("a tap in the window returns the bubble, faster", function()
		local state = served()
		local tapAt = state.arrivesAt - 0.1
		local event = only(DuelRules.tap(state, "Raider", tapAt), "Volley")
		expect.equal(event.to, "Defender")
		expect.equal(event.launchedAt, tapAt)
		local flight = DuelDefs.nextFlight(DuelDefs.SERVE_FLIGHT_SECONDS)
		expect.truthy(math.abs((event.arrivesAt :: number) - (tapAt + flight)) < EPS)
	end)

	t.test("taps exactly at the window's edges return the bubble", function()
		local opening = served()
		only(DuelRules.tap(opening, "Raider", opening.arrivesAt - DuelDefs.RETURN_WINDOW_EARLY), "Volley")
		local closing = served()
		only(DuelRules.tap(closing, "Raider", closing.arrivesAt + DuelDefs.RETURN_WINDOW_LATE), "Volley")
	end)

	t.test("a tap before the window pops the bubble: a point to the other side", function()
		local state = served()
		local event = only(DuelRules.tap(state, "Raider", state.arrivesAt - DuelDefs.RETURN_WINDOW_EARLY - 0.01), "Point")
		expect.equal(event.scorer, "Defender")
		expect.equal(event.reason, "Early")
		expect.equal(event.defenderPoints, 1)
		expect.equal(state.phase, "Pause")
	end)

	t.test("a late tap the server has not yet called counts as missed", function()
		local state = served()
		local event = only(DuelRules.tap(state, "Raider", state.arrivesAt + DuelDefs.RETURN_WINDOW_LATE + 0.05), "Point")
		expect.equal(event.scorer, "Defender")
		expect.equal(event.reason, "Missed")
	end)

	t.test("a miss is called only after the lag allowance", function()
		local state = served()
		local closesAt = state.arrivesAt + DuelDefs.RETURN_WINDOW_LATE
		expect.equal(#DuelRules.step(state, closesAt + DuelDefs.MAX_LAG_COMPENSATION - 0.01), 0)
		local event = only(DuelRules.step(state, closesAt + DuelDefs.MAX_LAG_COMPENSATION), "Point")
		expect.equal(event.scorer, "Defender")
		expect.equal(event.reason, "Missed")
		-- The pause runs from when the window closed, not from when the miss was called.
		expect.equal(state.nextServeAt, closesAt + DuelDefs.POINT_PAUSE_SECONDS)
	end)

	t.test("taps from the wrong player, before launch or between serves are ignored", function()
		local state = DuelRules.new(START)
		expect.equal(#DuelRules.tap(state, "Raider", START - 0.5), 0) -- countdown
		DuelRules.step(state, START)
		expect.equal(#DuelRules.tap(state, "Defender", state.arrivesAt), 0) -- not flying to them
		expect.equal(#DuelRules.tap(state, "Raider", START - 0.01), 0) -- before this flight launched
		expect.equal(state.phase, "Flight")
		DuelRules.tap(state, "Raider", state.arrivesAt + 1) -- missed: point, then the pause
		expect.equal(state.phase, "Pause")
		expect.equal(#DuelRules.tap(state, "Defender", state.nextServeAt - 0.1), 0)
		expect.equal(#DuelRules.tap(state, "Raider", state.nextServeAt - 0.1), 0)
	end)

	t.test("each return speeds the bubble up, never below the minimum flight", function()
		local state = served()
		local expected = DuelDefs.SERVE_FLIGHT_SECONDS
		for _ = 1, 30 do
			DuelRules.tap(state, state.to, state.arrivesAt)
			expected = DuelDefs.nextFlight(expected)
			expect.truthy(math.abs(state.flight - expected) < EPS)
			expect.truthy(state.flight >= DuelDefs.MIN_FLIGHT_SECONDS)
		end
		expect.equal(state.flight, DuelDefs.MIN_FLIGHT_SECONDS)
	end)

	t.test("after a point the scorer gets the next serve, at serve speed", function()
		local state = served()
		rally(state, 3) -- now flying to the defender
		expect.equal(state.to, "Defender")
		local closesAt = state.arrivesAt + DuelDefs.RETURN_WINDOW_LATE
		DuelRules.step(state, closesAt + 1) -- the defender misses
		expect.equal(state.raiderPoints, 1)
		local events = DuelRules.step(state, state.nextServeAt)
		local event = only(events, "Volley")
		expect.equal(event.to, "Raider")
		expect.equal(state.flight, DuelDefs.SERVE_FLIGHT_SECONDS)
	end)

	t.test("first to the points target wins", function()
		local state = served()
		local ended: Event? = nil
		for _ = 1, DuelDefs.POINTS_TO_WIN do
			-- The defender misses each serve to them; the raider returns each one.
			DuelRules.step(state, state.nextServeAt)
			if state.to == "Raider" then
				DuelRules.tap(state, "Raider", state.arrivesAt)
			end
			for _, event in DuelRules.step(state, state.arrivesAt + 2) do
				if event.kind == "Ended" then
					ended = event
				end
			end
		end
		expect.truthy(ended)
		local final = ended :: Event
		expect.equal(final.winner, "Raider")
		expect.equal(final.endReason, "Points")
		expect.equal(final.raiderPoints, DuelDefs.POINTS_TO_WIN)
		expect.equal(state.phase, "Over")
		expect.equal(#DuelRules.step(state, state.endsAt + 10), 0)
		expect.equal(#DuelRules.tap(state, state.to, state.arrivesAt), 0)
	end)

	t.test("at the time cap a tie goes to the defender", function()
		local state = served()
		-- Return the bubble perfectly until the cap ends it at 0-0.
		while state.phase == "Flight" and state.arrivesAt + DuelDefs.RETURN_WINDOW_LATE < state.endsAt do
			DuelRules.tap(state, state.to, state.arrivesAt)
		end
		local events = DuelRules.step(state, state.endsAt + 1)
		local final = events[#events]
		expect.equal(final.kind, "Ended")
		expect.equal(final.winner, DuelDefs.TIE_WINNER)
		expect.equal(final.endReason, "TimeCap")
		expect.equal(final.raiderPoints, 0)
		expect.equal(final.defenderPoints, 0)
	end)

	t.test("at the time cap the player ahead wins", function()
		local state = served()
		DuelRules.step(state, state.arrivesAt + 1) -- raider misses: 0-1
		DuelRules.step(state, state.nextServeAt) -- serve to the defender
		DuelRules.tap(state, "Defender", state.arrivesAt)
		while state.phase == "Flight" and state.arrivesAt + DuelDefs.RETURN_WINDOW_LATE < state.endsAt do
			DuelRules.tap(state, state.to, state.arrivesAt)
		end
		local events = DuelRules.step(state, state.endsAt + 1)
		expect.equal(events[#events].winner, "Defender")
		expect.equal(state.defenderPoints, 1)
	end)

	t.test("the cap waits for a flight whose window closed before it", function()
		local state = served()
		-- Put a flight's window close just before the cap.
		state.arrivesAt = state.endsAt - DuelDefs.RETURN_WINDOW_LATE - 0.01
		local events = DuelRules.step(state, state.endsAt)
		expect.equal(#events, 0) -- the miss is not called yet, so the cap waits
		events = DuelRules.step(state, state.endsAt + DuelDefs.MAX_LAG_COMPENSATION)
		expect.equal(events[1].kind, "Point")
		expect.equal(events[2].kind, "Ended")
		expect.equal(events[2].endReason, "TimeCap")
		expect.equal(events[2].winner, "Defender") -- 0-1: the raider missed
	end)

	t.test("ending early sets the winner once", function()
		local state = served()
		local event = only(DuelRules.endEarly(state, "Defender", "Left"), "Ended")
		expect.equal(event.winner, "Defender")
		expect.equal(event.endReason, "Left")
		expect.equal(#DuelRules.endEarly(state, "Raider", "Left"), 0)
		expect.equal(state.winner, "Defender")
	end)

	t.test("the lag allowance is half the ping, capped", function()
		expect.equal(DuelRules.lagAllowance(0), 0)
		expect.equal(DuelRules.lagAllowance(0.1), 0.05)
		expect.equal(DuelRules.lagAllowance(5), DuelDefs.MAX_LAG_COMPENSATION)
		expect.equal(DuelRules.lagAllowance(-1), 0)
	end)

	t.test("random taps always end in a valid result within the cap", function()
		local rng = Random.new(7)
		for _ = 1, 100 do
			local state = DuelRules.new(START)
			local now = START
			local guard = 0
			while state.phase ~= "Over" do
				guard += 1
				assert(guard < 10_000, "duel did not end")
				DuelRules.step(state, now)
				if state.phase == "Flight" and rng:NextNumber() < 0.9 then
					-- Tap somewhere around arrival, sometimes early, sometimes late.
					local tapAt = state.arrivesAt + rng:NextNumber(-0.5, 0.3)
					if tapAt >= state.launchedAt then
						now = math.max(now, tapAt)
						DuelRules.tap(state, state.to, tapAt)
					end
				end
				now += 0.05
			end
			expect.truthy(state.winner == "Raider" or state.winner == "Defender")
			expect.truthy(state.raiderPoints <= DuelDefs.POINTS_TO_WIN and state.defenderPoints <= DuelDefs.POINTS_TO_WIN)
			if state.endReason == "Points" then
				local winnerPoints = if state.winner == "Raider" then state.raiderPoints else state.defenderPoints
				expect.equal(winnerPoints, DuelDefs.POINTS_TO_WIN)
			else
				expect.equal(state.endReason, "TimeCap")
			end
			if state.endReason == "TimeCap" and state.raiderPoints == state.defenderPoints then
				expect.equal(state.winner, DuelDefs.TIE_WINNER)
			end
		end
	end)
end
