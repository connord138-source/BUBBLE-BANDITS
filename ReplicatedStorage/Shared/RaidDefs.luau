--!strict
-- Shared contract: raids and base shields.
-- From docs/GDD.md (Raids and duels): the 15-minute first-session shield.
-- From the M2 decisions (docs/tasks/M2-raids-duels.md):
--   1. One rule after any raid, whatever the result: the base gets a visible
--      shield for RAID_SHIELD_SECONDS. It replaces the GDD's 60-second shield
--      plus 3-minute cooldown, which overlapped.
--   3. An active defender gets DEFEND_PROMPT_SECONDS to accept; otherwise the
--      Guard Bot duels for them.
--   4. ARENA_SLOTS arenas, so every pair on an 8-player server can duel at once.
--   5. Starting a raid ends the raider's own raid shield. The first-session
--      shield is never ended early.
-- Everything else is a first-pass tuning value.

local CritterDefs = require(script.Parent.CritterDefs)

export type ShieldKind = "FirstSession" | "Raid"

local RaidDefs = {
	FIRST_SESSION_SHIELD_SECONDS = 15 * 60, -- GDD
	RAID_SHIELD_SECONDS = 3 * 60, -- decision 1
	RAIDING_ENDS_OWN_SHIELD = true, -- decision 5 (raid shield only)

	-- Server check: the raider's HumanoidRootPart must be within this many
	-- studs of the pedestal holding the critter. Tuning.
	GRAB_DISTANCE = 12,
	-- Client: how far away a rival's critter can be tapped. The server still
	-- checks GRAB_DISTANCE.
	TAP_DISTANCE = 60,

	DEFEND_PROMPT_SECONDS = 5, -- decision 3

	-- A defender who wins earns a bounty worth this many seconds of the
	-- critter's own income (tier income times mutation), and at least
	-- BOUNTY_MIN coins. Tuning. Small next to the critter's value, so two
	-- friends gain little by staging raids (and each raid shields the base).
	BOUNTY_INCOME_SECONDS = 60,
	BOUNTY_MIN = 25,

	ARENA_SLOTS = 4, -- decision 4
}

-- Coins a winning defender earns for keeping a critter.
function RaidDefs.bounty(critterId: string, mutation: CritterDefs.MutationId?): number
	local critter = CritterDefs.CritterById[critterId]
	local tier = critter and CritterDefs.TierById[critter.tier]
	if tier == nil then
		return RaidDefs.BOUNTY_MIN
	end
	local mutationDef = mutation and CritterDefs.MutationById[mutation]
	local income = tier.baseIncome
	local multiplier = if mutationDef then mutationDef.incomeMultiplier else 1
	return math.max(RaidDefs.BOUNTY_MIN, math.floor(income * multiplier * RaidDefs.BOUNTY_INCOME_SECONDS))
end

return table.freeze(RaidDefs)
