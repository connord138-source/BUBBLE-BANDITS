--!strict
-- 10,000 simulated catches through the same rolls the server uses
-- (CaptureRules.rollCritter and rollMutation at Luck level 0). Tier and
-- mutation shares must match CritterDefs: within 2 percentage points for the
-- common outcomes, and present at all for the rare ones. A fixed seed keeps
-- the run repeatable.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local CritterDefs = require(ReplicatedStorage.Shared.CritterDefs)
local LauncherDefs = require(ReplicatedStorage.Shared.LauncherDefs)
local CaptureRules = require(ServerScriptService.Services.CaptureRules)

local CATCHES = 10000
local TOLERANCE = 2 -- percentage points
local SEED = 20261209
local CHECKED_TIERS: { [string]: true } = { Common = true, Uncommon = true, Rare = true }

return function(t: any)
	local expect = t.expect

	-- Run the simulation once and share it between the cases.
	local tierCounts: { [string]: number } = {}
	local mutationCounts: { [string]: number } = {}
	local rng = Random.new(SEED)
	local luck = LauncherDefs.valueAt("Luck", 0)
	for _ = 1, CATCHES do
		local critter = CaptureRules.rollCritter(rng:NextNumber(), rng:NextNumber())
		tierCounts[critter.tier] = (tierCounts[critter.tier] or 0) + 1
		local mutation = CaptureRules.rollMutation(rng:NextNumber(), luck) or "None"
		mutationCounts[mutation] = (mutationCounts[mutation] or 0) + 1
	end

	local totalWeight = 0
	for _, tier in CritterDefs.Tiers do
		totalWeight += tier.spawnWeight
	end

	local function percent(count: number?): number
		return (count or 0) / CATCHES * 100
	end

	local function report(label: string, actual: number, expected: number)
		print(string.format("    %-10s %6.2f%%  (CritterDefs %6.2f%%)", label, actual, expected))
	end

	t.test("10,000 catches: Common to Rare within 2 points, rarer tiers present, Secret never", function()
		for _, tier in CritterDefs.Tiers do
			local expected = tier.spawnWeight / totalWeight * 100
			local actual = percent(tierCounts[tier.id])
			report(tier.id, actual, expected)
			if CHECKED_TIERS[tier.id] then
				expect.truthy(math.abs(actual - expected) <= TOLERANCE)
			elseif tier.spawnWeight > 0 then
				expect.truthy(actual > 0)
			else
				expect.equal(actual, 0)
			end
		end
	end)

	t.test("10,000 catches: mutations within 2 points and each one present", function()
		local anyMutation = 0
		for _, mutation in CritterDefs.Mutations do
			local expected = mutation.chance * luck * 100
			local actual = percent(mutationCounts[mutation.id])
			anyMutation += expected
			report(mutation.id, actual, expected)
			expect.truthy(math.abs(actual - expected) <= TOLERANCE)
			expect.truthy(actual > 0)
		end
		report("None", percent(mutationCounts.None), 100 - anyMutation)
	end)
end
