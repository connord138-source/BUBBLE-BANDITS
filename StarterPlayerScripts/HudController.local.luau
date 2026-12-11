--!strict
-- Minimal HUD, built in code: coin count, a shield timer while your base is
-- shielded, a Critters panel (place a critter on a pedestal or store it in the
-- Vault) and an Upgrades panel (launcher levels and pedestals). Laid out at a
-- 1280x720 reference size and scaled to fit the screen. Everything sits at the
-- edges so the centre stays clear for the capture ring.
--
-- The client only shows what the server reports and sends intents. The
-- server checks every price, coin count and move.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local BaseDefs = require(ReplicatedStorage.Shared.BaseDefs)
local CritterDefs = require(ReplicatedStorage.Shared.CritterDefs)
local LauncherDefs = require(ReplicatedStorage.Shared.LauncherDefs)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Strings = require(ReplicatedStorage.Shared.Strings)

-- Layout, in pixels at the reference size.
local REFERENCE_SIZE = Vector2.new(1280, 720)
local MARGIN = 16
local COIN_PILL_SIZE = Vector2.new(260, 64)
local SHIELD_PILL_SIZE = Vector2.new(220, 64) -- right of the coin count
local TAB_BUTTON_SIZE = Vector2.new(180, 72)
local TAB_GAP = 12
local PANEL_SIZE = Vector2.new(480, 520) -- right edge; ends above the phone jump button
local PANEL_TITLE_HEIGHT = 56
local ROW_HEIGHT = 76
local ROW_GAP = 8
local ROW_BUTTON_SIZE = Vector2.new(130, 60)
local SUBTITLE_TEXT_SIZE = 18 -- fixed, so every row's subtitle is the same size
local SWATCH_SIZE = 44
local CORNER = 12

local COLORS = {
	Panel = Color3.fromRGB(35, 40, 60),
	Row = Color3.fromRGB(55, 62, 88),
	Button = Color3.fromRGB(80, 90, 125),
	ButtonActive = Color3.fromRGB(110, 170, 255),
	Buy = Color3.fromRGB(90, 190, 110),
	CannotAfford = Color3.fromRGB(110, 110, 125),
	Coin = Color3.fromRGB(255, 205, 70),
	Shield = Color3.fromRGB(120, 200, 255),
	Text = Color3.fromRGB(255, 255, 255),
	SubText = Color3.fromRGB(190, 195, 215),
	TextOutline = Color3.fromRGB(30, 30, 50),
}

local player = Players.LocalPlayer

type View = {
	coins: number,
	critters: { Remotes.CritterRecord },
	launcherLevels: Remotes.LauncherLevels,
	pedestalCount: number,
}

local view: View? = nil
local openPanel: ("Critters" | "Upgrades")? = nil

-- Building blocks ------------------------------------------------------------

local function corner(parent: Instance, radius: number?)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius or CORNER)
	c.Parent = parent
end

local function label(parent: Instance, name: string, text: string, size: UDim2, position: UDim2, color: Color3?): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.Size = size
	l.Position = position
	l.Font = Enum.Font.FredokaOne
	l.TextScaled = true
	l.TextColor3 = color or COLORS.Text
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.Text = text
	l.Parent = parent
	return l
end

local function button(parent: Instance, name: string, text: string, size: UDim2, color: Color3): TextButton
	local b = Instance.new("TextButton")
	b.Name = name
	b.Size = size
	b.BackgroundColor3 = color
	b.Font = Enum.Font.FredokaOne
	b.TextScaled = true
	b.TextColor3 = COLORS.Text
	b.Text = text
	b.AutoButtonColor = true
	corner(b)
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, 8)
	padding.PaddingRight = UDim.new(0, 8)
	padding.PaddingTop = UDim.new(0, 8)
	padding.PaddingBottom = UDim.new(0, 8)
	padding.Parent = b
	b.Parent = parent
	return b
end

