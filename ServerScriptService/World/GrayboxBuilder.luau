--!strict
-- Builds the graybox world from basic parts at server start. Nothing is
-- hand-placed, so the world lives in git.
--
-- Game logic finds everything by name. Final models can replace any
-- placeholder part as long as they keep the same names and attachments:
--
--   Workspace.World
--     Ground
--     Wilds.Meadow.Floor                     zone floor, attribute ZoneId; critters roam on it
--     SpawnArea.SpawnLocation                where players appear
--     Plots.Plot<n>                          Model; attributes PlotIndex, OwnerUserId (0 = free)
--       Floor
--       Pedestals.Pedestal<i>                attributes Index, Unlocked; i = 1..PEDESTAL_CAP
--         CritterPoint                       Attachment: a displayed critter stands here
--       Vault
--         VaultPoint                         Attachment: front of the Vault, for interaction
--       CollectPad                           players touch it to collect coins
--         PadGui.PadLabel                    TextLabel showing the owner's uncollected coins
--       Sign.OwnerGui.OwnerLabel             TextLabel showing the owner's name
--       Critters                             Folder: the owner's displayed critter models
--       ShieldDome                           only while the base is shielded (setShieldDome)
--     Arenas.Arena<n>                        Model; attribute ArenaSlot; n = 1..RaidDefs.ARENA_SLOTS
--       Platform
--         CameraPoint                        Attachment: the duel camera, looking at the bubble's line
--       RaiderPodium, DefenderPodium
--         StandPoint                         Attachment: the player stands here, facing the other podium
--         BubblePoint                        Attachment: the bubble leaves and arrives here
--       GuardBot                             Model on DefenderPodium, only during a Guard Bot duel (setGuardBot)
--       Scoreboard.ScoreGui                  SurfaceGui facing the camera
--         RaiderScore, DefenderScore         TextLabels: each side's points (left: raider)

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BaseDefs = require(ReplicatedStorage.Shared.BaseDefs)
local RaidDefs = require(ReplicatedStorage.Shared.RaidDefs)
local GrayboxLayout = require(script.Parent.GrayboxLayout)

local GrayboxBuilder = {}

local COLORS = GrayboxLayout.COLORS
local UPRIGHT_CYLINDER = CFrame.Angles(0, 0, math.rad(90)) -- a Cylinder's axis is its X axis

local function makePart(name: string, size: Vector3, cframe: CFrame, color: Color3, parent: Instance): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.CFrame = cframe
	part.Color = color
	part.Material = Enum.Material.SmoothPlastic
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Anchored = true
	part.Parent = parent
	return part
end

-- A flat upright cylinder (disc) centred at `center`.
local function makeDisc(name: string, radius: number, thickness: number, center: CFrame, color: Color3, parent: Instance): Part
	local disc = makePart(name, Vector3.new(thickness, radius * 2, radius * 2), center * UPRIGHT_CYLINDER, color, parent)
	disc.Shape = Enum.PartType.Cylinder
	return disc
end

local function makePoint(name: string, part: BasePart, worldCFrame: CFrame): Attachment
	local attachment = Instance.new("Attachment")
	attachment.Name = name
	attachment.Parent = part
	attachment.WorldCFrame = worldCFrame
	return attachment
end

-- Shows a pedestal as unlocked (solid) or locked (faded). Used by PlotService too.
function GrayboxBuilder.setPedestalUnlocked(pedestal: BasePart, unlocked: boolean)
	pedestal:SetAttribute("Unlocked", unlocked)
	pedestal.Color = if unlocked then COLORS.Pedestal else COLORS.PedestalLocked
	pedestal.Transparency = if unlocked then 0 else GrayboxLayout.PEDESTAL_LOCKED_TRANSPARENCY
end

-- Shows or hides the see-through dome over a shielded base. Used by RaidService.
-- The dome is only a visual: players, taps and the camera pass through it.
function GrayboxBuilder.setShieldDome(plot: Model, shown: boolean)
	local dome = plot:FindFirstChild("ShieldDome")
	if not shown then
		if dome then
			dome:Destroy()
		end
		return
	end
	if dome then
		return
	end
	local diameter = GrayboxLayout.SHIELD_DOME_DIAMETER
	local ball = makePart("ShieldDome", Vector3.one * diameter, plot:GetPivot(), COLORS.ShieldDome, plot)
	ball.Shape = Enum.PartType.Ball
	ball.Material = Enum.Material.ForceField
	ball.Transparency = GrayboxLayout.SHIELD_DOME_TRANSPARENCY
	ball.CanCollide = false
	ball.CanTouch = false
	ball.CanQuery = false
	ball.CastShadow = false
end

