--!strict
-- Raids: grab checks, the defend prompt, base shields and the steal itself.
--
-- A raider taps a critter on a rival's pedestal (GrabCritter). The server runs
-- every check in RaidRules.checkGrab. If all pass, the raider's own raid shield
-- ends (decision 5) and the defender gets the Defend! prompt (decision 3). If
-- they accept in time they duel in person; otherwise the Guard Bot does. A
-- defender who is away from the keyboard (GuardBot.isAway) gets no prompt: the
-- Guard Bot defends at once. Either way the duel goes to DuelService through
-- the one starter function it registers with RaidService.setDuelStarter.
-- DuelService calls RaidService.transfer for a raider win and
-- RaidService.finish when the duel is over, which frees both players and
-- shields the defender's base (decision 1).
--
-- Both players count as "in a duel" from the grab until finish, so neither can
-- start or receive another raid meanwhile.
--
-- Shields: each base's shield (RaidRules.shield) is checked every second. When
-- it changes, the dome over the plot is shown or hidden and every client gets
-- ShieldChanged.

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local BaseDefs = require(ReplicatedStorage.Shared.BaseDefs)
local CritterDefs = require(ReplicatedStorage.Shared.CritterDefs)
local RaidDefs = require(ReplicatedStorage.Shared.RaidDefs)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local DataService = require(script.Parent.DataService)
local GuardBot = require(script.Parent.GuardBot)
local PlotService = require(script.Parent.PlotService)
local RaidRules = require(script.Parent.RaidRules)
local RemoteGuard = require(script.Parent.RemoteGuard)
local SyncService = require(script.Parent.SyncService)
local GrayboxBuilder = require(ServerScriptService.World.GrayboxBuilder)
local GrayboxLayout = require(ServerScriptService.World.GrayboxLayout)

type Profile = DataService.Profile
type CritterRecord = Remotes.CritterRecord

-- What DuelService gets for each duel. record is a copy of the grabbed critter
-- as it was at the grab. guardBot is true when the bot defends.
export type DuelRequest = {
	duelId: string,
	raider: Player,
	defender: Player,
	record: CritterRecord,
	guardBot: boolean,
}

type Raid = {
	duelId: string,
	raider: Player,
	defender: Player,
	record: CritterRecord,
	phase: "Prompt" | "Duel",
	expiresAt: number, -- server time the defend prompt closes
}

type ShownShield = { kind: RaidRules.ShieldKind?, endsAt: number }

local SHIELD_CHECK_SECONDS = 1

local RaidService = {}

local started = false
local raidById: { [string]: Raid } = {}
local raidByPlayer: { [Player]: Raid } = {}
local shownShields: { [Player]: ShownShield } = {}
local duelStarter: ((DuelRequest) -> ())? = nil
local warnedNoDuelStarter = false

local function unixNow(): number
	return os.time()
end

local function serverNow(): number
	return workspace:GetServerTimeNow()
end

local function rootPosition(player: Player): Vector3?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root.Position
	end
	return nil
end

local function critterName(critterId: string): string
	local critter = CritterDefs.CritterById[critterId]
	return if critter then critter.displayName else critterId
end

-- Room ---------------------------------------------------------------------

-- True if the profile has somewhere to keep one more critter.
function RaidService.hasRoom(profile: Profile): boolean
	return PlotService.freePedestal(profile) ~= nil or PlotService.vaultCount(profile) < BaseDefs.VAULT_SIZE
end

-- The steal ----------------------------------------------------------------

-- The steal on two profiles, in one step that never yields: removes the
-- critter from `from` and adds it to `to` on its first free pedestal, else its
-- Vault. It keeps its uid, critter and mutation. Moves nothing and returns
-- false if `from` does not own the uid, `to` already does, or `to` has no room.
-- The critter is found wherever it is in `from`: one moved to the Vault after
-- the grab is still at stake.
function RaidService.moveRecord(from: Profile, to: Profile, uid: string): boolean
	if from == to then
		return false
	end
	local index: number? = nil
	for i, record in from.critters do
		if record.uid == uid then
			index = i
			break
		end
	end
	if index == nil then
		return false
	end
	for _, record in to.critters do
		if record.uid == uid then
			return false
		end
	end
	if not RaidService.hasRoom(to) then
		return false
	end
	local pedestal = PlotService.freePedestal(to)
	local record = table.remove(from.critters, index) :: CritterRecord
	table.insert(to.critters, {
		uid = record.uid,
		critterId = record.critterId,
		mutation = record.mutation,
		pedestal = pedestal,
	})
	return true
end

