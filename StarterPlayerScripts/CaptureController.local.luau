--!strict
-- Client side of the capture shot. One input, mouse or touch:
--   1. Tap a wild critter: ask the server to start the timing ring.
--   2. Tap anywhere: shoot. The server judges the shot; this script only
--      draws the ring and shows what the server reports.
-- All UI is built here in code.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CaptureDefs = require(ReplicatedStorage.Shared.CaptureDefs)
local CritterDefs = require(ReplicatedStorage.Shared.CritterDefs)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Strings = require(ReplicatedStorage.Shared.Strings)

local WILD_TAG = "WildCritter" -- set by SpawnService
local AIM_REQUEST_TIMEOUT = 0.6 -- seconds to wait for the server before allowing another tap
local RING_GRACE = 0.25 -- seconds the ring may run past its end before it closes on its own

local COLORS = {
	Ring = Color3.fromRGB(255, 255, 255),
	Good = Color3.fromRGB(120, 220, 140),
	Perfect = Color3.fromRGB(255, 225, 90),
	Miss = Color3.fromRGB(255, 140, 140),
	Text = Color3.fromRGB(255, 255, 255),
	TextOutline = Color3.fromRGB(30, 30, 50),
}

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local aimRemote = Remotes.get("AimAtCritter")
local shootRemote = Remotes.get("Shoot")

type Aim = {
	spawnId: string,
	startedAt: number,
	model: Model,
	band: CaptureDefs.Band,
}

local aim: Aim? = nil
local aimRequestedAt = -math.huge

-- UI ----------------------------------------------------------------------

local gui = Instance.new("ScreenGui")
gui.Name = "CaptureGui"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 5

-- Covers the screen while the ring runs, so any tap is the shot.
local shootButton = Instance.new("TextButton")
shootButton.Name = "ShootButton"
shootButton.Size = UDim2.fromScale(1, 1)
shootButton.BackgroundTransparency = 1
shootButton.Text = ""
shootButton.AutoButtonColor = false
shootButton.Visible = false
shootButton.ZIndex = 10
shootButton.Parent = gui

local ringRoot = Instance.new("Frame")
ringRoot.Name = "Ring"
ringRoot.AnchorPoint = Vector2.new(0.5, 0.5)
ringRoot.BackgroundTransparency = 1
ringRoot.Visible = false
ringRoot.Parent = gui

-- A circle drawn as a stroke. With Inner stroke, the stroke covers from the
-- circle's edge inward by its thickness.
local function makeCircle(name: string, color: Color3, transparency: number, zIndex: number): (Frame, UIStroke)
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.5)
	frame.BackgroundTransparency = 1
	frame.ZIndex = zIndex
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = frame
	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Transparency = transparency
	stroke.BorderStrokePosition = Enum.BorderStrokePosition.Inner
	stroke.Parent = frame
	frame.Parent = ringRoot
	return frame, stroke
end

local goodBand, goodStroke = makeCircle("GoodBand", COLORS.Good, 0.35, 1)
local perfectBand, perfectStroke = makeCircle("PerfectBand", COLORS.Perfect, 0.1, 2)
local ring, ringStroke = makeCircle("ShrinkingRing", COLORS.Ring, 0, 3)
ringStroke.Thickness = 4

local message = Instance.new("TextLabel")
message.Name = "Message"
message.AnchorPoint = Vector2.new(0.5, 0.5)
message.Position = UDim2.fromScale(0.5, 0.2)
message.Size = UDim2.fromScale(0.6, 0.08)
message.BackgroundTransparency = 1
message.Font = Enum.Font.FredokaOne
message.TextScaled = true
message.TextColor3 = COLORS.Text
message.TextStrokeColor3 = COLORS.TextOutline
message.TextStrokeTransparency = 0
message.Text = ""
message.Visible = false
message.Parent = gui

gui.Parent = player:WaitForChild("PlayerGui")

local messageToken = 0
local function showMessage(text: string, color: Color3?)
	messageToken += 1
	local token = messageToken
	message.Text = text
	message.TextColor3 = color or COLORS.Text
	message.Visible = true
	task.delay(CaptureDefs.MESSAGE_SECONDS, function()
		if messageToken == token then
			message.Visible = false
		end
	end)
end

-- Looks up a Strings entry by a dotted path such as "Capture.OutOfRange".
local function lookup(path: string): string?
	local node: any = Strings
	for part in string.gmatch(path, "[^%.]+") do
		if typeof(node) ~= "table" then
			return nil
		end
		node = node[part]
	end
	return if typeof(node) == "string" then node else nil
end

-- Ring --------------------------------------------------------------------

local function maxDiameter(): number
	local size = camera.ViewportSize
	return math.min(size.X, size.Y) * CaptureDefs.RING_SCREEN_SHARE
end