-- Plot n sits on the ring, facing the Meadow.
function GrayboxBuilder.plotCFrame(index: number): CFrame
	local angle = (index - 1) / GrayboxLayout.PLOT_COUNT * math.pi * 2
	local position = Vector3.new(math.cos(angle), 0, math.sin(angle)) * GrayboxLayout.PLOT_RING_RADIUS
	return CFrame.lookAt(position, Vector3.zero)
end

local function buildPlot(index: number, parent: Instance)
	local origin = GrayboxBuilder.plotCFrame(index)
	local floorTop = GrayboxLayout.PLOT_THICKNESS

	local plot = Instance.new("Model")
	plot.Name = "Plot" .. index
	plot:SetAttribute("PlotIndex", index)
	plot:SetAttribute("OwnerUserId", 0)

	local floor = makePart(
		"Floor",
		Vector3.new(GrayboxLayout.PLOT_SIZE, GrayboxLayout.PLOT_THICKNESS, GrayboxLayout.PLOT_SIZE),
		origin * CFrame.new(0, floorTop / 2, 0),
		COLORS.PlotFloor,
		plot
	)
	plot.PrimaryPart = floor

	-- Pedestals, numbered row by row from the front.
	local pedestals = Instance.new("Folder")
	pedestals.Name = "Pedestals"
	pedestals.Parent = plot
	local columns = GrayboxLayout.PEDESTAL_COLUMNS
	local spacing = GrayboxLayout.PEDESTAL_SPACING
	local height = GrayboxLayout.PEDESTAL_HEIGHT
	local firstX = -(columns - 1) * spacing / 2
	for i = 1, BaseDefs.PEDESTAL_CAP do
		local row = (i - 1) // columns
		local column = (i - 1) % columns
		local x = firstX + column * spacing
		local z = GrayboxLayout.PEDESTAL_FRONT_ROW_Z + row * spacing
		local pedestal = makeDisc(
			"Pedestal" .. i,
			GrayboxLayout.PEDESTAL_DIAMETER / 2,
			height,
			origin * CFrame.new(x, floorTop + height / 2, z),
			COLORS.Pedestal,
			pedestals
		)
		pedestal:SetAttribute("Index", i)
		makePoint("CritterPoint", pedestal, origin * CFrame.new(x, floorTop + height, z))
		GrayboxBuilder.setPedestalUnlocked(pedestal, i <= BaseDefs.STARTING_PEDESTALS)
	end

	local vaultSize = GrayboxLayout.VAULT_SIZE
	local vault = makePart(
		"Vault",
		vaultSize,
		origin * CFrame.new(0, floorTop + vaultSize.Y / 2, GrayboxLayout.VAULT_Z),
		COLORS.Vault,
		plot
	)
	makePoint("VaultPoint", vault, origin * CFrame.new(0, floorTop, GrayboxLayout.VAULT_Z - vaultSize.Z / 2))

	local padSize = GrayboxLayout.COLLECT_PAD_SIZE
	local pad = makePart(
		"CollectPad",
		padSize,
		origin * CFrame.new(0, floorTop + padSize.Y / 2, GrayboxLayout.COLLECT_PAD_Z),
		COLORS.CollectPad,
		plot
	)
	pad.Material = Enum.Material.Neon
	local padGui = Instance.new("BillboardGui")
	padGui.Name = "PadGui"
	padGui.Size = GrayboxLayout.PAD_LABEL_SIZE
	padGui.StudsOffset = Vector3.new(0, GrayboxLayout.PAD_LABEL_HEIGHT, 0)
	padGui.MaxDistance = GrayboxLayout.PAD_LABEL_MAX_DISTANCE
	padGui.Parent = pad
	local padLabel = Instance.new("TextLabel")
	padLabel.Name = "PadLabel"
	padLabel.Size = UDim2.fromScale(1, 1)
	padLabel.BackgroundTransparency = 1
	padLabel.TextScaled = true
	padLabel.Font = Enum.Font.FredokaOne
	padLabel.TextColor3 = COLORS.PadText
	padLabel.TextStrokeColor3 = COLORS.PadTextOutline
	padLabel.TextStrokeTransparency = 0
	padLabel.Text = ""
	padLabel.Parent = padGui

	local signSize = GrayboxLayout.SIGN_SIZE
	local sign = makePart(
		"Sign",
		signSize,
		origin
			* CFrame.new(
				GrayboxLayout.SIGN_X,
				floorTop + GrayboxLayout.SIGN_POST_HEIGHT + signSize.Y / 2,
				GrayboxLayout.SIGN_Z
			),
		COLORS.Sign,
		plot
	)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "OwnerGui"
	gui.Face = Enum.NormalId.Front -- faces the Meadow
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.Parent = sign
	local label = Instance.new("TextLabel")
	label.Name = "OwnerLabel"
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.TextScaled = true
	label.Font = Enum.Font.FredokaOne
	label.TextColor3 = COLORS.SignText
	label.Text = ""
	label.Parent = gui

	local critters = Instance.new("Folder")
	critters.Name = "Critters"
	critters.Parent = plot

	plot.WorldPivot = origin
	plot.Parent = parent
