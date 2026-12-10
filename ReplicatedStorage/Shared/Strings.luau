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
	Shield = "Shield {time}",
})

Strings.Notices = table.freeze({
	NotEnoughCoins = "Not enough coins",
	PedestalsFull = "All pedestals are full",
	PedestalCapReached = "You have every pedestal",
	VaultFull = "Your Vault is full",
	MaxLevel = "Already at max level",
	TooFast = "Slow down a little",
	BaseShielded = "This base is shielded",
	TooFarToGrab = "Get closer to grab it",
	OwnerInDuel = "They're already in a duel",
	AlreadyInDuel = "Finish your duel first",
	NoRoomForCritter = "Make room in your Vault first",
	ShieldEndedByRaid = "Your shield ended because you raided",
})

-- Raids and duels. Icons, colour and motion carry the meaning; these are the
-- backup labels. Keep the tone friendly: the duel is a game of catch.
Strings.Raid = table.freeze({
	Defend = "Defend!",
	Grabbed = "{name} grabbed your {critter}!",
	GuardBotDefending = "Guard Bot is defending your {critter}",
})

Strings.Duel = table.freeze({
	GetReady = "Get ready!",
	Go = "Go!",
	Tap = "Tap!",
	You = "You",
	GuardBot = "Guard Bot",
	TimeUp = "Time!",
	YouWon = "You won!",
	NiceTry = "Nice try!",
	CritterYours = "{critter} is yours!",
	CritterStays = "{critter} stays home!",
	CritterLeft = "{critter} went home with {name}",
	Bounty = "+{coins} coins",
	OpponentLeft = "Your opponent left",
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

-- Seconds as minutes and seconds, e.g. 125 -> "2:05". Rounds up, so a timer
-- shows 0:00 only once it has run out.
function Strings.formatClock(seconds: number): string
	local whole = math.max(0, math.ceil(seconds))
	return string.format("%d:%02d", whole // 60, whole % 60)
end

return table.freeze(Strings)