-- The single steal step: moves the critter from the defender's profile to the
-- raider's (RaidService.moveRecord), then redraws both plots, syncs both
-- clients and saves both profiles. Returns whether it moved. Yields while
-- saving, after the move. Does nothing if either player has left.
function RaidService.transfer(defender: Player, raider: Player, uid: string): boolean
	local from = DataService.getProfile(defender)
	local to = DataService.getProfile(raider)
	if from == nil or to == nil or not RaidService.moveRecord(from, to, uid) then
		return false
	end
	PlotService.refresh(defender)
	PlotService.refresh(raider)
	SyncService.sync(defender)
	SyncService.sync(raider)
	DataService.saveNow(defender)
	DataService.saveNow(raider)
	return true
end

-- Shields --------------------------------------------------------------------

local function shieldPayload(player: Player, shown: ShownShield): Remotes.ShieldChangedPayload
	-- Profile times are unix seconds; payload times are server time.
	local endsAt = if shown.kind then serverNow() + (shown.endsAt - unixNow()) else 0
	return { userId = player.UserId, kind = shown.kind, endsAt = endsAt }
end

-- Recomputes a player's shield. If it changed, shows or hides the dome over
-- their plot and tells every client.
local function refreshShield(player: Player)
	local profile = DataService.getProfile(player)
	if profile == nil then
		return
	end
	local kind, endsAt = RaidRules.shield(profile, unixNow())
	local shown = shownShields[player]
	if shown and shown.kind == kind and shown.endsAt == endsAt then
		return
	end
	local current: ShownShield = { kind = kind, endsAt = endsAt }
	shownShields[player] = current
	local plot = PlotService.getPlot(player)
	if plot then
		GrayboxBuilder.setShieldDome(plot, kind ~= nil)
	end
	local payload = shieldPayload(player, current)
	for _, other in Players:GetPlayers() do
		RemoteGuard.fire(other, "ShieldChanged", payload)
	end
end

-- True if the player's base is shielded now.
function RaidService.isShielded(player: Player): boolean
	local profile = DataService.getProfile(player)
	return profile ~= nil and RaidRules.shield(profile, unixNow()) ~= nil
end

-- Raids --------------------------------------------------------------------

-- True from the grab until the duel is finished, for both players.
function RaidService.isInRaid(player: Player): boolean
	return raidByPlayer[player] ~= nil
end

-- DuelService registers the one function that runs a duel. Called once.
function RaidService.setDuelStarter(starter: (DuelRequest) -> ())
	assert(duelStarter == nil, "RaidService.setDuelStarter called twice")
	duelStarter = starter
end

-- Ends a raid and frees both players for new raids. DuelService calls it once
-- the duel is over. With `shieldDefender`, the defender's base gets the
-- post-raid shield (decision 1); pass false for a cancelled raid.
function RaidService.finish(duelId: string, shieldDefender: boolean)
	local raid = raidById[duelId]
	if raid == nil then
		return
	end
	raidById[duelId] = nil
	if raidByPlayer[raid.raider] == raid then
		raidByPlayer[raid.raider] = nil
	end
	if raidByPlayer[raid.defender] == raid then
		raidByPlayer[raid.defender] = nil
	end
	if shieldDefender then
		local profile = DataService.getProfile(raid.defender)
		if profile then
			RaidRules.applyRaidShield(profile, unixNow())
			refreshShield(raid.defender)
		end
	end
end

-- The prompt is over: hand the duel to DuelService.
local function handOff(raid: Raid, guardBot: boolean)
	raid.phase = "Duel"
	local starter = duelStarter
	if starter == nil then
		if not warnedNoDuelStarter then
			warnedNoDuelStarter = true
			warn("[RaidService] no duel starter is registered (DuelService arrives in M2 PR 3); raid cancelled")
		end
		RaidService.finish(raid.duelId, false)
		return
	end
	if guardBot then
		RemoteGuard.notify(raid.defender, "Raid.GuardBotDefending", { critter = critterName(raid.record.critterId) })
	end
	local request: DuelRequest = {
		duelId = raid.duelId,
		raider = raid.raider,
		defender = raid.defender,
		record = table.clone(raid.record),
		guardBot = guardBot,
	}
	task.spawn(starter, request)
end

-- Finds the online player whose profile holds the critter, with the profile
-- and the critter's record.
local function findOwner(uid: string): (Player?, Profile?, CritterRecord?)
	for _, player in Players:GetPlayers() do
		local profile = DataService.getProfile(player)
		if profile == nil then
			continue
		end
		for _, record in profile.critters do
			if record.uid == uid then
				return player, profile, record
			end
		end
	end
	return nil, nil, nil
end

