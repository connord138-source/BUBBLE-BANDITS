--!strict
-- Client side of the Bubble Volley duel. Built in code, phone first.
--   * The camera shows the arena from the side; the bubble flies between the
--     two podiums through the middle of the screen, which nothing else covers.
--   * Tap anywhere to return the bubble when it flies to you. A ring shrinks
--     onto the bubble at the moment it arrives and turns green while a return
--     counts. One tap per flight: a tap before the ring turns green pops it.
--   * Score dots and the clock at the top; the countdown and the result above
--     the centre.
-- The server judges every tap; this script only draws what it reports. Icons,
-- colour and motion carry the meaning; text is a backup.

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local CritterDefs = require(ReplicatedStorage.Shared.CritterDefs)
local DuelDefs = require(ReplicatedStorage.Shared.DuelDefs)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Strings = require(ReplicatedStorage.Shared.Strings)

type Side = Remotes.Side

local REFERENCE_SIZE = Vector2.new(1280, 720)
local BUBBLE_DIAMETER = 2.5 -- studs
local BUBBLE_ARC = 3 -- studs the bubble rises at the middle of a flight
local RING_GROW = 3 -- the ring's diameter at launch, in bubble diameters
local VIEW_HALF_WIDTH = 22 -- studs either side of the arena's centre the camera must show
local SPARKLE_COUNT = 24
local GO_SECONDS = 0.6 -- how long "Go!" stays up
local ARENA_WAIT_SECONDS = 5 -- for the arena to stream in
-- After the result, the duel view ends once the server has sent your
-- character back (this far from the arena), or after the fallback time.
local LEFT_ARENA_DISTANCE = 40
local RESULT_FALLBACK_SECONDS = 10

local COLORS = {
	Raider = Color3.fromRGB(255, 170, 80), -- matches the arena podiums
	Defender = Color3.fromRGB(110, 170, 255),
	Bubble = Color3.fromRGB(170, 230, 255),
	Ring = Color3.fromRGB(255, 255, 255),
	RingOpen = Color3.fromRGB(120, 230, 140),
	Panel = Color3.fromRGB(35, 40, 60),
	DotEmpty = Color3.fromRGB(70, 75, 100),
	Text = Color3.fromRGB(255, 255, 255),
	TextOutline = Color3.fromRGB(30, 30, 50),
	Win = Color3.fromRGB(255, 225, 90),
}

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local returnRemote = Remotes.get("ReturnBubble")

type Flight = { to: Side, launchedAt: number, arrivesAt: number, tapped: boolean }
type Duel = {
	duelId: string,
	side: Side,
	startsAt: number,
	endsAt: number,
	arenaSlot: number,
	record: Remotes.CritterRecord,
	arena: Model?,
	raiderPoints: number,
	defenderPoints: number,
	flight: Flight?,
	endedAt: number?, -- os.clock() when the result arrived
	timeUp: boolean,
}

local duel: Duel? = nil

-- UI helpers -----------------------------------------------------------------

local function corner(parent: Instance, radius: number?)
	local c = Instance.new("UICorner")
	c.CornerRadius = if radius then UDim.new(0, radius) else UDim.new(0.5, 0)
	c.Parent = parent
end

local function textLabel(parent: Instance, name: string, size: UDim2, position: UDim2, anchor: Vector2?): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.Size = size
	label.Position = position
	label.AnchorPoint = anchor or Vector2.zero
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.TextColor3 = COLORS.Text
	label.TextStrokeColor3 = COLORS.TextOutline
	label.TextStrokeTransparency = 0
	label.Text = ""
	label.Parent = parent
	return label
end

local function circle(parent: Instance, name: string, size: number, position: UDim2, color: Color3): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.Size = UDim2.fromOffset(size, size)
	frame.Position = position
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.BackgroundColor3 = color
	corner(frame)
	frame.Parent = parent
	return frame
end

-- Screen ---------------------------------------------------------------------

local gui = Instance.new("ScreenGui")
gui.Name = "DuelGui"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 7 -- above RaidGui and CaptureGui: during a duel every tap is a return
gui.Enabled = false

-- Covers the screen, so a tap anywhere returns the bubble.
local tapButton = Instance.new("TextButton")
tapButton.Name = "TapButton"
tapButton.Size = UDim2.fromScale(1, 1)
tapButton.BackgroundTransparency = 1
tapButton.Text = ""
tapButton.AutoButtonColor = false
tapButton.ZIndex = 10 -- over the score and result, which take no input
tapButton.Parent = gui

