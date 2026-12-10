--!strict
-- Capture validation: shots out of range, during reload, or outside the
-- timing window are rejected. Uses the CaptureRules checks and
-- CaptureDefs.judge that CaptureService runs on every shot, with the
-- launcher stats from LauncherDefs.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local CaptureDefs = require(ReplicatedStorage.Shared.CaptureDefs)
local CritterDefs = require(ReplicatedStorage.Shared.CritterDefs)
local LauncherDefs = require(ReplicatedStorage.Shared.LauncherDefs)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local CaptureRules = require(ServerScriptService.Services.CaptureRules)

return function(t: any)
	local expect = t.expect

	t.test("shots out of range are rejected, at every Range level", function()
		local stat = LauncherDefs.StatById.Range
		for level = 0, stat.maxLevel do
			local range = LauncherDefs.valueAt("Range", level)
			local reach = range + CaptureDefs.RANGE_TOLERANCE
			local origin = Vector3.new(10, 3, -20)
			expect.truthy(CaptureRules.inRange(origin, origin + Vector3.new(reach, 0, 0), range))
			expect.falsy(CaptureRules.inRange(origin, origin + Vector3.new(reach + 0.01, 0, 0), range))
			expect.falsy(CaptureRules.inRange(origin, origin + Vector3.new(0, 0, -(reach * 3)), range))
		end
	end)

	t.test("shots during reload are rejected, at every Reload level", function()
		local stat = LauncherDefs.StatById.Reload
		for level = 0, stat.maxLevel do
			local reload = LauncherDefs.valueAt("Reload", level)
			local last = 500
			expect.truthy(CaptureRules.isReloading(last, reload, last))
			expect.truthy(CaptureRules.isReloading(last, reload, last + reload - 0.01))
			-- Just after the reload ends (reload values like 1.6 - 0.1 carry float noise).
			expect.falsy(CaptureRules.isReloading(last, reload, last + reload + 1e-6))
		end
		-- A player who has never shot is never reloading.
		expect.falsy(CaptureRules.isReloading(-math.huge, LauncherDefs.valueAt("Reload", 0), 0))
	end)

	t.test("shots outside the timing window are a Miss for every critter", function()
		local startedAt = 1000
		for _, critter in CritterDefs.Critters do
			local band = CaptureDefs.band(critter.sweetSpot)
			local function shotAt(progress: number, ping: number): string
				local now = startedAt + progress * CaptureDefs.RING_SECONDS
				return CaptureDefs.judge(CaptureRules.shotProgress(startedAt, now, ping), critter.sweetSpot)
			end
			-- Inside the window on a perfect connection.
			expect.equal(shotAt(CaptureDefs.SWEET_SPOT_CENTER, 0), "Perfect")
			expect.truthy(shotAt(band.goodFrom + 0.01, 0) ~= "Miss")
			-- Too early, too late, and long after the ring closed.
			expect.equal(shotAt(band.goodFrom - 0.01, 0), "Miss")
			expect.equal(shotAt(band.goodTo + 0.01, 0), "Miss")
			expect.equal(shotAt(1.5, 0), "Miss")
			expect.equal(shotAt(0, 0), "Miss")
		end
	end)

	t.test("lag allowance is capped, so a high ping cannot move a late shot into the window", function()
		local critter = CritterDefs.Critters[1]
		local band = CaptureDefs.band(critter.sweetSpot)
		local startedAt = 0
		-- Arrives just past the window plus the largest allowance.
		local late = startedAt + band.goodTo * CaptureDefs.RING_SECONDS + CaptureDefs.MAX_LAG_COMPENSATION + 0.02
		for _, ping in { 0, 0.3, 1, 10 } do
			local progress = CaptureRules.shotProgress(startedAt, late, ping)
			expect.equal(CaptureDefs.judge(progress, critter.sweetSpot), "Miss")
		end
		-- A shot exactly on time stays on time with a moderate ping.
		local onTime = startedAt + CaptureDefs.SWEET_SPOT_CENTER * CaptureDefs.RING_SECONDS + 0.05
		expect.equal(CaptureDefs.judge(CaptureRules.shotProgress(startedAt, onTime, 0.1), critter.sweetSpot), "Perfect")
	end)

	t.test("malformed aim and shoot payloads are rejected before any check runs", function()
		for _, name in { "AimAtCritter", "Shoot" } :: { Remotes.RemoteName } do
			local validate = Remotes.Definitions[name].validate :: (any) -> boolean
			expect.truthy(validate({ spawnId = "abc" }))
			expect.falsy(validate(nil))
			expect.falsy(validate("abc"))
			expect.falsy(validate({}))
			expect.falsy(validate({ spawnId = 5 }))
			expect.falsy(validate({ spawnId = "" }))
			expect.falsy(validate({ spawnId = string.rep("x", 65) }))
		end
	end)
end
