--!strict
-- Shared definitions for the capture shot: the timing ring and its rules.
-- The flee time comes from docs/GDD.md (Capture). Everything else is a
-- first-pass tuning value. The server judges shots; the client only draws the
-- ring from these same numbers.
--
-- The ring: tapping a critter starts a ring that shrinks from full size to
-- nothing over RING_SECONDS. Ring progress runs from 0 (full size) to 1 (gone).
-- Each critter's sweet spot (CritterDefs sweetSpot, a fraction of the ring) is
-- centred on SWEET_SPOT_CENTER. A shot in the middle PERFECT_SHARE of the sweet
-- spot is Perfect, anywhere else in it is Good, and outside it is a Miss.

export type ShotResult = "Perfect" | "Good" | "Miss"

-- Progress range of a sweet spot: Good inside [goodFrom, goodTo], Perfect
-- inside [perfectFrom, perfectTo].
export type Band = {
	goodFrom: number,
	goodTo: number,
	perfectFrom: number,
	perfectTo: number,
}

local CaptureDefs = {
	RING_SECONDS = 1.4,
	SWEET_SPOT_CENTER = 0.7,
	PERFECT_SHARE = 0.35,

	FLEE_SECONDS = 3, -- GDD: a Miss makes the critter flee for 3 seconds
	FLEE_SPEED_MULTIPLIER = 2.5,

	-- Server checks.
	RANGE_TOLERANCE = 4, -- studs added to the Range stat for movement between checks
	MAX_LAG_COMPENSATION = 0.15, -- seconds; at most this much of the player's measured ping is forgiven

	-- Client: how far away a critter can be tapped. The server still checks Range.
	TAP_DISTANCE = 120,
	-- Client: ring diameter at full size, as a share of the screen's shorter side.
	RING_SCREEN_SHARE = 0.32,
	-- Client: seconds a result or notice stays on screen.
	MESSAGE_SECONDS = 1.5,
}

-- The sweet-spot band for a critter's sweetSpot width.
function CaptureDefs.band(sweetSpot: number): Band
	local half = sweetSpot / 2
	local perfectHalf = half * CaptureDefs.PERFECT_SHARE
	local center = CaptureDefs.SWEET_SPOT_CENTER
	return {
		goodFrom = center - half,
		goodTo = center + half,
		perfectFrom = center - perfectHalf,
		perfectTo = center + perfectHalf,
	}
end

-- Judges a shot taken at ring `progress` (0 to 1) against a sweet spot.
function CaptureDefs.judge(progress: number, sweetSpot: number): ShotResult
	local band = CaptureDefs.band(sweetSpot)
	if progress >= band.perfectFrom and progress <= band.perfectTo then
		return "Perfect"
	elseif progress >= band.goodFrom and progress <= band.goodTo then
		return "Good"
	end
	return "Miss"
end

return table.freeze(CaptureDefs)
