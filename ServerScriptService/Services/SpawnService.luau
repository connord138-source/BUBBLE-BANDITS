--!strict
-- Spawns wild critters in the Meadow on a server timer, picked by the tier
-- weights in CritterDefs, up to a cap. Moves them by code (wander, rest, flee)
-- and removes them when their time is up or when they are caught. Every
-- player sees the same critters.
--
-- Each wild critter is a Model in World.Wilds.Meadow.Spawns named by its
-- spawn id, tagged "WildCritter", with attributes SpawnId and CritterId and a
-- ClickDetector the client listens to.

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local CaptureDefs = require(ReplicatedStorage.Shared.CaptureDefs)
local CritterDefs = require(ReplicatedStorage.Shared.CritterDefs)
local CaptureRules = require(script.Parent.CaptureRules)
local SpawnConfig = require(script.Parent.SpawnConfig)
local CritterPlaceholder = require(ServerScriptService.World.CritterPlaceholder)
local GrayboxLayout = require(ServerScriptService.World.GrayboxLayout)

local SpawnService = {}

SpawnService.TAG = "WildCritter"

type WildCritter = {
	spawnId: string,
	critter: CritterDefs.Critter,
	model: Model,
	position: Vector3,
	target: Vector3,
	restUntil: number,
	expiresAt: number,
	fleeUntil: number,
	fleeFrom: Vector3,
}

local rng = Random.new()
local wild: { [string]: WildCritter } = {}
local aliveCount = 0
local removedCallbacks: { (spawnId: string) -> () } = {}
local spawnsFolder: Folder? = nil
local groundY = 0
local started = false

local function clock(): number
	return os.clock()
end

-- Keeps a point on the Meadow, off the spawn pad and away from the edge.
local function clampToMeadow(point: Vector3): Vector3
	local flat = Vector2.new(point.X, point.Z)
	local outer = GrayboxLayout.MEADOW_RADIUS - SpawnConfig.EDGE_MARGIN
	local inner = GrayboxLayout.SPAWN_RADIUS + SpawnConfig.SPAWN_PAD_CLEARANCE
	local distance = flat.Magnitude
	if distance < 1e-3 then
		flat = Vector2.new(inner, 0)
	elseif distance > outer then
		flat = flat.Unit * outer
	elseif distance < inner then
		flat = flat.Unit * inner
	end
	return Vector3.new(flat.X, groundY, flat.Y)
end

local function randomMeadowPoint(): Vector3
	local inner = GrayboxLayout.SPAWN_RADIUS + SpawnConfig.SPAWN_PAD_CLEARANCE
	local outer = GrayboxLayout.MEADOW_RADIUS - SpawnConfig.EDGE_MARGIN
	-- sqrt spreads points evenly over the ring's area
	local radius = math.sqrt(rng:NextNumber(inner * inner, outer * outer))
	local angle = rng:NextNumber(0, math.pi * 2)
	return Vector3.new(math.cos(angle) * radius, groundY, math.sin(angle) * radius)
end

local function nextTarget(from: Vector3): Vector3
	local angle = rng:NextNumber(0, math.pi * 2)
	local distance = rng:NextNumber(SpawnConfig.WANDER_DISTANCE / 3, SpawnConfig.WANDER_DISTANCE)
	return clampToMeadow(from + Vector3.new(math.cos(angle), 0, math.sin(angle)) * distance)
end

local function place(entry: WildCritter, facing: Vector3)
	local flatFacing = Vector3.new(facing.X, 0, facing.Z)
	local look = if flatFacing.Magnitude > 1e-3 then entry.position + flatFacing else entry.position + Vector3.zAxis
	entry.model:PivotTo(CFrame.lookAt(entry.position, look))
end

local function spawnOne()
	local folder = spawnsFolder :: Folder
	local critter = CaptureRules.rollCritter(rng:NextNumber(), rng:NextNumber())
	local spawnId = HttpService:GenerateGUID(false)

	local model = CritterPlaceholder.create(critter.id)
	model.Name = spawnId
	model:SetAttribute("SpawnId", spawnId)
	model:SetAttribute("CritterId", critter.id)
	model:AddTag(SpawnService.TAG)
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic -- reaches clients whole, with its ClickDetector
	local detector = Instance.new("ClickDetector")
	detector.MaxActivationDistance = CaptureDefs.TAP_DISTANCE
	detector.Parent = model

	local now = clock()
	local position = randomMeadowPoint()
	local entry: WildCritter = {
		spawnId = spawnId,
		critter = critter,
		model = model,
		position = position,
		target = nextTarget(position),
		restUntil = now,
		expiresAt = now + rng:NextNumber(SpawnConfig.LIFETIME_MIN, SpawnConfig.LIFETIME_MAX),
		fleeUntil = 0,
		fleeFrom = position,
	}
	place(entry, entry.target - position)
	model.Parent = folder
	wild[spawnId] = entry
	aliveCount += 1
