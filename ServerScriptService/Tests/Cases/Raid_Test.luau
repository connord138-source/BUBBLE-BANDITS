--!strict
-- Raid rules and the steal step, without players: every grab check
-- (RaidRules.checkGrab), the plot footprint, base shields, and
-- RaidService.moveRecord, the in-memory step RaidService.transfer runs on the
-- two profiles. A critter must never be on both profiles or on neither.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local BaseDefs = require(ReplicatedStorage.Shared.BaseDefs)
local ProfileSchema = require(ReplicatedStorage.Shared.ProfileSchema)
local RaidDefs = require(ReplicatedStorage.Shared.RaidDefs)
local RaidRules = require(ServerScriptService.Services.RaidRules)
local RaidService = require(ServerScriptService.Services.RaidService)

local NOW = 1_800_000_000 -- a fixed unix time

return function(t: any)
	local expect = t.expect

	-- Grab checks -----------------------------------------------------------

	local function goodFacts(): RaidRules.GrabFacts
		return {
			ownerFound = true,
			isOwnCritter = false,
			displayed = true,
			raiderInRaid = false,
			ownerInRaid = false,
			ownerShielded = false,
			insideOwnerPlot = true,
			distance = RaidDefs.GRAB_DISTANCE - 1,
			raiderHasRoom = true,
		}
	end

	local function check(change: (RaidRules.GrabFacts) -> ()): (boolean, string?)
		local facts = goodFacts()
		change(facts)
		return RaidRules.checkGrab(facts)
	end

	t.test("a grab that passes every check starts a raid", function()
		local ok, notice = RaidRules.checkGrab(goodFacts())
		expect.truthy(ok)
		expect.equal(notice, nil)
	end)

	t.test("a grab exactly at the grab distance is allowed", function()
		local ok = check(function(f)
			f.distance = RaidDefs.GRAB_DISTANCE
		end)
		expect.truthy(ok)
	end)

	-- Each failed check, with the notice the raider sees (nil = no notice).
	local failures: { { name: string, change: (RaidRules.GrabFacts) -> (), notice: string? } } = {
		{
			name = "owner not on the server",
			change = function(f)
				f.ownerFound = false
			end,
			notice = nil,
		},
		{
			name = "raider's own critter",
			change = function(f)
				f.isOwnCritter = true
			end,
			notice = nil,
		},
		{
			name = "critter in the Vault",
			change = function(f)
				f.displayed = false
			end,
			notice = nil,
		},
		{
			name = "raider already in a duel",
			change = function(f)
				f.raiderInRaid = true
			end,
			notice = "Notices.AlreadyInDuel",
		},
		{
			name = "owner already in a duel",
			change = function(f)
				f.ownerInRaid = true
			end,
			notice = "Notices.OwnerInDuel",
		},
		{
			name = "owner's base shielded",
			change = function(f)
				f.ownerShielded = true
			end,
			notice = "Notices.BaseShielded",
		},
		{
			name = "raider outside the owner's plot",
			change = function(f)
				f.insideOwnerPlot = false
			end,
			notice = "Notices.TooFarToGrab",
		},
		{
			name = "raider beyond the grab distance",
			change = function(f)
				f.distance = RaidDefs.GRAB_DISTANCE + 0.01
			end,
			notice = "Notices.TooFarToGrab",
		},
		{
			name = "raider has no room for the critter",
			change = function(f)
				f.raiderHasRoom = false
			end,
			notice = "Notices.NoRoomForCritter",
		},
	}
	for _, case in failures do
		t.test("a grab is refused: " .. case.name, function()
			local ok, notice = check(case.change)
			expect.falsy(ok)
			expect.equal(notice, case.notice)
		end)
	end

	-- Plot footprint ----------------------------------------------------------

	t.test("inside the plot means over its square footprint, at any height", function()
		local pivot = CFrame.lookAt(Vector3.new(145, 0, 0), Vector3.zero) -- rotated, like a real plot
		local size = 64
		expect.truthy(RaidRules.isInsidePlot(pivot, size, pivot.Position))
		expect.truthy(RaidRules.isInsidePlot(pivot, size, pivot:PointToWorldSpace(Vector3.new(31.9, 3, -31.9))))
		expect.truthy(RaidRules.isInsidePlot(pivot, size, pivot:PointToWorldSpace(Vector3.new(0, 40, 0))))
		expect.falsy(RaidRules.isInsidePlot(pivot, size, pivot:PointToWorldSpace(Vector3.new(32.1, 3, 0))))
		expect.falsy(RaidRules.isInsidePlot(pivot, size, pivot:PointToWorldSpace(Vector3.new(0, 3, -32.1))))
	end)

	-- Shields ----------------------------------------------------------------

	local function profileJoinedAt(firstJoin: number): ProfileSchema.Profile
		return ProfileSchema.new(firstJoin)
	end

	t.test("a new player's base is shielded for the first session", function()
		local profile = profileJoinedAt(NOW)
		local kind, endsAt = RaidRules.shield(profile, NOW + 1)
		expect.equal(kind, "FirstSession")
		expect.equal(endsAt, NOW + RaidDefs.FIRST_SESSION_SHIELD_SECONDS)
		local afterKind, afterEnds = RaidRules.shield(profile, NOW + RaidDefs.FIRST_SESSION_SHIELD_SECONDS)
		expect.equal(afterKind, nil)
		expect.equal(afterEnds, 0)
	end)

	t.test("after a raid the base is shielded for the raid shield time", function()
		local profile = profileJoinedAt(0)
		expect.equal(RaidRules.shield(profile, NOW), nil)
		RaidRules.applyRaidShield(profile, NOW)
		expect.equal(profile.lastRaidedAt, NOW)
		local kind, endsAt = RaidRules.shield(profile, NOW + 1)
		expect.equal(kind, "Raid")
		expect.equal(endsAt, NOW + RaidDefs.RAID_SHIELD_SECONDS)
		expect.equal(RaidRules.shield(profile, NOW + RaidDefs.RAID_SHIELD_SECONDS), nil)
	end)

	t.test("with both shields up, the later one shows", function()
		local profile = profileJoinedAt(NOW)
		profile.shieldUntil = NOW + 10 -- ends before the first-session shield
		expect.equal(RaidRules.shield(profile, NOW + 1), "FirstSession")
		profile.shieldUntil = NOW + RaidDefs.FIRST_SESSION_SHIELD_SECONDS + 60 -- ends after it
		expect.equal(RaidRules.shield(profile, NOW + 1), "Raid")
	end)

	t.test("raiding ends the raider's raid shield", function()
		local profile = profileJoinedAt(0)
		RaidRules.applyRaidShield(profile, NOW)
		expect.equal(RaidDefs.RAIDING_ENDS_OWN_SHIELD, true)
		expect.truthy(RaidRules.endOwnRaidShield(profile, NOW + 5))
		expect.equal(RaidRules.shield(profile, NOW + 5), nil)
		expect.falsy(RaidRules.endOwnRaidShield(profile, NOW + 6)) -- nothing left to end
	end)

	t.test("raiding never ends the first-session shield", function()
		local profile = profileJoinedAt(NOW)
		expect.falsy(RaidRules.endOwnRaidShield(profile, NOW + 5))
		expect.equal(RaidRules.shield(profile, NOW + 5), "FirstSession")
	end)

	-- The steal --------------------------------------------------------------

	local function profileWith(critters: { ProfileSchema.CritterRecord }): ProfileSchema.Profile
		local profile = ProfileSchema.new(0)
		profile.critters = critters
		return profile
	end

	local function count(profile: ProfileSchema.Profile, uid: string): number
		local n = 0
		for _, record in profile.critters do
			if record.uid == uid then
				n += 1
			end
		end
		return n
	end

	local function find(profile: ProfileSchema.Profile, uid: string): ProfileSchema.CritterRecord?
		for _, record in profile.critters do
			if record.uid == uid then
				return record
			end
		end
		return nil
	end

	t.test("a steal moves the critter onto the raider's first free pedestal", function()
		local defender = profileWith({
			{ uid = "keep", critterId = "puffkit", pedestal = 1 },
			{ uid = "prize", critterId = "prism_owl", mutation = "Golden", pedestal = 2 },
		})
		local raider = profileWith({ { uid = "mine", critterId = "moss_mouse", pedestal = 1 } })

		expect.truthy(RaidService.moveRecord(defender, raider, "prize"))

		expect.equal(count(defender, "prize"), 0)
		expect.equal(count(raider, "prize"), 1)
		expect.equal(#defender.critters, 1)
		expect.equal(#raider.critters, 2)
		local moved = find(raider, "prize") :: ProfileSchema.CritterRecord
		expect.equal(moved.critterId, "prism_owl")
		expect.equal(moved.mutation, "Golden")
		expect.equal(moved.pedestal, 2)
	end)

	t.test("a steal goes to the raider's Vault when every pedestal is taken", function()
		local full: { ProfileSchema.CritterRecord } = {}
		for i = 1, BaseDefs.STARTING_PEDESTALS do
			table.insert(full, { uid = "p" .. i, critterId = "puffkit", pedestal = i })
		end
		local raider = profileWith(full)
		local defender = profileWith({ { uid = "prize", critterId = "puffkit", pedestal = 3 } })

		expect.truthy(RaidService.moveRecord(defender, raider, "prize"))
		expect.equal((find(raider, "prize") :: ProfileSchema.CritterRecord).pedestal, nil)
	end)

	t.test("a steal moves nothing when the raider has no room", function()
		local critters: { ProfileSchema.CritterRecord } = {}
		for i = 1, BaseDefs.STARTING_PEDESTALS do
			table.insert(critters, { uid = "p" .. i, critterId = "puffkit", pedestal = i })
		end
		for i = 1, BaseDefs.VAULT_SIZE do
			table.insert(critters, { uid = "v" .. i, critterId = "puffkit" })
		end
		local raider = profileWith(critters)
		local defender = profileWith({ { uid = "prize", critterId = "puffkit", pedestal = 3 } })

		expect.falsy(RaidService.moveRecord(defender, raider, "prize"))
		expect.equal(count(defender, "prize"), 1)
		expect.equal(count(raider, "prize"), 0)
	end)

	t.test("a steal of a uid the defender does not own moves nothing", function()
		local defender = profileWith({ { uid = "a", critterId = "puffkit", pedestal = 1 } })
		local raider = profileWith({})
		expect.falsy(RaidService.moveRecord(defender, raider, "missing"))
		expect.equal(#defender.critters, 1)
		expect.equal(#raider.critters, 0)
	end)

	t.test("a steal never makes a second copy of a uid", function()
		local defender = profileWith({ { uid = "dup", critterId = "puffkit", pedestal = 1 } })
		local raider = profileWith({ { uid = "dup", critterId = "puffkit", pedestal = 1 } })
		expect.falsy(RaidService.moveRecord(defender, raider, "dup"))
		expect.equal(count(defender, "dup"), 1)
		expect.equal(count(raider, "dup"), 1)
	end)

	t.test("a player cannot steal from themselves", function()
		local profile = profileWith({ { uid = "a", critterId = "puffkit", pedestal = 1 } })
		expect.falsy(RaidService.moveRecord(profile, profile, "a"))
		expect.equal(count(profile, "a"), 1)
	end)

	t.test("a critter moved to the Vault after the grab is still at stake", function()
		local defender = profileWith({ { uid = "prize", critterId = "puffkit" } })
		local raider = profileWith({})
		expect.truthy(RaidService.moveRecord(defender, raider, "prize"))
		expect.equal(count(defender, "prize"), 0)
		expect.equal(count(raider, "prize"), 1)
	end)
end