-- Screen -----------------------------------------------------------------------

local gui = Instance.new("ScreenGui")
gui.Name = "HudGui"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = false -- stay below the Roblox top bar
gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets -- and clear of phone notches
gui.DisplayOrder = 1 -- under CaptureGui, whose shoot button must cover the HUD while aiming

-- Root is sized in reference pixels; UIScale maps it onto the real screen.
local root = Instance.new("Frame")
root.Name = "Root"
root.BackgroundTransparency = 1
root.Parent = gui
local uiScale = Instance.new("UIScale")
uiScale.Parent = root

local function fitToScreen()
	local screen = gui.AbsoluteSize
	if screen.X <= 0 or screen.Y <= 0 then
		return
	end
	local scale = math.min(screen.X / REFERENCE_SIZE.X, screen.Y / REFERENCE_SIZE.Y)
	uiScale.Scale = scale
	root.Size = UDim2.fromOffset(screen.X / scale, screen.Y / scale)
end

-- Coin count, top left.
local coinPill = Instance.new("Frame")
coinPill.Name = "Coins"
coinPill.Size = UDim2.fromOffset(COIN_PILL_SIZE.X, COIN_PILL_SIZE.Y)
coinPill.Position = UDim2.fromOffset(MARGIN, MARGIN)
coinPill.BackgroundColor3 = COLORS.Panel
coinPill.BackgroundTransparency = 0.15
corner(coinPill, COIN_PILL_SIZE.Y / 2)
coinPill.Parent = root

local coinIcon = Instance.new("Frame")
coinIcon.Name = "Icon"
coinIcon.Size = UDim2.fromOffset(COIN_PILL_SIZE.Y - 16, COIN_PILL_SIZE.Y - 16)
coinIcon.Position = UDim2.fromOffset(8, 8)
coinIcon.BackgroundColor3 = COLORS.Coin
corner(coinIcon, COIN_PILL_SIZE.Y)
coinIcon.Parent = coinPill

local coinLabel = label(
	coinPill,
	"Amount",
	"0",
	UDim2.new(1, -(COIN_PILL_SIZE.Y + 16), 1, -16),
	UDim2.fromOffset(COIN_PILL_SIZE.Y + 4, 8)
)

-- Shield timer, right of the coin count. Shown only while your base is shielded.
local shieldPill = Instance.new("Frame")
shieldPill.Name = "Shield"
shieldPill.Size = UDim2.fromOffset(SHIELD_PILL_SIZE.X, SHIELD_PILL_SIZE.Y)
shieldPill.Position = UDim2.fromOffset(MARGIN + COIN_PILL_SIZE.X + TAB_GAP, MARGIN)
shieldPill.BackgroundColor3 = COLORS.Panel
shieldPill.BackgroundTransparency = 0.15
shieldPill.Visible = false
corner(shieldPill, SHIELD_PILL_SIZE.Y / 2)
shieldPill.Parent = root

local shieldIcon = Instance.new("Frame")
shieldIcon.Name = "Icon"
shieldIcon.Size = UDim2.fromOffset(SHIELD_PILL_SIZE.Y - 16, SHIELD_PILL_SIZE.Y - 16)
shieldIcon.Position = UDim2.fromOffset(8, 8)
shieldIcon.BackgroundColor3 = COLORS.Shield
shieldIcon.BackgroundTransparency = 0.3
corner(shieldIcon, SHIELD_PILL_SIZE.Y)
local shieldRim = Instance.new("UIStroke")
shieldRim.Color = COLORS.Text
shieldRim.Thickness = 3
shieldRim.Parent = shieldIcon
shieldIcon.Parent = shieldPill

local shieldLabel = label(
	shieldPill,
	"Time",
	"",
	UDim2.new(1, -(SHIELD_PILL_SIZE.Y + 16), 1, -16),
	UDim2.fromOffset(SHIELD_PILL_SIZE.Y + 4, 8)
)

