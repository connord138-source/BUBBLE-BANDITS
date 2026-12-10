--!strict
-- Tests for income math (IncomeRules), purchases (UpgradeService), moving
-- critters (PlotService.moveCritter) and coin formatting. Uses made-up
-- profiles only; no player is needed.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local BaseDefs = require(ReplicatedStorage.Shared.BaseDefs)
local CritterDefs = require(ReplicatedStorage.Shared.CritterDefs)
local LauncherDefs = require(ReplicatedStorage.Shared.LauncherDefs)
local ProfileSchema = require(ReplicatedStorage.Shared.ProfileSchema)
local Strings = require(ReplicatedStorage.Shared.Strings)
local IncomeRules = require(ServerScriptService.Services.IncomeRules)
local PlotService = require(ServerScriptService.Services.PlotService)
local UpgradeService = require(ServerScriptService.Services.UpgradeService)

return function(t: any)
	local expect = t.expect

	local function firstOfTier(tierId: string): string
		for _, critter in CritterDefs.Critters do
			if critter.tier == tierId then
				return critter.id
			end
		end
		error(`no critter in tier {tierId}`)
	end

	local function record(uid: string, critterId: string, pedestal: number?, mutation: CritterDefs.MutationId?)
		return { uid = uid, critterId = critterId, pedestal = pedestal, mutation = mutation }
	end

	local common = firstOfTier("Common")
	local rare = firstOfTier("Rare")
	local commonIncome = CritterDefs.TierById.Common.baseIncome
	local rareIncome = CritterDefs.TierById.Rare.baseIncome
	local golden = CritterDefs.MutationById.Golden.incomeMultiplier

	t.test("displayed critters earn tier income times mutation; the Vault earns nothing", function()
		local profile = ProfileSchema.new(0)
		profile.critters = {
			record("a", common, 1),
			record("b", rare, 2, "Golden"),
			record("c", rare, nil), -- Vault
		}
		expect.equal(IncomeRules.ratePerSecond(profile), commonIncome + rareIncome * golden)
	end)

	t.test("locked or doubled-up pedestals do not earn", function()
		local profile = ProfileSchema.new(0)
		profile.critters = {
			record("a", common, 1),
			record("b", common, 1), -- same pedestal: counted once
			record("c", common, BaseDefs.STARTING_PEDESTALS + 1), -- locked
		}
		expect.equal(IncomeRules.ratePerSecond(profile), commonIncome)
	end)

	t.test("offline earnings pay for time away and stop at the cap", function()
		local profile = ProfileSchema.new(0)
		profile.critters = { record("a", common, 1) }
		profile.lastSeen = 1000
		expect.equal(IncomeRules.offlineEarnings(profile, 1000 + 60), 60 * commonIncome)
		local cap = BaseDefs.OFFLINE_EARNINGS_CAP_SECONDS
		expect.equal(IncomeRules.offlineEarnings(profile, 1000 + cap * 5), cap * commonIncome)
		expect.equal(IncomeRules.offlineEarnings(profile, 900), 0) -- clock behind the save
		profile.lastSeen = 0 -- never saved
		expect.equal(IncomeRules.offlineEarnings(profile, 5000), 0)
	end)

	t.test("launcher levels cost coins and stop at max", function()
		local profile = ProfileSchema.new(0)
		local cost = LauncherDefs.nextCost("Range", 0) :: number
		profile.coins = cost - 1
		expect.equal(UpgradeService.buyLauncherLevel(profile, "Range"), "Notices.NotEnoughCoins")
		expect.equal(profile.launcherLevels.Range, 0)
		expect.equal(profile.coins, cost - 1)

		profile.coins = cost
		expect.equal(UpgradeService.buyLauncherLevel(profile, "Range"), nil)
		expect.equal(profile.launcherLevels.Range, 1)
		expect.equal(profile.coins, 0)

		profile.coins = 10 ^ 9
		profile.launcherLevels.Range = LauncherDefs.StatById.Range.maxLevel
		expect.equal(UpgradeService.buyLauncherLevel(profile, "Range"), "Notices.MaxLevel")
		expect.equal(profile.coins, 10 ^ 9)
	end)

	t.test("pedestals cost coins and stop at the cap", function()
		local profile = ProfileSchema.new(0)
		local cost = BaseDefs.nextPedestalCost(profile.pedestalCount) :: number
		profile.coins = cost - 1
		expect.equal(UpgradeService.buyPedestal(profile), "Notices.NotEnoughCoins")
		profile.coins = cost
		expect.equal(UpgradeService.buyPedestal(profile), nil)
		expect.equal(profile.pedestalCount, BaseDefs.STARTING_PEDESTALS + 1)
		expect.equal(profile.coins, 0)

		profile.coins = 10 ^ 9
		profile.pedestalCount = BaseDefs.PEDESTAL_CAP
		expect.equal(UpgradeService.buyPedestal(profile), "Notices.PedestalCapReached")
		expect.equal(profile.pedestalCount, BaseDefs.PEDESTAL_CAP)
	end)

	t.test("critters move between free pedestals and the Vault", function()
		local profile = ProfileSchema.new(0)
		profile.critters = { record("a", common, 1), record("b", common, nil) }

		expect.deepEqual({ PlotService.moveCritter(profile, "b", 1) }, { false, "Notices.PedestalsFull" })
		expect.deepEqual({ PlotService.moveCritter(profile, "b", BaseDefs.STARTING_PEDESTALS + 1) }, { false })
		expect.deepEqual({ PlotService.moveCritter(profile, "missing", 2) }, { false })
		expect.equal(profile.critters[2].pedestal, nil)

		expect.deepEqual({ PlotService.moveCritter(profile, "b", 2) }, { true })
		expect.equal(profile.critters[2].pedestal, 2)
		expect.deepEqual({ PlotService.moveCritter(profile, "a") }, { true })
		expect.equal(profile.critters[1].pedestal, nil)
	end)

	t.test("a full Vault refuses another critter", function()
		local profile = ProfileSchema.new(0)
		for index = 1, BaseDefs.VAULT_SIZE do
			table.insert(profile.critters, record("v" .. index, common, nil))
		end
		table.insert(profile.critters, record("shown", common, 1))
		expect.deepEqual({ PlotService.moveCritter(profile, "shown") }, { false, "Notices.VaultFull" })
		expect.equal(profile.critters[#profile.critters].pedestal, 1)
	end)

	t.test("coin counts get thousands separators", function()
		expect.equal(Strings.formatCount(0), "0")
		expect.equal(Strings.formatCount(999), "999")
		expect.equal(Strings.formatCount(1000), "1,000")
		expect.equal(Strings.formatCount(123456), "123,456")
		expect.equal(Strings.formatCount(1234567.9), "1,234,567")
		expect.equal(Strings.formatCount(-2500), "-2,500")
	end)
end
