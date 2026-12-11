--!strict
-- GuardBot tuning that only the server uses. First-pass values. The bot's
-- timing (its error spread by base level) is in ReplicatedStorage.Shared.DuelDefs.

return table.freeze({
	-- A player counts as away from the keyboard after this many seconds with
	-- no movement and no request to the server. Matches the roughly two
	-- minutes after which Roblox itself classes a player as idle.
	AWAY_SECONDS = 120,
	-- How often each character's position is sampled for movement.
	ACTIVITY_CHECK_SECONDS = 1,
	-- A root part that moved at least this many studs since the last sample
	-- counts as activity.
	ACTIVITY_MOVE_STUDS = 0.5,
})
