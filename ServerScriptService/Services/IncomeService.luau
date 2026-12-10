--!strict
-- Coin income. Displayed critters earn coins every second into the owner's
-- collect pad. Stepping onto the pad moves those coins into the profile, and
-- standing on it keeps collecting every tick (Touched alone fires only on a
-- new contact, so it would miss a player who stays put). Coins
-- left on the pad go into the profile when the player leaves, so nothing is
-- lost. On join, the player gets offline earnings for the time since their
-- last save, capped at BaseDefs.OFFLINE_EARNINGS_CAP_SECONDS.
--
-- The server owns every number here: the client only sees the results.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Strings = require(ReplicatedStorage.Shared.Strings)
local DataService = require(script.Parent.DataService)
local EconomyConfig = require(script.Parent.EconomyConfig)
local IncomeRules = require(script.Parent.IncomeRules)
local RemoteGuard = require(script.Parent.RemoteGuard)
local SyncService = require(script.Parent.SyncService)
local GrayboxLayout = require(ServerScriptService.World.GrayboxLayout)

local IncomeService = {}

-- Uncollected coins on each player's pad (may hold a fraction between ticks).
local pending: { [Player]: number } = {}
local lastCollectAt: { [Player]: number } = {}
local plotsFolder: Instance? = nil

local function padLabel(plot: Instance): TextLabel?
	local pad = plot:FindFirstChild("CollectPad")
	local gui = pad and pad:FindFirstChild("PadGui")
	local label = gui and gui:FindFirstChild("PadLabel")
	return if label and label:IsA("TextLabel") then label else nil
end

local function ownerOf(plot: Instance): Player?
	local userId = plot:GetAttribute("OwnerUserId")
	if typeof(userId) ~= "number" or userId == 0 then
		return nil
	end
	return Players:GetPlayerByUserId(userId)
end

local function updatePadLabels()
	if plotsFolder == nil then
		return
	end
	for _, plot in plotsFolder:GetChildren() do
		local label = padLabel(plot)
		if label == nil then
			continue
		end
		local owner = ownerOf(plot)
		local amount = owner and pending[owner]
		local text = if amount then Strings.format(Strings.Hud.PadCoins, { coins = Strings.formatCount(amount) }) else ""
		if label.Text ~= text then
			label.Text = text
		end
	end
end

-- Moves the whole coins on the player's pad into their profile.
-- Returns how many coins moved.
function IncomeService.collect(player: Player): number
	local profile = DataService.getProfile(player)
	local amount = pending[player]
	if profile == nil or amount == nil then
		return 0
	end
	local whole = math.floor(amount)
	if whole <= 0 then
		return 0
	end
	pending[player] = amount - whole
	profile.coins += whole
	SyncService.coins(player)
	updatePadLabels()
	return whole
end

-- Uncollected coins on the player's pad, or nil before their profile loads.
function IncomeService.pending(player: Player): number?
	return pending[player]
end

-- True if `position` is over the pad's top surface: inside its footprint
-- (plus a small margin) and not too far above it. Works for a rotated pad.
function IncomeService.isOverPad(padCFrame: CFrame, padSize: Vector3, position: Vector3): boolean
	local localPosition = padCFrame:PointToObjectSpace(position)
	local halfX = padSize.X / 2 + EconomyConfig.PAD_STAND_MARGIN
	local halfZ = padSize.Z / 2 + EconomyConfig.PAD_STAND_MARGIN
	local aboveTop = localPosition.Y - padSize.Y / 2
	return math.abs(localPosition.X) <= halfX
		and math.abs(localPosition.Z) <= halfZ
		and aboveTop >= 0
		and aboveTop <= EconomyConfig.PAD_STAND_HEIGHT
end

-- Collects for the player unless they collected within COLLECT_COOLDOWN.
local function collectWithCooldown(player: Player)
	local now = os.clock()
	if now - (lastCollectAt[player] or -math.huge) < EconomyConfig.COLLECT_COOLDOWN then
		return
	end
	lastCollectAt[player] = now
	IncomeService.collect(player)
end

-- Collects for each owner whose character is standing on their own pad.
local function collectForStandingOwners()
	if plotsFolder == nil then
		return
	end
	for _, plot in plotsFolder:GetChildren() do
		local owner = ownerOf(plot)
		local pad = plot:FindFirstChild("CollectPad")
		local character = owner and owner.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if owner and pad and pad:IsA("BasePart") and root and root:IsA("BasePart") then
			if IncomeService.isOverPad(pad.CFrame, pad.Size, root.Position) then
				collectWithCooldown(owner)
			end
		end
	end
end

local function tick(dt: number)
	for player, amount in pending do
		local profile = DataService.getProfile(player)
		if profile then
			pending[player] = IncomeRules.accrue(amount, profile, dt)
		end
	end
	collectForStandingOwners()
	updatePadLabels()
end

local function onPadTouched(plot: Instance, hit: BasePart)
	local character = hit:FindFirstAncestorOfClass("Model")
	local player = character and Players:GetPlayerFromCharacter(character)
	if player == nil or ownerOf(plot) ~= player then
		return
	end
	collectWithCooldown(player)
end

local function onProfileLoaded(player: Player, profile: DataService.Profile)
	pending[player] = 0
	local earned = IncomeRules.offlineEarnings(profile, os.time())
	if earned <= 0 then
		return
	end
	profile.coins += earned
	SyncService.coins(player)
	task.delay(EconomyConfig.OFFLINE_NOTICE_DELAY, function()
		if player:IsDescendantOf(Players) then
			RemoteGuard.notify(player, "Hud.OfflineEarnings", { coins = Strings.formatCount(earned) })
		end
	end)
end

-- Coins still on the pad are saved with the profile.
local function onReleasing(player: Player, profile: DataService.Profile)
	local amount = pending[player]
	pending[player] = nil
	lastCollectAt[player] = nil
	if amount and amount >= 1 then
		profile.coins += math.floor(amount)
	end
end

-- Call once at server start, after GrayboxBuilder.build, Remotes.init,
-- DataService.start and PlotService.start.
function IncomeService.start()
	assert(plotsFolder == nil, "IncomeService.start called twice")
	local world = workspace:FindFirstChild(GrayboxLayout.FOLDER_NAME)
	local plots = world and world:FindFirstChild("Plots")
	assert(plots, "IncomeService.start: build the world first")
	plotsFolder = plots

	for _, plot in plots:GetChildren() do
		local pad = plot:FindFirstChild("CollectPad")
		if pad and pad:IsA("BasePart") then
			pad.Touched:Connect(function(hit: BasePart)
				onPadTouched(plot, hit)
			end)
		end
	end

	DataService.onProfileLoaded(onProfileLoaded)
	DataService.onReleasing(onReleasing)
	Players.PlayerRemoving:Connect(function(player)
		-- Covers a player whose profile never loaded.
		lastCollectAt[player] = nil
	end)

	task.spawn(function()
		local last = os.clock()
		while true do
			task.wait(EconomyConfig.INCOME_TICK)
			local now = os.clock()
			tick(now - last)
			last = now
		end
	end)
end

return table.freeze(IncomeService)
