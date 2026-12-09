--!strict
-- Tests for PlotService.placeCritters, run in Play. Draws made-up profiles on
-- a plot nobody owns and clears it afterwards.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local BaseDefs = require(ReplicatedStorage.Shared.BaseDefs)
local ProfileSchema = require(ReplicatedStorage.Shared.ProfileSchema)
local PlotService = require(ServerScriptService.Services.PlotService)
local GrayboxLayout = require(ServerScriptService.World.GrayboxLayout)

return function(t: any)
	local expect = t.expect

	local function findFreePlot(): Model?
		local world = workspace:FindFirstChild(GrayboxLayout.FOLDER_NAME)
		local plots = world and world:FindFirstChild("Plots")
		if plots == nil then
			return nil
		end
		for index = GrayboxLayout.PLOT_COUNT, 1, -1 do
			local plot = plots:FindFirstChild("Plot" .. index)
			if plot and plot:IsA("Model") and plot:GetAttribute("OwnerUserId") == 0 then
				return plot
			end
		end
		return nil
	end

	local function profileWith(critters: { ProfileSchema.CritterRecord }): ProfileSchema.Profile
		local profile = ProfileSchema.new(0)
		profile.critters = critters
		return profile
	end

	local function placed(plot: Model): { [string]: Model }
		local result = {}
		for _, model in (plot:FindFirstChild("Critters") :: Instance):GetChildren() do
			if model:IsA("Model") then
				result[model.Name] = model
			end
		end
		return result
	end

	local plot = findFreePlot()
	if plot == nil then
		print("[SKIP] PlotService_Test | no free plot to draw on")
		return
	end
	local testPlot: Model = plot

	-- A displayed critter stands on top of its pedestal's CritterPoint.
	t.test("a displayed critter stands on its pedestal", function()
		PlotService.placeCritters(testPlot, profileWith({ { uid = "a", critterId = "puffkit", pedestal = 3 } }))

		local model = placed(testPlot).a
		local point = (testPlot :: any).Pedestals.Pedestal3.CritterPoint :: Attachment
		expect.truthy(model)
		local bottom = model:GetPivot().Position - Vector3.new(0, model:GetExtentsSize().Y / 2, 0)
		expect.truthy((bottom - point.WorldPosition).Magnitude < 0.01)
		expect.equal(model:GetAttribute("CritterId"), "puffkit")
		expect.equal(model:GetAttribute("Pedestal"), 3)
		PlotService.placeCritters(testPlot, profileWith({}))
	end)

	-- Critters in the Vault are not drawn on the plot.
	t.test("vaulted critters are not placed", function()
		PlotService.placeCritters(testPlot, profileWith({ { uid = "v", critterId = "puffkit" } }))

		expect.equal(next(placed(testPlot)), nil)
	end)

	-- Pedestals beyond the unlocked count, doubled-up pedestals and unknown ids are skipped.
	t.test("invalid placements are skipped", function()
		PlotService.placeCritters(
			testPlot,
			profileWith({
				{ uid = "ok", critterId = "moss_mouse", pedestal = 1 },
				{ uid = "same", critterId = "pebble_pup", pedestal = 1 },
				{ uid = "locked", critterId = "puffkit", pedestal = BaseDefs.STARTING_PEDESTALS + 1 },
				{ uid = "unknown", critterId = "not_a_critter", pedestal = 2 },
			})
		)

		local models = placed(testPlot)
		expect.truthy(models.ok)
		expect.falsy(models.same)
		expect.falsy(models.locked)
		expect.falsy(models.unknown)
		PlotService.placeCritters(testPlot, profileWith({}))
	end)

	-- Drawing a profile replaces what was there before.
	t.test("placing again replaces the previous critters", function()
		PlotService.placeCritters(testPlot, profileWith({ { uid = "first", critterId = "puffkit", pedestal = 1 } }))
		PlotService.placeCritters(testPlot, profileWith({ { uid = "second", critterId = "puffkit", pedestal = 2 } }))

		local models = placed(testPlot)
		expect.falsy(models.first)
		expect.truthy(models.second)
		PlotService.placeCritters(testPlot, profileWith({}))
	end)
end
