--!strict
-- Pure income math, kept apart from IncomeService so tests can check it
-- without players. A displayed critter earns its tier's base income times its
-- mutation multiplier every second. Vaulted critters earn nothing.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BaseDefs = require(ReplicatedStorage.Shared.BaseDefs)
local CritterDefs = require(ReplicatedStorage.Shared.CritterDefs)
local ProfileSchema = require(ReplicatedStorage.Shared.ProfileSchema)

local IncomeRules = {}

-- Coins per second one critter earns while displayed. 0 for unknown ids.
function IncomeRules.critterIncome(record: ProfileSchema.CritterRecord): number
	local critter = CritterDefs.CritterById[record.critterId]
	local tier = critter and CritterDefs.TierById[critter.tier]
	if tier == nil then
		return 0
	end
	local mutation = record.mutation and CritterDefs.MutationById[record.mutation]
	return tier.baseIncome * (if mutation then mutation.incomeMultiplier else 1)
end

-- Coins per second the profile's displayed critters earn together. Only one
-- critter per unlocked pedestal counts.
function IncomeRules.ratePerSecond(profile: ProfileSchema.Profile): number
	local counted: { [number]: true } = {}
	local rate = 0
	for _, record in profile.critters do
		local index = record.pedestal
		if index and index >= 1 and index <= profile.pedestalCount and not counted[index] then
			counted[index] = true
			rate += IncomeRules.critterIncome(record)
		end
	end
	return rate
end

-- Uncollected coins after `dt` more seconds of income.
function IncomeRules.accrue(pending: number, profile: ProfileSchema.Profile, dt: number): number
	return pending + IncomeRules.ratePerSecond(profile) * dt
end

-- Whole coins earned while away: the displayed income for the time since the
-- last save, capped at BaseDefs.OFFLINE_EARNINGS_CAP_SECONDS. `now` is unix
-- seconds. A profile that was never saved (lastSeen 0) earns nothing.
function IncomeRules.offlineEarnings(profile: ProfileSchema.Profile, now: number): number
	if profile.lastSeen <= 0 then
		return 0
	end
	local away = math.clamp(now - profile.lastSeen, 0, BaseDefs.OFFLINE_EARNINGS_CAP_SECONDS)
	return math.floor(IncomeRules.ratePerSecond(profile) * away)
end

return table.freeze(IncomeRules)
