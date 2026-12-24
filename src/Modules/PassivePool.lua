-- A pool is shared by the heatmap, Power Report and optimizer. A session is
-- specific to one immutable build snapshot, metric and optional reference tree.
-- Each helper has one mailbox. A cancelled coroutine leaves at most one batch
-- per helper and its results cannot be mistaken for a subsequent search.
local pool = { }
local workers, started, stopping = { }, false, false
local serial, lastUse = 0, 0
local cpu

function PassiveWorkerRequest(id, response)
	local worker = workers[id]
	if stopping or not worker or worker.failed then return "stop" end
	if not worker.task and GetTime() - lastUse > 60000 then
		worker.retired = true
		return "stop"
	end
	if response == "ready" then
		worker.ready = true
	elseif response and worker.task then
		if response:sub(1, 6) == "error " then
			ConPrintf("Passive worker %d: %s", id, response)
			worker.failed = true
			return "stop"
		end
		worker.task.response = response
		worker.task = nil
	end
	local command = worker.command
	worker.command = nil
	return command
end

function pool.width()
	return #workers + 1
end

function pool.shutdown()
	stopping = true
	for _, worker in ipairs(workers) do
		if launch.subScripts[worker.id] then return false end
	end
	return true
end

function pool.start()
	if stopping or coroutine.running() or POB_PASSIVE_WORKER or not LaunchSubScript or
		not launch.subScripts or not GetRuntimePath or GetScriptPath() == "" then return end
	lastUse = GetTime()
	if started then
		-- An idle worker returns from the subscript before we reuse its slot.
		for _, worker in ipairs(workers) do
			if not worker.retired or launch.subScripts[worker.id] then return end
		end
		workers = { }
	end
	started = true
	local ok, count, order = pcall(function()
		cpu = cpu or LoadModule("Modules/PassiveCPU")
		return cpu.layout()
	end)
	if not ok then
		ConPrintf("Cannot determine passive worker count: %s", tostring(count))
		return
	end
	if count == 0 then return end
	local file = io.open(GetScriptPath() .. "/Modules/PassiveWorker.lua", "rb")
	if not file then return end
	local script = file:read("*a")
	file:close()
	launch.passivePool = pool
	for i = 1, count do
		local ok, id = pcall(LaunchSubScript, script, "Inflate,Deflate,PassiveWorkerRequest", "",
			i, GetScriptPath(), GetRuntimePath(), launch.versionNumber, order[i])
		if not ok or not id then
			ConPrintf("Could not start passive worker %d: %s", i, tostring(id))
			break
		end
		workers[i] = { id = id, size = 16 }
		launch:RegisterSubScript(id, function(success, err)
			if not success then ConPrintf("Passive worker %d stopped: %s", i, tostring(err)) end
		end)
	end
end

