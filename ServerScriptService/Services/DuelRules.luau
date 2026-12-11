--!strict
-- Pure Bubble Volley rules: the duel's state machine. No services and no
-- players, so tests can run whole duels directly. DuelService owns one State
-- per duel, feeds it the server clock and each player's taps, and sends the
-- events it returns to the clients.
--
-- Times are server seconds (workspace:GetServerTimeNow()). All numbers come
-- from DuelDefs; see its header for the rules of one flight.
--
-- Phases:
--   Countdown  before the first serve (nextServeAt)
--   Flight     the bubble flies to `to`, arriving at arrivesAt
--   Pause      after a point, before the next serve (nextServeAt)
--   Over       the duel has a winner
--
-- A miss is declared MAX_LAG_COMPENSATION seconds after the return window
-- closes, so a tap from a lagging player still counts if it was in time. The
-- point is dated when the window closed.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DuelDefs = require(ReplicatedStorage.Shared.DuelDefs)

export type Side = DuelDefs.Side
export type EndReason = DuelDefs.EndReason
export type PointReason = DuelDefs.PointReason
export type Phase = "Countdown" | "Flight" | "Pause" | "Over"

export type State = {
	phase: Phase,
	raiderPoints: number,
	defenderPoints: number,
	endsAt: number, -- the time cap
	nextServeAt: number, -- Countdown and Pause: when the next serve flies
	serveTo: Side, -- who the next serve flies to
	to: Side, -- Flight: who the bubble is flying to
	launchedAt: number,
	arrivesAt: number,
	flight: number, -- seconds of the current flight
	winner: Side?,
	endReason: EndReason?,
}

-- What changed, in order. DuelService turns each into a remote.
export type Event = {
	kind: "Volley" | "Point" | "Ended",
	-- Volley
	to: Side?,
	launchedAt: number?,
	arrivesAt: number?,
	-- Point
	scorer: Side?,
	reason: PointReason?,
	-- Ended
	winner: Side?,
	endReason: EndReason?,
	-- Point and Ended: the score after it
	raiderPoints: number,
	defenderPoints: number,
}

local DuelRules = {}

function DuelRules.other(side: Side): Side
	return if side == "Raider" then "Defender" else "Raider"
end

-- How much of a player's round-trip ping is forgiven when judging a tap.
function DuelRules.lagAllowance(ping: number): number
	return math.clamp(ping / 2, 0, DuelDefs.MAX_LAG_COMPENSATION)
end

-- A new duel. The first serve flies at startsAt; the time cap runs from then.
function DuelRules.new(startsAt: number): State
	return {
		phase = "Countdown",
		raiderPoints = 0,
		defenderPoints = 0,
		endsAt = startsAt + DuelDefs.TIME_CAP_SECONDS,
		nextServeAt = startsAt,
		serveTo = DuelDefs.FIRST_SERVE_TO,
		to = DuelDefs.FIRST_SERVE_TO,
		launchedAt = 0,
		arrivesAt = 0,
		flight = DuelDefs.SERVE_FLIGHT_SECONDS,
		winner = nil,
		endReason = nil,
	}
end

local function points(state: State, side: Side): number
	return if side == "Raider" then state.raiderPoints else state.defenderPoints
end

local function finish(state: State, winner: Side, reason: EndReason, events: { Event })
	state.phase = "Over"
	state.winner = winner
	state.endReason = reason
	table.insert(events, {
		kind = "Ended",
		winner = winner,
		endReason = reason,
		raiderPoints = state.raiderPoints,
		defenderPoints = state.defenderPoints,
	})
end

local function launch(state: State, to: Side, at: number, flight: number, events: { Event })
	state.phase = "Flight"
	state.to = to
	state.flight = flight
	state.launchedAt = at
	state.arrivesAt = at + flight
	table.insert(events, {
		kind = "Volley",
		to = to,
		launchedAt = state.launchedAt,
		arrivesAt = state.arrivesAt,
		raiderPoints = state.raiderPoints,
		defenderPoints = state.defenderPoints,
	})
end

local function score(state: State, scorer: Side, reason: PointReason, at: number, events: { Event })
	if scorer == "Raider" then
		state.raiderPoints += 1
	else
		state.defenderPoints += 1
	end
	table.insert(events, {
		kind = "Point",
		scorer = scorer,
		reason = reason,
		raiderPoints = state.raiderPoints,
		defenderPoints = state.defenderPoints,
	})
	if points(state, scorer) >= DuelDefs.POINTS_TO_WIN then
		finish(state, scorer, "Points", events)
		return
	end
	-- The next serve flies to the scorer.
	state.phase = "Pause"
	state.nextServeAt = at + DuelDefs.POINT_PAUSE_SECONDS
	state.serveTo = scorer
end

local function timeCapWinner(state: State): Side
	if state.raiderPoints > state.defenderPoints then
		return "Raider"
	elseif state.defenderPoints > state.raiderPoints then
		return "Defender"
	end
	return DuelDefs.TIE_WINNER
end

-- Moves the duel on to `now`: serves, misses and the time cap, in time order.
-- Returns what happened. Safe to call every frame.
function DuelRules.step(state: State, now: number): { Event }
	local events: { Event } = {}
	while state.phase ~= "Over" do
		if state.phase == "Flight" then
			local missAt = state.arrivesAt + DuelDefs.RETURN_WINDOW_LATE
			if missAt < state.endsAt then
				-- This flight is settled before the cap, so the cap waits for it.
				if now >= missAt + DuelDefs.MAX_LAG_COMPENSATION then
					score(state, DuelRules.other(state.to), "Missed", missAt, events)
					continue
				end
				break
			end
		elseif state.nextServeAt < state.endsAt and now >= state.nextServeAt then
			launch(state, state.serveTo, state.nextServeAt, DuelDefs.SERVE_FLIGHT_SECONDS, events)
			continue
		end
		if now >= state.endsAt then
			finish(state, timeCapWinner(state), "TimeCap", events)
		end
		break
	end
	return events
end

-- A tap from `side`, dated tapAt (the server's receive time minus the lag
-- allowance). Only the player the bubble is flying to can tap; other taps,
-- and taps from before this flight launched, are ignored. Inside the return
-- window the bubble flies back, faster. Before it, the bubble pops: a point to
-- the other side. After it, the flight was missed.
function DuelRules.tap(state: State, side: Side, tapAt: number): { Event }
	local events = DuelRules.step(state, tapAt)
	if state.phase ~= "Flight" or side ~= state.to or tapAt < state.launchedAt then
		return events
	end
	local opensAt = state.arrivesAt - DuelDefs.RETURN_WINDOW_EARLY
	local closesAt = state.arrivesAt + DuelDefs.RETURN_WINDOW_LATE
	if tapAt < opensAt then
		score(state, DuelRules.other(side), "Early", tapAt, events)
	elseif tapAt <= closesAt then
		launch(state, DuelRules.other(side), tapAt, DuelDefs.nextFlight(state.flight), events)
	else
		score(state, DuelRules.other(side), "Missed", closesAt, events)
	end
	for _, event in DuelRules.step(state, tapAt) do
		table.insert(events, event)
	end
	return events
end

-- Ends the duel now with `winner`, e.g. when a player leaves. Returns the
-- Ended event, or nothing if the duel was already over.
function DuelRules.endEarly(state: State, winner: Side, reason: EndReason): { Event }
	local events: { Event } = {}
	if state.phase ~= "Over" then
		finish(state, winner, reason, events)
	end
	return events
end

return table.freeze(DuelRules)