-- Root is sized in reference pixels; UIScale maps it onto the real screen.
local root = Instance.new("Frame")
root.Name = "Root"
root.BackgroundTransparency = 1
root.Active = false
root.Parent = gui
local uiScale = Instance.new("UIScale")
uiScale.Parent = root

local function fitToScreen()
	local screen = gui.AbsoluteSize
	if screen.X <= 0 or screen.Y <= 0 then
		return
	end
	local scale = math.min(screen.X / REFERENCE_SIZE.X, screen.Y / REFERENCE_SIZE.Y)
	uiScale.Scale = scale
	root.Size = UDim2.fromOffset(screen.X / scale, screen.Y / scale)
end

-- Top bar: raider's pill, the clock, the defender's pill. Each pill has a
-- colour swatch, a name and one dot per point needed to win.
local PILL_SIZE = Vector2.new(250, 76)
local CLOCK_SIZE = Vector2.new(110, 76)
local DOT_SIZE = 22

local topBar = Instance.new("Frame")
topBar.Name = "TopBar"
topBar.AnchorPoint = Vector2.new(0.5, 0)
topBar.Position = UDim2.new(0.5, 0, 0, 16)
topBar.Size = UDim2.fromOffset(PILL_SIZE.X * 2 + CLOCK_SIZE.X + 16, PILL_SIZE.Y)
topBar.BackgroundTransparency = 1
topBar.Parent = root

type Pill = { frame: Frame, name: TextLabel, dots: { Frame }, color: Color3 }

local function makePill(sideName: string, x: number, color: Color3, mirrored: boolean): Pill
	local frame = Instance.new("Frame")
	frame.Name = sideName
	frame.Size = UDim2.fromOffset(PILL_SIZE.X, PILL_SIZE.Y)
	frame.Position = UDim2.fromOffset(x, 0)
	frame.BackgroundColor3 = COLORS.Panel
	frame.BackgroundTransparency = 0.15
	corner(frame, PILL_SIZE.Y / 2)
	frame.Parent = topBar
	local swatchX = if mirrored then PILL_SIZE.X - PILL_SIZE.Y / 2 else PILL_SIZE.Y / 2
	local swatch = circle(frame, "Swatch", PILL_SIZE.Y - 16, UDim2.fromOffset(swatchX, PILL_SIZE.Y / 2), color)
	local rim = Instance.new("UIStroke")
	rim.Color = COLORS.Text
	rim.Thickness = 3
	rim.Parent = swatch
	local textX = if mirrored then 12 else PILL_SIZE.Y
	local name = textLabel(frame, "Name", UDim2.fromOffset(PILL_SIZE.X - PILL_SIZE.Y - 12, 34), UDim2.fromOffset(textX, 8))
	name.TextXAlignment = if mirrored then Enum.TextXAlignment.Right else Enum.TextXAlignment.Left
	local dots: { Frame } = {}
	for i = 1, DuelDefs.POINTS_TO_WIN do
		local offset = (i - 1) * (DOT_SIZE + 10) + DOT_SIZE / 2
		local dotX = if mirrored then PILL_SIZE.X - PILL_SIZE.Y - offset else PILL_SIZE.Y + offset
		local dot = circle(frame, "Dot" .. i, DOT_SIZE, UDim2.fromOffset(dotX, PILL_SIZE.Y - 20), COLORS.DotEmpty)
		local dotRim = Instance.new("UIStroke")
		dotRim.Color = COLORS.Text
		dotRim.Thickness = 2
		dotRim.Parent = dot
		table.insert(dots, dot)
	end
	return { frame = frame, name = name, dots = dots, color = color }
end

local raiderPill = makePill("Raider", 0, COLORS.Raider, false)
local defenderPill = makePill("Defender", PILL_SIZE.X + CLOCK_SIZE.X + 16, COLORS.Defender, true)

local clock = Instance.new("Frame")
clock.Name = "Clock"
clock.Size = UDim2.fromOffset(CLOCK_SIZE.X, CLOCK_SIZE.Y)
clock.Position = UDim2.fromOffset(PILL_SIZE.X + 8, 0)
clock.BackgroundColor3 = COLORS.Panel
clock.BackgroundTransparency = 0.15
corner(clock, 20)
clock.Parent = topBar
local clockLabel = textLabel(clock, "Time", UDim2.new(1, -16, 1, -20), UDim2.fromOffset(8, 10))

