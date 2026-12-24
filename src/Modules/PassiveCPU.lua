-- Size the calculator pool using the cores available to PoB. Windows schedules
-- the workers, including which logical processor each one runs on.
local cpu = { }
local ffi
if jit and jit.os == "Windows" and jit.arch == "x64" then
	ffi = require("ffi")
	ffi.cdef[[
		typedef struct { uint64_t mask; int relationship; uint32_t padding; uint64_t data[2]; } PoBProcessor;
		typedef struct { uint32_t size, load; uint64_t total, available, other[5]; } PoBMemory;
		int GetLogicalProcessorInformation(PoBProcessor*, uint32_t*);
		int GlobalMemoryStatusEx(PoBMemory*);
		void* GetCurrentProcess(void);
		int GetProcessAffinityMask(void*, uint64_t*, uint64_t*);
	]]
end

local function topology()
	local size = ffi.new("uint32_t[1]")
	ffi.C.GetLogicalProcessorInformation(nil, size)
	local stride = ffi.sizeof("PoBProcessor")
	if size[0] == 0 then return end
	local entries = ffi.new("PoBProcessor[?]", size[0] / stride)
	local mask = ffi.new("uint64_t[1]")
	if ffi.C.GetLogicalProcessorInformation(entries, size) == 0 or
		ffi.C.GetProcessAffinityMask(ffi.C.GetCurrentProcess(), mask, ffi.new("uint64_t[1]")) == 0 then return end
	local cores, logical = 0, 0
	for i = 0, size[0] / stride - 1 do
		if entries[i].relationship == 0 then -- RelationProcessorCore
			local available = bit.band(entries[i].mask, mask[0])
			if available ~= 0 then cores = cores + 1 end
			while available ~= 0 do
				logical = logical + 1
				available = bit.band(available, available - 1)
			end
		end
	end
	return cores, logical
end

function cpu.workerCount()
	local cores, logical
	if ffi then cores, logical = topology() end
	cores = cores or tonumber(os.getenv("NUMBER_OF_PROCESSORS")) or 1
	local limit = tonumber(os.getenv("POB_PASSIVE_WORKERS")) or (cores - 1)
	local memoryLimit = 3
	if ffi then
		local memory = ffi.new("PoBMemory")
		memory.size = ffi.sizeof(memory)
		if ffi.C.GlobalMemoryStatusEx(memory) ~= 0 then
			-- Budget for peak usage while several private builds load together.
			memoryLimit = math.floor((tonumber(memory.available) / 2^30 - 2) / 2)
		end
	end
	return math.max(0, math.min(math.floor(limit), memoryLimit, (logical or cores) - 1))
end

return cpu
