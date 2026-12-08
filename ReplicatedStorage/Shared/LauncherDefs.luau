--!strict
-- Shared contract: launcher (bubble wand) stats bought with coins.
-- The four stats come from docs/GDD.md (Capture). Every number here is a
-- first-pass tuning value; the GDD does not set levels, effects or costs.

local Strings = require(script.Parent.Strings)

export type StatId = "Range" | "Reload" | "BubblePower" | "Luck"

export type Stat = {
	id: StatId,
	displayName: string,
	base: number, -- value at level 0
	perLevel: number, -- added per level (negative lowers the value)
	maxLevel: number,
	costs: { number }, -- costs[n] = coins to go from level n - 1 to level n
	unit: string, -- what the value measures, for HUD formatting and readers
}

local function stat(id: StatId, base: number, perLevel: number, costs: { number }, unit: string): Stat
	return table.freeze({
		id = id,
		displayName = Strings.LauncherStats[id],
		base = base,
		perLevel = perLevel,
		maxLevel = #costs,
		costs = table.freeze(costs),
		unit = unit,
	})
end

local Stats: { Stat } = table.freeze({
	-- Shot range in studs: 40 at level 0, 88 at max.
	stat("Range", 40, 6, { 50, 150, 400, 1000, 2500, 6000, 15000, 35000 }, "studs"),
	-- Seconds between shots: 1.6 at level 0, 0.8 at max.
	stat("Reload", 1.6, -0.1, { 75, 200, 500, 1200, 3000, 7000, 16000, 40000 }, "seconds"),
	-- Bubble hits removed by a Good shot: 1 at level 0, 5 at max.
	stat("BubblePower", 1, 1, { 300, 1500, 6000, 25000 }, "hits"),
	-- Multiplier on every mutation chance: x1.0 at level 0, x2.0 at max.
	stat("Luck", 1, 0.1, { 200, 500, 1200, 3000, 7000, 15000, 30000, 60000, 120000, 250000 }, "multiplier"),
})

local StatById: { [string]: Stat } = {}
for _, s in Stats do
	StatById[s.id] = s
end

local LauncherDefs = {
	Stats = Stats,
	StatById = table.freeze(StatById),
}

-- Effective value of a stat at a level. Levels outside 0..maxLevel are clamped.
function LauncherDefs.valueAt(statId: StatId, level: number): number
	local s = StatById[statId]
	assert(s, `LauncherDefs: unknown stat "{statId}"`)
	local clamped = math.clamp(math.floor(level), 0, s.maxLevel)
	return s.base + s.perLevel * clamped
end

-- Coins to buy the next level, or nil when the stat is already at max.
function LauncherDefs.nextCost(statId: StatId, currentLevel: number): number?
	local s = StatById[statId]
	assert(s, `LauncherDefs: unknown stat "{statId}"`)
	return s.costs[math.floor(currentLevel) + 1]
end

return table.freeze(LauncherDefs)
