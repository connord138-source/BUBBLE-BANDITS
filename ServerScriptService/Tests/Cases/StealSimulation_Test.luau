--!strict
-- 100 raids between two profiles, with both outcomes, through
-- RaidService.moveRecord: the in-memory steal step RaidService.transfer runs
-- before it saves (transfer itself needs two live players; the two-player
-- playtest covers it). After every raid the total critter count is unchanged,
-- every uid is unique, and no uid is on both profiles. Also sweeps every
-- combination of failed grab checks.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local BaseDefs = require(ReplicatedStorage.Shared.BaseDefs)
local CritterDefs = require(ReplicatedStorage.Shared.CritterDefs)
local ProfileSchema = require(ReplicatedStorage.Shared.ProfileSchema)
local RaidDefs = require(ReplicatedStorage.Shared.RaidDefs)
local RaidRules = require(ServerScriptService.Services.RaidRules)
local RaidService = require(ServerScriptService.Services.RaidService)

type Profile = ProfileSchema.Profile
type CritterRecord = ProfileSchema.CritterRecord

return function(t: any)
	local expect = t.expect

	-- A profile with `displayed` critters on its first pedestals and `vaulted`
	-- in its Vault, with uids prefixed by `tag`.
	local function makeProfile(tag: string, displayed: number, vaulted: number, rng: Random): Profile
		local profile = ProfileSchema.new(0)
		local critters: { CritterRecord } = {}
		local ids = {}
		for _, critter in CritterDefs.Critters do
			if critter.tier ~= "Secret" then
				table.insert(ids, critter.id)
			end
		end
		for i = 1, displayed + vaulted do
			table.insert(critters, {
				uid = `{tag}-{i}`,
				critterId = ids[rng:NextInteger(1, #ids)],
				mutation = if rng:NextNumber() < 0.2 then "Shiny" else nil,
				pedestal = if i <= displayed then i else nil,
			})
		end
		profile.critters = critters
		return profile
	end

	-- Every uid on either profile, and how many times it appears.
	local function census(a: Profile, b: Profile): ({ [string]: number }, number)
		local seen: { [string]: number } = {}
		local total = 0
		for _, profile in { a, b } do
			for _, record in profile.critters do
				seen[record.uid] = (seen[record.uid] or 0) + 1
				total += 1
			end
		end
		return seen, total
	end

	local function onProfile(profile: Profile, uid: string): CritterRecord?
		for _, record in profile.critters do
			if record.uid == uid then
				return record
			end
		end
		return nil
	end

	local function displayedOf(profile: Profile): { CritterRecord }
		local list = {}
		for _, record in profile.critters do
			if record.pedestal ~= nil then
				table.insert(list, record)
			end
		end
		return list
	end

	-- Pedestals are unique and unlocked on a profile.
	local function checkPedestals(profile: Profile)
		local used: { [number]: boolean } = {}
		for _, record in profile.critters do
			local pedestal = record.pedestal
			if pedestal ~= nil then
				expect.truthy(pedestal >= 1 and pedestal <= profile.pedestalCount)
				expect.falsy(used[pedestal])
				used[pedestal] = true
			end
		end
	end

	t.test("100 raids with both outcomes never duplicate or lose a critter", function()
		local rng = Random.new(77)
		local a = makeProfile("A", BaseDefs.STARTING_PEDESTALS, 4, rng)
		local b = makeProfile("B", BaseDefs.STARTING_PEDESTALS - 2, 2, rng)
		local _, startTotal = census(a, b)
		local raids, steals, kept, noRoom = 0, 0, 0, 0
		for _ = 1, 100 do
			-- Either player raids the other; the grab needs a displayed critter.
			local raider, defender = a, b
			if rng:NextNumber() < 0.5 then
				raider, defender = b, a
			end
			local targets = displayedOf(defender)
			if #targets == 0 then
				raider, defender = defender, raider
				targets = displayedOf(defender)
			end
			assert(#targets > 0, "neither profile has a displayed critter")
			local target = targets[rng:NextInteger(1, #targets)]
			local before = table.clone(target)
			raids += 1

			if rng:NextNumber() < 0.5 then
				-- Raider wins: the one steal step.
				local hadRoom = RaidService.hasRoom(raider)
				local moved = RaidService.moveRecord(defender, raider, target.uid)
				expect.equal(moved, hadRoom)
				if moved then
					steals += 1
					expect.equal(onProfile(defender, target.uid), nil)
					local now = onProfile(raider, target.uid) :: CritterRecord
					expect.truthy(now)
					expect.equal(now.critterId, before.critterId)
					expect.equal(now.mutation, before.mutation)
				else
					noRoom += 1
					expect.truthy(onProfile(defender, target.uid))
				end
			else
				-- Defender wins: the critter stays, the defender earns the bounty.
				kept += 1
				local coins = defender.coins
				defender.coins += RaidDefs.bounty(target.critterId, target.mutation)
				expect.truthy(defender.coins > coins)
				expect.truthy(onProfile(defender, target.uid))
				expect.equal(onProfile(raider, target.uid), nil)
			end

			local seen, total = census(a, b)
			expect.equal(total, startTotal)
			for _, n in seen do
				expect.equal(n, 1)
			end
			checkPedestals(a)
			checkPedestals(b)
		end
		print(string.format("[StealSim] %d raids: %d stolen, %d kept by the defender, %d refused for no room; %d critters before and after",
			raids, steals, kept, noRoom, startTotal))
		expect.equal(raids, 100)
		expect.truthy(steals > 0 and kept > 0)
	end)

	t.test("every combination of failed grab checks is refused", function()
		local good: RaidRules.GrabFacts = {
			ownerFound = true,
			isOwnCritter = false,
			displayed = true,
			raiderInRaid = false,
			ownerInRaid = false,
			ownerShielded = false,
			insideOwnerPlot = true,
			distance = RaidDefs.GRAB_DISTANCE,
			raiderHasRoom = true,
		}
		-- Each check, and how to make it fail.
		local breaks: { (RaidRules.GrabFacts) -> () } = {
			function(f) f.ownerFound = false end,
			function(f) f.isOwnCritter = true end,
			function(f) f.displayed = false end,
			function(f) f.raiderInRaid = true end,
			function(f) f.ownerInRaid = true end,
			function(f) f.ownerShielded = true end,
			function(f) f.insideOwnerPlot = false end,
			function(f) f.distance = RaidDefs.GRAB_DISTANCE + 0.01 end,
			function(f) f.raiderHasRoom = false end,
		}
		local combos = 0
		for mask = 0, 2 ^ #breaks - 1 do
			local facts = table.clone(good)
			for i, breakIt in breaks do
				if bit32.extract(mask, i - 1) == 1 then
					breakIt(facts)
				end
			end
			local ok = RaidRules.checkGrab(facts)
			expect.equal(ok, mask == 0)
			combos += 1
		end
		expect.equal(combos, 512)
	end)
end