end

local function removeEntry(spawnId: string): WildCritter?
	local entry = wild[spawnId]
	if entry == nil then
		return nil
	end
	wild[spawnId] = nil
	aliveCount -= 1
	entry.model:Destroy()
	for _, callback in removedCallbacks do
		task.spawn(callback, spawnId)
	end
	return entry
end

local function step(dt: number)
	local now = clock()
	local expired = {}
	for spawnId, entry in wild do
		if now >= entry.expiresAt then
			table.insert(expired, spawnId)
			continue
		end
		local speed = entry.critter.moveSpeed
		local direction: Vector3
		if now < entry.fleeUntil then
			direction = entry.position - entry.fleeFrom
			direction = Vector3.new(direction.X, 0, direction.Z)
			if direction.Magnitude < 1e-3 then
				direction = Vector3.xAxis
			end
			speed *= CaptureDefs.FLEE_SPEED_MULTIPLIER
		elseif now < entry.restUntil then
			continue
		else
			direction = entry.target - entry.position
			if direction.Magnitude <= speed * dt then
				entry.position = entry.target
				entry.target = nextTarget(entry.position)
				entry.restUntil = now + rng:NextNumber(SpawnConfig.PAUSE_MIN, SpawnConfig.PAUSE_MAX)
				place(entry, direction)
				continue
			end
		end
		local move = direction.Unit * speed * dt
		entry.position = clampToMeadow(entry.position + move)
		place(entry, move)
	end
	for _, spawnId in expired do
		removeEntry(spawnId)
	end
end

-- Call once at server start, after GrayboxBuilder.build.
function SpawnService.start()
	assert(not started, "SpawnService.start called twice")
	started = true
	local world = workspace:FindFirstChild(GrayboxLayout.FOLDER_NAME)
	local wilds = world and world:FindFirstChild("Wilds")
	local meadow = wilds and wilds:FindFirstChild("Meadow")
	assert(meadow, "SpawnService.start: build the world first")
	groundY = GrayboxLayout.MEADOW_THICKNESS + CritterPlaceholder.standHeight()

	local folder = Instance.new("Folder")
	folder.Name = "Spawns"
	folder.Parent = meadow
	spawnsFolder = folder

	for _ = 1, math.min(SpawnConfig.FIRST_WAVE, SpawnConfig.MAX_ALIVE) do
		spawnOne()
	end
	task.spawn(function()
		while true do
			task.wait(SpawnConfig.SPAWN_INTERVAL)
			if aliveCount < SpawnConfig.MAX_ALIVE then
				spawnOne()
			end
		end
	end)
	RunService.Heartbeat:Connect(step)
end

-- A wild critter's id and current position, or nil if it is gone.
function SpawnService.get(spawnId: string): (CritterDefs.Critter?, Vector3?)
	local entry = wild[spawnId]
	if entry == nil then
		return nil, nil
	end
	return entry.critter, entry.position
end

-- Removes a wild critter, e.g. once it is caught. Returns its critter, or nil
-- if it was already gone.
function SpawnService.remove(spawnId: string): CritterDefs.Critter?
	local entry = removeEntry(spawnId)
	return entry and entry.critter
end

-- Makes a wild critter run away from a point for the flee time.
function SpawnService.flee(spawnId: string, from: Vector3)
	local entry = wild[spawnId]
	if entry then
		entry.fleeUntil = clock() + CaptureDefs.FLEE_SECONDS
		entry.fleeFrom = from
		entry.restUntil = 0
	end
end

-- Calls `callback(spawnId)` whenever a wild critter is removed for any reason.
function SpawnService.onRemoved(callback: (spawnId: string) -> ())
	table.insert(removedCallbacks, callback)
end

-- Number of wild critters alive now.
function SpawnService.count(): number
	return aliveCount
end

return table.freeze(SpawnService)
