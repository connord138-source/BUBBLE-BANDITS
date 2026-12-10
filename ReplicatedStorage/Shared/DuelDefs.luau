--!strict
-- Shared contract: the Bubble Volley duel. The server runs the volley and
-- judges every return; the client draws the bubble from these same numbers.
--
-- From docs/GDD.md (Raids and duels): first to 2 points, 60-second cap, a tie
-- goes to the defender, the bubble speeds up on each return, a miss pops it
-- and gives the other player a point. Launcher stats and purchases never
-- change any of this: both players always get the same speeds and windows.
-- Everything else is a first-pass tuning value.
--
-- One flight: the bubble leaves one player at launchedAt and reaches the other
-- at arrivesAt = launchedAt + flight seconds. The receiver returns it by
-- tapping inside the return window, from RETURN_WINDOW_EARLY seconds before
-- arrivesAt to RETURN_WINDOW_LATE seconds after. A tap before the window, or
-- no tap by its end, pops the bubble: a point to the other player.
--
-- Flight times: a serve takes SERVE_FLIGHT_SECONDS. Each return then takes the
-- previous flight times SPEEDUP_PER_RETURN, never less than MIN_FLIGHT_SECONDS.
-- After a point the next serve starts from the serve time again.
--
-- Serves: the first serve flies to the raider. After a point, the next serve
-- flies to the player who scored it, so nobody faces two serves in a row
-- straight after missing.
--
-- Guard Bot: it taps at arrivesAt plus a random error drawn from a normal
-- distribution with mean GUARD_BOT_MEAN_ERROR and a spread (standard
-- deviation) set by base level. Base level is the defender's unlocked
-- pedestal count (decision 2). A bigger base is better guarded. The bot is
-- tuned a little weaker than a good player (decision 3), and it only knows
-- what a player's client is told.

local BaseDefs = require(script.Parent.BaseDefs)

export type Side = "Raider" | "Defender"
-- Why a duel ended. "Left": a player left the server or the duel mid-way.
export type EndReason = "Points" | "TimeCap" | "Left"
-- Why a point was scored. "Early": tapped before the window. "Missed": no tap in time.
export type PointReason = "Early" | "Missed"

local DuelDefs = {
	POINTS_TO_WIN = 2, -- GDD
	TIME_CAP_SECONDS = 60, -- GDD
	TIE_WINNER = "Defender" :: Side, -- GDD
	FIRST_SERVE_TO = "Raider" :: Side,

	COUNTDOWN_SECONDS = 3,
	POINT_PAUSE_SECONDS = 1.5, -- after a point, before the next serve

	SERVE_FLIGHT_SECONDS = 1.6,
	SPEEDUP_PER_RETURN = 0.9,
	MIN_FLIGHT_SECONDS = 0.55,

	RETURN_WINDOW_EARLY = 0.3,
	RETURN_WINDOW_LATE = 0.15,

	-- At most this much of a player's measured ping is forgiven when judging a
	-- tap, as in capture (CaptureDefs.MAX_LAG_COMPENSATION).
	MAX_LAG_COMPENSATION = 0.15,

	GUARD_BOT_MEAN_ERROR = 0,
	GUARD_BOT_SPREAD_AT_MIN_LEVEL = 0.22, -- seconds, at BaseDefs.STARTING_PEDESTALS
	GUARD_BOT_SPREAD_AT_MAX_LEVEL = 0.14, -- seconds, at BaseDefs.PEDESTAL_CAP
}

assert(DuelDefs.MIN_FLIGHT_SECONDS > DuelDefs.RETURN_WINDOW_EARLY + DuelDefs.RETURN_WINDOW_LATE,
	"DuelDefs: the fastest flight must be longer than the return window")
assert(DuelDefs.SPEEDUP_PER_RETURN > 0 and DuelDefs.SPEEDUP_PER_RETURN < 1, "DuelDefs: SPEEDUP_PER_RETURN must be in (0, 1)")

-- Flight seconds for the next return, after a flight of `previous` seconds.
function DuelDefs.nextFlight(previous: number): number
	return math.max(DuelDefs.MIN_FLIGHT_SECONDS, previous * DuelDefs.SPEEDUP_PER_RETURN)
end

-- Guard Bot timing spread (seconds) for a base with `pedestalCount` unlocked
-- pedestals. Clamped to the pedestal range.
function DuelDefs.guardBotSpread(pedestalCount: number): number
	local low, high = BaseDefs.STARTING_PEDESTALS, BaseDefs.PEDESTAL_CAP
	local t = math.clamp((pedestalCount - low) / (high - low), 0, 1)
	return DuelDefs.GUARD_BOT_SPREAD_AT_MIN_LEVEL
		+ (DuelDefs.GUARD_BOT_SPREAD_AT_MAX_LEVEL - DuelDefs.GUARD_BOT_SPREAD_AT_MIN_LEVEL) * t
end

return table.freeze(DuelDefs)
