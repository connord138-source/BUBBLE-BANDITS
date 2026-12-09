--!strict
-- Placeholder critter model until Tripo models land (M3): one part coloured by
-- tier, with a different material for each mutation. The model's pivot is the
-- centre of its Body part.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CritterDefs = require(ReplicatedStorage.Shared.CritterDefs)
local GrayboxLayout = require(script.Parent.GrayboxLayout)

local CritterPlaceholder = {}

-- Builds an unparented model for a critter id, with an optional mutation id.
function CritterPlaceholder.create(critterId: string, mutation: string?): Model
	local critter = CritterDefs.CritterById[critterId]
	assert(critter, `CritterPlaceholder: unknown critter "{critterId}"`)
	local tier = CritterDefs.TierById[critter.tier]

	local model = Instance.new("Model")
	model.Name = critterId
	model:SetAttribute("CritterId", critterId)

	local body = Instance.new("Part")
	body.Name = "Body"
	body.Size = CritterDefs.PLACEHOLDER_SIZE
	body.Color = tier.color
	body.Material = Enum.Material.SmoothPlastic
	body.TopSurface = Enum.SurfaceType.Smooth
	body.BottomSurface = Enum.SurfaceType.Smooth
	body.Anchored = true
	body.CanCollide = false
	body.CanTouch = false

	if mutation ~= nil then
		local look = GrayboxLayout.MUTATION_LOOK[mutation]
		assert(look, `CritterPlaceholder: unknown mutation "{mutation}"`)
		body.Material = look.material
		if look.color then
			body.Color = look.color
		end
		model:SetAttribute("Mutation", mutation)
	end

	body.Parent = model
	model.PrimaryPart = body
	return model
end

-- Height from a model's pivot down to the surface it stands on.
function CritterPlaceholder.standHeight(): number
	return CritterDefs.PLACEHOLDER_SIZE.Y / 2
end

return table.freeze(CritterPlaceholder)