-- Panel buttons, under the coin count.
local function tabButton(name: string, text: string, index: number): TextButton
	local b = button(root, name, text, UDim2.fromOffset(TAB_BUTTON_SIZE.X, TAB_BUTTON_SIZE.Y), COLORS.Button)
	b.Position = UDim2.fromOffset(MARGIN, MARGIN + COIN_PILL_SIZE.Y + TAB_GAP + (index - 1) * (TAB_BUTTON_SIZE.Y + TAB_GAP))
	return b
end

local crittersTab = tabButton("CrittersButton", Strings.Hud.Inventory, 1)
local upgradesTab = tabButton("UpgradesButton", Strings.Hud.Upgrades, 2)

-- The panel, on the right edge.
local panel = Instance.new("Frame")
panel.Name = "Panel"
panel.AnchorPoint = Vector2.new(1, 0)
panel.Size = UDim2.fromOffset(PANEL_SIZE.X, PANEL_SIZE.Y)
panel.Position = UDim2.new(1, -MARGIN, 0, MARGIN)
panel.BackgroundColor3 = COLORS.Panel
panel.BackgroundTransparency = 0.1
panel.Visible = false
corner(panel)
panel.Parent = root

local panelTitle = label(
	panel,
	"Title",
	"",
	UDim2.new(0.6, -MARGIN, 0, PANEL_TITLE_HEIGHT - 16),
	UDim2.fromOffset(MARGIN, 8)
)
local panelInfo = label(
	panel,
	"Info",
	"",
	UDim2.new(0.4, -MARGIN, 0, PANEL_TITLE_HEIGHT - 24),
	UDim2.new(0.6, 0, 0, 12),
	COLORS.SubText
)
panelInfo.TextXAlignment = Enum.TextXAlignment.Right

local list = Instance.new("ScrollingFrame")
list.Name = "List"
list.Size = UDim2.new(1, -MARGIN * 2, 1, -(PANEL_TITLE_HEIGHT + MARGIN))
list.Position = UDim2.fromOffset(MARGIN, PANEL_TITLE_HEIGHT)
list.BackgroundTransparency = 1
list.BorderSizePixel = 0
list.ScrollBarThickness = 8
list.AutomaticCanvasSize = Enum.AutomaticSize.Y
list.CanvasSize = UDim2.new()
list.Parent = panel
local layout = Instance.new("UIListLayout")
layout.Padding = UDim.new(0, ROW_GAP)
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Parent = list

gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitToScreen)
gui.Parent = player:WaitForChild("PlayerGui")
fitToScreen()

-- Rows -------------------------------------------------------------------------

-- A row: colour swatch, title and subtitle on the left, one button on the right.
local function row(order: number, swatch: Color3?, title: string, subtitle: string, buttonText: string, buttonColor: Color3): TextButton
	local frame = Instance.new("Frame")
	frame.Name = "Row" .. order
	frame.LayoutOrder = order
	frame.Size = UDim2.new(1, -12, 0, ROW_HEIGHT)
	frame.BackgroundColor3 = COLORS.Row
	corner(frame)

	local textLeft = 12
	if swatch then
		local box = Instance.new("Frame")
		box.Name = "Swatch"
		box.Size = UDim2.fromOffset(SWATCH_SIZE, SWATCH_SIZE)
		box.Position = UDim2.new(0, 12, 0.5, -SWATCH_SIZE / 2)
		box.BackgroundColor3 = swatch
		corner(box, 8)
		box.Parent = frame
		textLeft = 12 + SWATCH_SIZE + 12
	end
	local textWidth = -(textLeft + ROW_BUTTON_SIZE.X + 20)
	label(frame, "Title", title, UDim2.new(1, textWidth, 0.5, -6), UDim2.fromOffset(textLeft, 8))
	local sub =
		label(frame, "Subtitle", subtitle, UDim2.new(1, textWidth, 0.5, -10), UDim2.new(0, textLeft, 0.5, 2), COLORS.SubText)
	sub.TextScaled = false
	sub.TextSize = SUBTITLE_TEXT_SIZE
	sub.TextTruncate = Enum.TextTruncate.AtEnd

	local b = button(frame, "Action", buttonText, UDim2.fromOffset(ROW_BUTTON_SIZE.X, ROW_BUTTON_SIZE.Y), buttonColor)
	b.AnchorPoint = Vector2.new(1, 0.5)
	b.Position = UDim2.new(1, -8, 0.5, 0)
	frame.Parent = list
	return b
