--!strict
-- Tests for Services.ProfileStore on the memory backend, with a fake clock and
-- no real waits. Covers the save/load round trip, session locking, migration
-- and error handling.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local BaseDefs = require(ReplicatedStorage.Shared.BaseDefs)
local ProfileSchema = require(ReplicatedStorage.Shared.ProfileSchema)
local DataConfig = require(ServerScriptService.Services.DataConfig)
local ProfileStore = require(ServerScriptService.Services.ProfileStore)

local START_TIME = 1_000_000
local KEY = "player_1"
local USER_ID = 1

return function(t: any)
	local expect = t.expect

	local function makeClock()
		local clock = { time = START_TIME }
		function clock.now(): number
			return clock.time
		end
		return clock
	end

	local function newStore(backend: ProfileStore.Backend, lockId: string, clock: any, extra: { [string]: any }?)
		local options: { [string]: any } = {
			backend = backend,
			lockId = lockId,
			now = clock.now,
			wait = function() end,
		}
		for k, v in extra or {} do
			options[k] = v
		end
		return ProfileStore.new(options :: any)
	end

	-- Reads what the backend holds for a key without changing it.
	local function peek(backend: ProfileStore.Backend, key: string): any
		local stored = nil
		backend.update(key, function(old: any)
			stored = old
			return nil
		end)
		return stored
	end

	-- Writes a raw value to the backend with no lock.
	local function seed(backend: ProfileStore.Backend, key: string, value: any)
		backend.update(key, function()
			return value
		end)
	end

	-- A player with no save gets a fresh profile with the schema's defaults.
	t.test("a new player gets a fresh default profile", function()
		local clock = makeClock()
		local store = newStore(ProfileStore.memoryBackend(), "A", clock)

		local session, result = store.load(KEY, USER_ID)

		expect.equal(result, "Loaded")
		assert(session)
		expect.deepEqual(session.profile, ProfileSchema.new(START_TIME))
		expect.equal(session.profile.coins, BaseDefs.STARTING_COINS)
		expect.equal(session.profile.pedestalCount, BaseDefs.STARTING_PEDESTALS)
		expect.truthy(session.canSave)
	end)

	-- Everything saved by one server comes back the same on another.
	t.test("a saved profile loads back unchanged on another server", function()
		local backend = ProfileStore.memoryBackend()
		local clock = makeClock()
		local serverA = newStore(backend, "A", clock)
		local sessionA = assert(serverA.load(KEY, USER_ID))
		sessionA.profile.coins = 1234
		sessionA.profile.pedestalCount = 9
		sessionA.profile.launcherLevels.Range = 2
		sessionA.profile.launcherLevels.Luck = 5
		table.insert(sessionA.profile.critters, { uid = "u1", critterId = "puffkit", mutation = "Shiny", pedestal = 3 })
		table.insert(sessionA.profile.critters, { uid = "u2", critterId = "moss_mouse" })
		clock.time = START_TIME + 500

		local saved = serverA.save(sessionA, true)
		local sessionB, result = newStore(backend, "B", clock).load(KEY, USER_ID)

		expect.truthy(saved)
		expect.equal(result, "Loaded")
		assert(sessionB)
		expect.deepEqual(sessionB.profile, {
			version = ProfileSchema.VERSION,
			coins = 1234,
			critters = {
				{ uid = "u1", critterId = "puffkit", mutation = "Shiny", pedestal = 3 },
				{ uid = "u2", critterId = "moss_mouse" },
			},
			launcherLevels = { Range = 2, Reload = 0, BubblePower = 0, Luck = 5 },
			pedestalCount = 9,
			lastSeen = START_TIME + 500,
			firstJoin = START_TIME,
			shieldUntil = 0,
			lastRaidedAt = 0,
		})
	end)

	-- While one server holds the profile, another cannot load it.
	t.test("a second server cannot load a profile another server holds", function()
		local backend = ProfileStore.memoryBackend()
		local clock = makeClock()
		assert(newStore(backend, "A", clock).load(KEY, USER_ID))

		local sessionB, result = newStore(backend, "B", clock).load(KEY, USER_ID)

		expect.equal(sessionB, nil)
		expect.equal(result, "Locked")
	end)

	-- A lock that nobody refreshed within LOCK_EXPIRY (e.g. a crashed server) can be taken over.
	t.test("an expired lock can be taken over", function()
		local backend = ProfileStore.memoryBackend()
		local clock = makeClock()
		assert(newStore(backend, "A", clock).load(KEY, USER_ID))
		clock.time = START_TIME + DataConfig.LOCK_EXPIRY + 1

		local _, result = newStore(backend, "B", clock).load(KEY, USER_ID)

		expect.equal(result, "Loaded")
	end)

	-- An autosave refreshes the lock, so a live server keeps its player past the first expiry.
	t.test("an autosave keeps the lock", function()
		local backend = ProfileStore.memoryBackend()
		local clock = makeClock()
		local serverA = newStore(backend, "A", clock)
		local sessionA = assert(serverA.load(KEY, USER_ID))
		clock.time = START_TIME + DataConfig.LOCK_EXPIRY - 10
		expect.truthy(serverA.save(sessionA, false))
		clock.time = START_TIME + DataConfig.LOCK_EXPIRY + 10

		local _, result = newStore(backend, "B", clock).load(KEY, USER_ID)

		expect.equal(result, "Locked")
	end)

	-- A server whose lock was taken over can never overwrite the newer data.
	t.test("a server that lost its lock cannot overwrite the profile", function()
		local backend = ProfileStore.memoryBackend()
		local clock = makeClock()
		local serverA = newStore(backend, "A", clock)
		local sessionA = assert(serverA.load(KEY, USER_ID))
		clock.time = START_TIME + DataConfig.LOCK_EXPIRY + 1
		local serverB = newStore(backend, "B", clock)
		local sessionB = assert(serverB.load(KEY, USER_ID))
		sessionB.profile.coins = 50
		assert(serverB.save(sessionB, false))
		sessionA.profile.coins = 999

		local saved = serverA.save(sessionA, false)

		expect.falsy(saved)
		expect.falsy(sessionA.canSave)
		expect.equal(peek(backend, KEY).coins, 50)
	end)

	-- After the final save releases the profile, that session writes nothing more.
	t.test("a released session cannot save again", function()
		local backend = ProfileStore.memoryBackend()
		local clock = makeClock()
		local serverA = newStore(backend, "A", clock)
		local sessionA = assert(serverA.load(KEY, USER_ID))
		sessionA.profile.coins = 10
		assert(serverA.save(sessionA, true))
		sessionA.profile.coins = 20

		local saved = serverA.save(sessionA, false)

		expect.falsy(saved)
		expect.equal(peek(backend, KEY).coins, 10)
	end)

	-- A profile written by a newer server version is loaded read-only and never overwritten.
	t.test("a profile from a newer version loads read-only", function()
		local backend = ProfileStore.memoryBackend()
		local clock = makeClock()
		seed(backend, KEY, { version = ProfileSchema.VERSION + 1, coins = 7 })
		local serverA = newStore(backend, "A", clock)

		local sessionA, result = serverA.load(KEY, USER_ID)
		assert(sessionA)
		sessionA.profile.coins = 999
		local saved = serverA.save(sessionA, true)

		expect.equal(result, "Loaded")
		expect.falsy(sessionA.canSave)
		expect.falsy(saved)
		expect.deepEqual(peek(backend, KEY), { version = ProfileSchema.VERSION + 1, coins = 7 })
	end)

	-- Old saves are upgraded step by step to the current version on load.
	t.test("an old profile is migrated on load", function()
		local backend = ProfileStore.memoryBackend()
		local clock = makeClock()
		seed(backend, KEY, { version = 1, coins = 3 })
		local store = newStore(backend, "A", clock, {
			version = 3,
			migrations = {
				[1] = function(data)
					data.gems = 5
					return data
				end,
				[2] = function(data)
					data.coins = data.coins * 10
					return data
				end,
			},
		})

		local session, result = store.load(KEY, USER_ID)

		expect.equal(result, "Loaded")
		assert(session)
		expect.deepEqual(session.profile, { version = 3, coins = 30, gems = 5 })
		expect.deepEqual(peek(backend, KEY), { version = 3, coins = 30, gems = 5 })
	end)

	-- A save with no known path to the current version is an error, and the save is left alone.
	t.test("a profile with no migration path is reported as an error", function()
		local backend = ProfileStore.memoryBackend()
		local clock = makeClock()
		seed(backend, KEY, { version = 1, coins = 3 })
		local store = newStore(backend, "A", clock, { version = 2, migrations = {} })

		local session, result = store.load(KEY, USER_ID)

		expect.equal(session, nil)
		expect.equal(result, "Error")
		expect.deepEqual(peek(backend, KEY), { version = 1, coins = 3 })
	end)

	-- Data that is not a profile is reported as an error and never overwritten.
	t.test("saved data that is not a profile is reported as an error", function()
		local backend = ProfileStore.memoryBackend()
		local clock = makeClock()
		seed(backend, KEY, "not a profile")

		local session, result = newStore(backend, "A", clock).load(KEY, USER_ID)

		expect.equal(session, nil)
		expect.equal(result, "Error")
		expect.equal(peek(backend, KEY), "not a profile")
	end)

	-- Request errors are retried, so a few failures in a row still load.
	t.test("backend errors are retried", function()
		local inner = ProfileStore.memoryBackend()
		local failuresLeft = DataConfig.RETRY_ATTEMPTS - 1
		local flaky: ProfileStore.Backend = {
			update = function(key, transform)
				if failuresLeft > 0 then
					failuresLeft -= 1
					error("simulated outage")
				end
				inner.update(key, transform)
			end,
		}

		local _, result = newStore(flaky, "A", makeClock()).load(KEY, USER_ID)

		expect.equal(result, "Loaded")
	end)

	-- A backend that keeps failing gives an error instead of default data.
	t.test("a backend that keeps failing reports an error", function()
		local broken: ProfileStore.Backend = {
			update = function()
				error("simulated outage")
			end,
		}

		local session, result = newStore(broken, "A", makeClock()).load(KEY, USER_ID)

		expect.equal(session, nil)
		expect.equal(result, "Error")
	end)
end
