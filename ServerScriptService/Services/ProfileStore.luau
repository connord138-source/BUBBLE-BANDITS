--!strict
-- Session-locked profile storage over a key-value backend.
--
-- Every read and write goes through one atomic update (UpdateAsync on a real
-- DataStore), which checks the lock in the key's metadata first:
--   load: refuses a key another server locked less than LOCK_EXPIRY ago,
--         otherwise writes this server's lock id and returns the profile.
--   save: writes only while this server's lock id is still on the key, so a
--         server that lost its lock can never overwrite newer data.
-- Requests for one key run one at a time, in order. Errors are retried with backoff.
--
-- DataService uses a DataStore backend in live servers, and the memory backend
-- when Studio has no data store access. Tests use the memory backend directly.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ProfileSchema = require(ReplicatedStorage.Shared.ProfileSchema)
local DataConfig = require(script.Parent.DataConfig)

export type Profile = ProfileSchema.Profile

-- Same contract as the UpdateAsync callback: return nil to cancel the write.
export type Transform = (old: any, keyInfo: any) -> (any, { number }?, { [string]: any }?)
export type Backend = {
	update: (key: string, transform: Transform) -> (),
}

export type LoadResult = "Loaded" | "Locked" | "Error"

-- Migrates saved data from version n to n + 1. ProfileStore sets the version field.
export type Migration = (data: { [string]: any }) -> { [string]: any }

export type Session = {
	key: string,
	userId: number,
	profile: Profile,
	canSave: boolean, -- false for read-only sessions and after losing the lock
	released: boolean,
}

export type Store = {
	load: (key: string, userId: number) -> (Session?, LoadResult, string?),
	save: (session: Session, release: boolean) -> (boolean, string?),
}

export type Options = {
	backend: Backend,
	lockId: string, -- unique per server
	now: (() -> number)?, -- unix seconds; defaults to os.time
	wait: ((seconds: number) -> ())?, -- defaults to task.wait
	version: number?, -- target schema version; defaults to ProfileSchema.VERSION
	migrations: { [number]: Migration }?, -- defaults to MIGRATIONS below
}

-- MIGRATIONS[n] turns a version n profile into version n + 1.
-- Add a step here whenever ProfileSchema.VERSION goes up.
local MIGRATIONS: { [number]: Migration } = {}

local ProfileStore = {}

local function deepCopy(value: any): any
	if typeof(value) ~= "table" then
		return value
	end
	local result = {}
	for k, v in value do
		result[deepCopy(k)] = deepCopy(v)
	end
	return result
end

local function readMetadata(keyInfo: any): { [string]: any }
	if keyInfo == nil then
		return {}
	end
	local metadata = keyInfo:GetMetadata()
	if typeof(metadata) == "table" then
		return metadata
	end
	return {}
end