end

local function clearRows()
	for _, child in list:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

local function critterName(record: Remotes.CritterRecord): string
	local critter = CritterDefs.CritterById[record.critterId]
	local name = if critter then critter.displayName else record.critterId
	local mutation = record.mutation and CritterDefs.MutationById[record.mutation]
	return if mutation then mutation.displayName .. " " .. name else name
end

local function freePedestal(current: View): number?
	local taken: { [number]: true } = {}
	for _, record in current.critters do
		if record.pedestal then
			taken[record.pedestal] = true
		end
	end
	for index = 1, current.pedestalCount do
		if not taken[index] then
			return index
		end
	end
	return nil
end

local moveRemote = Remotes.get("MoveCritter")
local buyLevelRemote = Remotes.get("BuyLauncherLevel")
local buyPedestalRemote = Remotes.get("BuyPedestal")

local function drawCritters(current: View)
	local displayed = 0
	for _, record in current.critters do
		if record.pedestal then
			displayed += 1
		end
	end
	panelTitle.Text = Strings.Hud.Inventory
	panelInfo.Text = Strings.format(Strings.Hud.PedestalCount, { count = displayed, cap = current.pedestalCount })

	if #current.critters == 0 then
		local empty = label(list, "Empty", Strings.Hud.NoCritters, UDim2.new(1, -12, 0, ROW_HEIGHT), UDim2.new())
		empty.TextXAlignment = Enum.TextXAlignment.Center
		return
	end

	-- Displayed critters first, by pedestal, then the Vault.
	local sorted = table.clone(current.critters)
	table.sort(sorted, function(a, b)
		local pa = a.pedestal or math.huge
		local pb = b.pedestal or math.huge
		if pa ~= pb then
			return pa < pb
		end
		return a.uid < b.uid
	end)

	local free = freePedestal(current)
	for order, record in sorted do
		local critter = CritterDefs.CritterById[record.critterId]
		local tier = critter and CritterDefs.TierById[critter.tier]
		local where = if record.pedestal
			then Strings.format(Strings.Hud.PedestalNumber, { index = record.pedestal })
			else Strings.Hud.Vault
		local subtitle = if tier then tier.displayName .. " · " .. where else where
		local uid = record.uid
		if record.pedestal then
			local b = row(order, tier and tier.color, critterName(record), subtitle, Strings.Hud.Store, COLORS.Button)
			b.Activated:Connect(function()
				moveRemote:FireServer({ uid = uid })
			end)
		else
			local b = row(
				order,
				tier and tier.color,
				critterName(record),
				subtitle,
				Strings.Hud.Place,
				if free then COLORS.Buy else COLORS.CannotAfford
			)
			b.Activated:Connect(function()
				-- With every pedestal taken, ask anyway: the server says why it can't.
				moveRemote:FireServer({ uid = uid, pedestal = free or 1 })
			end)
		end
	end
end

local function costButtonText(cost: number?): string
	return if cost then Strings.format(Strings.Hud.Cost, { cost = Strings.formatCount(cost) }) else Strings.Hud.Max
end

local function costColor(current: View, cost: number?): Color3
	return if cost and current.coins >= cost then COLORS.Buy else COLORS.CannotAfford
end