end

-- Arena n sits in a corner of the ground. Its local +z points back toward the
-- Meadow, so the duel camera looks outward, away from the busy world.
function GrayboxBuilder.arenaCFrame(slot: number): CFrame
	local offset = GrayboxLayout.ARENA_CORNER_OFFSET
	local signX = if slot == 1 or slot == 4 then 1 else -1
	local signZ = if slot <= 2 then 1 else -1
	local center = Vector3.new(signX * offset, 0, signZ * offset)
	return CFrame.lookAt(center, center * 2)
end

local function scoreLabel(name: string, x: number, color: Color3, parent: Instance)
	local label = Instance.new("TextLabel")
	label.Name = name
	label.Size = UDim2.fromScale(0.5, 1)
	label.Position = UDim2.fromScale(x, 0)
	label.BackgroundTransparency = 1
	label.TextScaled = true
	label.Font = Enum.Font.FredokaOne
	label.TextColor3 = color
	label.Text = ""
	label.Parent = parent
end

local function buildArena(slot: number, parent: Instance)
	local origin = GrayboxBuilder.arenaCFrame(slot)
	local platformSize = GrayboxLayout.ARENA_PLATFORM_SIZE
	local platformTop = platformSize.Y

	local arena = Instance.new("Model")
	arena.Name = "Arena" .. slot
	arena:SetAttribute("ArenaSlot", slot)

	local platform = makePart(
		"Platform",
		platformSize,
		origin * CFrame.new(0, platformTop / 2, 0),
		COLORS.ArenaPlatform,
		arena
	)
	arena.PrimaryPart = platform

	-- Podiums face each other across the platform: raider at -x, defender at +x.
	local podiumSize = GrayboxLayout.ARENA_PODIUM_SIZE
	local podiumTop = platformTop + podiumSize.Y
	local bubbleY = podiumTop + GrayboxLayout.ARENA_BUBBLE_HEIGHT
	for _, side in { { name = "RaiderPodium", sign = -1, color = COLORS.RaiderPodium }, { name = "DefenderPodium", sign = 1, color = COLORS.DefenderPodium } } do
		local x = side.sign * GrayboxLayout.ARENA_PODIUM_X
		local podium = makePart(
			side.name,
			podiumSize,
			origin * CFrame.new(x, platformTop + podiumSize.Y / 2, 0),
			side.color,
			arena
		)
		local stand = Vector3.new(x, podiumTop, 0)
		makePoint("StandPoint", podium, origin * CFrame.lookAt(stand, Vector3.new(-x, podiumTop, 0)))
		local bubbleX = x - side.sign * GrayboxLayout.ARENA_BUBBLE_INSET
		makePoint("BubblePoint", podium, origin * CFrame.new(bubbleX, bubbleY, 0))
	end

	local boardSize = GrayboxLayout.ARENA_SCOREBOARD_SIZE
	local board = makePart(
		"Scoreboard",
		boardSize,
		-- Turned half a turn so its front face looks at the camera.
		origin
			* CFrame.new(0, platformTop + GrayboxLayout.ARENA_SCOREBOARD_HEIGHT, GrayboxLayout.ARENA_SCOREBOARD_Z)
			* CFrame.Angles(0, math.pi, 0),
		COLORS.Scoreboard,
		arena
	)
	local scoreGui = Instance.new("SurfaceGui")
	scoreGui.Name = "ScoreGui"
	scoreGui.Face = Enum.NormalId.Front
	scoreGui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	scoreGui.PixelsPerStud = 40
	scoreGui.Parent = board
	scoreLabel("RaiderScore", 0, COLORS.RaiderPodium, scoreGui)
	scoreLabel("DefenderScore", 0.5, COLORS.DefenderPodium, scoreGui)

	makePoint(
		"CameraPoint",
		platform,
		origin * CFrame.lookAt(GrayboxLayout.ARENA_CAMERA_OFFSET, Vector3.new(0, bubbleY, 0))
	)

	arena.WorldPivot = origin
	arena.Parent = parent
end

