--!strict
-- Shared contract: every remote, its payload type, and its rules.
--
-- Convention: each remote carries exactly one table payload.
-- ToServer remotes are player intents. The server must run `validate` and
-- enforce `rateLimit` (per player) before acting, and must never trust a client
-- value for coins, timing or position. ToClient remotes report server state.
--
-- Times in payloads (startedAt, launchedAt, endsAt...) are
-- workspace:GetServerTimeNow() seconds, so clients can compare them with their
-- own synced clock.
--
-- Rate limits are first-pass tuning values.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local BaseDefs = require(script.Parent.BaseDefs)
local DuelDefs = require(script.Parent.DuelDefs)
local LauncherDefs = require(script.Parent.LauncherDefs)
local ProfileSchema = require(script.Parent.ProfileSchema)
local RaidDefs = require(script.Parent.RaidDefs)

export type CritterRecord = ProfileSchema.CritterRecord
export type LauncherLevels = ProfileSchema.LauncherLevels
export type StatId = LauncherDefs.StatId
export type ShotResult = "Perfect" | "Good" | "Miss"
export type Side = DuelDefs.Side
export type EndReason = DuelDefs.EndReason
export type PointReason = DuelDefs.PointReason
export type ShieldKind = RaidDefs.ShieldKind

-- ToServer payloads (client intents) -------------------------------------

-- Tap a wild critter: the server starts its timing ring for this player.
export type AimAtCritterPayload = { spawnId: string }
-- Tap again: the server judges the shot from its own clock, not the client's.
export type ShootPayload = { spawnId: string }
-- Move an owned critter to a pedestal, or to the Vault when pedestal is nil.
export type MoveCritterPayload = { uid: string, pedestal: number? }
export type BuyLauncherLevelPayload = { stat: StatId }
export type BuyPedestalPayload = {}
-- Ask for a full ProfileSync, e.g. once the client UI has loaded.
export type RequestSyncPayload = {}
-- Tap a critter displayed on a rival's pedestal (its model's Uid attribute).
-- The server finds the owner and runs every raid check.
export type GrabCritterPayload = { uid: string }
-- The defender accepts the defend prompt and duels in person.
export type AcceptDefendPayload = { duelId: string }
-- Tap to return the bubble. The server judges it from its own clock.
export type ReturnBubblePayload = { duelId: string }

-- ToClient payloads (server reports) -------------------------------------

-- startedAt is workspace:GetServerTimeNow() when the ring began.
export type AimStartedPayload = { spawnId: string, startedAt: number }
export type ShotResultPayload = { spawnId: string, result: ShotResult, hitsLeft: number }
export type CritterCaughtPayload = { record: CritterRecord }
export type ProfileSyncPayload = {
	coins: number,
	critters: { CritterRecord },
	launcherLevels: LauncherLevels,
	pedestalCount: number,
}
export type CoinsChangedPayload = { coins: number }
-- key is a path into Strings, e.g. "Notices.NotEnoughCoins"; values fill its placeholders.
export type NoticePayload = { key: string, values: { [string]: string | number }? }
-- To the defender: someone grabbed one of your critters. Accept before
-- expiresAt to duel in person; otherwise the Guard Bot defends.
export type DefendPromptPayload = { duelId: string, raiderUserId: number, record: CritterRecord, expiresAt: number }
-- To both players. side is the receiving player's own side. guardBot is true
-- when the bot defends. The first serve flies at startsAt (after the
-- countdown); endsAt is the time cap.
export type DuelStartedPayload = {
	duelId: string,
	side: Side,
	raiderUserId: number,
	defenderUserId: number,
	guardBot: boolean,
	record: CritterRecord,
	arenaSlot: number,
	startsAt: number,
	endsAt: number,
}
-- To both players: the bubble is flying to `to`, arriving at arrivesAt.
export type VolleyUpdatePayload = { duelId: string, to: Side, launchedAt: number, arrivesAt: number }
export type PointScoredPayload = {
	duelId: string,
	scorer: Side,
	reason: PointReason,
	raiderPoints: number,
	defenderPoints: number,
}
-- To both players. bounty is the coins the defender earned (0 if the raider won).
export type DuelEndedPayload = {
	duelId: string,
	winner: Side,
	reason: EndReason,
	raiderPoints: number,
	defenderPoints: number,
	bounty: number,
}
-- To everyone: a base's shield changed. endsAt 0 means no shield; kind is nil then.
export type ShieldChangedPayload = { userId: number, kind: ShieldKind?, endsAt: number }

export type RemoteName =
	"AimAtCritter"
	| "Shoot"
	| "MoveCritter"
	| "BuyLauncherLevel"
	| "BuyPedestal"
	| "RequestSync"
	| "GrabCritter"
	| "AcceptDefend"
	| "ReturnBubble"
	| "AimStarted"
	| "ShotResult"
	| "CritterCaught"
	| "ProfileSync"
	| "CoinsChanged"
	| "Notice"
	| "DefendPrompt"
	| "DuelStarted"
	| "VolleyUpdate"
	| "PointScored"
	| "DuelEnded"
	| "ShieldChanged"

