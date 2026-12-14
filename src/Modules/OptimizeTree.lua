-- Reconnect the player's chosen passives using fewer ordinary attribute nodes.
-- Search on node sets only. Nothing here changes the spec or the undo stack.
local function sorted(set)
	local list = { }
	for node in pairs(set) do
		list[#list + 1] = node
	end
	table.sort(list, function(a, b) return a.id < b.id end)
	return list
end

-- Keep the component connected to the active class. Remote allocations and
-- weapon-specific branches stay where they are, including their attachment points.
local function graph(spec, env)
	local root
	for _, node in pairs(spec.allocNodes) do
		if node.type == "ClassStart" then
			root = node
			break
		end
	end
	if not root then return end
	local function ordinary(node)
		return not node.ascendancyName and not node.isFreeAllocate and (node.allocMode or 0) == 0
	end
	local original, queue = { [root] = true }, { root }
	for _, node in ipairs(queue) do
		for _, other in ipairs(node.linked) do
			if other.alloc and ordinary(other) and not original[other] then
				original[other] = true
				queue[#queue + 1] = other
			end
		end
	end
	local locked = { }
	for _, node in ipairs(queue) do
		for _, other in ipairs(node.linked) do
			if other.alloc and not original[other] then
				locked[node] = true
			end
		end
	end
	local travel, minor, wanted = { }, { }, { }
	local function classify(node)
		if node.type ~= "Normal" or locked[node] or not ordinary(node) or node.id >= 65536
			or (node.alloc and not original[node]) or env.grantedPassives[node.id] or node.isGrantedPassive
			or node.isMultipleChoice or node.isMultipleChoiceOption or node.isMultipleChoiceVariant
			or node.isJewelSocket or node.containJewelSocket or node.unlockConstraint or node.variantRequirement
			or node.conqueredBy or (node.intuitiveLeapLikesAffecting and node.intuitiveLeapLikesAffecting[1])
			or spec.ignoredNodes[node.id] then
			return
		end
		if node.isAttribute then
			local override = spec.hashOverrides[node.id]
			if not override or override.dn == "Strength" or override.dn == "Dexterity" or override.dn == "Intelligence" then
				travel[node] = true
			end
		elseif node.modKey and node.modKey ~= "" and not spec.hashOverrides[node.id] then
			-- Compare both the parsed modifiers and their complete wording. Two
			-- identical passives in different jewel radii may not have the same effect.
			local key = node.modKey .. "\n" .. table.concat(node.sd, "\n")
			for i, radius in ipairs(env.radiusJewelList) do
				if radius.nodes[node.id] then key = key .. "|" .. i end
			end
			minor[node] = key
			if original[node] then wanted[key] = true end
		end
	end
	for _, node in pairs(spec.nodes) do classify(node) end
	local links = { }
	for _, node in pairs(spec.nodes) do
		if original[node] or travel[node] or wanted[minor[node]] then
			links[node] = { }
		end
	end
	for node, list in pairs(links) do
		for _, other in ipairs(node.linked) do
			if links[other] then list[#list + 1] = other end
		end
		table.sort(list, function(a, b)
			if original[a] ~= original[b] then return original[a] == true end
			return a.id < b.id
		end)
	end
	return root, original, travel, minor, links
end

-- Start with a required cluster or a possible shared junction. Grow a connected
-- tree by finding the nearest remaining cluster from *all* nodes reached so far.
-- Absorb adjacent required nodes for free. Only new travel nodes count as cost.
local function connect(seed, required, count, travel, links, limit)
	local taken, tree, cost = { }, { }, 0
	local function add(node)
		tree[#tree + 1] = node
		taken[node] = true
		if required[node] then count = count - 1 else cost = cost + 1 end
	end
	add(seed)
	local expanded = 0
	while count > 0 do
		while expanded < #tree do
			expanded = expanded + 1
			for _, other in ipairs(links[tree[expanded]]) do
				if required[other] and not taken[other] then add(other) end
			end
		end
		if count == 0 then break end
		if cost >= limit then return end
		local queue, from = { }, { }
		for _, node in ipairs(tree) do
			for _, nextNode in ipairs(links[node]) do
				if travel[nextNode] and not taken[nextNode] and not from[nextNode] then
					queue[#queue + 1] = nextNode
					from[nextNode] = node
				end
			end
		end
		local target
		for _, node in ipairs(queue) do
			for _, other in ipairs(links[node]) do
				if not taken[other] and not from[other] then
					if required[other] then
						target = node
						break
					elseif travel[other] then
						queue[#queue + 1] = other
						from[other] = node
					end
				end
			end
			if target then break end
		end
		if not target then return end
		while not taken[target] do
			add(target)
			target = from[target]
		end
	end
	return taken
end

-- Remove unused ends and loops, including those already in the original tree.
-- Check connectivity after each removal since two shortcuts can depend on each other.
local function prune(root, taken, required, count, travel, links)
	local function reachesAll()
		local seen, queue, left = { [root] = true }, { root }, count
		for _, node in ipairs(queue) do
			if required[node] then
				left = left - 1
				if left == 0 then return true end
			end
			for _, other in ipairs(links[node]) do
				if taken[other] and not seen[other] then
					seen[other] = true
					queue[#queue + 1] = other
				end
			end
		end
		return false
	end
	local cost, changes = 0, 0
	local nodes = sorted(taken)
	for _, node in ipairs(nodes) do
		if travel[node] then
			taken[node] = nil
			if not reachesAll() then
				taken[node] = true
				cost = cost + 1
			end
		end
		if taken[node] and not node.alloc then changes = changes + 1 end
	end
	return cost, changes
end

-- Index simple chains of interchangeable minors by their multiset of bonuses.
-- This lets us enter a cluster from the opposite side even when moving just
-- one passive would temporarily disconnect it. Never trade two small bonuses
-- for a single larger one, or use a stat the player did not choose.
local function chains(nodes, minor, links, counts, checkpoint)
	local result, seen, path, used = { }, { }, { }, { }
	local function visit(node)
		local key = minor[node]
		if not nodes[node] or used[node] or not key or (counts[key] or 0) == 0 then return end
		counts[key] = counts[key] - 1
		used[node] = true
		path[#path + 1] = node
		local ids, keys = { }, { }
		for i, n in ipairs(path) do ids[i], keys[i] = n.id, minor[n] end
		table.sort(ids)
		local signature = table.concat(ids, ",")
		if not seen[signature] then
			seen[signature] = true
			table.sort(keys)
			local group = table.concat(keys, "\0")
			result[group] = result[group] or { }
			table.insert(result[group], { unpack(path) })
			checkpoint()
		end
		for _, other in ipairs(links[node]) do visit(other) end
		path[#path] = nil
		used[node] = nil
		counts[key] = counts[key] + 1
	end
	for _, node in ipairs(sorted(nodes)) do visit(node) end
	return result
end

return function(spec, env, checkpoint)
	local root, original, travel, minor, links = graph(spec, env)
	if not root then return end
	local required, count, initial = { }, 0, 0
	for node in pairs(original) do
		if travel[node] then
			initial = initial + 1
		else
			required[node] = true
			count = count + 1
		end
	end
	if initial == 0 then return end
	local best, cost, changes = original, initial, 0
	local function consider(taken)
		if taken then
			local price, edits = prune(root, taken, required, count, travel, links)
			if price < cost or price == cost and edits < changes then
				best, cost, changes = taken, price, edits
			end
		end
		checkpoint()
	end
	local baseline = { }
	for node in pairs(original) do baseline[node] = true end
	consider(baseline)
	local ordered = sorted(links)
	repeat
		local previous = cost
		-- Try different starting clusters and shared junctions. This can
		-- replace several whole branches in one pass, without a swap radius.
		for _, node in ipairs(ordered) do
			if required[node] or travel[node] and #links[node] >= 3 then
				consider(connect(node, required, count, travel, links, initial))
			end
		end
		if cost == 0 then break end
		local counts, unused = { }, { }
		for node in pairs(required) do
			local key = minor[node]
			if key then counts[key] = (counts[key] or 0) + 1 end
		end
		for node in pairs(links) do
			if minor[node] and not required[node] then unused[node] = true end
		end
		local old = chains(required, minor, links, counts, checkpoint)
		local alternatives = chains(unused, minor, links, counts, checkpoint)
		local groups = { }
		for key in pairs(old) do
			if alternatives[key] then groups[#groups + 1] = key end
		end
		table.sort(groups)
		for _, group in ipairs(groups) do
			for _, remove in ipairs(old[group]) do
				for _, node in ipairs(remove) do required[node] = nil end
				for _, add in ipairs(alternatives[group]) do
					for _, node in ipairs(add) do required[node] = true end
					consider(connect(root, required, count, travel, links, initial))
					consider(connect(add[1], required, count, travel, links, initial))
					for _, node in ipairs(add) do required[node] = nil end
				end
				for _, node in ipairs(remove) do required[node] = true end
			end
		end
		for node in pairs(links) do required[node] = best[node] and not travel[node] or nil end
	until cost == previous or cost == 0
	if cost == initial then return end
	local add, remove = { }, { }
	for node in pairs(original) do if not best[node] then remove[node] = true end end
	for node in pairs(best) do if not original[node] then add[node] = true end end
	return { add = add, remove = remove, saved = initial - cost }
end
