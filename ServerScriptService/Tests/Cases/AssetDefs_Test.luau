--!strict
-- M3 shared contract: AssetDefs. Checks the 26 first-pass models, their face
-- limits (GDD and M3 decision 3) and that every critter has a model entry.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AssetDefs = require(ReplicatedStorage.Shared.AssetDefs)
local CritterDefs = require(ReplicatedStorage.Shared.CritterDefs)

return function(t: any)
	local expect = t.expect

	t.test("every critter has exactly one critter model entry, and no extras", function()
		for _, critter in CritterDefs.Critters do
			local a = AssetDefs.AssetById[critter.id]
			expect.truthy(a ~= nil)
			expect.equal(a.group, "Critter")
		end
		for _, a in AssetDefs.Assets do
			if a.group == "Critter" then
				expect.truthy(CritterDefs.CritterById[a.id] ~= nil)
			end
		end
	end)

	t.test("the first art pass has 26 models: 12 critters, 4 launchers, 5 base, 5 props", function()
		local counts: { [string]: number } = {}
		for _, a in AssetDefs.Assets do
			counts[a.group] = (counts[a.group] or 0) + 1
		end
		expect.equal(#AssetDefs.Assets, 26)
		expect.equal(counts.Critter, 12)
		expect.equal(counts.Launcher, 4)
		expect.equal(counts.Base, 5)
		expect.equal(counts.Prop, 5)
	end)

	t.test("face limits match the GDD and decision 3", function()
		local expected: { [string]: number } = {
			pedestal = 600,
			fence_segment = 300,
			collect_pad = 1000,
			plot_sign = 1500,
			vault = 3000,
		}
		for _, a in AssetDefs.Assets do
			expect.truthy(a.faceLimit > 0 and a.faceLimit == math.floor(a.faceLimit))
			if a.group == "Critter" or a.group == "Prop" then
				expect.equal(a.faceLimit, 3000)
			elseif a.group == "Launcher" then
				expect.equal(a.faceLimit, 4000)
			else
				expect.equal(a.faceLimit, expected[a.id])
			end
		end
	end)

	t.test("recorded fields are valid, and an empty asset id means the placeholder", function()
		for _, a in AssetDefs.Assets do
			expect.truthy(a.scale > 0)
			expect.equal(typeof(a.rotation), "Vector3")
			if a.assetId ~= nil then
				expect.truthy(a.assetId > 0 and a.assetId == math.floor(a.assetId))
				expect.truthy(AssetDefs.hasModel(a.id))
			else
				expect.falsy(AssetDefs.hasModel(a.id))
			end
			if a.faceCount ~= nil then
				expect.truthy(a.faceCount > 0 and a.faceCount <= a.faceLimit)
			end
		end
		expect.falsy(AssetDefs.hasModel("not_an_asset"))
	end)

	t.test("budget and render rule match the GDD", function()
		expect.equal(AssetDefs.TRIANGLE_BUDGET, 150000)
		expect.equal(AssetDefs.RENDER_FIDELITY, Enum.RenderFidelity.Automatic)
	end)
end
