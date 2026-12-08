--!strict
-- Shared contract: base (plot) economy.
-- Starting pedestals, pedestal cap and the offline cap come from docs/GDD.md (Base).
-- Pedestal costs, Vault size and starting coins are first-pass tuning values.

local BaseDefs = {
	STARTING_COINS = 0,
	STARTING_PEDESTALS = 8,
	PEDESTAL_CAP = 24,
	VAULT_SIZE = 20, -- critters stored safely; they earn nothing
	OFFLINE_EARNINGS_CAP_SECONDS = 2 * 60 * 60, -- 2 hours
}

-- PEDESTAL_COSTS[n] = coins for pedestal number STARTING_PEDESTALS + n (9th to 24th).
local PEDESTAL_COSTS: { number } = table.freeze({
	250,
	500,
	900,
	1500,
	2500,
	4000,
	6500,
	10000,
	15000,
	22000,
	32000,
	45000,
	65000,
	90000,
	125000,
	175000,
})
assert(
	BaseDefs.STARTING_PEDESTALS + #PEDESTAL_COSTS == BaseDefs.PEDESTAL_CAP,
	"BaseDefs: pedestal costs must cover every pedestal up to the cap"
)

-- Coins to buy the next pedestal for a player who owns `ownedCount`, or nil at the cap.
local function nextPedestalCost(ownedCount: number): number?
	return PEDESTAL_COSTS[math.floor(ownedCount) - BaseDefs.STARTING_PEDESTALS + 1]
end

return table.freeze({
	STARTING_COINS = BaseDefs.STARTING_COINS,
	STARTING_PEDESTALS = BaseDefs.STARTING_PEDESTALS,
	PEDESTAL_CAP = BaseDefs.PEDESTAL_CAP,
	VAULT_SIZE = BaseDefs.VAULT_SIZE,
	OFFLINE_EARNINGS_CAP_SECONDS = BaseDefs.OFFLINE_EARNINGS_CAP_SECONDS,
	PEDESTAL_COSTS = PEDESTAL_COSTS,
	nextPedestalCost = nextPedestalCost,
})
