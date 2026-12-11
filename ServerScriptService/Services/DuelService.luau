--!strict
-- Bubble Volley duels on the server, on top of the pure DuelRules.
--
-- RaidService hands each duel over through the one function DuelService
-- registers with RaidService.setDuelStarter. A duel takes a free arena slot,
-- puts both players on their podiums (held in place), counts down and runs
-- the volley: the server steps DuelRules every frame and judges every
-- ReturnBubble tap on its own clock, forgiving at most the capped lag
-- allowance. Clients only render what VolleyUpdate, PointScored and DuelEnded
-- report.
--
-- The result: a raider win moves the critter (RaidService.transfer, the one
-- steal step); a defender win pays the bounty. After DuelConfig.RESULT_SECONDS
-- both players go back to where they stood, the arena is freed and
-- RaidService.finish shields the defender's base (decision 1).
--
-- Mid-duel:
--   * A defender who leaves keeps the critter: the duel is cancelled, no bounty.
--   * A raider who leaves loses: the defender wins and gets the bounty.
--   * A player who dies or resets stays in the duel. The new character goes
--     back on the podium, and the clock does not stop.
--
-- Guard Bot duels arrive in M2 PR 4. Until then they are cancelled.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local DuelDefs = require(ReplicatedStorage.Shared.DuelDefs)
local RaidDefs = require(ReplicatedStorage.Shared.RaidDefs)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local DataService = require(script.Parent.DataService)
local DuelConfig = require(script.Parent.DuelConfig)
local DuelRules = require(script.Parent.DuelRules)
local RaidService = require(script.Parent.RaidService)
local RemoteGuard = require(script.Parent.RemoteGuard)
local SyncService = require(script.Parent.SyncService)
local GrayboxLayout = require(ServerScriptService.World.GrayboxLayout)

type Side = DuelRules.Side

type Duel = {
	duelId: string,
	raider: Player,
	defender: Player,
	record: Remotes.CritterRecord,
	guardBot: boolean,
	slot: number,
	arena: Model,
	state: DuelRules.State,
	returnTo: { [Player]: CFrame }, -- where each player stood before the duel
	connections: { RBXScriptConnection },
	ending: boolean, -- the result is being applied; taps and leaves are ignored
}

local DuelService = {}

local started = false
local duels: { [string]: Duel } = {}
local duelByPlayer: { [Player]: Duel } = {}
local slotInUse: { [number]: boolean } = {}
local warnedNoGuardBot = false

local function serverNow(): number
	return workspace:GetServerTimeNow()
end

local function isHere(player: Player): boolean
	return player:IsDescendantOf(Players)
end

local function players(duel: Duel): { Player }
	return { duel.raider, duel.defender }
end

local function sideOf(duel: Duel, player: Player): Side?
	if player == duel.raider then
		return "Raider"
	elseif player == duel.defender then
		return "Defender"
	end
	return nil
end

-- Arenas ---------------------------------------------------------------------

local function getArena(slot: number): Model?
	local world = workspace:FindFirstChild(GrayboxLayout.FOLDER_NAME)
	local arenas = world and world:FindFirstChild("Arenas")
	local arena = arenas and arenas:FindFirstChild("Arena" .. slot)
	return if arena and arena:IsA("Model") then arena else nil
end

local function takeSlot(): (number?, Model?)
	for slot = 1, RaidDefs.ARENA_SLOTS do
		if not slotInUse[slot] then
			local arena = getArena(slot)
			if arena then
				slotInUse[slot] = true
				return slot, arena
			end
		end
	end
	return nil, nil
end

-- Shows the score on the arena's scoreboard, or clears it.
local function setScoreboard(duel: Duel, shown: boolean)
	local board = duel.arena:FindFirstChild("Scoreboard")
	local gui = board and board:FindFirstChild("ScoreGui")
	if gui == nil then
		return
	end
	local scores = { RaiderScore = duel.state.raiderPoints, DefenderScore = duel.state.defenderPoints }
	for name, points in scores do
		local label = gui:FindFirstChild(name)
		if label and label:IsA("TextLabel") then
			label.Text = if shown then tostring(points) else ""
		end
	end
end

-- Characters -------------------------------------------------------------------

