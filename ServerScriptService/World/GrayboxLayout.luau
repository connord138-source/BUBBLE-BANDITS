--!strict
-- Graybox world layout: sizes, positions and placeholder colours, in studs.
-- First-pass values; GrayboxBuilder and CritterPlaceholder read their numbers
-- only from here. The ground's top face is at y = 0 and the Meadow is centred
-- on the origin. Plot-local positions use the plot's own frame: z runs from
-- the front edge (negative, facing the Meadow) to the back edge (positive),
-- and x runs side to side.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BaseDefs = require(ReplicatedStorage.Shared.BaseDefs)

export type MutationLook = { material: Enum.Material, color: Color3? }

local PEDESTAL_COLUMNS = 6
local PEDESTAL_ROWS = math.ceil(BaseDefs.PEDESTAL_CAP / PEDESTAL_COLUMNS)

return table.freeze({
	FOLDER_NAME = "World",

	-- Parts the Studio Baseplate template leaves in Workspace. The builder
	-- removes them at server start so they cannot overlap the built world.
	TEMPLATE_LEFTOVERS = table.freeze({ "Baseplate", "SpawnLocation" }),

	GROUND_SIZE = 440, -- square, centred on the origin
	GROUND_THICKNESS = 4,

	-- Wilds: the Meadow is a flat disc in the centre.
	MEADOW_RADIUS = 90,
	MEADOW_THICKNESS = 0.4,

	-- Spawn area: a round pad in the middle of the Meadow, so the first catch is close.
	SPAWN_RADIUS = 10,
	SPAWN_HEIGHT = 1,

	-- Base plots in a ring around the Meadow.
	PLOT_COUNT = 8,
	PLOT_RING_RADIUS = 145, -- origin to plot centre
	PLOT_SIZE = 64, -- square
	PLOT_THICKNESS = 0.4,

	-- Pedestals: every slot up to the cap is built; PlotService marks the ones
	-- the owner has unlocked. Numbered row by row, front row first.
	PEDESTAL_COLUMNS = PEDESTAL_COLUMNS,
	PEDESTAL_ROWS = PEDESTAL_ROWS,
	PEDESTAL_SPACING = 8,
	PEDESTAL_FRONT_ROW_Z = -10,
	PEDESTAL_DIAMETER = 4,
	PEDESTAL_HEIGHT = 1.5,
	PEDESTAL_LOCKED_TRANSPARENCY = 0.6,

	VAULT_SIZE = Vector3.new(12, 8, 6),
	VAULT_Z = 25, -- centre, near the back edge

	COLLECT_PAD_SIZE = Vector3.new(8, 0.4, 8),
	COLLECT_PAD_Z = -23, -- near the front edge
	PAD_LABEL_SIZE = UDim2.fromScale(8, 2), -- studs; floats above the pad
	PAD_LABEL_HEIGHT = 7, -- studs above the pad's centre, clear of a standing character
	PAD_LABEL_MAX_DISTANCE = 120, -- studs; hidden beyond this

	SIGN_SIZE = Vector3.new(12, 5, 0.6),
	SIGN_X = -20,
	SIGN_Z = -30,
	SIGN_POST_HEIGHT = 3, -- gap between the plot floor and the bottom of the sign

	-- Shield dome over a shielded base: a see-through ball centred on the plot,
	-- wide enough to cover its corners (64 * sqrt(2) is about 90.5) without
	-- touching the next plot or the Meadow.
	SHIELD_DOME_DIAMETER = 92,
	SHIELD_DOME_TRANSPARENCY = 0.3,

	-- Duel arenas (one per RaidDefs.ARENA_SLOTS), in the ground's corners: past
	-- the plot ring and clear of the ground's edge. Arena-local frame: x runs
	-- from the raider's podium (negative) to the defender's (positive), and
	-- +z points back toward the Meadow, where the duel camera sits.
	ARENA_CORNER_OFFSET = 175, -- x and z of each arena centre, from the origin
	ARENA_PLATFORM_SIZE = Vector3.new(40, 1, 20),
	ARENA_PODIUM_SIZE = Vector3.new(6, 2, 6),
	ARENA_PODIUM_X = 15, -- podium centres at -x (raider) and +x (defender)
	ARENA_BUBBLE_INSET = 3, -- the bubble leaves and arrives this far in front of a podium's centre
	ARENA_BUBBLE_HEIGHT = 4, -- above the podium top, about chest height
	ARENA_SCOREBOARD_SIZE = Vector3.new(14, 6, 0.6),
	ARENA_SCOREBOARD_Z = -8, -- behind the podiums, facing the camera
	ARENA_SCOREBOARD_HEIGHT = 9, -- centre, above the platform top
	ARENA_CAMERA_OFFSET = Vector3.new(0, 10, 36), -- duel camera, looking at the bubble's line

	-- The Guard Bot's graybox figure, on the defender's podium during a Guard
	-- Bot duel: a body block, a round head and a visor facing the raider.
	GUARD_BOT_BODY_SIZE = Vector3.new(2.6, 3, 1.6),
	GUARD_BOT_HEAD_DIAMETER = 2.2,
	GUARD_BOT_VISOR_SIZE = Vector3.new(1.6, 0.6, 0.3),

	COLORS = table.freeze({
		Ground = Color3.fromRGB(120, 160, 95),
		Meadow = Color3.fromRGB(150, 205, 110),
		Spawn = Color3.fromRGB(240, 235, 210),
		PlotFloor = Color3.fromRGB(205, 195, 170),
		Pedestal = Color3.fromRGB(235, 235, 240),
		PedestalLocked = Color3.fromRGB(150, 150, 160),
		Vault = Color3.fromRGB(90, 110, 150),
		CollectPad = Color3.fromRGB(255, 205, 70),
		Sign = Color3.fromRGB(110, 80, 55),
		SignText = Color3.fromRGB(255, 255, 255),
		PadText = Color3.fromRGB(255, 235, 120),
		PadTextOutline = Color3.fromRGB(60, 45, 10),
		ShieldDome = Color3.fromRGB(120, 200, 255),
		ArenaPlatform = Color3.fromRGB(225, 220, 240),
		RaiderPodium = Color3.fromRGB(255, 170, 80),
		DefenderPodium = Color3.fromRGB(110, 170, 255),
		Scoreboard = Color3.fromRGB(45, 50, 75),
		GuardBotBody = Color3.fromRGB(150, 225, 210),
		GuardBotVisor = Color3.fromRGB(60, 70, 110),
	}),

	-- Placeholder look for mutated critters until Tripo models land (M3).
	MUTATION_LOOK = table.freeze({
		Shiny = table.freeze({ material = Enum.Material.Neon }),
		Golden = table.freeze({ material = Enum.Material.Metal, color = Color3.fromRGB(255, 200, 40) }),
		Rainbow = table.freeze({ material = Enum.Material.ForceField }),
	}) :: { [string]: MutationLook },
})
