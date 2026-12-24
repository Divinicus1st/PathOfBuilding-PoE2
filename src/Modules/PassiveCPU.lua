-- Enumerate processors available to this process. Prefer one logical CPU per
-- core before using SMT siblings. Affinity is optional and only affects helpers.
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
		void* GetCurrentThread(void);
		int GetProcessAffinityMask(void*, uint64_t*, uint64_t*);
		uint64_t SetThreadAffinityMask(void*, uint64_t);
		uint32_t SetThreadIdealProcessor(void*, uint32_t);
	]]
end

local function topology()
	local cores, siblings = { }, { }
	local size = ffi.new("uint32_t[1]")
	ffi.C.GetLogicalProcessorInformation(nil, size)
	local stride = ffi.sizeof("PoBProcessor")
	if size[0] == 0 then return end
	local entries = ffi.new("PoBProcessor[?]", size[0] / stride)
	local mask = ffi.new("uint64_t[1]")
	if ffi.C.GetLogicalProcessorInformation(entries, size) == 0 or
		ffi.C.GetProcessAffinityMask(ffi.C.GetCurrentProcess(), mask, ffi.new("uint64_t[1]")) == 0 then return end
	for i = 0, size[0] / stride - 1 do
		if entries[i].relationship == 0 then
			local list = cores
			for index = 0, 63 do
				if bit.band(entries[i].mask, mask[0], bit.lshift(ffi.new("uint64_t", 1), index)) ~= 0 then
					list[#list + 1] = index
					list = siblings
				end
			end
		end
	end
	return cores, siblings
end

function cpu.layout()
	local cores, siblings
	if ffi then cores, siblings = topology() end
	local count = cores and #cores or tonumber(os.getenv("NUMBER_OF_PROCESSORS")) or 1
	local order = { }
	if cores then
		-- Leave the first core free for the UI when suggesting processors.
		for i = 2, #cores do order[#order + 1] = cores[i] end
		for _, index in ipairs(siblings) do order[#order + 1] = index end
	end
	local limit = tonumber(os.getenv("POB_PASSIVE_WORKERS")) or (count - 1)
	local memoryLimit = 3
	if ffi then
		local memory = ffi.new("PoBMemory")
		memory.size = ffi.sizeof(memory)
		if ffi.C.GlobalMemoryStatusEx(memory) ~= 0 then
			-- Budget for peak usage while several private builds load together.
			memoryLimit = math.floor((tonumber(memory.available) / 2^30 - 2) / 2)
		end
	end
	return math.max(0, math.min(math.floor(limit), memoryLimit, cores and #order or count - 1)), order
end

function cpu.place(index)
	if not ffi or not index then return end
	local policy = os.getenv("POB_PASSIVE_AFFINITY")
	if policy == "pin" then
		ffi.C.SetThreadAffinityMask(ffi.C.GetCurrentThread(), bit.lshift(ffi.new("uint64_t", 1), index))
	elseif policy == "prefer" then
		ffi.C.SetThreadIdealProcessor(ffi.C.GetCurrentThread(), index)
	end
end

return cpu
