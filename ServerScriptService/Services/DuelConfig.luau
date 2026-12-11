--!strict
-- DuelService tuning that only the server uses. First-pass values. The duel's
-- rules (points, speeds, windows) are in ReplicatedStorage.Shared.DuelDefs.

return table.freeze({
	-- Seconds both players stay in the arena after the result, so they can see
	-- it, before they go back to where they were.
	RESULT_SECONDS = 3,
	-- Seconds to wait for a respawned character's root part before putting it
	-- back on its podium.
	CHARACTER_WAIT_SECONDS = 5,
	-- An R6 character's root sits this far above the floor (R15 uses HipHeight).
	R6_ROOT_HEIGHT = 3,
})