function ProfileStore.new(options: Options): Store
	local backend = options.backend
	local lockId = options.lockId
	local now: () -> number = options.now or os.time
	local wait: (number) -> () = options.wait or function(seconds: number)
		task.wait(seconds)
	end
	local targetVersion = options.version or ProfileSchema.VERSION
	local migrations = options.migrations or MIGRATIONS

	-- One queue per key so requests for a key run in the order they were made.
	local queues: { [string]: { thread } } = {}

	local function acquireKey(key: string)
		local queue = queues[key]
		if queue == nil then
			queues[key] = {}
			return
		end
		table.insert(queue, coroutine.running())
		coroutine.yield()
	end

	local function releaseKey(key: string)
		local queue = queues[key]
		if queue ~= nil and #queue > 0 then
			task.spawn(table.remove(queue, 1) :: thread)
		else
			queues[key] = nil
		end
	end

	local function update(key: string, transform: Transform): (boolean, string?)
		local lastError = "unknown error"
		for attempt = 1, DataConfig.RETRY_ATTEMPTS do
			local ok, err = pcall(backend.update, key, transform)
			if ok then
				return true, nil
			end
			lastError = tostring(err)
			if attempt < DataConfig.RETRY_ATTEMPTS then
				local backoff = math.min(DataConfig.RETRY_MAX_DELAY, DataConfig.RETRY_BASE_DELAY * 2 ^ (attempt - 1))
				wait(backoff + math.random() * backoff * 0.5)
			end
		end
		return false, lastError
	end

	local function isLockedByOther(metadata: { [string]: any }, time: number): boolean
		local holder = metadata.lockId
		if typeof(holder) ~= "string" or holder == lockId then
			return false
		end
		local lockTime = tonumber(metadata.lockTime) or 0
		return time - lockTime < DataConfig.LOCK_EXPIRY
	end

	-- Returns the migrated data and whether this server may save it.
	-- Data from a newer version is returned read-only. Pure: runs inside the transform.
	local function migrate(data: any): (any, boolean, string?)
		if typeof(data) ~= "table" or typeof(data.version) ~= "number" then
			return nil, false, "saved data is not a profile"
		end
		if data.version > targetVersion then
			return data, false, `saved data is version {data.version}, this server knows up to {targetVersion}`
		end
		while data.version < targetVersion do
			local from = data.version
			local step = migrations[from]
			if step == nil then
				return nil, false, `no migration from version {from}`
			end
			data = step(data)
			data.version = from + 1
		end
		return data, true, nil
	end

	local function load(key: string, userId: number): (Session?, LoadResult, string?)
		for attempt = 1, DataConfig.LOCK_WAIT_ATTEMPTS do
			-- Reset on every call: UpdateAsync may run the transform more than once.
			local outcome: LoadResult = "Error"
			local loaded: any = nil
			local writable = false
			local message: string? = nil

			acquireKey(key)
			local ok, err = update(key, function(old: any, keyInfo: any)
				local time = now()
				loaded, writable, message = nil, false, nil
				if isLockedByOther(readMetadata(keyInfo), time) then
					outcome = "Locked"
					return nil
				end
				if old == nil then
					outcome, loaded, writable = "Loaded", ProfileSchema.new(time), true
				else
					local data, canSave, migrateMessage = migrate(old)
					if data == nil then
						outcome, message = "Error", migrateMessage
						return nil
					end
					outcome, loaded, writable, message = "Loaded", data, canSave, migrateMessage
				end
				if not writable then
					return nil -- read-only: take no lock, write nothing
				end
				return loaded, { userId }, { lockId = lockId, lockTime = time }
			end)
			releaseKey(key)

			if not ok then
				return nil, "Error", err
			end
			if outcome == "Loaded" then
				local session: Session = {
					key = key,
					userId = userId,
					profile = loaded :: Profile,
					canSave = writable,
					released = false,
				}
				return session, "Loaded", message
			end
			if outcome == "Error" then
				return nil, "Error", message
			end
			if attempt < DataConfig.LOCK_WAIT_ATTEMPTS then
				wait(DataConfig.LOCK_WAIT_DELAY)
			end
		end
		return nil, "Locked", "another server still holds this profile"
	end

	local function save(session: Session, release: boolean): (boolean, string?)
		if session.released then
			return false, "session already released"
		end
		if not session.canSave then
			session.released = session.released or release
			return false, "session is read-only"
		end

		local lockLost = false
		acquireKey(session.key)
		local ok, err = update(session.key, function(_old: any, keyInfo: any)
			local time = now()
			lockLost = readMetadata(keyInfo).lockId ~= lockId
			if lockLost then
				return nil
			end
			session.profile.lastSeen = time
			local metadata = if release then {} else { lockId = lockId, lockTime = time }
			return session.profile, { session.userId }, metadata
		end)
		releaseKey(session.key)

		if release then
			session.released = true
		end
		if not ok then
			return false, err
		end
		if lockLost then
			session.canSave = false
			return false, "another server took this profile"
		end
		return true, nil
	end

	return {
		load = load,
		save = save,
	}
end

-- Backend over a real DataStore.
function ProfileStore.dataStoreBackend(dataStore: DataStore): Backend
	return {
		update = function(key: string, transform: Transform)
			dataStore:UpdateAsync(key, transform :: any)
		end,
	}
end

-- Backend kept in server memory, with the same contract as UpdateAsync.
-- Values are copied in and out, as a real data store serializes them.
function ProfileStore.memoryBackend(): Backend
	local entries: { [string]: { value: any, metadata: { [string]: any }, userIds: { number } } } = {}
	return {
		update = function(key: string, transform: Transform)
			local entry = entries[key]
			local keyInfo = nil
			if entry ~= nil then
				keyInfo = {
					GetMetadata = function()
						return deepCopy(entry.metadata)
					end,
					GetUserIds = function()
						return deepCopy(entry.userIds)
					end,
				}
			end
			local value, userIds, metadata = transform(if entry then deepCopy(entry.value) else nil, keyInfo)
			if value ~= nil then
				entries[key] = {
					value = deepCopy(value),
					metadata = deepCopy(metadata or {}),
					userIds = deepCopy(userIds or {}),
				}
			end
		end,
	}
end

return table.freeze(ProfileStore)
