--!strict
-- Gives each player a free base plot when they join and frees it when they
-- leave. Shows the owner's name on the sign, marks the pedestals they have
-- unlocked, and places their displayed critters on those pedestals once their
-- profile has loaded. The player's plot index is set as the Player attribute
-- "PlotIndex" so the client can find its own plot.
--
-- Each displayed critter model is tagged "DisplayedCritter" and has a
-- ClickDetector, so a rival can tap it to raid (RaidController). The model's
-- Uid attribute names the critter; the server checks every grab.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local BaseDefs = require(ReplicatedStorage.Shared.BaseDefs)
local CritterDefs = require(ReplicatedStorage.Shared.CritterDefs)
local RaidDefs = require(ReplicatedStorage.Shared.RaidDefs)
local DataService = require(script.Parent.DataService)
local RemoteGuard = require(script.Parent.RemoteGuard)
local SyncService = require(script.Parent.SyncService)
local CritterPlaceholder = require(ServerScriptService.World.CritterPlaceholder)
local GrayboxBuilder = require(ServerScriptService.World.GrayboxBuilder)
local GrayboxLayout = require(ServerScriptService.World.GrayboxLayout)

local PlotService = {}

PlotService.DISPLAYED_TAG = "DisplayedCritter"

local plotsFolder: Instance? = nil
local plotByPlayer: { [Player]: Model } = {}

local function getPlotsFolder(): Instance
	assert(plotsFolder, "PlotService.start has not run")
	return plotsFolder
end

local function setOwnerName(plot: Model, name: string)
	local label = plot:FindFirstChild("Sign")
	label = label and label:FindFirstChild("OwnerGui")
	label = label and label:FindFirstChild("OwnerLabel")
	if label and label:IsA("TextLabel") then
		label.Text = name
	end
end

local function setUnlockedPedestals(plot: Model, unlockedCount: number)
	local pedestals = plot:FindFirstChild("Pedestals")
	if pedestals == nil then
		return
	end
	for _, pedestal in pedestals:GetChildren() do
		local index = pedestal:GetAttribute("Index")
		if pedestal:IsA("BasePart") and typeof(index) == "number" then
			GrayboxBuilder.setPedestalUnlocked(pedestal, index <= unlockedCount)
		end
	end
end

local function getCrittersFolder(plot: Model): Instance
	local folder = plot:FindFirstChild("Critters")
	assert(folder, `{plot.Name} has no Critters folder`)
	return folder
end

-- Draws a profile's displayed critters on a plot, replacing whatever was there.
-- Skips (with a warning) critters on locked or doubled-up pedestals and unknown ids.
function PlotService.placeCritters(plot: Model, profile: DataService.Profile)
	local folder = getCrittersFolder(plot)
	folder:ClearAllChildren()
	local pedestals = plot:FindFirstChild("Pedestals")
	local used: { [number]: true } = {}
	for _, record in profile.critters do
		local index = record.pedestal
		if index == nil then
			continue -- in the Vault
		end
		local pedestal = pedestals and pedestals:FindFirstChild("Pedestal" .. index)
		local point = pedestal and pedestal:FindFirstChild("CritterPoint")
		if
			index > profile.pedestalCount
			or used[index]
			or CritterDefs.CritterById[record.critterId] == nil
			or not (point and point:IsA("Attachment"))
		then
			warn(`[PlotService] not placing critter {record.uid} ({record.critterId}) on pedestal {index}`)
			continue
		end
		used[index] = true
		local model = CritterPlaceholder.create(record.critterId, record.mutation)
		model.Name = record.uid
		model:SetAttribute("Uid", record.uid)
		model:SetAttribute("Pedestal", index)
		model:AddTag(PlotService.DISPLAYED_TAG)
		model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic -- reaches clients whole, with its ClickDetector
		local detector = Instance.new("ClickDetector")
		detector.MaxActivationDistance = RaidDefs.TAP_DISTANCE
		detector.Parent = model
		model:PivotTo((point :: Attachment).WorldCFrame * CFrame.new(0, CritterPlaceholder.standHeight(), 0))
		model.Parent = folder
	end
end

local function findFreePlot(): Model?
	for index = 1, GrayboxLayout.PLOT_COUNT do
		local plot = getPlotsFolder():FindFirstChild("Plot" .. index)
		if plot and plot:IsA("Model") and plot:GetAttribute("OwnerUserId") == 0 then
			return plot
		end
	end
	return nil
end

