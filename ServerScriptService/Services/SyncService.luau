--!strict
-- Sends each player the parts of their profile the HUD draws: a full
-- ProfileSync when the profile loads, after it changes, and when the client
-- asks; a CoinsChanged when only the coin count moved. Copies only: the
-- client never gets a reference it could use to change server state.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Shared.Remotes)
local DataService = require(script.Parent.DataService)
local RemoteGuard = require(script.Parent.RemoteGuard)

local SyncService = {}

-- Sends the full profile view. Does nothing while the profile is loading.
function SyncService.sync(player: Player)
	local profile = DataService.getProfile(player)
	if profile == nil then
		return
	end
	local critters = table.create(#profile.critters)
	for index, record in profile.critters do
		critters[index] = table.clone(record)
	end
	local payload: Remotes.ProfileSyncPayload = {
		coins = profile.coins,
		critters = critters,
		launcherLevels = table.clone(profile.launcherLevels),
		pedestalCount = profile.pedestalCount,
	}
	RemoteGuard.fire(player, "ProfileSync", payload)
end

-- Sends just the coin count.
function SyncService.coins(player: Player)
	local profile = DataService.getProfile(player)
	if profile then
		RemoteGuard.fire(player, "CoinsChanged", { coins = profile.coins })
	end
end

-- Call once at server start, after Remotes.init and DataService.start.
function SyncService.start()
	DataService.onProfileLoaded(SyncService.sync)
	RemoteGuard.connect("RequestSync", function(player: Player)
		SyncService.sync(player)
	end)
end

return table.freeze(SyncService)
