--!strict
-- Shared contract: the saved player profile.
-- Bump VERSION whenever a field is added, removed or changes meaning, and add a
-- migration step in DataService for the old version. The client gets copies of
-- this shape for display only; the server owns the real profile.

local BaseDefs = require(script.Parent.BaseDefs)
local CritterDefs = require(script.Parent.CritterDefs)
local LauncherDefs = require(script.Parent.LauncherDefs)

export type MutationId = CritterDefs.MutationId
export type StatId = LauncherDefs.StatId

export type CritterRecord = {
	uid: string, -- unique per owned critter (HttpService GUID); stable across saves and steals
	critterId: string, -- key into CritterDefs.CritterById
	mutation: MutationId?, -- nil = no mutation
	pedestal: number?, -- 1..pedestalCount when displayed; nil = stored in the Vault
}

export type LauncherLevels = {
	Range: number,
	Reload: number,
	BubblePower: number,
	Luck: number,
}

export type Profile = {
	version: number,
	coins: number,
	critters: { CritterRecord },
	launcherLevels: LauncherLevels,
	pedestalCount: number,
	lastSeen: number, -- unix seconds of the last save; 0 = never saved (no offline earnings)

	-- Raid protection, read by RaidService in M2. Stored now so the schema does
	-- not change next milestone. Unused in M1.
	firstJoin: number, -- unix seconds of the first join; drives the first-session shield
	shieldUntil: number, -- unix seconds; base cannot be raided before this
	lastRaidedAt: number, -- unix seconds of the last raid on this base; 0 = never
}

local VERSION = 1

-- A fresh profile for a first-time player. `now` is unix seconds (os.time()).
local function new(now: number): Profile
	return {
		version = VERSION,
		coins = BaseDefs.STARTING_COINS,
		critters = {},
		launcherLevels = {
			Range = 0,
			Reload = 0,
			BubblePower = 0,
			Luck = 0,
		},
		pedestalCount = BaseDefs.STARTING_PEDESTALS,
		lastSeen = 0,
		firstJoin = now,
		shieldUntil = 0,
		lastRaidedAt = 0,
	}
end

return table.freeze({
	VERSION = VERSION,
	new = new,
})