-- Countdown, "Go!" and "Time!", above the bubble's line.
local bigLabel = textLabel(root, "Countdown", UDim2.fromOffset(320, 150), UDim2.fromScale(0.5, 0.3), Vector2.new(0.5, 0.5))

-- Backup text while a return counts, below the bubble's line.
local tapHint = textLabel(root, "TapHint", UDim2.fromOffset(260, 70), UDim2.fromScale(0.5, 0.8), Vector2.new(0.5, 0.5))
tapHint.Text = Strings.Duel.Tap
tapHint.TextColor3 = COLORS.RingOpen
tapHint.Visible = false

-- Result: a title, the critter's tier colour, and what happened to it.
local result = Instance.new("Frame")
result.Name = "Result"
result.AnchorPoint = Vector2.new(0.5, 0.5)
result.Position = UDim2.fromScale(0.5, 0.33)
result.Size = UDim2.fromOffset(640, 230)
result.BackgroundColor3 = COLORS.Panel
result.BackgroundTransparency = 0.15
result.Visible = false
corner(result, 28)
result.Parent = root
local resultScale = Instance.new("UIScale")
resultScale.Parent = result
local resultSwatch = circle(result, "Critter", 110, UDim2.fromOffset(95, 115), COLORS.Bubble)
local resultRim = Instance.new("UIStroke")
resultRim.Thickness = 5
resultRim.Parent = resultSwatch
local resultTitle = textLabel(result, "Title", UDim2.fromOffset(450, 80), UDim2.fromOffset(170, 22))
local resultLine = textLabel(result, "Line", UDim2.fromOffset(450, 50), UDim2.fromOffset(170, 108))
local resultBounty = textLabel(result, "Bounty", UDim2.fromOffset(450, 44), UDim2.fromOffset(170, 164))
resultBounty.TextColor3 = COLORS.Win
for _, label in { resultTitle, resultLine, resultBounty } do
	label.TextXAlignment = Enum.TextXAlignment.Left
end

gui.Parent = player:WaitForChild("PlayerGui")
gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitToScreen)
fitToScreen()

-- The bubble (client-only) -----------------------------------------------------

local bubble: Part? = nil
local ringFrame: Frame? = nil
local ringStroke: UIStroke? = nil
local ringGui: BillboardGui? = nil

local function makeBubble()
	local part = Instance.new("Part")
	part.Name = "DuelBubble"
	part.Shape = Enum.PartType.Ball
	part.Size = Vector3.one * BUBBLE_DIAMETER
	part.Material = Enum.Material.Glass
	part.Color = COLORS.Bubble
	part.Transparency = 0.35
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false

	-- The timing ring: a circle around the bubble that shrinks onto it.
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "Timing"
	billboard.Size = UDim2.fromScale(BUBBLE_DIAMETER * RING_GROW, BUBBLE_DIAMETER * RING_GROW)
	billboard.AlwaysOnTop = true
	billboard.LightInfluence = 0
	billboard.Enabled = false
	billboard.Parent = part
	local function ringCircle(name: string, fraction: number, thickness: number): (Frame, UIStroke)
		local frame = Instance.new("Frame")
		frame.Name = name
		frame.AnchorPoint = Vector2.new(0.5, 0.5)
		frame.Position = UDim2.fromScale(0.5, 0.5)
		frame.Size = UDim2.fromScale(fraction, fraction)
		frame.BackgroundTransparency = 1
		corner(frame)
		local stroke = Instance.new("UIStroke")
		stroke.Color = COLORS.Ring
		stroke.Thickness = thickness
		stroke.Parent = frame
		frame.Parent = billboard
		return frame, stroke
	end
	ringCircle("Target", 1 / RING_GROW, 2)
	ringFrame, ringStroke = ringCircle("Ring", 1, 4)
	ringGui = billboard

	part.Parent = workspace
	bubble = part
end

local function destroyBubble()
	if bubble then
		bubble:Destroy()
	end
	bubble, ringFrame, ringStroke, ringGui = nil, nil, nil, nil
end

