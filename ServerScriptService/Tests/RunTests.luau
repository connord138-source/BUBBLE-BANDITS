--!strict
-- Test runner. Discovers case modules under Tests.Cases and runs them.
-- Each case module returns function(t) and registers cases with t.test(name, fn),
-- asserting with t.expect. Run during Play from the server:
--   require(game.ServerScriptService.Tests.RunTests)(filter?, timeoutSeconds?)
-- Prints one line per case and a [SUMMARY] line, and returns the totals.

local function fmt(value: any): string
	if type(value) == "string" then
		return string.format("%q", value)
	end
	return tostring(value)
end

local function deepEqual(a: any, b: any): boolean
	if a == b then
		return true
	end
	if type(a) ~= "table" or type(b) ~= "table" then
		return false
	end
	for k, v in a do
		if not deepEqual(v, b[k]) then
			return false
		end
	end
	for k in b do
		if a[k] == nil then
			return false
		end
	end
	return true
end

local expect = {}

function expect.equal(actual: any, expected: any)
	if actual ~= expected then
		error(`expected {fmt(expected)}, got {fmt(actual)}`, 2)
	end
end

function expect.truthy(value: any)
	if not value then
		error(`expected truthy, got {fmt(value)}`, 2)
	end
end

function expect.falsy(value: any)
	if value then
		error(`expected falsy, got {fmt(value)}`, 2)
	end
end

function expect.deepEqual(actual: any, expected: any)
	if not deepEqual(actual, expected) then
		error("tables are not deeply equal", 2)
	end
end

function expect.throws(fn: () -> ()): any
	local ok, err = pcall(fn)
	if ok then
		error("expected the function to throw, but it returned normally", 2)
	end
	return err
end

table.freeze(expect)

-- Runs one case on its own thread. The timeout only bounds cases that yield.
local function runOne(fn: () -> (), timeout: number): (string, number, string?)
	local done, ok, err = false, false, nil
	local started = os.clock()
	task.spawn(function()
		ok, err = pcall(fn)
		done = true
	end)
	while not done and os.clock() - started < timeout do
		task.wait()
	end
	local elapsed = os.clock() - started
	if not done then
		return "TIMEOUT", elapsed, `exceeded {timeout}s`
	elseif ok then
		return "PASS", elapsed, nil
	end
	return "FAIL", elapsed, tostring(err)
end

export type Totals = { run: number, passed: number, failed: number }

return function(filter: string?, timeout: number?): Totals
	local caseTimeout = timeout or 5
	local totals: Totals = { run = 0, passed = 0, failed = 0 }
	local started = os.clock()

	for _, module in script.Parent.Cases:GetDescendants() do
		if not module:IsA("ModuleScript") then
			continue
		end
		if filter ~= nil and not string.find(module.Name, filter, 1, true) then
			continue
		end
		local requireOk, caseFn = pcall(require, module)
		if not requireOk or type(caseFn) ~= "function" then
			totals.run += 1
			totals.failed += 1
			warn(`[FAIL] {module.Name} | case module did not return a function: {caseFn}`)
			continue
		end
		local t = { expect = expect }
		function t.test(name: string, fn: () -> ())
			totals.run += 1
			local status, elapsed, message = runOne(fn, caseTimeout)
			if status == "PASS" then
				totals.passed += 1
				print(string.format("[PASS] %s > %s (%.3fs)", module.Name, name, elapsed))
			else
				totals.failed += 1
				warn(string.format("[%s] %s > %s (%.3fs) | %s", status, module.Name, name, elapsed, message or ""))
			end
		end
		local buildOk, buildErr = pcall(caseFn, t)
		if not buildOk then
			totals.run += 1
			totals.failed += 1
			warn(`[FAIL] {module.Name} | error while running cases: {buildErr}`)
		end
	end

	print(
		string.format(
			"[SUMMARY] %d run, %d passed, %d failed, %.3fs",
			totals.run,
			totals.passed,
			totals.failed,
			os.clock() - started
		)
	)
	return totals
end
