--!strict
-- Tests for the capture rules (CaptureDefs.judge, CaptureRules) and the
-- remote rate limiter, plus a check of the live Wilds while in Play.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local CaptureDefs = require(ReplicatedStorage.Shared.CaptureDefs)
local CritterDefs = require(ReplicatedStorage.Shared.CritterDefs)
local CaptureRules = require(ServerScriptService.Services.CaptureRules)
local RemoteGuard = require(ServerScriptService.Services.RemoteGuard)
local SpawnConfig = require(ServerScriptService.Services.SpawnConfig)
local GrayboxLayout = require(ServerScriptService.World.GrayboxLayout)

return function(t: any)
	local expect = t.expect

	-- The centre of the sweet spot is Perfect, its edge is Good, outside is a Miss.
	t.test("shots are judged Perfect, Good or Miss by ring progress", function()
		local sweetSpot = 0.3
		local band = CaptureDefs.band(sweetSpot)
		expect.equal(CaptureDefs.judge(CaptureDefs.SWEET_SPOT_CENTER, sweetSpot), "Perfect")
		expect.equal(CaptureDefs.judge(band.goodFrom + 0.001, sweetSpot), "Good")
		expect.equal(CaptureDefs.judge(band.goodTo - 0.001, sweetSpot), "Good")
		expect.equal(CaptureDefs.judge(band.goodFrom - 0.001, sweetSpot), "Miss")
		expect.equal(CaptureDefs.judge(band.goodTo + 0.001, sweetSpot), "Miss")
		expect.equal(CaptureDefs.judge(0, sweetSpot), "Miss")
		expect.equal(CaptureDefs.judge(1.5, sweetSpot), "Miss")
	end)

	-- Every critter's sweet spot fits inside the ring.
	t.test("every sweet spot fits inside the ring", function()
		for _, critter in CritterDefs.Critters do
			local band = CaptureDefs.band(critter.sweetSpot)
			expect.truthy(band.goodFrom > 0 and band.goodTo < 1)
		end
	end)

	-- Rolls at the bottom and top of [0, 1) land on the most and least common tiers.
	t.test("tier rolls follow the weight order", function()
		expect.equal(CaptureRules.rollTier(0), "Common")
		expect.equal(CaptureRules.rollTier(0.9999999), "Mythic")
		expect.equal(CaptureRules.rollTier(0.6), "Uncommon") -- Common covers the first 60%
	end)

	-- Secret critters never spawn in the Wilds.
	t.test("rolled critters are never Secret", function()
		for i = 0, 999 do
			local critter = CaptureRules.rollCritter(i / 1000, (i * 7 % 1000) / 1000)
			expect.truthy(critter.tier ~= "Secret")
		end
	end)

	-- Mutation thresholds match CritterDefs chances, scaled by Luck.
	t.test("mutation rolls match the chances and scale with Luck", function()
		expect.equal(CaptureRules.rollMutation(0, 1), "Rainbow")
		expect.equal(CaptureRules.rollMutation(0.0005, 1), "Rainbow")
		expect.equal(CaptureRules.rollMutation(0.005, 1), "Golden")
		expect.equal(CaptureRules.rollMutation(0.03, 1), "Shiny")
		expect.equal(CaptureRules.rollMutation(0.07, 1), nil)
		-- Luck x2 doubles every chance, so 0.07 is now inside Shiny (0.022 + 0.1).
		expect.equal(CaptureRules.rollMutation(0.07, 2), "Shiny")
	end)

	-- The rate limiter allows `count` calls per window, then frees up as calls age out.
	t.test("the rate limiter blocks calls over the limit", function()
		local time = 0
		local limiter = RemoteGuard.newRateLimiter(2, 1, function()
			return time
		end)
		expect.truthy(limiter:allow("a"))
		expect.truthy(limiter:allow("a"))
		expect.falsy(limiter:allow("a"))
		expect.truthy(limiter:allow("b")) -- keys are separate
		time = 1
		expect.truthy(limiter:allow("a"))
	end)

	-- Live check: wild critters exist, stay under the cap and stay on the Meadow.
	t.test("wild critters stay under the cap and on the Meadow", function()
		local world = workspace:FindFirstChild(GrayboxLayout.FOLDER_NAME)
		local spawns = world and world:FindFirstChild("Wilds")
		spawns = spawns and spawns:FindFirstChild("Meadow")
		spawns = spawns and spawns:FindFirstChild("Spawns")
		assert(spawns, "no Spawns folder; run in Play")
		local models = spawns:GetChildren()
		expect.truthy(#models > 0)
		expect.truthy(#models <= SpawnConfig.MAX_ALIVE)
		for _, model in models do
			assert(model:IsA("Model"))
			expect.truthy(model:HasTag("WildCritter"))
			expect.truthy(model:FindFirstChildOfClass("ClickDetector"))
			local position = model:GetPivot().Position
			expect.truthy(Vector2.new(position.X, position.Z).Magnitude <= GrayboxLayout.MEADOW_RADIUS)
		end
	end)
end
