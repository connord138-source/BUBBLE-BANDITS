--!strict
-- Client side of raids. Built in code.
--   * Tap a critter on a rival's pedestal (mouse or touch) to grab it. The
--     server runs every check and answers with a notice if the grab fails.
--   * When someone grabs one of your critters, a pulsing Defend! button pops
--     up with the critter's colour and a shrinking time bar. Tap it before the
--     bar runs out to duel in person; otherwise the Guard Bot defends.
-- Icons, colour and motion carry the meaning; text is a backup.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local CritterDefs = require(ReplicatedStorage.Shared.CritterDefs)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Strings = require(ReplicatedStorage.Shared.Strings)

local DISPLAYED_TAG = "DisplayedCritter" -- set by PlotService
local GRAB_COOLDOWN = 0.5 -- seconds between grab requests from this client

-- Layout, as fractions of the screen's short side.
local PROMPT_BUTTON_SIZE = 0.3
local PROMPT_POSITION = UDim2.fromScale(0.5, 0.62)
local PULSE_SCALE = 1.12
local PULSE_SECONDS = 0.35

local COLORS = {
	Shield = Color3.fromRGB(120, 200, 255),
	ShieldRim = Color3.fromRGB(255, 255, 255),
	Bar = Color3.fromRGB(255, 225, 90),
	BarBack = Color3.fromRGB(35, 40, 60),
	Text = Color3.fromRGB(255, 255, 255),
	TextOutline = Color3.fromRGB(30, 30, 50),
}

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local grabRemote = Remotes.get("GrabCritter")
local acceptRemote = Remotes.get("AcceptDefend")

local lastGrabAt = -math.huge

-- Grab ---------------------------------------------------------------------