-- A burst of sparkles where the bubble popped.
local function sparkle(position: Vector3)
	local holder = Instance.new("Part")
	holder.Name = "BubbleSparkles"
	holder.Size = Vector3.one * 0.2
	holder.Transparency = 1
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanTouch = false
	holder.CanQuery = false
	holder.Position = position
	local emitter = Instance.new("ParticleEmitter")
	emitter.Rate = 0
	emitter.Color = ColorSequence.new(COLORS.Ring, COLORS.Bubble)
	emitter.Size = NumberSequence.new(0.5, 0)
	emitter.Lifetime = NumberRange.new(0.4, 0.8)
	emitter.Speed = NumberRange.new(6, 10)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.LightEmission = 1
	emitter.Parent = holder
	holder.Parent = workspace
	emitter:Emit(SPARKLE_COUNT)
	Debris:AddItem(holder, 2)
end

local function popBubble()
	local part = bubble
	if part and part.Transparency < 1 then
		sparkle(part.Position)
	end
	if part then
		part.Transparency = 1
	end
	if ringGui then
		ringGui.Enabled = false
	end
end

-- Arena and camera -------------------------------------------------------------

local function point(arena: Model, side: Side, name: string): Attachment?
	local podium = arena:FindFirstChild(side .. "Podium")
	local found = podium and podium:FindFirstChild(name)
	return if found and found:IsA("Attachment") then found else nil
end

local function cameraCFrame(arena: Model): CFrame?
	local platform = arena:FindFirstChild("Platform")
	local cameraPoint = platform and platform:FindFirstChild("CameraPoint")
	local raiderPoint = point(arena, "Raider", "BubblePoint")
	local defenderPoint = point(arena, "Defender", "BubblePoint")
	if not (cameraPoint and cameraPoint:IsA("Attachment") and raiderPoint and defenderPoint) then
		return nil
	end
	-- Back the camera off on narrow screens so both podiums stay in view.
	local base = cameraPoint.WorldCFrame
	local middle = (raiderPoint.WorldPosition + defenderPoint.WorldPosition) / 2
	local distance = (base.Position - middle).Magnitude
	local viewport = camera.ViewportSize
	local aspect = if viewport.Y > 0 then viewport.X / viewport.Y else 16 / 9
	local halfHeight = math.tan(math.rad(camera.FieldOfView / 2))
	local needed = VIEW_HALF_WIDTH / (halfHeight * aspect)
	return base * CFrame.new(0, 0, math.max(0, needed - distance))
end

local function findArena(slot: number): Model?
	local world = workspace:WaitForChild("World", ARENA_WAIT_SECONDS)
	local arenas = world and world:WaitForChild("Arenas", ARENA_WAIT_SECONDS)
	local arena = arenas and arenas:WaitForChild("Arena" .. slot, ARENA_WAIT_SECONDS)
	if not (arena and arena:IsA("Model")) then
		return nil
	end
	-- Wait for the named points too; parts stream in on their own.
	for _, side in { "Raider", "Defender" } do
		local podium = arena:WaitForChild(side .. "Podium", ARENA_WAIT_SECONDS)
		if podium then
			podium:WaitForChild("BubblePoint", ARENA_WAIT_SECONDS)
		end
	end
	local platform = arena:WaitForChild("Platform", ARENA_WAIT_SECONDS)
	if platform then
		platform:WaitForChild("CameraPoint", ARENA_WAIT_SECONDS)
	end
	return arena
end

-- Duel view --------------------------------------------------------------------

local hudWasEnabled = false

local function setHud(shown: boolean)
	local hud = player.PlayerGui:FindFirstChild("HudGui")
	if hud and hud:IsA("ScreenGui") then
		if shown then
			hud.Enabled = hudWasEnabled or hud.Enabled
		else
			hudWasEnabled = hud.Enabled
			hud.Enabled = false
		end
	end
end

local function nameFor(userId: number, guardBot: boolean): string
	if userId == player.UserId then
		return Strings.Duel.You
	end
	if guardBot then
		return Strings.Duel.GuardBot
	end
	local other = Players:GetPlayerByUserId(userId)
	return if other then other.DisplayName else ""
end

local function fillDots(pill: Pill, points: number)
	for i, dot in pill.dots do
		dot.BackgroundColor3 = if i <= points then pill.color else COLORS.DotEmpty
	end
end

local function showPoints(raiderPoints: number, defenderPoints: number)
	fillDots(raiderPill, raiderPoints)
	fillDots(defenderPill, defenderPoints)