local function rootOf(character: Model?): BasePart?
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- Height of the root part's centre above the floor the character stands on.
local function rootHeight(character: Model, root: BasePart): number
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.RigType == Enum.HumanoidRigType.R15 then
		return humanoid.HipHeight + root.Size.Y / 2
	end
	return DuelConfig.R6_ROOT_HEIGHT
end

-- Puts the player's character on their podium, facing the other podium, and
-- holds it there (root anchored) for the duel.
local function placeOnPodium(duel: Duel, player: Player)
	local side = sideOf(duel, player)
	local character = player.Character
	local root = rootOf(character)
	if side == nil or character == nil or root == nil then
		return
	end
	local podium = duel.arena:FindFirstChild(side .. "Podium")
	local stand = podium and podium:FindFirstChild("StandPoint")
	if not (stand and stand:IsA("Attachment")) then
		return
	end
	root.Anchored = true
	character:PivotTo(stand.WorldCFrame * CFrame.new(0, rootHeight(character, root), 0))
end

-- Lets the character go, back where the player stood before the duel.
local function sendBack(duel: Duel, player: Player)
	local character = player.Character
	local root = rootOf(character)
	if character == nil or root == nil then
		return
	end
	local target = duel.returnTo[player]
	if target then
		character:PivotTo(target)
	end
	root.Anchored = false
end

-- Reports ----------------------------------------------------------------------

local function fireBoth(duel: Duel, name: Remotes.RemoteName, payload: { [string]: any })
	for _, player in players(duel) do
		if isHere(player) then
			RemoteGuard.fire(player, name, payload)
		end
	end
end

-- Pays the defender's bounty. Returns the coins paid.
local function payBounty(duel: Duel): number
	local profile = DataService.getProfile(duel.defender)
	if profile == nil then
		return 0
	end
	local bounty = RaidDefs.bounty(duel.record.critterId, duel.record.mutation)
	profile.coins += bounty
	SyncService.coins(duel.defender)
	return bounty
end

-- Applies the result once the duel is over, shows it, then sends both players
-- back and frees the arena. `leaver` is the player who left mid-duel, if any.
-- Yields.
local function conclude(duel: Duel, leaver: Player?)
	if duel.ending then
		return
	end
	duel.ending = true
	local state = duel.state
	local winner = state.winner :: Side
	local bounty = 0
	if winner == "Raider" then
		if not RaidService.transfer(duel.defender, duel.raider, duel.record.uid) then
			warn(`[DuelService] duel {duel.duelId}: the raider won but the critter could not move; it stays with the defender`)
		end
	elseif leaver ~= duel.defender then
		-- A defender who left gets nothing: the duel is cancelled.
		bounty = payBounty(duel)
	end

	local ended: Remotes.DuelEndedPayload = {
		duelId = duel.duelId,
		winner = winner,
		reason = state.endReason :: DuelRules.EndReason,
		raiderPoints = state.raiderPoints,
		defenderPoints = state.defenderPoints,
		bounty = bounty,
	}
	fireBoth(duel, "DuelEnded", ended)

	task.wait(DuelConfig.RESULT_SECONDS)

	for _, connection in duel.connections do
		connection:Disconnect()
	end
	for _, player in players(duel) do
		if isHere(player) then
			sendBack(duel, player)
		end
		if duelByPlayer[player] == duel then
			duelByPlayer[player] = nil
		end
	end
	setScoreboard(duel, false)
	duels[duel.duelId] = nil
	slotInUse[duel.slot] = nil
	RaidService.finish(duel.duelId, true)
end

-- Sends what DuelRules reported to the clients, and concludes the duel when it
-- ends.
local function handleEvents(duel: Duel, events: { DuelRules.Event }, leaver: Player?)
	for _, event in events do
		if event.kind == "Volley" then
			local volley: Remotes.VolleyUpdatePayload = {
				duelId = duel.duelId,
				to = event.to :: Side,
				launchedAt = event.launchedAt :: number,
				arrivesAt = event.arrivesAt :: number,
			}
			fireBoth(duel, "VolleyUpdate", volley)
		elseif event.kind == "Point" then
			setScoreboard(duel, true)
			local point: Remotes.PointScoredPayload = {
				duelId = duel.duelId,
				scorer = event.scorer :: Side,
				reason = event.reason :: DuelRules.PointReason,
				raiderPoints = event.raiderPoints,
				defenderPoints = event.defenderPoints,
			}
			fireBoth(duel, "PointScored", point)
		elseif event.kind == "Ended" then
			task.spawn(conclude, duel, leaver)
		end
	end
