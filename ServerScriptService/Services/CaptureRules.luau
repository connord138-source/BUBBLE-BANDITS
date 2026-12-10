--!strict
-- Pure capture rules, kept apart from services so tests can run them many
-- times: which critter spawns, which mutation a catch rolls, and the range,
-- reload and timing checks on a shot. Each function takes its random numbers
-- and times as arguments.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CaptureDefs = require(ReplicatedStorage.Shared.CaptureDefs)
local CritterDefs = require(ReplicatedStorage.Shared.CritterDefs)

local CaptureRules = {}

-- Critters grouped by tier, for tiers that spawn in the Wilds and have critters.
local crittersByTier: { [string]: { CritterDefs.Critter } } = {}
for _, critter in CritterDefs.Critters do
	local list = crittersByTier[critter.tier]
	if list == nil then
		list = {}
		crittersByTier[critter.tier] = list
	end
	table.insert(list, critter)
end

local spawnTiers: { CritterDefs.Tier } = {}
local totalWeight = 0
for _, tier in CritterDefs.Tiers do
	if tier.spawnWeight > 0 and crittersByTier[tier.id] then
		table.insert(spawnTiers, tier)
		totalWeight += tier.spawnWeight
	end
end
assert(totalWeight > 0, "CaptureRules: no tier can spawn")

-- Picks a tier by spawn weight. `roll` is a number in [0, 1).
function CaptureRules.rollTier(roll: number): CritterDefs.TierId
	local target = roll * totalWeight
	for _, tier in spawnTiers do
		target -= tier.spawnWeight
		if target < 0 then
			return tier.id
		end
	end
	return spawnTiers[#spawnTiers].id
end

-- Picks a critter: a tier by weight, then a critter in that tier evenly.
-- `tierRoll` and `critterRoll` are numbers in [0, 1).
function CaptureRules.rollCritter(tierRoll: number, critterRoll: number): CritterDefs.Critter
	local list = crittersByTier[CaptureRules.rollTier(tierRoll)]
	local index = math.clamp(math.floor(critterRoll * #list) + 1, 1, #list)
	return list[index]
end

-- Rolls a mutation on catch. Each mutation's chance is multiplied by the Luck
-- stat value. `roll` is a number in [0, 1). Returns nil for no mutation.
function CaptureRules.rollMutation(roll: number, luck: number): CritterDefs.MutationId?
	local threshold = 0
	for _, mutation in CritterDefs.Mutations do -- rarest first
		threshold += mutation.chance * luck
		if roll < threshold then
			return mutation.id
		end
	end
	return nil
end

-- True if a shooter at `from` can reach a critter at `to` with this Range
-- stat value (studs), allowing CaptureDefs.RANGE_TOLERANCE for movement.
function CaptureRules.inRange(from: Vector3, to: Vector3, range: number): boolean
	return (from - to).Magnitude <= range + CaptureDefs.RANGE_TOLERANCE
end

-- True if a shot at `now` comes less than `reloadSeconds` after the last one.
function CaptureRules.isReloading(lastShotAt: number, reloadSeconds: number, now: number): boolean
	return now - lastShotAt < reloadSeconds
end

-- How far the timing ring had run (0 at the start, 1 at its end) when a shot
-- arrived at `now`, all on the server clock. Up to MAX_LAG_COMPENSATION
-- seconds of one-way latency (half the round-trip `ping`) is forgiven.
function CaptureRules.shotProgress(startedAt: number, now: number, ping: number): number
	local lag = math.clamp(ping / 2, 0, CaptureDefs.MAX_LAG_COMPENSATION)
	return (now - startedAt - lag) / CaptureDefs.RING_SECONDS
end

return table.freeze(CaptureRules)