end

local function endDuelView()
	duel = nil
	destroyBubble()
	gui.Enabled = false
	result.Visible = false
	bigLabel.Text = ""
	tapHint.Visible = false
	camera.CameraType = Enum.CameraType.Custom
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		camera.CameraSubject = humanoid
	end
	setHud(true)
end

local function startDuelView(payload: Remotes.DuelStartedPayload)
	if duel then
		endDuelView()
	end
	local current: Duel = {
		duelId = payload.duelId,
		side = payload.side,
		startsAt = payload.startsAt,
		endsAt = payload.endsAt,
		arenaSlot = payload.arenaSlot,
		record = payload.record,
		arena = nil,
		raiderPoints = 0,
		defenderPoints = 0,
		flight = nil,
		endedAt = nil,
		timeUp = false,
	}
	duel = current
	raiderPill.name.Text = nameFor(payload.raiderUserId, false)
	defenderPill.name.Text = nameFor(payload.defenderUserId, payload.guardBot)
	showPoints(0, 0)
	result.Visible = false
	tapButton.Visible = true
	gui.Enabled = true
	setHud(false)
	makeBubble()
	if bubble then
		bubble.Transparency = 1
	end
	camera.CameraType = Enum.CameraType.Scriptable

	local arena = findArena(payload.arenaSlot)
	if duel == current then
		current.arena = arena
	end
end