end

-- Duels -------------------------------------------------------------------------

-- Starts a duel for a raid whose defend prompt is over. Registered with
-- RaidService.setDuelStarter.
local function run(request: RaidService.DuelRequest)
	if request.guardBot then
		if not warnedNoGuardBot then
			warnedNoGuardBot = true
			warn("[DuelService] the Guard Bot arrives in M2 PR 4; Guard Bot raids are cancelled until then")
		end
		RaidService.finish(request.duelId, false)
		return
	end
	if not isHere(request.raider) or not isHere(request.defender) then
		RaidService.finish(request.duelId, false)
		return
	end
	local slot, arena = takeSlot()
	if slot == nil or arena == nil then
		warn("[DuelService] no free arena; raid cancelled")
		RaidService.finish(request.duelId, false)
		return
	end

	local duel: Duel = {
		duelId = request.duelId,
		raider = request.raider,
		defender = request.defender,
		record = table.clone(request.record),
		guardBot = request.guardBot,
		slot = slot,
		arena = arena,
		state = DuelRules.new(serverNow() + DuelDefs.COUNTDOWN_SECONDS),
		returnTo = {},
		connections = {},
		ending = false,
	}
	duels[duel.duelId] = duel
	duelByPlayer[duel.raider] = duel
	duelByPlayer[duel.defender] = duel

	for _, player in players(duel) do
		local root = rootOf(player.Character)
		if root then
			duel.returnTo[player] = root.CFrame
		end
		placeOnPodium(duel, player)
		-- Dying or resetting does not end the duel: the new character goes back on the podium.
		table.insert(
			duel.connections,
			player.CharacterAdded:Connect(function(character)
				character:WaitForChild("HumanoidRootPart", DuelConfig.CHARACTER_WAIT_SECONDS)
				if not duel.ending then
					placeOnPodium(duel, player)
				end
			end)
		)
	end
	setScoreboard(duel, true)

	for _, player in players(duel) do
		local payload: Remotes.DuelStartedPayload = {
			duelId = duel.duelId,
			side = sideOf(duel, player) :: Side,
			raiderUserId = duel.raider.UserId,
			defenderUserId = duel.defender.UserId,
			guardBot = duel.guardBot,
			record = table.clone(duel.record),
			arenaSlot = slot,
			startsAt = duel.state.nextServeAt,
			endsAt = duel.state.endsAt,
		}
		RemoteGuard.fire(player, "DuelStarted", payload)
	end
end

local function onReturnBubble(player: Player, payload: Remotes.ReturnBubblePayload)
	local duel = duels[payload.duelId]
	if duel == nil or duel.ending then
		return
	end
	local side = sideOf(duel, player)
	if side == nil or (side == "Defender" and duel.guardBot) then
		return
	end
	local tapAt = serverNow() - DuelRules.lagAllowance(player:GetNetworkPing())
	handleEvents(duel, DuelRules.tap(duel.state, side, tapAt))
end

local function onPlayerRemoving(player: Player)
	local duel = duelByPlayer[player]
	if duel == nil or duel.ending then
		return
	end
	-- Either way the defender is the winner: a raider who leaves loses, and a
	-- defender who leaves keeps the critter (conclude pays no bounty then).
	handleEvents(duel, DuelRules.endEarly(duel.state, "Defender", "Left"), player)
end

local function stepAll()
	local now = serverNow()
	for _, duel in duels do
		if not duel.ending then
			handleEvents(duel, DuelRules.step(duel.state, now))
		end
	end
end

-- Call once at server start, after RaidService.start.
function DuelService.start()
	assert(not started, "DuelService.start called twice")
	started = true
	RaidService.setDuelStarter(run)
	RemoteGuard.connect("ReturnBubble", onReturnBubble)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	RunService.Heartbeat:Connect(stepAll)
end

return table.freeze(DuelService)