-- Distance from the raider to the critter's pedestal, and whether the raider
-- is inside the owner's plot.
local function raiderPlacement(raider: Player, plot: Model?, pedestal: number?): (boolean, number)
	local position = rootPosition(raider)
	if position == nil or plot == nil or pedestal == nil then
		return false, math.huge
	end
	local pedestals = plot:FindFirstChild("Pedestals")
	local part = pedestals and pedestals:FindFirstChild("Pedestal" .. pedestal)
	local point = part and part:FindFirstChild("CritterPoint")
	if not (point and point:IsA("Attachment")) then
		return false, math.huge
	end
	local inside = RaidRules.isInsidePlot(plot:GetPivot(), GrayboxLayout.PLOT_SIZE, position)
	return inside, (position - point.WorldPosition).Magnitude
end

local function onGrab(raider: Player, payload: Remotes.GrabCritterPayload)
	local raiderProfile = DataService.getProfile(raider)
	if raiderProfile == nil then
		return
	end
	local owner, ownerProfile, record = findOwner(payload.uid)
	local inside, distance = false, math.huge
	if owner and record then
		inside, distance = raiderPlacement(raider, PlotService.getPlot(owner), record.pedestal)
	end
	local ok, notice = RaidRules.checkGrab({
		ownerFound = owner ~= nil and record ~= nil,
		isOwnCritter = owner == raider,
		displayed = record ~= nil and record.pedestal ~= nil,
		raiderInRaid = raidByPlayer[raider] ~= nil,
		ownerInRaid = owner ~= nil and raidByPlayer[owner] ~= nil,
		ownerShielded = ownerProfile ~= nil and RaidRules.shield(ownerProfile, unixNow()) ~= nil,
		insideOwnerPlot = inside,
		distance = distance,
		raiderHasRoom = RaidService.hasRoom(raiderProfile),
	})
	if not ok or owner == nil or record == nil then
		if notice then
			RemoteGuard.notify(raider, notice)
		end
		return
	end
	local defender: Player = owner

	-- Decision 5: raiding ends the raider's own raid shield.
	if RaidRules.endOwnRaidShield(raiderProfile, unixNow()) then
		refreshShield(raider)
		if not RaidService.isShielded(raider) then
			RemoteGuard.notify(raider, "Notices.ShieldEndedByRaid")
		end
	end

	local raid: Raid = {
		duelId = HttpService:GenerateGUID(false),
		raider = raider,
		defender = defender,
		record = table.clone(record),
		phase = "Prompt",
		expiresAt = serverNow() + RaidDefs.DEFEND_PROMPT_SECONDS,
	}
	raidById[raid.duelId] = raid
	raidByPlayer[raider] = raid
	raidByPlayer[defender] = raid

	-- An away defender would never see the prompt: the bot defends now.
	if GuardBot.isAway(defender) then
		handOff(raid, true)
		return
	end

	local prompt: Remotes.DefendPromptPayload = {
		duelId = raid.duelId,
		raiderUserId = raider.UserId,
		record = table.clone(raid.record),
		expiresAt = raid.expiresAt,
	}
	RemoteGuard.fire(defender, "DefendPrompt", prompt)
	task.delay(RaidDefs.DEFEND_PROMPT_SECONDS, function()
		if raidById[raid.duelId] == raid and raid.phase == "Prompt" then
			handOff(raid, true)
		end
	end)
end

local function onAcceptDefend(player: Player, payload: Remotes.AcceptDefendPayload)
	local raid = raidById[payload.duelId]
	if raid == nil or raid.defender ~= player or raid.phase ~= "Prompt" then
		return
	end
	if serverNow() > raid.expiresAt then
		return
	end
	handOff(raid, false)
end

local function onProfileLoaded(player: Player, _profile: Profile)
	-- Tell the newcomer about every shield already up, then everyone about theirs.
	for other, shown in shownShields do
		if other ~= player and shown.kind ~= nil and other:IsDescendantOf(Players) then
			RemoteGuard.fire(player, "ShieldChanged", shieldPayload(other, shown))
		end
	end
	refreshShield(player)
end

local function onPlayerRemoving(player: Player)
	shownShields[player] = nil
	-- A raid still at the prompt is cancelled. Once the duel runs, DuelService
	-- handles a player leaving and calls finish.
	local raid = raidByPlayer[player]
	if raid and raid.phase == "Prompt" then
		RaidService.finish(raid.duelId, false)
	end
end

-- Call once at server start, after Remotes.init, DataService, SyncService and PlotService.
function RaidService.start()
	assert(not started, "RaidService.start called twice")
	started = true
	RemoteGuard.connect("GrabCritter", onGrab)
	RemoteGuard.connect("AcceptDefend", onAcceptDefend)
	DataService.onProfileLoaded(onProfileLoaded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	task.spawn(function()
		while true do
			task.wait(SHIELD_CHECK_SECONDS)
			for _, player in Players:GetPlayers() do
				refreshShield(player)
			end
		end
	end)
end

return table.freeze(RaidService)