-- Assigns a plot if the player has none yet. Safe to call more than once.
local function ensurePlot(player: Player): Model?
	local plot = plotByPlayer[player]
	if plot then
		return plot
	end
	if not player:IsDescendantOf(Players) then
		return nil
	end
	plot = findFreePlot()
	if plot == nil then
		warn(`[PlotService] no free plot for {player.Name}; set the server size to {GrayboxLayout.PLOT_COUNT}`)
		return nil
	end
	plotByPlayer[player] = plot
	plot:SetAttribute("OwnerUserId", player.UserId)
	player:SetAttribute("PlotIndex", plot:GetAttribute("PlotIndex"))
	setOwnerName(plot, player.DisplayName)
	setUnlockedPedestals(plot, BaseDefs.STARTING_PEDESTALS)
	return plot
end

local function onProfileLoaded(player: Player, profile: DataService.Profile)
	local plot = ensurePlot(player)
	if plot == nil then
		return
	end
	setUnlockedPedestals(plot, profile.pedestalCount)
	PlotService.placeCritters(plot, profile)
end

local function onPlayerRemoving(player: Player)
	local plot = plotByPlayer[player]
	if plot == nil then
		return
	end
	plotByPlayer[player] = nil
	getCrittersFolder(plot):ClearAllChildren()
	GrayboxBuilder.setShieldDome(plot, false)
	setOwnerName(plot, "")
	setUnlockedPedestals(plot, BaseDefs.STARTING_PEDESTALS)
	plot:SetAttribute("OwnerUserId", 0)
end

-- The player's plot, or nil if they have none.
function PlotService.getPlot(player: Player): Model?
	return plotByPlayer[player]
end

-- The lowest unlocked pedestal with no critter on it, or nil if all are taken.
function PlotService.freePedestal(profile: DataService.Profile): number?
	local taken: { [number]: true } = {}
	for _, record in profile.critters do
		if record.pedestal then
			taken[record.pedestal] = true
		end
	end
	for index = 1, profile.pedestalCount do
		if not taken[index] then
			return index
		end
	end
	return nil
end

-- How many critters are stored in the Vault.
function PlotService.vaultCount(profile: DataService.Profile): number
	local count = 0
	for _, record in profile.critters do
		if record.pedestal == nil then
			count += 1
		end
	end
	return count
end

-- Redraws the player's plot from their profile, e.g. after a critter moves
-- or a pedestal is bought.
function PlotService.refresh(player: Player)
	local plot = plotByPlayer[player]
	local profile = DataService.getProfile(player)
	if plot and profile then
		setUnlockedPedestals(plot, profile.pedestalCount)
		PlotService.placeCritters(plot, profile)
	end
end

-- Moves an owned critter onto an empty unlocked pedestal, or into the Vault
-- when `pedestal` is nil. Returns true if it moved, and the Strings path of a
-- notice to show when it did not (nil when there is nothing to tell the player,
-- e.g. an unknown uid or a move to where it already is).
function PlotService.moveCritter(profile: DataService.Profile, uid: string, pedestal: number?): (boolean, string?)
	local record = nil
	for _, candidate in profile.critters do
		if candidate.uid == uid then
			record = candidate
			break
		end
	end
	if record == nil or record.pedestal == pedestal then
		return false, nil
	end
	if pedestal == nil then
		if PlotService.vaultCount(profile) >= BaseDefs.VAULT_SIZE then
			return false, "Notices.VaultFull"
		end
	else
		if pedestal < 1 or pedestal > profile.pedestalCount or pedestal ~= math.floor(pedestal) then
			return false, nil
		end
		for _, other in profile.critters do
			if other.pedestal == pedestal then
				return false, "Notices.PedestalsFull"
			end
		end
	end
	record.pedestal = pedestal
	return true, nil
end

local function onMoveCritter(player: Player, payload: { uid: string, pedestal: number? })
	local profile = DataService.getProfile(player)
	if profile == nil then
		return
	end
	local moved, notice = PlotService.moveCritter(profile, payload.uid, payload.pedestal)
	if notice then
		RemoteGuard.notify(player, notice)
	end
	if moved then
		PlotService.refresh(player)
		SyncService.sync(player)
	end
end

-- Call once at server start, after GrayboxBuilder.build, Remotes.init and DataService.start.
function PlotService.start()
	assert(plotsFolder == nil, "PlotService.start called twice")
	local world = workspace:FindFirstChild(GrayboxLayout.FOLDER_NAME)
	local plots = world and world:FindFirstChild("Plots")
	assert(plots, "PlotService.start: build the world first")
	plotsFolder = plots

	Players.PlayerAdded:Connect(ensurePlot)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	for _, player in Players:GetPlayers() do
		ensurePlot(player)
	end
	DataService.onProfileLoaded(onProfileLoaded)
	RemoteGuard.connect("MoveCritter", onMoveCritter)
end

return table.freeze(PlotService)
