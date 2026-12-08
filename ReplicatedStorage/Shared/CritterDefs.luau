--!strict
-- Shared contract: rarity tiers, mutations and critters.
-- Tier weights, base income and mutations come from docs/GDD.md (Critters and rarity).
-- Move speed, hits needed and sweet-spot size are first-pass tuning values (not in the GDD).

local Strings = require(script.Parent.Strings)

export type TierId = "Common" | "Uncommon" | "Rare" | "Epic" | "Legendary" | "Mythic" | "Secret"
export type MutationId = "Shiny" | "Golden" | "Rainbow"

export type Tier = {
	id: TierId,
	order: number, -- 1 = most common
	displayName: string,
	spawnWeight: number, -- percent of Wilds spawns; Secret is events only (0)
	baseIncome: number, -- coins per second while displayed on a pedestal
	color: Color3, -- placeholder part colour until Tripo models land (M3)
}

export type Mutation = {
	id: MutationId,
	displayName: string,
	chance: number, -- probability per catch at Luck level 0 (0.05 = 5%)
	incomeMultiplier: number,
}

export type Critter = {
	id: string,
	displayName: string,
	tier: TierId,
	moveSpeed: number, -- studs per second while roaming
	hitsNeeded: number, -- Good shots needed (each removes Bubble Power hits); Perfect catches at once
	sweetSpot: number, -- sweet-spot width as a fraction of the timing ring (0 to 1)
}

local function tier(id: TierId, order: number, spawnWeight: number, baseIncome: number, color: Color3): Tier
	return table.freeze({
		id = id,
		order = order,
		displayName = Strings.Tiers[id],
		spawnWeight = spawnWeight,
		baseIncome = baseIncome,
		color = color,
	})
end

-- GDD table: spawn weight and base income per tier.
local Tiers: { Tier } = table.freeze({
	tier("Common", 1, 60, 1, Color3.fromRGB(190, 190, 190)),
	tier("Uncommon", 2, 25, 4, Color3.fromRGB(110, 200, 110)),
	tier("Rare", 3, 10, 15, Color3.fromRGB(90, 150, 240)),
	tier("Epic", 4, 4, 60, Color3.fromRGB(170, 100, 230)),
	tier("Legendary", 5, 0.9, 300, Color3.fromRGB(250, 170, 60)),
	tier("Mythic", 6, 0.1, 2000, Color3.fromRGB(240, 90, 150)),
	tier("Secret", 7, 0, 10000, Color3.fromRGB(40, 40, 50)),
})

local function mutation(id: MutationId, chance: number, incomeMultiplier: number): Mutation
	return table.freeze({
		id = id,
		displayName = Strings.Mutations[id],
		chance = chance,
		incomeMultiplier = incomeMultiplier,
	})
end

-- GDD: Shiny 5% x2, Golden 1% x5, Rainbow 0.1% x20. Listed rarest first,
-- the order a single roll should check them in.
local Mutations: { Mutation } = table.freeze({
	mutation("Rainbow", 0.001, 20),
	mutation("Golden", 0.01, 5),
	mutation("Shiny", 0.05, 2),
})

-- First-pass difficulty per tier, applied to each placeholder critter below.
local MOVE_SPEED: { [TierId]: number } = {
	Common = 6,
	Uncommon = 8,
	Rare = 10,
	Epic = 12,
	Legendary = 14,
	Mythic = 16,
	Secret = 16,
}
local HITS_NEEDED: { [TierId]: number } = {
	Common = 1,
	Uncommon = 2,
	Rare = 3,
	Epic = 4,
	Legendary = 6,
	Mythic = 8,
	Secret = 8,
}
local SWEET_SPOT: { [TierId]: number } = {
	Common = 0.3,
	Uncommon = 0.24,
	Rare = 0.18,
	Epic = 0.14,
	Legendary = 0.1,
	Mythic = 0.07,
	Secret = 0.07,
}

local function critter(id: string, tierId: TierId): Critter
	local displayName = (Strings.Critters :: { [string]: string })[id]
	assert(displayName, `CritterDefs: no display name in Strings.Critters for "{id}"`)
	return table.freeze({
		id = id,
		displayName = displayName,
		tier = tierId,
		moveSpeed = MOVE_SPEED[tierId],
		hitsNeeded = HITS_NEEDED[tierId],
		sweetSpot = SWEET_SPOT[tierId],
	})
end

-- 12 placeholder critters for M1: 4 Common, 3 Uncommon, 2 Rare, 1 Epic, 1 Legendary, 1 Mythic.
local Critters: { Critter } = table.freeze({
	critter("puffkit", "Common"),
	critter("moss_mouse", "Common"),
	critter("pebble_pup", "Common"),
	critter("dandelamb", "Common"),
	critter("bumblebub", "Uncommon"),
	critter("snorkel_snail", "Uncommon"),
	critter("clover_fox", "Uncommon"),
	critter("lantern_newt", "Rare"),
	critter("puddle_otter", "Rare"),
	critter("prism_owl", "Epic"),
	critter("cloud_whale", "Legendary"),
	critter("sunbeam_drake", "Mythic"),
})

local TierById: { [string]: Tier } = {}
for _, t in Tiers do
	TierById[t.id] = t
end

local MutationById: { [string]: Mutation } = {}
for _, m in Mutations do
	MutationById[m.id] = m
end

local CritterById: { [string]: Critter } = {}
for _, c in Critters do
	assert(CritterById[c.id] == nil, `CritterDefs: duplicate critter id "{c.id}"`)
	CritterById[c.id] = c
end

return table.freeze({
	Tiers = Tiers,
	Mutations = Mutations,
	Critters = Critters,
	TierById = table.freeze(TierById),
	MutationById = table.freeze(MutationById),
	CritterById = table.freeze(CritterById),
	-- Placeholder model: one part per critter, coloured by tier.
	PLACEHOLDER_SIZE = Vector3.new(2, 2, 2),
})