-- The plot model a displayed critter stands on (its Critters folder's parent).
local function plotOf(model: Model): Instance?
	local folder = model.Parent
	return folder and folder.Parent
end

local function requestGrab(model: Model)
	local plot = plotOf(model)
	if plot == nil or plot:GetAttribute("OwnerUserId") == player.UserId then
		return -- your own critter
	end
	local uid = model:GetAttribute("Uid")
	if typeof(uid) ~= "string" or os.clock() - lastGrabAt < GRAB_COOLDOWN then
		return
	end
	lastGrabAt = os.clock()
	grabRemote:FireServer({ uid = uid })
end

local function watchCritter(model: Instance)
	if not model:IsA("Model") then
		return
	end
	local detector = model:FindFirstChildOfClass("ClickDetector")
	if detector then
		detector.MouseClick:Connect(function()
			requestGrab(model)
		end)
	end
end

CollectionService:GetInstanceAddedSignal(DISPLAYED_TAG):Connect(watchCritter)
for _, model in CollectionService:GetTagged(DISPLAYED_TAG) do
	watchCritter(model)
end

-- Defend prompt UI -------------------------------------------------------------

local gui = Instance.new("ScreenGui")
gui.Name = "RaidGui"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 6 -- above CaptureGui, so the prompt wins over an aim in progress
gui.Enabled = false

local promptButton = Instance.new("TextButton")
promptButton.Name = "DefendButton"
promptButton.AnchorPoint = Vector2.new(0.5, 0.5)
promptButton.Position = PROMPT_POSITION
promptButton.BackgroundColor3 = COLORS.Shield
promptButton.AutoButtonColor = true
promptButton.Text = ""
promptButton.Parent = gui
local promptCorner = Instance.new("UICorner")
promptCorner.CornerRadius = UDim.new(0.5, 0)
promptCorner.Parent = promptButton
local promptRim = Instance.new("UIStroke")
promptRim.Color = COLORS.ShieldRim
promptRim.Thickness = 6
promptRim.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
promptRim.Parent = promptButton
local pulse = Instance.new("UIScale")
pulse.Parent = promptButton

-- The grabbed critter's tier colour, in the middle of the shield.
local swatch = Instance.new("Frame")
swatch.Name = "Critter"
swatch.AnchorPoint = Vector2.new(0.5, 0.5)
swatch.Position = UDim2.fromScale(0.5, 0.42)
swatch.Size = UDim2.fromScale(0.42, 0.42)
swatch.Parent = promptButton
local swatchCorner = Instance.new("UICorner")
swatchCorner.CornerRadius = UDim.new(0.5, 0)
swatchCorner.Parent = swatch
local swatchRim = Instance.new("UIStroke")
swatchRim.Color = COLORS.ShieldRim
swatchRim.Thickness = 3
swatchRim.Parent = swatch

local defendLabel = Instance.new("TextLabel")
defendLabel.Name = "Label"
defendLabel.AnchorPoint = Vector2.new(0.5, 0)
defendLabel.Position = UDim2.fromScale(0.5, 0.68)
defendLabel.Size = UDim2.fromScale(0.8, 0.2)
defendLabel.BackgroundTransparency = 1
defendLabel.Font = Enum.Font.FredokaOne
defendLabel.TextScaled = true
defendLabel.TextColor3 = COLORS.Text
defendLabel.TextStrokeColor3 = COLORS.TextOutline
defendLabel.TextStrokeTransparency = 0
defendLabel.Text = Strings.Raid.Defend
defendLabel.Parent = promptButton

-- Time left: a bar under the button that shrinks to nothing.
local barBack = Instance.new("Frame")
barBack.Name = "TimeBar"
barBack.AnchorPoint = Vector2.new(0.5, 0)
barBack.Position = UDim2.fromScale(0.5, 1.12)
barBack.Size = UDim2.fromScale(1, 0.08)
barBack.BackgroundColor3 = COLORS.BarBack
barBack.Parent = promptButton
local barBackCorner = Instance.new("UICorner")
barBackCorner.CornerRadius = UDim.new(0.5, 0)
barBackCorner.Parent = barBack
local bar = Instance.new("Frame")
bar.Name = "Fill"
bar.Size = UDim2.fromScale(1, 1)
bar.BackgroundColor3 = COLORS.Bar
bar.Parent = barBack
local barCorner = Instance.new("UICorner")
barCorner.CornerRadius = UDim.new(0.5, 0)
barCorner.Parent = bar

-- Backup text above the button: who grabbed what.
local grabbedLabel = Instance.new("TextLabel")
grabbedLabel.Name = "Grabbed"
grabbedLabel.AnchorPoint = Vector2.new(0.5, 1)
grabbedLabel.Position = UDim2.fromScale(0.5, -0.08)
grabbedLabel.Size = UDim2.fromScale(2.4, 0.22)
grabbedLabel.BackgroundTransparency = 1
grabbedLabel.Font = Enum.Font.FredokaOne
grabbedLabel.TextScaled = true
grabbedLabel.TextColor3 = COLORS.Text
grabbedLabel.TextStrokeColor3 = COLORS.TextOutline
grabbedLabel.TextStrokeTransparency = 0
grabbedLabel.Parent = promptButton

gui.Parent = player:WaitForChild("PlayerGui")

local pulseTween =
	TweenService:Create(pulse, TweenInfo.new(PULSE_SECONDS, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {
		Scale = PULSE_SCALE,
	})

type Prompt = { duelId: string, shownAt: number, expiresAt: number }
local prompt: Prompt? = nil

local function hidePrompt()
	prompt = nil
	gui.Enabled = false
	pulseTween:Cancel()
	pulse.Scale = 1
end

local function sizePrompt()
	local viewport = camera.ViewportSize
	local side = math.min(viewport.X, viewport.Y) * PROMPT_BUTTON_SIZE
	promptButton.Size = UDim2.fromOffset(side, side)
end

local function showPrompt(payload: Remotes.DefendPromptPayload)
	local critter = CritterDefs.CritterById[payload.record.critterId]
	local tier = critter and CritterDefs.TierById[critter.tier]
	local raider = Players:GetPlayerByUserId(payload.raiderUserId)
	swatch.BackgroundColor3 = if tier then tier.color else COLORS.ShieldRim
	grabbedLabel.Text = Strings.format(Strings.Raid.Grabbed, {
		name = if raider then raider.DisplayName else "",
		critter = if critter then critter.displayName else payload.record.critterId,
	})
	prompt = { duelId = payload.duelId, shownAt = workspace:GetServerTimeNow(), expiresAt = payload.expiresAt }
	sizePrompt()
	bar.Size = UDim2.fromScale(1, 1)
	gui.Enabled = true
	pulse.Scale = 1
	pulseTween:Play()
end

promptButton.Activated:Connect(function()
	local current = prompt
	if current == nil then
		return
	end
	acceptRemote:FireServer({ duelId = current.duelId })
	hidePrompt()
end)

RunService.RenderStepped:Connect(function()
	local current = prompt
	if current == nil then
		return
	end
	local now = workspace:GetServerTimeNow()
	if now >= current.expiresAt then
		hidePrompt()
		return
	end
	local total = math.max(current.expiresAt - current.shownAt, 1e-3)
	bar.Size = UDim2.fromScale(math.clamp((current.expiresAt - now) / total, 0, 1), 1)
end)

camera:GetPropertyChangedSignal("ViewportSize"):Connect(sizePrompt)

-- Server reports ------------------------------------------------------------

Remotes.get("DefendPrompt").OnClientEvent:Connect(showPrompt)

Remotes.get("DuelStarted").OnClientEvent:Connect(function(payload: Remotes.DuelStartedPayload)
	if prompt and prompt.duelId == payload.duelId then
		hidePrompt()
	end
end)
