--!strict
-- Judges capture shots on the server. The client only says "aim at this
-- critter" and "shoot"; the server checks range, reload and the timing window
-- against its own clock, applies Perfect / Good / Miss, rolls a mutation on
-- catch and adds the critter to the profile.
--
-- Shot progress per critter is kept per player, so one player's Good shots do
-- not help another. A Miss makes the critter flee and stops that player
-- aiming at it for the flee time.

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BaseDefs = require(ReplicatedStorage.Shared.BaseDefs)
local CaptureDefs = require(ReplicatedStorage.Shared.CaptureDefs)
local CritterDefs = require(ReplicatedStorage.Shared.CritterDefs)
local LauncherDefs = require(ReplicatedStorage.Shared.LauncherDefs)
local CaptureRules = require(script.Parent.CaptureRules)
local DataService = require(script.Parent.DataService)
local PlotService = require(script.Parent.PlotService)
local RemoteGuard = require(script.Parent.RemoteGuard)
local SpawnService = require(script.Parent.SpawnService)

local CaptureService = {}

type Aim = { spawnId: string, startedAt: number }
type State = {
	aim: Aim?,
	lastShotAt: number,
	hitsLeft: { [string]: number }, -- spawnId -> bubble hits still needed
	blockedUntil: { [string]: number }, -- spawnId -> time this player may aim again
}

local rng = Random.new()
local states: { [Player]: State } = {}

local function now(): number
	return workspace:GetServerTimeNow()
end

local function getState(player: Player): State
	local state = states[player]
	if state == nil then
		state = { aim = nil, lastShotAt = -math.huge, hitsLeft = {}, blockedUntil = {} }
		states[player] = state
	end
	return state
end

local function stat(profile: DataService.Profile, statId: LauncherDefs.StatId): number
	return LauncherDefs.valueAt(statId, profile.launcherLevels[statId])
end

local function rootPosition(player: Player): Vector3?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root.Position
	end
	return nil
end

-- True if the critter is within the player's Range. Sends a notice if not.
local function checkRange(player: Player, profile: DataService.Profile, critterPosition: Vector3): boolean
	local position = rootPosition(player)
	if position == nil then
		return false
	end
	if (position - critterPosition).Magnitude > stat(profile, "Range") + CaptureDefs.RANGE_TOLERANCE then
		RemoteGuard.notify(player, "Capture.OutOfRange")
		return false
	end
	return true
end

-- True if the player has somewhere to keep one more critter. Sends a notice if not.
local function checkRoom(player: Player, profile: DataService.Profile): boolean
	if PlotService.freePedestal(profile) or PlotService.vaultCount(profile) < BaseDefs.VAULT_SIZE then
		return true
	end
	RemoteGuard.notify(player, "Notices.VaultFull")
	return false
end

local function isReloading(state: State, profile: DataService.Profile, time: number): boolean
	return time - state.lastShotAt < stat(profile, "Reload")
end

local function onAim(player: Player, payload: { spawnId: string })
	local profile = DataService.getProfile(player)
	if profile == nil then
		return
	end
	local state = getState(player)
	local time = now()
	local critter, position = SpawnService.get(payload.spawnId)
	if critter == nil or position == nil then
		return
	end
	if time < (state.blockedUntil[payload.spawnId] or 0) then
		RemoteGuard.notify(player, "Capture.Fled")
		return
	end
	if isReloading(state, profile, time) then
		RemoteGuard.notify(player, "Capture.Reloading")
		return
	end
	if not checkRange(player, profile, position) or not checkRoom(player, profile) then
		return
	end
	state.aim = { spawnId = payload.spawnId, startedAt = time }
	RemoteGuard.fire(player, "AimStarted", { spawnId = payload.spawnId, startedAt = time })
end

-- Adds a caught critter to the profile: on the first free pedestal, else the Vault.
local function award(player: Player, profile: DataService.Profile, critter: CritterDefs.Critter)
	local record = {
		uid = HttpService:GenerateGUID(false),
		critterId = critter.id,
		mutation = CaptureRules.rollMutation(rng:NextNumber(), stat(profile, "Luck")),
		pedestal = PlotService.freePedestal(profile),
	}
	table.insert(profile.critters, record)
	PlotService.refresh(player)
	RemoteGuard.fire(player, "CritterCaught", { record = table.clone(record) })
end

local function onShoot(player: Player, payload: { spawnId: string })
	local profile = DataService.getProfile(player)
	local state = states[player]
	local aim = state and state.aim
	if profile == nil or state == nil or aim == nil or aim.spawnId ~= payload.spawnId then
		return
	end
	state.aim = nil
	local time = now()
	local spawnId = payload.spawnId
	local critter, position = SpawnService.get(spawnId)
	if critter == nil or position == nil then
		return
	end
	if isReloading(state, profile, time) then
		RemoteGuard.notify(player, "Capture.Reloading")
		return
	end
	if not checkRange(player, profile, position) then
		return
	end
	state.lastShotAt = time

	-- Judge from the server clock, forgiving up to MAX_LAG_COMPENSATION of the
	-- player's one-way latency as measured by the server.
	local lag = math.clamp(player:GetNetworkPing() / 2, 0, CaptureDefs.MAX_LAG_COMPENSATION)
	local progress = (time - aim.startedAt - lag) / CaptureDefs.RING_SECONDS
	local result = CaptureDefs.judge(progress, critter.sweetSpot)

	local hitsLeft = state.hitsLeft[spawnId] or critter.hitsNeeded
	if result == "Perfect" then
		hitsLeft = 0
	elseif result == "Good" then
		hitsLeft = math.max(0, hitsLeft - stat(profile, "BubblePower"))
	end

	if result == "Miss" then
		state.hitsLeft[spawnId] = hitsLeft
		state.blockedUntil[spawnId] = time + CaptureDefs.FLEE_SECONDS
		local from = rootPosition(player) or position
		SpawnService.flee(spawnId, from)
		RemoteGuard.fire(player, "ShotResult", { spawnId = spawnId, result = result, hitsLeft = hitsLeft })
		return
	end

	if hitsLeft > 0 then
		state.hitsLeft[spawnId] = hitsLeft
		RemoteGuard.fire(player, "ShotResult", { spawnId = spawnId, result = result, hitsLeft = hitsLeft })
		return
	end

	-- Caught. Check room again: the profile may have changed since the aim.
	if not checkRoom(player, profile) then
		return
	end
	RemoteGuard.fire(player, "ShotResult", { spawnId = spawnId, result = result, hitsLeft = 0 })
	local caught = SpawnService.remove(spawnId)
	if caught then
		award(player, profile, caught)
	end
end

-- Call once at server start, after Remotes.init, DataService, PlotService and SpawnService.
function CaptureService.start()
	RemoteGuard.connect("AimAtCritter", onAim)
	RemoteGuard.connect("Shoot", onShoot)
	Players.PlayerRemoving:Connect(function(player)
		states[player] = nil
	end)
	SpawnService.onRemoved(function(spawnId)
		for _, state in states do
			state.hitsLeft[spawnId] = nil
			state.blockedUntil[spawnId] = nil
			if state.aim and state.aim.spawnId == spawnId then
				state.aim = nil
			end
		end
	end)
end

return table.freeze(CaptureService)
