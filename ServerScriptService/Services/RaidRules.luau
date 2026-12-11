--!strict
-- Pure raid rules: the grab checks, the plot footprint and base shields. No
-- services and no players, so tests can run every case directly. RaidService
-- gathers the facts from the live game and applies the results.
--
-- Times here are unix seconds (os.time()), like the profile fields they read.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ProfileSchema = require(ReplicatedStorage.Shared.ProfileSchema)
local RaidDefs = require(ReplicatedStorage.Shared.RaidDefs)

export type Profile = ProfileSchema.Profile
export type ShieldKind = RaidDefs.ShieldKind

-- What RaidService knows about one grab, read from the live game.
export type GrabFacts = {
	ownerFound: boolean, -- the critter belongs to a player on this server
	isOwnCritter: boolean,
	displayed: boolean, -- on a pedestal, not in the Vault
	raiderInRaid: boolean, -- already raiding or defending (prompt or duel)
	ownerInRaid: boolean,
	ownerShielded: boolean,
	insideOwnerPlot: boolean,
	distance: number, -- studs from the raider to the critter's pedestal
	raiderHasRoom: boolean, -- a free pedestal or Vault space for a won critter
}

local RaidRules = {}

-- Runs every grab check in order. Returns true if the raid may start. When it
-- may not, also returns the Strings path of the notice to show, or nil when the
-- tap needs no answer (a stale tap, the player's own critter, a vaulted one).
function RaidRules.checkGrab(facts: GrabFacts): (boolean, string?)
	if not facts.ownerFound or facts.isOwnCritter or not facts.displayed then
		return false, nil
	end
	if facts.raiderInRaid then
		return false, "Notices.AlreadyInDuel"
	end
	if facts.ownerInRaid then
		return false, "Notices.OwnerInDuel"
	end
	if facts.ownerShielded then
		return false, "Notices.BaseShielded"
	end
	if not facts.insideOwnerPlot or facts.distance > RaidDefs.GRAB_DISTANCE then
		return false, "Notices.TooFarToGrab"
	end
	if not facts.raiderHasRoom then
		return false, "Notices.NoRoomForCritter"
	end
	return true, nil
end

-- True if `position` is over a square plot's footprint. `plotPivot` is the
-- plot's centre at floor level; height is ignored (the grab distance bounds it).
function RaidRules.isInsidePlot(plotPivot: CFrame, plotSize: number, position: Vector3): boolean
	local localPosition = plotPivot:PointToObjectSpace(position)
	local half = plotSize / 2
	return math.abs(localPosition.X) <= half and math.abs(localPosition.Z) <= half
end

-- The base's shield at `now`: its kind and the unix time it ends, or nil and 0
-- when there is none. If both shields are up, the one that ends later shows.
-- The first-session shield runs for FIRST_SESSION_SHIELD_SECONDS of wall-clock
-- time from the first join (an offline base cannot be raided anyway).
function RaidRules.shield(profile: Profile, now: number): (ShieldKind?, number)
	local firstSessionEnds = profile.firstJoin + RaidDefs.FIRST_SESSION_SHIELD_SECONDS
	local raidEnds = profile.shieldUntil
	if firstSessionEnds > now and firstSessionEnds >= raidEnds then
		return "FirstSession", firstSessionEnds
	end
	if raidEnds > now then
		return "Raid", raidEnds
	end
	return nil, 0
end

-- Decision 1: after any raid, whatever the result, the defender's base is
-- shielded for RAID_SHIELD_SECONDS.
function RaidRules.applyRaidShield(profile: Profile, now: number)
	profile.shieldUntil = now + RaidDefs.RAID_SHIELD_SECONDS
	profile.lastRaidedAt = now
end

-- Decision 5: starting a raid ends the raider's own raid shield. The
-- first-session shield is separate (from firstJoin) and is never ended early.
-- Returns true if a running raid shield was ended.
function RaidRules.endOwnRaidShield(profile: Profile, now: number): boolean
	if not RaidDefs.RAIDING_ENDS_OWN_SHIELD or profile.shieldUntil <= now then
		return false
	end
	profile.shieldUntil = 0
	return true
end

return table.freeze(RaidRules)