local function drawUpgrades(current: View)
	panelTitle.Text = Strings.Hud.Upgrades
	panelInfo.Text = ""
	for order, stat in LauncherDefs.Stats do
		local level = current.launcherLevels[stat.id]
		local cost = LauncherDefs.nextCost(stat.id, level)
		local statId = stat.id
		local b = row(
			order,
			nil,
			stat.displayName,
			Strings.format(Strings.Hud.Level, { level = level }),
			costButtonText(cost),
			costColor(current, cost)
		)
		b.Activated:Connect(function()
			buyLevelRemote:FireServer({ stat = statId })
		end)
	end
	local cost = BaseDefs.nextPedestalCost(current.pedestalCount)
	local b = row(
		#LauncherDefs.Stats + 1,
		nil,
		Strings.Hud.BuyPedestal,
		Strings.format(Strings.Hud.PedestalCount, { count = current.pedestalCount, cap = BaseDefs.PEDESTAL_CAP }),
		costButtonText(cost),
		costColor(current, cost)
	)
	b.Activated:Connect(function()
		buyPedestalRemote:FireServer({})
	end)
end

local function render()
	local current = view
	coinLabel.Text = if current then Strings.formatCount(current.coins) else ""
	crittersTab.BackgroundColor3 = if openPanel == "Critters" then COLORS.ButtonActive else COLORS.Button
	upgradesTab.BackgroundColor3 = if openPanel == "Upgrades" then COLORS.ButtonActive else COLORS.Button
	panel.Visible = openPanel ~= nil and current ~= nil
	clearRows()
	if current == nil then
		return
	end
	if openPanel == "Critters" then
		drawCritters(current)
	elseif openPanel == "Upgrades" then
		drawUpgrades(current)
	end
end

crittersTab.Activated:Connect(function()
	openPanel = if openPanel == "Critters" then nil else "Critters"
	render()
end)
upgradesTab.Activated:Connect(function()
	openPanel = if openPanel == "Upgrades" then nil else "Upgrades"
	render()
end)

-- Server reports ---------------------------------------------------------------

Remotes.get("ProfileSync").OnClientEvent:Connect(function(payload: Remotes.ProfileSyncPayload)
	view = {
		coins = payload.coins,
		critters = payload.critters,
		launcherLevels = payload.launcherLevels,
		pedestalCount = payload.pedestalCount,
	}
	render()
end)

Remotes.get("CoinsChanged").OnClientEvent:Connect(function(payload: Remotes.CoinsChangedPayload)
	local current = view
	if current then
		current.coins = payload.coins
		-- Only the coin text and the buy colours change; redraw just enough.
		coinLabel.Text = Strings.formatCount(current.coins)
		if openPanel == "Upgrades" then
			render()
		end
	end
end)

-- Server time your base's shield ends; 0 = no shield.
local shieldEndsAt = 0

Remotes.get("ShieldChanged").OnClientEvent:Connect(function(payload: Remotes.ShieldChangedPayload)
	if payload.userId == player.UserId then
		shieldEndsAt = payload.endsAt
	end
end)

RunService.Heartbeat:Connect(function()
	local remaining = shieldEndsAt - workspace:GetServerTimeNow()
	local shielded = remaining > 0
	if shieldPill.Visible ~= shielded then
		shieldPill.Visible = shielded
	end
	if shielded then
		local text = Strings.format(Strings.Hud.Shield, { time = Strings.formatClock(remaining) })
		if shieldLabel.Text ~= text then
			shieldLabel.Text = text
		end
	end
end)

Remotes.get("CritterCaught").OnClientEvent:Connect(function(payload: Remotes.CritterCaughtPayload)
	local current = view
	if current == nil then
		return
	end
	for _, record in current.critters do
		if record.uid == payload.record.uid then
			return
		end
	end
	table.insert(current.critters, payload.record)
	if openPanel == "Critters" then
		render()
	end
end)

render()
-- The profile may have loaded before this script listened; ask for it.
Remotes.get("RequestSync"):FireServer({})