local function encode(nodes)
	local ids = { }
	for node in pairs(nodes or { }) do ids[#ids + 1] = node.id end
	return table.concat(ids, ",")
end

local function send(worker, command)
	local task = { start = GetTime() }
	worker.command, worker.task = command, task
	return task
end

local function decode(reply, expected)
	local scores = { }
	for a, b, c in reply:gmatch("(%S+) (%S+) (%S+)\n") do
		local row = { tonumber(a), tonumber(b), tonumber(c) }
		for i = 1, 3 do
			local n = row[i]
			if not n or n ~= n or math.abs(n) == math.huge then return end
		end
		scores[#scores + 1] = row
	end
	if #scores == expected then return scores end
end

-- Maintain a queue of independent jobs. Workers take chunks from the end,
-- the desktop scores from the front. Shorten batches near the tail and let
-- the desktop finish any missing results after a failure or timeout.
local function map(session, jobs, checkpoint)
	local results, pending = { }, { }
	local first, last, done, start = 1, #jobs, 0, GetTime()
	local function localScore(i)
		return { session.tab:PassiveScore(session.calc(jobs[i]), session.base, session.metric) }
	end
	local function collect(worker, task)
		local scores = decode(task.response, task.size)
		if scores and not worker.checked then
			local sample = localScore(task.first)
			for k = 1, 3 do
				if scores[1][k] ~= sample[k] then scores = nil break end
			end
			worker.checked = scores ~= nil
		end
		if not scores then
			worker.rejected = true
			ConPrintf("Passive worker result mismatch, using the local calculator.")
			return
		end
		for i, score in ipairs(scores) do
			local index = task.first + i - 1
			if not results[index] then
				results[index] = score
				done = done + 1
			end
		end
		local elapsed = math.max(1, GetTime() - task.start)
		worker.size = math.min(64, math.max(4, math.floor(task.size * 120 / elapsed)))
	end
	local function pump()
		lastUse = GetTime()
		local active = false
		for _, worker in ipairs(workers) do
			local task = pending[worker]
			if task and task.response then
				collect(worker, task)
				pending[worker] = nil
			end
			if worker.ready and not worker.failed and not worker.retired and not worker.task and launch.subScripts[worker.id] then
				if worker.session ~= session.id then
					worker.session, worker.checked, worker.rejected = session.id, false, false
					worker.init = send(worker, session.message)
				elseif worker.init then
					worker.rejected = worker.init.response ~= session.baseline
					worker.init = nil
					if worker.rejected then ConPrintf("Passive worker baseline mismatch, using the local calculator.") end
				end
				if not worker.task and not worker.rejected and last >= first then
					local size = math.min(worker.size, last - first + 1, math.max(2, math.ceil((last - first + 1) / #workers)))
					local batch = { }
					for i = last - size + 1, last do
						batch[#batch + 1] = encode(jobs[i].addNodes) .. ":" .. encode(jobs[i].removeNodes) .. "\n"
					end
					local chunk = send(worker, table.concat(batch))
					chunk.first, chunk.size = last - size + 1, size
					pending[worker] = chunk
					last = last - size
				end
			end
			local current = pending[worker]
			if current and launch.subScripts[worker.id] and not worker.failed and GetTime() - current.start < 3000 then
				active = true
			end
		end
		return active
	end
	local active = pump()
	while done < #jobs do
		-- An expensive Full DPS call can block the desktop for many frames.
		-- Keep it free to dispatch work once helpers are available. A late
		-- or failed worker can only delay its own rows up to the timeout.
		local wait = active and (session.expensive or first > last)
		if not wait then
			if not results[first] then
				local before = GetTime()
				results[first] = localScore(first)
				if GetTime() - before > 12 and session.metric.stat == "FullDPS" then session.expensive = true end
				done = done + 1
			end
			first = first + 1
		end
		if wait or GetTime() - start >= 8 then
			if checkpoint then checkpoint(done / #jobs) end
			coroutine.yield()
			start = GetTime()
			active = pump()
		end
	end
	return results
end

function pool.session(tab, metric, removed)
	if stopping or not workers[1] or not coroutine.running() or not tab.miscCalculator then return end
	local index
	for i, entry in ipairs(data.powerStatList) do
		if entry == metric then index = i break end
	end
	if not index then return end
	local cache = tab.passiveSession
	if not cache or cache.calculator ~= tab.miscCalculator then
		local xml = tab.build:SaveDB("passive calculation", true)
		if not xml then return end
		cache = { calculator = tab.miscCalculator, xml = xml }
		tab.passiveSession = cache
	end
	local key = index .. ":" .. encode(removed)
	if cache.key ~= key then
		serial = serial + 1
		local calc, base = tab:GetPowerCalculator(metric)
		if removed then base = calc({ removeNodes = removed }) end
		cache.key = key
		local session = { id = serial, tab = tab, calc = calc, base = base, metric = metric,
			message = "B" .. key .. ":" .. cache.xml, baseline = tab:PassiveBaseline(base, metric) }
		cache.run = function(jobs, checkpoint) return map(session, jobs, checkpoint) end
	end
	return cache.run
end

return pool
