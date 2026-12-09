--!strict
-- Tuning for DataService and ProfileStore. First-pass values.
-- The autosave also refreshes the session lock, so LOCK_EXPIRY must stay well
-- above AUTOSAVE_INTERVAL or a healthy server could lose its own lock.

return table.freeze({
	STORE_NAME = "PlayerProfiles",
	KEY_PREFIX = "player_",
	-- Written once per Studio playtest to check whether Studio can reach data stores.
	STUDIO_PROBE_KEY = "studio_access_probe",

	AUTOSAVE_INTERVAL = 120, -- seconds between saves for each player (first save is offset randomly)
	LOCK_EXPIRY = 360, -- seconds after which a lock not refreshed by a save can be taken over

	-- Loading a profile another server still holds (e.g. a fast rejoin).
	LOCK_WAIT_ATTEMPTS = 6,
	LOCK_WAIT_DELAY = 5, -- seconds between attempts

	-- Data store request errors: retried in order, with exponential backoff.
	RETRY_ATTEMPTS = 4,
	RETRY_BASE_DELAY = 1, -- seconds
	RETRY_MAX_DELAY = 8, -- seconds

	SHUTDOWN_TIMEOUT = 25, -- seconds to wait for final saves (Roblox allows 30)
})