-- Shows or removes the Guard Bot's figure on an arena's defender podium,
-- standing on its StandPoint and facing the raider.
function GrayboxBuilder.setGuardBot(arena: Model, shown: boolean)
	local existing = arena:FindFirstChild("GuardBot")
	if not shown then
		if existing then
			existing:Destroy()
		end
		return
	end
	local podium = arena:FindFirstChild("DefenderPodium")
	local stand = podium and podium:FindFirstChild("StandPoint")
	if existing or not (stand and stand:IsA("Attachment")) then
		return
	end
	local bodySize = GrayboxLayout.GUARD_BOT_BODY_SIZE
	local headDiameter = GrayboxLayout.GUARD_BOT_HEAD_DIAMETER
	local base = stand.WorldCFrame

	local bot = Instance.new("Model")
	bot.Name = "GuardBot"
	local body = makePart("Body", bodySize, base * CFrame.new(0, bodySize.Y / 2, 0), COLORS.GuardBotBody, bot)
	local headCFrame = base * CFrame.new(0, bodySize.Y + headDiameter / 2, 0)
	local head = makePart("Head", Vector3.one * headDiameter, headCFrame, COLORS.GuardBotBody, bot)
	head.Shape = Enum.PartType.Ball
	-- The StandPoint looks at the raider (-z), so the visor goes on the head's front.
	local visorSize = GrayboxLayout.GUARD_BOT_VISOR_SIZE
	makePart("Visor", visorSize, headCFrame * CFrame.new(0, 0, -headDiameter / 2), COLORS.GuardBotVisor, bot)
	for _, part in bot:GetChildren() do
		if part:IsA("BasePart") then
			part.CanCollide = false
			part.CanTouch = false
			part.CanQuery = false
		end
	end
	bot.PrimaryPart = body
	bot.Parent = arena
end

-- Builds Workspace.World, replacing any earlier copy. Call once at server start.
function GrayboxBuilder.build(): Folder
	local existing = workspace:FindFirstChild(GrayboxLayout.FOLDER_NAME)
	if existing then
		existing:Destroy()
	end
	for _, name in GrayboxLayout.TEMPLATE_LEFTOVERS do
		local leftover = workspace:FindFirstChild(name)
		if leftover and leftover:IsA("BasePart") then
			leftover:Destroy()
		end
	end

	-- Built outside the DataModel and parented once at the end.
	local world = Instance.new("Folder")
	world.Name = GrayboxLayout.FOLDER_NAME

	local groundSize = GrayboxLayout.GROUND_SIZE
	local thickness = GrayboxLayout.GROUND_THICKNESS
	makePart(
		"Ground",
		Vector3.new(groundSize, thickness, groundSize),
		CFrame.new(0, -thickness / 2, 0),
		COLORS.Ground,
		world
	)

	local wilds = Instance.new("Folder")
	wilds.Name = "Wilds"
	wilds.Parent = world
	local meadow = Instance.new("Model")
	meadow.Name = "Meadow"
	meadow.Parent = wilds
	local meadowFloor = makeDisc(
		"Floor",
		GrayboxLayout.MEADOW_RADIUS,
		GrayboxLayout.MEADOW_THICKNESS,
		CFrame.new(0, GrayboxLayout.MEADOW_THICKNESS / 2, 0),
		COLORS.Meadow,
		meadow
	)
	meadowFloor:SetAttribute("ZoneId", "Meadow")
	meadow.PrimaryPart = meadowFloor

	local spawnArea = Instance.new("Model")
	spawnArea.Name = "SpawnArea"
	spawnArea.Parent = world
	local spawnLocation = Instance.new("SpawnLocation")
	spawnLocation.Name = "SpawnLocation"
	spawnLocation.Shape = Enum.PartType.Cylinder
	spawnLocation.Size = Vector3.new(GrayboxLayout.SPAWN_HEIGHT, GrayboxLayout.SPAWN_RADIUS * 2, GrayboxLayout.SPAWN_RADIUS * 2)
	spawnLocation.CFrame = CFrame.new(0, GrayboxLayout.SPAWN_HEIGHT / 2, 0) * UPRIGHT_CYLINDER
	spawnLocation.Color = COLORS.Spawn
	spawnLocation.Material = Enum.Material.SmoothPlastic
	spawnLocation.TopSurface = Enum.SurfaceType.Smooth
	spawnLocation.Anchored = true
	spawnLocation.Neutral = true
	spawnLocation.Duration = 0 -- no spawn force field
	spawnLocation.Parent = spawnArea

	local plots = Instance.new("Folder")
	plots.Name = "Plots"
	plots.Parent = world
	for index = 1, GrayboxLayout.PLOT_COUNT do
		buildPlot(index, plots)
	end

	local arenas = Instance.new("Folder")
	arenas.Name = "Arenas"
	arenas.Parent = world
	for slot = 1, RaidDefs.ARENA_SLOTS do
		buildArena(slot, arenas)
	end

	world.Parent = workspace
	return world
end

return table.freeze(GrayboxBuilder)