export type Direction = "ToServer" | "ToClient"
export type RateLimit = { count: number, window: number } -- at most `count` calls per `window` seconds per player

export type Definition = {
	direction: Direction,
	rateLimit: RateLimit?, -- required for ToServer
	validate: ((payload: any) -> boolean)?, -- required for ToServer; checks shape only
}

local MAX_ID_LENGTH = 64

local function isTable(value: any): boolean
	return typeof(value) == "table"
end

local function isId(value: any): boolean
	return typeof(value) == "string" and #value > 0 and #value <= MAX_ID_LENGTH
end

local function isPedestalIndex(value: any): boolean
	return typeof(value) == "number" and value == math.floor(value) and value >= 1 and value <= BaseDefs.PEDESTAL_CAP
end

local function hasSpawnId(payload: any): boolean
	return isTable(payload) and isId(payload.spawnId)
end

local function hasDuelId(payload: any): boolean
	return isTable(payload) and isId(payload.duelId)
end

local Definitions: { [RemoteName]: Definition } = {
	AimAtCritter = {
		direction = "ToServer",
		rateLimit = { count = 5, window = 1 },
		validate = hasSpawnId,
	},
	Shoot = {
		direction = "ToServer",
		rateLimit = { count = 5, window = 1 },
		validate = hasSpawnId,
	},
	MoveCritter = {
		direction = "ToServer",
		rateLimit = { count = 6, window = 1 },
		validate = function(payload: any): boolean
			return isTable(payload) and isId(payload.uid) and (payload.pedestal == nil or isPedestalIndex(payload.pedestal))
		end,
	},
	BuyLauncherLevel = {
		direction = "ToServer",
		rateLimit = { count = 3, window = 1 },
		validate = function(payload: any): boolean
			return isTable(payload) and typeof(payload.stat) == "string" and LauncherDefs.StatById[payload.stat] ~= nil
		end,
	},
	BuyPedestal = {
		direction = "ToServer",
		rateLimit = { count = 2, window = 1 },
		validate = isTable,
	},
	RequestSync = {
		direction = "ToServer",
		rateLimit = { count = 1, window = 2 },
		validate = isTable,
	},
	GrabCritter = {
		direction = "ToServer",
		rateLimit = { count = 2, window = 1 },
		validate = function(payload: any): boolean
			return isTable(payload) and isId(payload.uid)
		end,
	},
	AcceptDefend = {
		direction = "ToServer",
		rateLimit = { count = 2, window = 1 },
		validate = hasDuelId,
	},
	-- Generous enough for the fastest rally; an extra tap outside the window
	-- already costs the tapper a point.
	ReturnBubble = {
		direction = "ToServer",
		rateLimit = { count = 6, window = 1 },
		validate = hasDuelId,
	},
	AimStarted = { direction = "ToClient" },
	ShotResult = { direction = "ToClient" },
	CritterCaught = { direction = "ToClient" },
	ProfileSync = { direction = "ToClient" },
	CoinsChanged = { direction = "ToClient" },
	Notice = { direction = "ToClient" },
	DefendPrompt = { direction = "ToClient" },
	DuelStarted = { direction = "ToClient" },
	VolleyUpdate = { direction = "ToClient" },
	PointScored = { direction = "ToClient" },
	DuelEnded = { direction = "ToClient" },
	ShieldChanged = { direction = "ToClient" },
}

for name, def in Definitions do
	if def.direction == "ToServer" then
		assert(def.rateLimit and def.validate, `Remotes: ToServer remote "{name}" needs rateLimit and validate`)
	end
	table.freeze(def)
end
table.freeze(Definitions)

-- Runtime container in ReplicatedStorage. Created only while the game runs
-- (never in Edit), so Script Sync never sees it.
local FOLDER_NAME = "RemoteEvents"

local Remotes = {
	Definitions = Definitions,
}

-- Server only: create every RemoteEvent. Call once at server start, before any
-- client can ask for a remote.
function Remotes.init()
	assert(RunService:IsServer() and RunService:IsRunning(), "Remotes.init runs on the server during play only")
	local folder = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = FOLDER_NAME
	end
	assert(folder, "Remotes: folder missing")
	for name in Definitions do
		if not folder:FindFirstChild(name) then
			local event = Instance.new("RemoteEvent")
			event.Name = name
			event.Parent = folder
		end
	end
	folder.Parent = ReplicatedStorage
end

-- Returns the RemoteEvent for a name. On the server, Remotes.init must have run.
-- On the client this waits for the server to create it.
function Remotes.get(name: RemoteName): RemoteEvent
	assert(Definitions[name], `Remotes: unknown remote "{name}"`)
	local folder: Instance
	if RunService:IsServer() then
		local found = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
		assert(found, "Remotes.get called before Remotes.init")
		folder = found
	else
		folder = ReplicatedStorage:WaitForChild(FOLDER_NAME)
	end
	local event = if RunService:IsServer() then folder:FindFirstChild(name) else folder:WaitForChild(name)
	assert(event and event:IsA("RemoteEvent"), `Remotes: "{name}" is not a RemoteEvent`)
	return event
end

return table.freeze(Remotes)
