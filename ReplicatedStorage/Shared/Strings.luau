--!strict
-- Shared contract: every player-facing string. English only.
-- Placeholders use {name} and are filled by Strings.format.

local Strings = {}

Strings.Tiers = table.freeze({
	Common = "Common",
	Uncommon = "Uncommon",
	Rare = "Rare",
	Epic = "Epic",
	Legendary = "Legendary",
	Mythic = "Mythic",
	Secret = "Secret",
})

Strings.Mutations = table.freeze({
	Shiny = "Shiny",
	Golden = "Golden",
	Rainbow = "Rainbow",
})

-- Keyed by critter id in CritterDefs.
Strings.Critters = table.freeze({
	puffkit = "Puffkit",
	moss_mouse = "Moss Mouse",
	pebble_pup = "Pebble Pup",
	dandelamb = "Dandelamb",
	bumblebub = "Bumblebub",
	snorkel_snail = "Snorkel Snail",
	clover_fox = "Clover Fox",
	lantern_newt = "Lantern Newt",
	puddle_otter = "Puddle Otter",
	prism_owl = "Prism Owl",
	cloud_whale = "Cloud Whale",
	sunbeam_drake = "Sunbeam Drake",
})

Strings.LauncherStats = table.freeze({
	Range = "Range",
	Reload = "Reload",
	BubblePower = "Bubble Power",
	Luck = "Luck",
})

Strings.Capture = table.freeze({
	Perfect = "Perfect!",
	Good = "Good!",
	Miss = "Miss",
	Caught = "Caught {critter}!",
	CaughtMutated = "Caught a {mutation} {critter}!",
	Fled = "It got away for a moment!",
	OutOfRange = "Too far away",
	Reloading = "Reloading",
})

Strings.Hud = table.freeze({
	Coins = "Coins",
	Inventory = "Critters",
	Upgrades = "Upgrades",
	Place = "Place",
	Store = "Store",
	Vault = "Vault",
	Buy = "Buy",
	Max = "Max",
	Level = "Level {level}",
	Cost = "{cost} coins",
	Pedestal = "Pedestal",
	BuyPedestal = "Buy pedestal",
	Collect = "Collect",
	OfflineEarnings = "You earned {coins} coins while away!",
	PadCoins = "{coins} coins",
	PedestalNumber = "Pedestal {index}",
	PedestalCount = "{count} / {cap}",
	NoCritters = "Catch critters in the Meadow!",
})

Strings.Notices = table.freeze({
	NotEnoughCoins = "Not enough coins",
	PedestalsFull = "All pedestals are full",
	PedestalCapReached = "You have every pedestal",
	VaultFull = "Your Vault is full",
	MaxLevel = "Already at max level",
	TooFast = "Slow down a little",
})

Strings.Data = table.freeze({
	-- Shown when a player is removed because their save could not be loaded.
	LoadFailed = "We couldn't load your save. Please rejoin in a minute.",
})

-- Replaces each {key} in the template with tostring(values[key]).
-- Unknown keys are left as written so missing values are easy to spot.
function Strings.format(template: string, values: { [string]: any }): string
	local result = string.gsub(template, "{(%w+)}", function(key: string): string?
		local value = values[key]
		if value == nil then
			return nil
		end
		return tostring(value)
	end)
	return result
end

-- Whole number with thousands separators, e.g. 12345 -> "12,345".
function Strings.formatCount(value: number): string
	local digits = tostring(math.floor(math.abs(value)))
	local grouped = string.reverse((string.gsub(string.reverse(digits), "(%d%d%d)", "%1,")))
	if string.sub(grouped, 1, 1) == "," then
		grouped = string.sub(grouped, 2)
	end
	return if value < 0 then "-" .. grouped else grouped
end

return table.freeze(Strings)
