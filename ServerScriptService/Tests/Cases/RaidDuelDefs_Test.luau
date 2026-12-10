--!strict
-- M2 shared contracts: RaidDefs, DuelDefs, the new remotes and strings.
-- Checks the decided rules are what the definitions say, and that every new
-- client remote rejects malformed payloads.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BaseDefs = require(ReplicatedStorage.Shared.BaseDefs)
local DuelDefs = require(ReplicatedStorage.Shared.DuelDefs)
local RaidDefs = require(ReplicatedStorage.Shared.RaidDefs)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Strings = require(ReplicatedStorage.Shared.Strings)

return function(t: any)
	local expect = t.expect

	t.test("raid and duel rules match the GDD and the M2 decisions", function()
		expect.equal(RaidDefs.FIRST_SESSION_SHIELD_SECONDS, 15 * 60)
		expect.equal(RaidDefs.RAID_SHIELD_SECONDS, 3 * 60)
		expect.equal(RaidDefs.DEFEND_PROMPT_SECONDS, 5)
		expect.equal(RaidDefs.ARENA_SLOTS, 4)
		expect.equal(DuelDefs.POINTS_TO_WIN, 2)
		expect.equal(DuelDefs.TIME_CAP_SECONDS, 60)
		expect.equal(DuelDefs.TIE_WINNER, "Defender")
	end)

	t.test("the bubble speeds up on each return and stops at the minimum", function()
		local flight = DuelDefs.SERVE_FLIGHT_SECONDS
		for _ = 1, 100 do
			local nextFlight = DuelDefs.nextFlight(flight)
			expect.truthy(nextFlight <= flight)
			expect.truthy(nextFlight >= DuelDefs.MIN_FLIGHT_SECONDS)
			flight = nextFlight
		end
		expect.equal(flight, DuelDefs.MIN_FLIGHT_SECONDS)
	end)

	t.test("a bigger base gets a steadier Guard Bot, within the set range", function()
		local previous = math.huge
		for pedestals = BaseDefs.STARTING_PEDESTALS, BaseDefs.PEDESTAL_CAP do
			local spread = DuelDefs.guardBotSpread(pedestals)
			expect.truthy(spread < previous)
			previous = spread
		end
		expect.equal(DuelDefs.guardBotSpread(BaseDefs.STARTING_PEDESTALS), DuelDefs.GUARD_BOT_SPREAD_AT_MIN_LEVEL)
		expect.equal(DuelDefs.guardBotSpread(BaseDefs.PEDESTAL_CAP), DuelDefs.GUARD_BOT_SPREAD_AT_MAX_LEVEL)
		expect.equal(DuelDefs.guardBotSpread(0), DuelDefs.GUARD_BOT_SPREAD_AT_MIN_LEVEL)
		expect.equal(DuelDefs.guardBotSpread(999), DuelDefs.GUARD_BOT_SPREAD_AT_MAX_LEVEL)
	end)

	t.test("the defender's bounty follows the critter's income, with a floor", function()
		-- pebble_pup is Common (1 coin/s).
		expect.equal(RaidDefs.bounty("pebble_pup", nil), math.max(RaidDefs.BOUNTY_MIN, RaidDefs.BOUNTY_INCOME_SECONDS))
		-- cloud_whale is Legendary (300 coins/s); Golden is x5.
		expect.equal(RaidDefs.bounty("cloud_whale", nil), 300 * RaidDefs.BOUNTY_INCOME_SECONDS)
		expect.equal(RaidDefs.bounty("cloud_whale", "Golden"), 300 * 5 * RaidDefs.BOUNTY_INCOME_SECONDS)
		expect.equal(RaidDefs.bounty("not_a_critter", nil), RaidDefs.BOUNTY_MIN)
	end)

	t.test("malformed grab, accept and return payloads are rejected", function()
		local cases: { [Remotes.RemoteName]: string } = {
			GrabCritter = "uid",
			AcceptDefend = "duelId",
			ReturnBubble = "duelId",
		}
		for name, field in cases do
			local def = Remotes.Definitions[name]
			expect.equal(def.direction, "ToServer")
			expect.truthy(def.rateLimit ~= nil)
			local validate = def.validate :: (any) -> boolean
			expect.truthy(validate({ [field] = "abc" }))
			expect.falsy(validate(nil))
			expect.falsy(validate("abc"))
			expect.falsy(validate({}))
			expect.falsy(validate({ [field] = 5 }))
			expect.falsy(validate({ [field] = "" }))
			expect.falsy(validate({ [field] = string.rep("x", 65) }))
		end
	end)

	t.test("every new notice and duel line has text", function()
		for _, key in { "BaseShielded", "TooFarToGrab", "OwnerInDuel", "AlreadyInDuel", "NoRoomForCritter", "ShieldEndedByRaid" } do
			expect.truthy(typeof((Strings.Notices :: any)[key]) == "string")
		end
		expect.equal(Strings.formatClock(125), "2:05")
		expect.equal(Strings.formatClock(0.2), "0:01")
		expect.equal(Strings.formatClock(-3), "0:00")
	end)
end
