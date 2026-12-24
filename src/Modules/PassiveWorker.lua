-- One private Lua state per calculator. Bootstrap based on AdamZ-8113's
-- Power Report worker (#2736). Only strings cross the SimpleGraphic boundary.
local id, root, runtime, version, processor = ...
local request, inflate, deflate = PassiveWorkerRequest, Inflate, Deflate
local open, load = io.open, loadfile
local function absolute(path)
	if path:match("^%a:") or path:match("^[/\\]") then return path end
	return root .. "/" .. path
end

local function run()
	package.path = root .. "/?.lua;" .. runtime .. "/lua/?.lua;" .. package.path
	package.cpath = runtime .. "/?.dll;" .. package.cpath
	local ok, socket = pcall(require, "socket.core")
	if not ok then socket = assert(package.loadlib(runtime .. "/socket.dll", "luaopen_socket_core"))() end
	function io.open(path, ...) return open(absolute(path), ...) end
	function loadfile(path) return load(absolute(path)) end
	function dofile(path) return assert(loadfile(path))() end
	dofile("_SimpleGraphic.def.lua")
	dofile("Modules/PassiveCPU.lua").place(processor)
	local start = socket.gettime()
	function GetTime() return math.floor((socket.gettime() - start) * 1000) end
	function GetVirtualScreenSize() return 1920, 1080 end
	function GetScriptPath() return root end
	function GetRuntimePath() return runtime end
	function ConPrintf() end
	Inflate, Deflate = inflate, deflate
	__callbackTable__, arg, POB_PASSIVE_WORKER = { }, { }, true
	dofile("Launch.lua")
	-- The desktop trades memory for fewer collections. Multiplying its
	-- fourfold GC threshold by the number of copies can exhaust RAM.
	collectgarbage("setpause", 135)
	launch.devMode, launch.versionNumber, launch.startTime = true, version, GetTime()
	function launch:CheckForUpdate() end
	local app = LoadModule("Modules/Main")
	launch.main = app
	function app:ChangeUserPath() end
	app:Init()
	app.disableDevAutoSave = true

	local tab, nodes, calculate, base, loaded
	local function restore(list)
		if list == "" then return end
		local set = { }
		for key in list:gmatch("[^,]+") do set[assert(nodes[tonumber(key)], "Unknown passive")] = true end
		return set
	end
	local function evaluate(command)
		local metric, removed, xml = command:match("^B(%d+):([^:]*):(.*)$")
		if metric then
			if loaded ~= xml then
				wipeGlobalCache()
				app:SetMode("BUILD", false, "Passive calculation", xml)
				app:OnFrame()
				local build = app.modes.BUILD
				tab, nodes, loaded = build.calcsTab, build.spec.nodes, xml
			end
			tab.powerStat = assert(data.powerStatList[tonumber(metric)])
			calculate, base = tab:GetPowerCalculator()
			if removed ~= "" then base = calculate({ removeNodes = restore(removed) }) end
			return tab:PassiveBaseline(base)
		end
		local results = { }
		for add, remove in command:gmatch("([^:\n]*):([^:\n]*)\n") do
			local output = calculate({ addNodes = restore(add), removeNodes = restore(remove) })
			local primary, defence, reinforcement = tab:PassiveScore(output, base)
			results[#results + 1] = string.format("%.17g %.17g %.17g\n", primary, defence, reinforcement)
		end
		return table.concat(results)
	end

	local reply, idle, collected = "ready", socket.gettime(), true
	while true do
		local command = request(id, reply)
		reply = nil
		if command == "stop" then break end
		if command then
			local success, value = pcall(evaluate, command)
			reply = success and value or ("error " .. tostring(value))
			idle = socket.gettime()
			collected = false
		elseif not collected and socket.gettime() - idle > 2 then
			collectgarbage("collect")
			collected = true
		else
			socket.sleep(socket.gettime() - idle > 1 and 0.075 or 0.002)
		end
	end
end

local ok, err = xpcall(run, debug.traceback)
return ok, err
