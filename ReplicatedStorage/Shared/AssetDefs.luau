--!strict
-- Shared contract: the M3 art models (Tripo) and the triangle budget.
-- Face limits come from docs/GDD.md (Asset list), with the base-kit limits from
-- M3 decision 3. The prop picks are M3 decision 2. The launcher tier bands
-- (decision 5) live in LauncherDefs, not here.
--
-- Each entry starts with no asset id, which means "use the graybox
-- placeholder". After a model is generated, uploaded and checked in Studio,
-- its asset id, measured face count, scale and rotation fix are filled in here
-- and recorded in docs/tasks/M3-art-pass.md.

local CritterDefs = require(script.Parent.CritterDefs)

export type Group = "Critter" | "Launcher" | "Base" | "Prop"

export type Asset = {
	id: string,
	group: Group,
	faceLimit: number, -- the face limit requested from Tripo, and the most allowed in game
	assetId: number?, -- Roblox asset id once uploaded; nil = use the placeholder
	faceCount: number?, -- measured on the generated model
	scale: number, -- uniform scale applied after loading (1 until measured)
	rotation: Vector3, -- rotation fix in degrees (X, Y, Z), applied after loading
}

-- GDD: at most 150,000 visible triangles on a phone.
local TRIANGLE_BUDGET = 150_000

-- GDD: every MeshPart uses Automatic, so distant meshes drop detail.
local RENDER_FIDELITY = Enum.RenderFidelity.Automatic

local CRITTER_FACE_LIMIT = 3_000 -- GDD
local LAUNCHER_FACE_LIMIT = 4_000 -- GDD
local PROP_FACE_LIMIT = 3_000 -- GDD (Meadow props)

-- GDD base-kit row (M3 decision 3). First-pass values.
local BASE_FACE_LIMITS: { [string]: number } = {
	pedestal = 600,
	fence_segment = 300,
	collect_pad = 1_000,
	plot_sign = 1_500,
	vault = 3_000,
}

-- Fixed order, so lists and tests are stable.
local BASE_IDS = { "pedestal", "vault", "collect_pad", "plot_sign", "fence_segment" }

-- Starter bubble wand and 3 upgrade tiers (GDD). wand_1 is the starter.
local LAUNCHER_IDS = { "wand_1", "wand_2", "wand_3", "wand_4" }

-- M3 decision 2: the 5 Meadow props for the first art pass.
local PROP_IDS = { "tree_a", "tree_b", "rock", "mushrooms", "flower_patch" }

local function asset(id: string, group: Group, faceLimit: number): Asset
	return table.freeze({
		id = id,
		group = group,
		faceLimit = faceLimit,
		assetId = nil,
		faceCount = nil,
		scale = 1,
		rotation = Vector3.zero,
	})
end

local list: { Asset } = {}

-- One model per critter in CritterDefs (12 for the first art pass).
for _, critter in CritterDefs.Critters do
	table.insert(list, asset(critter.id, "Critter", CRITTER_FACE_LIMIT))
end
for _, id in LAUNCHER_IDS do
	table.insert(list, asset(id, "Launcher", LAUNCHER_FACE_LIMIT))
end
for _, id in BASE_IDS do
	local limit = BASE_FACE_LIMITS[id]
	assert(limit, `AssetDefs: no face limit for base piece "{id}"`)
	table.insert(list, asset(id, "Base", limit))
end
for _, id in PROP_IDS do
	table.insert(list, asset(id, "Prop", PROP_FACE_LIMIT))
end

local Assets: { Asset } = table.freeze(list)

local AssetById: { [string]: Asset } = {}
for _, a in Assets do
	assert(AssetById[a.id] == nil, `AssetDefs: duplicate asset id "{a.id}"`)
	AssetById[a.id] = a
end

-- True when the model has been uploaded and should replace its placeholder.
local function hasModel(id: string): boolean
	local a = AssetById[id]
	return a ~= nil and a.assetId ~= nil
end

return table.freeze({
	TRIANGLE_BUDGET = TRIANGLE_BUDGET,
	RENDER_FIDELITY = RENDER_FIDELITY,
	LAUNCHER_IDS = table.freeze(LAUNCHER_IDS),
	BASE_IDS = table.freeze(BASE_IDS),
	PROP_IDS = table.freeze(PROP_IDS),
	Assets = Assets,
	AssetById = table.freeze(AssetById),
	hasModel = hasModel,
})
