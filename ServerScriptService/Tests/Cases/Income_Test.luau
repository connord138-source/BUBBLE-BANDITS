--!strict
-- Income over time: a known set of displayed critters earns the expected
-- coins over a simulated minute of server ticks, and offline earnings stop at
-- the 2-hour cap. Uses IncomeRules, the same functions IncomeService runs.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local BaseDefs = require(ReplicatedStorage.Shared.BaseDefs)
local CritterDefs = require(ReplicatedStorage.Shared.CritterDefs)
local ProfileSchema = require(ReplicatedStorage.Shared.ProfileSchema)
local IncomeRules = require(ServerScriptService.Services.IncomeRules)

return function(t: any)
	local expect = t.expect

	local function critterOfTier(tierId: string): string
		for _, critter in CritterDefs.Critters do
			if critter.tier == tierId then
				return critter.id
			end
		end
		error(`no critter in tier {tierId}`)
	end

	local function income(tierId: CritterDefs.TierId, mutation: CritterDefs.MutationId?): number
		local multiplier = if mutation then CritterDefs.MutationById[mutation].incomeMultiplier else 1
		return CritterDefs.TierById[tierId].baseIncome * multiplier
	end

	-- Common + Uncommon Shiny + Rare Golden displayed, one Epic in the Vault.
	local function knownProfile(): ProfileSchema.Profile
		local profile = ProfileSchema.new(0)
		profile.critters = {
			{ uid = "a", critterId = critterOfTier("Common"), pedestal = 1 },
			{ uid = "b", critterId = critterOfTier("Uncommon"), mutation = "Shiny", pedestal = 2 },
			{ uid = "c", critterId = critterOfTier("Rare"), mutation = "Golden", pedestal = 5 },
			{ uid = "d", critterId = critterOfTier("Epic") }, -- Vault: earns nothing
		}
		return profile
	end

	local expectedPerSecond = income("Common") + income("Uncommon", "Shiny") + income("Rare", "Golden")

	t.test("a known set of displayed critters earns the expected coins over a simulated minute", function()
		local profile = knownProfile()
		-- Server ticks are never exactly 1 s apart; simulate uneven ticks that add up to 60 s.
		local rng = Random.new(7)
		local pending, elapsed = 0, 0
		while elapsed < 60 do
			local dt = math.min(0.9 + rng:NextNumber() * 0.2, 60 - elapsed)
			pending = IncomeRules.accrue(pending, profile, dt)
			elapsed += dt
		end
		print(string.format("    1 minute: %.3f coins (expected %d)", pending, expectedPerSecond * 60))
		expect.truthy(math.abs(pending - expectedPerSecond * 60) < 1e-6)
	end)

	t.test("offline earnings grow with time away and stop at 2 hours", function()
		local profile = knownProfile()
		local cap = BaseDefs.OFFLINE_EARNINGS_CAP_SECONDS
		expect.equal(cap, 2 * 60 * 60)
		profile.lastSeen = 1_000_000
		local function after(seconds: number): number
			return IncomeRules.offlineEarnings(profile, profile.lastSeen + seconds)
		end
		expect.equal(after(60), expectedPerSecond * 60)
		expect.equal(after(cap - 1), expectedPerSecond * (cap - 1))
		expect.equal(after(cap), expectedPerSecond * cap)
		expect.equal(after(cap + 1), expectedPerSecond * cap)
		expect.equal(after(cap * 12), expectedPerSecond * cap) -- a day away pays the same as 2 hours
	end)
end
