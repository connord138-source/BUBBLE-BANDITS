--!strict
-- Coin purchases: launcher levels and pedestals. Prices come from
-- LauncherDefs and BaseDefs; the server checks the price and the player's
-- coins itself and ignores anything the client claims.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BaseDefs = require(ReplicatedStorage.Shared.BaseDefs)
local LauncherDefs = require(ReplicatedStorage.Shared.LauncherDefs)
local DataService = require(script.Parent.DataService)
local PlotService = require(script.Parent.PlotService)
local RemoteGuard = require(script.Parent.RemoteGuard)
local SyncService = require(script.Parent.SyncService)

local UpgradeService = {}

-- Buys the next level of a launcher stat. Returns nil on success, or the
-- Strings path of the reason it failed. Changes the profile only on success.
function UpgradeService.buyLauncherLevel(profile: DataService.Profile, statId: LauncherDefs.StatId): string?
	local level = profile.launcherLevels[statId]
	local cost = LauncherDefs.nextCost(statId, level)
	if cost == nil then
		return "Notices.MaxLevel"
	end
	if profile.coins < cost then
		return "Notices.NotEnoughCoins"
	end
	profile.coins -= cost
	profile.launcherLevels[statId] = level + 1
	return nil
end

-- Buys the next pedestal. Returns nil on success, or the Strings path of the
-- reason it failed. Changes the profile only on success.
function UpgradeService.buyPedestal(profile: DataService.Profile): string?
	local cost = BaseDefs.nextPedestalCost(profile.pedestalCount)
	if cost == nil then
		return "Notices.PedestalCapReached"
	end
	if profile.coins < cost then
		return "Notices.NotEnoughCoins"
	end
	profile.coins -= cost
	profile.pedestalCount += 1
	return nil
end

local function onBuyLauncherLevel(player: Player, payload: { stat: LauncherDefs.StatId })
	local profile = DataService.getProfile(player)
	if profile == nil then
		return
	end
	local failure = UpgradeService.buyLauncherLevel(profile, payload.stat)
	if failure then
		RemoteGuard.notify(player, failure)
		return
	end
	SyncService.sync(player)
end

local function onBuyPedestal(player: Player)
	local profile = DataService.getProfile(player)
	if profile == nil then
		return
	end
	local failure = UpgradeService.buyPedestal(profile)
	if failure then
		RemoteGuard.notify(player, failure)
		return
	end
	PlotService.refresh(player)
	SyncService.sync(player)
end

-- Call once at server start, after Remotes.init, DataService and PlotService.
function UpgradeService.start()
	RemoteGuard.connect("BuyLauncherLevel", onBuyLauncherLevel)
	RemoteGuard.connect("BuyPedestal", onBuyPedestal)
end

return table.freeze(UpgradeService)
