--!strict
-- Pure capture rules, kept apart from services so tests can run them many
-- times: which critter spawns, and which mutation a catch rolls. Each function
-- takes its random numbers as arguments.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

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

return table.freeze(CaptureRules)