local function showResult(current: Duel, payload: Remotes.DuelEndedPayload)
	local won = payload.winner == current.side
	local critter = CritterDefs.CritterById[current.record.critterId]
	local tier = critter and CritterDefs.TierById[critter.tier]
	local critterName = if critter then critter.displayName else current.record.critterId
	local opponentName = if current.side == "Raider" then defenderPill.name.Text else raiderPill.name.Text

	local title: string
	local line: string
	if payload.reason == "Left" then
		title = Strings.Duel.OpponentLeft
		line = Strings.format(Strings.Duel.CritterStays, { critter = critterName })
	elseif payload.winner == "Raider" then
		title = if won then Strings.Duel.YouWon else Strings.Duel.NiceTry
		line = if current.side == "Raider"
			then Strings.format(Strings.Duel.CritterYours, { critter = critterName })
			else Strings.format(Strings.Duel.CritterLeft, { critter = critterName, name = opponentName })
	else
		title = if won then Strings.Duel.YouWon else Strings.Duel.NiceTry
		line = Strings.format(Strings.Duel.CritterStays, { critter = critterName })
	end

	resultTitle.Text = title
	resultTitle.TextColor3 = if won then COLORS.Win else COLORS.Text
	resultLine.Text = line
	resultSwatch.BackgroundColor3 = if tier then tier.color else COLORS.Bubble
	resultRim.Color = if won then COLORS.Win else COLORS.Text
	resultBounty.Text = if current.side == "Defender" and payload.bounty > 0
		then Strings.format(Strings.Duel.Bounty, { coins = Strings.formatCount(payload.bounty) })
		else ""
	result.Visible = true
	resultScale.Scale = 0.6
	TweenService:Create(resultScale, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
end

-- Frame loop -----------------------------------------------------------------

local function bubblePosition(arena: Model, flight: Flight, now: number): Vector3?
	local sender: Side = if flight.to == "Raider" then "Defender" else "Raider"
	local from = point(arena, sender, "BubblePoint")
	local to = point(arena, flight.to, "BubblePoint")
	if from == nil or to == nil then
		return nil
	end
	local duration = math.max(flight.arrivesAt - flight.launchedAt, 1e-3)
	local t = math.clamp((now - flight.launchedAt) / duration, 0, 1)
	local lift = BUBBLE_ARC * 4 * t * (1 - t)
	return from.WorldPosition:Lerp(to.WorldPosition, t) + Vector3.new(0, lift, 0)
end

RunService.RenderStepped:Connect(function()
	local current = duel
	if current == nil then
		return
	end
	local now = workspace:GetServerTimeNow()
	local arena = current.arena

	if arena then
		local view = cameraCFrame(arena)
		if view then
			camera.CameraType = Enum.CameraType.Scriptable
			camera.CFrame = view
		end
	end

	-- Clock, countdown, "Go!", "Time!".
	if current.endedAt == nil then -- the clock stops at the result
		local remaining = current.endsAt - math.max(now, current.startsAt)
		clockLabel.Text = Strings.formatClock(math.max(0, remaining))
	end
	if current.timeUp then
		bigLabel.Text = Strings.Duel.TimeUp
	elseif current.endedAt then
		bigLabel.Text = ""
	elseif now < current.startsAt then
		bigLabel.Text = tostring(math.ceil(current.startsAt - now))
	elseif now < current.startsAt + GO_SECONDS then
		bigLabel.Text = Strings.Duel.Go
	else
		bigLabel.Text = ""
	end

	-- The bubble and its timing ring.
	local flight = current.flight
	local part = bubble
	local showRing = false
	local open = false
	if flight and part and arena and current.endedAt == nil then
		local position = bubblePosition(arena, flight, now)
		if position then
			part.Position = position
			part.Transparency = 0.35
		end
		if flight.to == current.side and not flight.tapped then
			showRing = true
			local duration = math.max(flight.arrivesAt - flight.launchedAt, 1e-3)
			local left = math.clamp((flight.arrivesAt - now) / duration, 0, 1)
			local fraction = (1 + (RING_GROW - 1) * left) / RING_GROW
			open = now >= flight.arrivesAt - DuelDefs.RETURN_WINDOW_EARLY and now <= flight.arrivesAt + DuelDefs.RETURN_WINDOW_LATE
			if ringFrame and ringStroke then
				ringFrame.Size = UDim2.fromScale(fraction, fraction)
				ringStroke.Color = if open then COLORS.RingOpen else COLORS.Ring
			end
		end
	end
	if ringGui then
		ringGui.Enabled = showRing
	end
	tapHint.Visible = open

	-- After the result, leave the duel view once the server has sent us back.
	local endedAt = current.endedAt
	if endedAt then
		local character = player.Character
		local rootPart = character and character:FindFirstChild("HumanoidRootPart")
		local away = false
		if arena and rootPart and rootPart:IsA("BasePart") then
			away = (rootPart.Position - arena:GetPivot().Position).Magnitude > LEFT_ARENA_DISTANCE
		end
		if away or os.clock() - endedAt > RESULT_FALLBACK_SECONDS then
			endDuelView()
		end
	end
end)

-- Input --------------------------------------------------------------------------

-- On press, not release: the press is the moment the player chose.
tapButton.MouseButton1Down:Connect(function()
	local current = duel
	local flight = current and current.flight
	if current == nil or flight == nil or current.endedAt ~= nil then
		return
	end
	-- One tap per flight, and only while the bubble flies to you.
	if flight.to ~= current.side or flight.tapped or workspace:GetServerTimeNow() < flight.launchedAt then
		return
	end
	flight.tapped = true
	returnRemote:FireServer({ duelId = current.duelId })
end)

-- Server reports ---------------------------------------------------------------------

Remotes.get("DuelStarted").OnClientEvent:Connect(function(payload: Remotes.DuelStartedPayload)
	-- A defender whose Guard Bot is duelling for them is not in the arena.
	if payload.guardBot and payload.side == "Defender" then
		return
	end
	startDuelView(payload)
end)

Remotes.get("VolleyUpdate").OnClientEvent:Connect(function(payload: Remotes.VolleyUpdatePayload)
	local current = duel
	if current == nil or current.duelId ~= payload.duelId then
		return
	end
	current.flight = { to = payload.to, launchedAt = payload.launchedAt, arrivesAt = payload.arrivesAt, tapped = false }
end)

Remotes.get("PointScored").OnClientEvent:Connect(function(payload: Remotes.PointScoredPayload)
	local current = duel
	if current == nil or current.duelId ~= payload.duelId then
		return
	end
	current.flight = nil
	current.raiderPoints = payload.raiderPoints
	current.defenderPoints = payload.defenderPoints
	popBubble()
	showPoints(payload.raiderPoints, payload.defenderPoints)
end)

Remotes.get("DuelEnded").OnClientEvent:Connect(function(payload: Remotes.DuelEndedPayload)
	local current = duel
	if current == nil or current.duelId ~= payload.duelId then
		return
	end
	current.flight = nil
	current.endedAt = os.clock()
	current.timeUp = payload.reason == "TimeCap"
	popBubble()
	showPoints(payload.raiderPoints, payload.defenderPoints)
	tapButton.Visible = false
	showResult(current, payload)
end)
