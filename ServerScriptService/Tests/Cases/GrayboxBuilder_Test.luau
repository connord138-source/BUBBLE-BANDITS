--!strict
-- Tests for World.GrayboxBuilder and PlotService assignment, run in Play.
-- Reads the live world the server built at start (it is not rebuilt here,
-- because PlotService holds the live plots) and checks that every named point
-- game logic relies on exists.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local BaseDefs = require(ReplicatedStorage.Shared.BaseDefs)
local RaidDefs = require(ReplicatedStorage.Shared.RaidDefs)
local GrayboxBuilder = require(ServerScriptService.World.GrayboxBuilder)
local GrayboxLayout = require(ServerScriptService.World.GrayboxLayout)

return function(t: any)
	local expect = t.expect

	-- Read the live world built at server start; do not rebuild it under PlotService.
	local world = workspace:FindFirstChild(GrayboxLayout.FOLDER_NAME)

	-- The world folder exists after server start.
	t.test("the world is built at server start", function()
		expect.truthy(world)
	end)
	if world == nil then
		return
	end

	-- The Meadow floor is tagged as a zone so SpawnService can find it.
	t.test("the Meadow floor is a named zone", function()
		local floor = world:FindFirstChild("Wilds")
		floor = floor and floor:FindFirstChild("Meadow")
		floor = floor and floor:FindFirstChild("Floor")
		expect.truthy(floor and floor:IsA("BasePart"))
		expect.equal((floor :: Instance):GetAttribute("ZoneId"), "Meadow")
	end)

	-- Players spawn at the spawn area, and nowhere else.
	t.test("the spawn area is the only enabled spawn location", function()
		local spawnLocation = world:FindFirstChild("SpawnArea")
		spawnLocation = spawnLocation and spawnLocation:FindFirstChild("SpawnLocation")
		expect.truthy(spawnLocation and spawnLocation:IsA("SpawnLocation") and spawnLocation.Enabled)
		local enabled = 0
		for _, descendant in workspace:GetDescendants() do
			if descendant:IsA("SpawnLocation") and descendant.Enabled then
				enabled += 1
			end
		end
		expect.equal(enabled, 1)
	end)

	-- The Studio template's baseplate is gone, so it cannot overlap the ground.
	t.test("template leftovers are removed", function()
		for _, name in GrayboxLayout.TEMPLATE_LEFTOVERS do
			expect.equal(workspace:FindFirstChild(name), nil)
		end
	end)

	-- One plot per player slot, each numbered in order.
	t.test("there is one plot per player slot", function()
		local plots = world:FindFirstChild("Plots")
		assert(plots)
		expect.equal(#plots:GetChildren(), GrayboxLayout.PLOT_COUNT)
		for index = 1, GrayboxLayout.PLOT_COUNT do
			local plot = plots:FindFirstChild("Plot" .. index)
			expect.truthy(plot and plot:IsA("Model"))
			expect.equal((plot :: Instance):GetAttribute("PlotIndex"), index)
		end
	end)

	-- Every plot has every pedestal up to the cap, each with a critter attachment point.
	t.test("every plot has every pedestal with a CritterPoint", function()
		local plots = world:FindFirstChild("Plots")
		assert(plots)
		for _, plot in plots:GetChildren() do
			local pedestals = plot:FindFirstChild("Pedestals")
			assert(pedestals, `{plot.Name} has no Pedestals`)
			expect.equal(#pedestals:GetChildren(), BaseDefs.PEDESTAL_CAP)
			for i = 1, BaseDefs.PEDESTAL_CAP do
				local pedestal = pedestals:FindFirstChild("Pedestal" .. i)
				assert(pedestal, `{plot.Name} is missing Pedestal{i}`)
				expect.equal(pedestal:GetAttribute("Index"), i)
				local point = pedestal:FindFirstChild("CritterPoint")
				expect.truthy(point and point:IsA("Attachment"))
			end
		end
	end)

	-- Every plot has its Vault, collect pad, sign label and critter folder.
	t.test("every plot has a Vault, collect pad, sign and Critters folder", function()
		local plots = world:FindFirstChild("Plots")
		assert(plots)
		for _, plot in plots:GetChildren() do
			local vault = plot:FindFirstChild("Vault")
			expect.truthy(vault and vault:FindFirstChild("VaultPoint"))
			expect.truthy(plot:FindFirstChild("CollectPad"))
			local label = plot:FindFirstChild("Sign")
			label = label and label:FindFirstChild("OwnerGui")
			label = label and label:FindFirstChild("OwnerLabel")
			expect.truthy(label and label:IsA("TextLabel"))
			expect.truthy(plot:FindFirstChild("Critters"))
		end
	end)

	-- Each player in the server owns exactly one plot, and no two players share one.
	t.test("each player owns exactly one plot", function()
		local plots = world:FindFirstChild("Plots")
		assert(plots)
		for _, player in Players:GetPlayers() do
			local owned = 0
			for _, plot in plots:GetChildren() do
				if plot:GetAttribute("OwnerUserId") == player.UserId then
					owned += 1
				end
			end
			expect.equal(owned, 1)
			expect.equal(player:GetAttribute("PlotIndex") ~= nil, true)
		end
	end)

	-- One duel arena per slot, with every named point DuelService and the duel client use.
	t.test("every arena slot has podiums, points, a scoreboard and a camera point", function()
		local arenas = world:FindFirstChild("Arenas")
		expect.truthy(arenas)
		assert(arenas)
		expect.equal(#arenas:GetChildren(), RaidDefs.ARENA_SLOTS)
		for slot = 1, RaidDefs.ARENA_SLOTS do
			local arena = arenas:FindFirstChild("Arena" .. slot)
			expect.truthy(arena and arena:IsA("Model"))
			assert(arena)
			expect.equal(arena:GetAttribute("ArenaSlot"), slot)
			local platform = arena:FindFirstChild("Platform")
			local camera = platform and platform:FindFirstChild("CameraPoint")
			expect.truthy(camera and camera:IsA("Attachment"))
			for _, name in { "RaiderPodium", "DefenderPodium" } do
				local podium = arena:FindFirstChild(name)
				expect.truthy(podium)
				assert(podium)
				local stand = podium:FindFirstChild("StandPoint")
				local bubble = podium:FindFirstChild("BubblePoint")
				expect.truthy(stand and stand:IsA("Attachment"))
				expect.truthy(bubble and bubble:IsA("Attachment"))
			end
			local gui = arena:FindFirstChild("Scoreboard")
			gui = gui and gui:FindFirstChild("ScoreGui")
			expect.truthy(gui and gui:FindFirstChild("RaiderScore") and gui:FindFirstChild("DefenderScore"))
		end
	end)

	-- The podiums face each other, and arenas stay off the plots and on the ground.
	t.test("arenas sit clear of the plots, with podiums facing each other", function()
		local arenas = world:FindFirstChild("Arenas")
		assert(arenas)
		local plotReach = GrayboxLayout.PLOT_RING_RADIUS + GrayboxLayout.PLOT_SIZE * math.sqrt(2) / 2
		local platform = GrayboxLayout.ARENA_PLATFORM_SIZE
		local arenaReach = math.sqrt((platform.X / 2) ^ 2 + (platform.Z / 2) ^ 2)
		for _, arena in arenas:GetChildren() do
			assert(arena:IsA("Model"))
			local center = arena:GetPivot().Position
			expect.truthy(center.Magnitude - arenaReach > plotReach)
			expect.truthy(math.abs(center.X) + arenaReach < GrayboxLayout.GROUND_SIZE / 2)
			expect.truthy(math.abs(center.Z) + arenaReach < GrayboxLayout.GROUND_SIZE / 2)
			local raider = (arena :: any).RaiderPodium.StandPoint.WorldCFrame :: CFrame
			local defender = (arena :: any).DefenderPodium.StandPoint.WorldCFrame :: CFrame
			local across = (defender.Position - raider.Position).Unit
			expect.truthy(raider.LookVector:Dot(across) > 0.99)
			expect.truthy(defender.LookVector:Dot(-across) > 0.99)
		end
	end)

	-- The Guard Bot's figure appears on the defender's podium, facing the raider,
	-- and goes away again. Uses a copy of an arena so live duels are untouched.
	t.test("the Guard Bot figure stands on the defender podium, facing the raider", function()
		local arenas = world:FindFirstChild("Arenas")
		local live = arenas and arenas:FindFirstChild("Arena1")
		assert(live and live:IsA("Model"))
		local arena = live:Clone()
		local existing = arena:FindFirstChild("GuardBot")
		if existing then
			existing:Destroy()
		end
		GrayboxBuilder.setGuardBot(arena, true)
		GrayboxBuilder.setGuardBot(arena, true)
		local bots = 0
		for _, child in arena:GetChildren() do
			if child.Name == "GuardBot" then
				bots += 1
			end
		end
		expect.equal(bots, 1)
		local bot = arena:FindFirstChild("GuardBot") :: Model
		local stand = (arena :: any).DefenderPodium.StandPoint.WorldCFrame :: CFrame
		local raider = (arena :: any).RaiderPodium.StandPoint.WorldCFrame :: CFrame
		local body = bot:FindFirstChild("Body") :: BasePart
		local visor = bot:FindFirstChild("Visor") :: BasePart
		expect.truthy(math.abs(body.Position.Y - body.Size.Y / 2 - stand.Position.Y) < 1e-3)
		expect.truthy((Vector3.new(body.Position.X, 0, body.Position.Z) - Vector3.new(stand.Position.X, 0, stand.Position.Z)).Magnitude < 1e-3)
		-- The visor is on the raider's side of the head.
		local head = bot:FindFirstChild("Head") :: BasePart
		expect.truthy((visor.Position - raider.Position).Magnitude < (head.Position - raider.Position).Magnitude)
		for _, part in bot:GetDescendants() do
			if part:IsA("BasePart") then
				expect.falsy(part.CanCollide)
			end
		end
		GrayboxBuilder.setGuardBot(arena, false)
		expect.equal(arena:FindFirstChild("GuardBot"), nil)
		arena:Destroy()
	end)
end
