--!strict
-- Tests for World.GrayboxBuilder and PlotService assignment, run in Play.
-- Reads the live world the server built at start (it is not rebuilt here,
-- because PlotService holds the live plots) and checks that every named point
-- game logic relies on exists.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local BaseDefs = require(ReplicatedStorage.Shared.BaseDefs)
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
end
