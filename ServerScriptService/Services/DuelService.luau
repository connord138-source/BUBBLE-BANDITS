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
-- Guard Bot duels: the defender stays where they are and gets no duel
-- remotes. The bot's figure stands on the defender's podium, and a GuardBot
-- hears each VolleyUpdate as it is fired and taps for the defender. A bot win
-- still pays the defender's bounty. At the end the defender gets a notice
-- with the result.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local CritterDefs = require(ReplicatedStorage.Shared.CritterDefs)
local DuelDefs = require(ReplicatedStorage.Shared.DuelDefs)
local RaidDefs = require(ReplicatedStorage.Shared.RaidDefs)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local DataService = require(script.Parent.DataService)
local DuelConfig = require(script.Parent.DuelConfig)
local DuelRules = require(script.Parent.DuelRules)
local GuardBot = require(script.Parent.GuardBot)
local RaidService = require(script.Parent.RaidService)
local RemoteGuard = require(script.Parent.RemoteGuard)
local SyncService = require(script.Parent.SyncService)
local GrayboxBuilder = require(ServerScriptService.World.GrayboxBuilder)
local GrayboxLayout = require(ServerScriptService.World.GrayboxLayout)

type Side = DuelRules.Side

type Duel = {
	duelId: string,
	raider: Player,
	defender: Player,
	record: Remotes.CritterRecord,
	guardBot: boolean,
	bot: GuardBot.Bot?, -- set in Guard Bot duels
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

local function serverNow(): number
	return workspace:GetServerTimeNow()
end

local function isHere(player: Player): boolean
	return player:IsDescendantOf(Players)
end

local function players(duel: Duel): { Player }
	return { duel.raider, duel.defender }
end

-- The players standing in the arena: both, or only the raider when the Guard
-- Bot defends.
local function arenaPlayers(duel: Duel): { Player }
	return if duel.guardBot then { duel.raider } else players(duel)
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

-- Sends a duel remote to every player in the arena.
local function fireArena(duel: Duel, name: Remotes.RemoteName, payload: { [string]: any })
	for _, player in arenaPlayers(duel) do
		if isHere(player) then
			RemoteGuard.fire(player, name, payload)
		end
	end
end

-- Tells a defender whose Guard Bot duelled for them how it went.
local function notifyBotResult(duel: Duel, winner: Side)
	local critter = CritterDefs.CritterById[duel.record.critterId]
	local name = if critter then critter.displayName else duel.record.critterId
	if winner == "Defender" then
		RemoteGuard.notify(duel.defender, "Duel.CritterStays", { critter = name })
	else
		RemoteGuard.notify(duel.defender, "Duel.CritterLeft", { critter = name, name = duel.raider.DisplayName })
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
	local bot = duel.bot
	if bot then
		GuardBot.stop(bot)
	end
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
	fireArena(duel, "DuelEnded", ended)
	if duel.guardBot and isHere(duel.defender) then
		notifyBotResult(duel, winner)
	end

	task.wait(DuelConfig.RESULT_SECONDS)

	for _, connection in duel.connections do
		connection:Disconnect()
	end
	for _, player in arenaPlayers(duel) do
		if isHere(player) then
			sendBack(duel, player)
		end
	end
	for _, player in players(duel) do
		if duelByPlayer[player] == duel then
			duelByPlayer[player] = nil
		end
	end
	setScoreboard(duel, false)
	GrayboxBuilder.setGuardBot(duel.arena, false)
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
			fireArena(duel, "VolleyUpdate", volley)
			-- The bot hears the flight when the clients do, and from the same payload.
			local bot = duel.bot
			if bot then
				GuardBot.onVolley(bot, volley)
			end
		elseif event.kind == "Point" then
			setScoreboard(duel, true)
			local point: Remotes.PointScoredPayload = {
				duelId = duel.duelId,
				scorer = event.scorer :: Side,
				reason = event.reason :: DuelRules.PointReason,
				raiderPoints = event.raiderPoints,
				defenderPoints = event.defenderPoints,
			}
			fireArena(duel, "PointScored", point)
		elseif event.kind == "Ended" then
			task.spawn(conclude, duel, leaver)
		end
	end
end

-- Duels -------------------------------------------------------------------------

-- Starts a duel for a raid whose defend prompt is over. Registered with
-- RaidService.setDuelStarter.
local function run(request: RaidService.DuelRequest)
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
		bot = nil,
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

	for _, player in arenaPlayers(duel) do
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
	if duel.guardBot then
		local profile = DataService.getProfile(duel.defender)
		local pedestalCount = if profile then profile.pedestalCount else 0
		duel.bot = GuardBot.new(pedestalCount, function(tapAt: number)
			if duels[duel.duelId] == duel and not duel.ending then
				handleEvents(duel, DuelRules.tap(duel.state, "Defender", tapAt))
			end
		end)
		GrayboxBuilder.setGuardBot(arena, true)
	end
	setScoreboard(duel, true)

	for _, player in arenaPlayers(duel) do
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