-- Sizes a band circle to cover ring progress [from, to].
local function sizeBand(frame: Frame, stroke: UIStroke, from: number, to: number, full: number)
	local outer = full * (1 - from)
	local inner = full * (1 - to)
	frame.Size = UDim2.fromOffset(outer, outer)
	stroke.Thickness = math.max(1, (outer - inner) / 2)
end

local function endAim()
	aim = nil
	ringRoot.Visible = false
	shootButton.Visible = false
end

local function startAim(spawnId: string, startedAt: number)
	local model: Model? = nil
	for _, tagged in CollectionService:GetTagged(WILD_TAG) do
		if tagged:IsA("Model") and tagged:GetAttribute("SpawnId") == spawnId then
			model = tagged
			break
		end
	end
	local critterId = model and model:GetAttribute("CritterId")
	local critter = typeof(critterId) == "string" and CritterDefs.CritterById[critterId]
	if model == nil or not critter then
		return
	end
	aim = {
		spawnId = spawnId,
		startedAt = startedAt,
		model = model,
		band = CaptureDefs.band(critter.sweetSpot),
	}
	ringRoot.Visible = true
	shootButton.Visible = true
end

RunService.RenderStepped:Connect(function()
	local current = aim
	if current == nil then
		return
	end
	local progress = (workspace:GetServerTimeNow() - current.startedAt) / CaptureDefs.RING_SECONDS
	if current.model.Parent == nil or progress > 1 + RING_GRACE / CaptureDefs.RING_SECONDS then
		endAim()
		return
	end
	local screen, onScreen = camera:WorldToViewportPoint(current.model:GetPivot().Position)
	if onScreen then
		ringRoot.Position = UDim2.fromOffset(screen.X, screen.Y)
	end
	local full = maxDiameter()
	ringRoot.Size = UDim2.fromOffset(full, full)
	sizeBand(goodBand, goodStroke, current.band.goodFrom, current.band.goodTo, full)
	sizeBand(perfectBand, perfectStroke, current.band.perfectFrom, current.band.perfectTo, full)
	local diameter = full * math.clamp(1 - progress, 0, 1)
	ring.Size = UDim2.fromOffset(diameter, diameter)
end)

-- Input -------------------------------------------------------------------

local function requestAim(model: Model)
	if aim ~= nil or os.clock() - aimRequestedAt < AIM_REQUEST_TIMEOUT then
		return
	end
	local spawnId = model:GetAttribute("SpawnId")
	if typeof(spawnId) ~= "string" then
		return
	end
	aimRequestedAt = os.clock()
	aimRemote:FireServer({ spawnId = spawnId })
end

local function watchCritter(model: Instance)
	if not model:IsA("Model") then
		return
	end
	local detector = model:FindFirstChildOfClass("ClickDetector")
	if detector then
		detector.MouseClick:Connect(function()
			requestAim(model)
		end)
	end
end

CollectionService:GetInstanceAddedSignal(WILD_TAG):Connect(watchCritter)
for _, model in CollectionService:GetTagged(WILD_TAG) do
	watchCritter(model)
end

shootButton.Activated:Connect(function()
	local current = aim
	if current == nil then
		return
	end
	shootRemote:FireServer({ spawnId = current.spawnId })
	endAim()
end)

-- Server reports ------------------------------------------------------------

Remotes.get("AimStarted").OnClientEvent:Connect(function(payload: Remotes.AimStartedPayload)
	aimRequestedAt = -math.huge
	startAim(payload.spawnId, payload.startedAt)
end)

local RESULT_COLORS: { [string]: Color3 } = {
	Perfect = COLORS.Perfect,
	Good = COLORS.Good,
	Miss = COLORS.Miss,
}

Remotes.get("ShotResult").OnClientEvent:Connect(function(payload: Remotes.ShotResultPayload)
	showMessage(Strings.Capture[payload.result], RESULT_COLORS[payload.result])
end)

Remotes.get("CritterCaught").OnClientEvent:Connect(function(payload: Remotes.CritterCaughtPayload)
	local record = payload.record
	local critter = CritterDefs.CritterById[record.critterId]
	local name = if critter then critter.displayName else record.critterId
	if record.mutation then
		local mutation = CritterDefs.MutationById[record.mutation]
		showMessage(Strings.format(Strings.Capture.CaughtMutated, {
			mutation = if mutation then mutation.displayName else record.mutation,
			critter = name,
		}), COLORS.Perfect)
	else
		showMessage(Strings.format(Strings.Capture.Caught, { critter = name }), COLORS.Perfect)
	end
end)

Remotes.get("Notice").OnClientEvent:Connect(function(payload: Remotes.NoticePayload)
	aimRequestedAt = -math.huge
	local template = lookup(payload.key)
	if template then
		showMessage(Strings.format(template, payload.values or {}))
	end
end)
