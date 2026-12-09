--!strict
-- Integration test: a profile round-trips through the real DataStore.
-- Needs a published place with Studio access to API services, run in Play.
-- Uses its own data store and a random key, and deletes the key afterwards.
-- Skipped (with a [SKIP] line) when data stores are unreachable.

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local ServerScriptService = game:GetService("ServerScriptService")

local ProfileStore = require(ServerScriptService.Services.ProfileStore)

local TEST_STORE_NAME = "Test_PlayerProfiles"
local USER_ID = 1

return function(t: any)
	local expect = t.expect

	local okStore, dataStore = pcall(function()
		return DataStoreService:GetDataStore(TEST_STORE_NAME)
	end)
	local reachable = okStore
		and pcall(function()
			dataStore:UpdateAsync("probe", function()
				return os.time()
			end)
		end)
	if not reachable then
		print("[SKIP] DataStoreRoundTrip_Test | data stores are not reachable from this session")
		return
	end

	-- Saved on one server and loaded on another through the real DataStore, the profile is unchanged.
	t.test("a profile round-trips through the real data store", function()
		local key = "test_" .. HttpService:GenerateGUID(false)
		local backend = ProfileStore.dataStoreBackend(dataStore)
		local ok, err = pcall(function()
			local serverA = ProfileStore.new({ backend = backend, lockId = "test-A-" .. HttpService:GenerateGUID(false) })
			local sessionA = assert(serverA.load(key, USER_ID))
			sessionA.profile.coins = 4321
			sessionA.profile.launcherLevels.Reload = 3
			table.insert(sessionA.profile.critters, { uid = "u1", critterId = "prism_owl", mutation = "Golden", pedestal = 1 })
			expect.truthy(serverA.save(sessionA, true))

			local serverB = ProfileStore.new({ backend = backend, lockId = "test-B-" .. HttpService:GenerateGUID(false) })
			local sessionB, result = serverB.load(key, USER_ID)
			expect.equal(result, "Loaded")
			assert(sessionB)
			expect.deepEqual(sessionB.profile, sessionA.profile)
			expect.truthy(serverB.save(sessionB, true))
		end)
		pcall(function()
			dataStore:RemoveAsync(key)
		end)
		if not ok then
			error(err, 0)
		end
	end)
end
