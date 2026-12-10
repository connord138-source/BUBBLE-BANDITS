--!strict
-- Owns every player's profile on this server.
-- Loads it on join, saves it on a timer and on leave, and releases it on
-- shutdown. ProfileStore session-locks each profile so two servers never write
-- the same player. Other services read and change profiles in memory through
-- getProfile; DataService decides when they are written.
--
-- In Studio without data store access, profiles live in memory for the
-- playtest only, and one warning says so.

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Strings = require(ReplicatedStorage.Shared.Strings)
local DataConfig = require(script.Parent.DataConfig)
local ProfileStore = require(script.Parent.ProfileStore)

export type Profile = ProfileStore.Profile

local DataService = {}

local store: ProfileStore.Store? = nil
local sessions: { [Player]: ProfileStore.Session } = {}
local loading: { [Player]: true } = {}
local leftWhileLoading: { [Player]: true } = {}
local loadedCallbacks: { (Player, Profile) -> () } = {}
local releasingCallbacks: { (Player, Profile) -> () } = {}
local finalSavesRunning = 0

local function keyFor(player: Player): string
	return DataConfig.KEY_PREFIX .. tostring(player.UserId)
end

local function getStore(): ProfileStore.Store
	assert(store, "DataService.start has not run")
	return store
end

local function chooseBackend(): ProfileStore.Backend
	if not RunService:IsStudio() then
		return ProfileStore.dataStoreBackend(DataStoreService:GetDataStore(DataConfig.STORE_NAME))
	end
	-- Studio: data stores work only when the place is published and
	-- "Enable Studio Access to API Services" is on. Probe with one write.
	local ok = pcall(function()
		local dataStore = DataStoreService:GetDataStore(DataConfig.STORE_NAME)
		dataStore:UpdateAsync(DataConfig.STUDIO_PROBE_KEY, function()
			return os.time()
		end)
	end)
	if ok then
		return ProfileStore.dataStoreBackend(DataStoreService:GetDataStore(DataConfig.STORE_NAME))
	end
	warn(
		"[DataService] Studio cannot reach data stores, so profiles are kept in memory and lost when this "
			.. "playtest stops. To save for real: File > Experience Settings > Security > "
			.. "Enable Studio Access to API Services."
	)
	return ProfileStore.memoryBackend()
end

-- Lets services write session-only state (e.g. uncollected coins) into the
-- profile right before its final save. Callbacks must not yield.
local function runReleasing(player: Player, session: ProfileStore.Session)
	for _, callback in releasingCallbacks do
		local ok, err = pcall(callback, player, session.profile)
		if not ok then
			warn(`[DataService] releasing callback failed for {session.key}: {err}`)
		end
	end
end

local function finalSave(session: ProfileStore.Session)
	finalSavesRunning += 1
	local ok, err = getStore().save(session, true)
	if not ok then
		warn(`[DataService] final save failed for {session.key}: {err}`)
	end
	finalSavesRunning -= 1
end

local function startAutosave(player: Player, session: ProfileStore.Session)
	task.spawn(function()
		-- Random offset so players and servers do not all save at once.
		task.wait(math.random() * DataConfig.AUTOSAVE_INTERVAL)
		while sessions[player] == session do
			local ok, err = getStore().save(session, false)
			if not ok then
				warn(`[DataService] autosave failed for {session.key}: {err}`)
			end
			task.wait(DataConfig.AUTOSAVE_INTERVAL)
		end
	end)
end

local function onPlayerAdded(player: Player)
	loading[player] = true
	local session, result, message = getStore().load(keyFor(player), player.UserId)
	loading[player] = nil

	if leftWhileLoading[player] then
		leftWhileLoading[player] = nil
		if session then
			finalSave(session)
		end
		return
	end
	if session == nil then
		warn(`[DataService] could not load {keyFor(player)} ({result}): {message}`)
		player:Kick(Strings.Data.LoadFailed)
		return
	end
	if not session.canSave then
		warn(`[DataService] {keyFor(player)} loaded read-only and will not be saved: {message}`)
	end

	sessions[player] = session
	startAutosave(player, session)
	for _, callback in loadedCallbacks do
		task.spawn(callback, player, session.profile)
	end
end

local function onPlayerRemoving(player: Player)
	local session = sessions[player]
	if session then
		sessions[player] = nil
		runReleasing(player, session)
		finalSave(session)
	elseif loading[player] then
		leftWhileLoading[player] = true
	end
end

local function onClose()
	for player, session in sessions do
		sessions[player] = nil
		runReleasing(player, session)
		task.spawn(finalSave, session)
	end
	local deadline = os.clock() + DataConfig.SHUTDOWN_TIMEOUT
	while (finalSavesRunning > 0 or next(loading) ~= nil) and os.clock() < deadline do
		task.wait()
	end
end

-- Call once at server start, before other services use profiles.
function DataService.start()
	assert(store == nil, "DataService.start called twice")
	store = ProfileStore.new({
		backend = chooseBackend(),
		lockId = HttpService:GenerateGUID(false),
	})
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
	game:BindToClose(onClose)
end

-- The player's profile, or nil while it loads (or if it failed to load).
-- Change it in place; DataService saves it.
function DataService.getProfile(player: Player): Profile?
	local session = sessions[player]
	return if session then session.profile else nil
end

-- Yields until the player's profile has loaded. Returns nil if the player left first.
function DataService.waitForProfile(player: Player): Profile?
	while sessions[player] == nil and player:IsDescendantOf(Players) do
		task.wait()
	end
	return DataService.getProfile(player)
end

-- Runs callback for every profile that finishes loading, including ones already loaded.
function DataService.onProfileLoaded(callback: (Player, Profile) -> ())
	table.insert(loadedCallbacks, callback)
	for player, session in sessions do
		task.spawn(callback, player, session.profile)
	end
end

-- Runs callback once for each loaded profile right before its final save (on
-- leave or shutdown). The callback must not yield; changes it makes are saved.
function DataService.onReleasing(callback: (Player, Profile) -> ())
	table.insert(releasingCallbacks, callback)
end

-- Saves now instead of waiting for the next autosave, e.g. right after a steal.
-- Yields. Returns false if the save failed or the profile cannot be saved.
function DataService.saveNow(player: Player): boolean
	local session = sessions[player]
	if session == nil then
		return false
	end
	local ok, err = getStore().save(session, false)
	if not ok then
		warn(`[DataService] save failed for {session.key}: {err}`)
	end
	return ok
end

return table.freeze(DataService)
