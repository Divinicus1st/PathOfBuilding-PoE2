-- Optimise one role at the current point cost. All calculations below are
-- overrides on the current build. Only ApplyTravelPlan edits the live spec.
local findBestPassives = LoadModule("Modules/BestPassives")
local epsilon = 1e-9

-- Measure a passive in context, including its interactions with other passives.
-- Only unambiguous, allocated small neighbours vote on a mixed node. Resolving
-- them in a separate pass keeps the result independent of iteration order.
local function classify(graph, calculate)
	local roles, mixed = { }, { }
	for node in pairs(graph.original) do
		if graph.eligible[node] then
			local offence, defence = calculate({ [node] = true })
			if offence < -epsilon and defence < -epsilon then
				mixed[node] = true
			elseif offence < -epsilon then
				roles[node] = "Offense"
			elseif defence < -epsilon then
				roles[node] = "Defense"
			end
		end
	end
	for node in pairs(mixed) do
		local votes = 0
		for _, other in ipairs(graph.links[node]) do
			if other.type == "Normal" and not mixed[other] then
				if roles[other] == "Defense" then votes = votes + 1 end
				if roles[other] == "Offense" then votes = votes - 1 end
			end
		end
		roles[node] = votes > 0 and "Defense" or "Offense"
	end
	return roles
end

-- Show Best starts from a virtual root. Build its paths outwards from the
-- fixed passives, leaving the real tree, heatmap and hover paths alone.
local function branches(graph, fixed, budget)
	local spec, queue, copies = { nodes = { } }, { }, { }
	for node in pairs(fixed) do queue[#queue + 1] = node end
	table.sort(queue, function(a, b) return a.id < b.id end)
	for _, node in ipairs(queue) do
		local parent = copies[node]
		if not parent or #parent.path < budget then
			for _, other in ipairs(graph.links[node]) do
				if not fixed[other] and not copies[other] then
					local proxy = { id = other.id, live = other, linked = { } }
					proxy.path = { proxy }
					if parent then
						for _, step in ipairs(parent.path) do table.insert(proxy.path, step) end
					end
					copies[other], spec.nodes[other.id] = proxy, proxy
					queue[#queue + 1] = other
				end
			end
		end
	end
	for node, proxy in pairs(copies) do
		for _, other in ipairs(graph.links[node]) do
			if copies[other] then table.insert(proxy.linked, copies[other]) end
		end
	end
	return spec, copies, queue
end

-- Two fixed branches may have been connected through a refunded passive.
-- A full candidate must reconnect every branch to the actual class start.
local function connected(graph, remove, add)
	local seen, queue = { [graph.root] = true }, { graph.root }
	for _, node in ipairs(queue) do
		for _, other in ipairs(graph.links[node]) do
			if not seen[other] and (add[other] or graph.original[other] and not remove[other]) then
				seen[other] = true
				queue[#queue + 1] = other
			end
		end
	end
	for node in pairs(graph.original) do
		if not remove[node] and not seen[node] then return false end
	end
	for node in pairs(add) do if not seen[node] then return false end end
	return true
end

local function search(graph, fixed, mode, calculate, checkpoint)
	local movable, budget = { }, 0
	for node in pairs(graph.original) do
		if not fixed[node] then
			movable[node] = true
			budget = budget + 1
		end
	end
	if budget == 0 then return end
	local spec, copies, queue = branches(graph, fixed, budget)
	local previous = { }
	for node in pairs(movable) do previous[copies[node]] = true end

	-- Always compare to the original build, even after refunding the entire
	-- budget. Shift the search scores so that its empty plan has value zero.
	local function score(remove, add)
		local offence, defence, reinforcement = calculate(remove, add)
		if mode == "Offense" then return offence, 0 end
		return defence, reinforcement
	end
	local empty, emptyTie = score(movable)
	local best, bestTie
	local function evaluate(nodes)
		local add, remove, count, swaps = { }, { }, 0, 0
		for proxy in pairs(nodes) do
			count = count + 1
			if not movable[proxy.live] then
				add[proxy.live] = true
				swaps = swaps + 1
			end
		end
		for node in pairs(movable) do
			if not nodes[copies[node]] then remove[node] = true end
		end
		if count == budget and not connected(graph, remove, add) then return -1e20, 0 end
		local gain, tie = score(remove, add)
		-- Show Best can prefer leaving points unspent. Retain the best legal
		-- equal-cost swap encountered during any stage of its search.
		if count == budget and swaps > 0 and gain > epsilon and
			(not best or gain > best.gain or gain == best.gain and
				(tie > bestTie or tie == bestTie and swaps < best.count)) then
			best = { mode = mode, add = add, remove = remove, saved = 0, gain = gain, count = swaps }
			bestTie = tie
		end
		return gain - empty, tie - emptyTie
	end

	-- Score each reachable path as a whole. Its marginal gain seeds the
	-- shortlist even when the first few passives do little individually.
	for _, node in ipairs(queue) do
		local proxy = copies[node]
		if proxy then
			local path = { }
			for _, step in ipairs(proxy.path) do path[step] = true end
			local value, tie = evaluate(path)
			local parent = proxy.path[2]
			proxy.value, proxy.tie = value, tie
			proxy.power = {
				singleStat = value - (parent and parent.value or 0),
				defence = tie - (parent and parent.tie or 0),
			}
		end
	end
	findBestPassives(spec, { }, budget, evaluate, checkpoint, previous)
	return best, bestTie
end

return function(calcs, mode, checkpoint, graph)
	local calc, base = calcs:GetMiscCalculator()
	local function calculate(remove, add)
		checkpoint()
		local output = calc({ removeNodes = remove, addNodes = add }, false, nil, true)
		return calcs:CalculateCombinedOffDefStat(output, base)
	end
	local roles = classify(graph, calculate)
	local parent, queue = { [graph.root] = graph.root }, { graph.root }
	for _, node in ipairs(queue) do
		for _, other in ipairs(graph.links[node]) do
			if graph.original[other] and not parent[other] then
				parent[other] = node
				queue[#queue + 1] = other
			end
		end
	end
	-- A small passive with no measured effect may be the way into a
	-- cluster. Include it only when its whole branch serves this role.
	-- Standalone utility passives and other branches stay fixed.
	local fixed, children, protected = { }, { }, { }
	for i = #queue, 1, -1 do
		local node = queue[i]
		local connector = not roles[node] and graph.eligible[node] and node.type == "Normal"
			and children[node] and not protected[node]
		if roles[node] ~= mode and not connector then fixed[node] = true end
		children[parent[node]] = true
		if fixed[node] or protected[node] then protected[parent[node]] = true end
	end
	-- Reuse the pathing search's articulation test to avoid spending search
	-- time on a passive no possible route can bypass.
	local mandatory = graph.junctions(graph.root, graph.links, { }, fixed)
	for node in pairs(mandatory) do fixed[node] = true end

	-- If the refunds separate fixed branches, disconnected combinations
	-- can crowd legal ones out of the shortlist. Also search with the
	-- original connections retained so ordinary leaf swaps still compete.
	local anchored, changed = { [graph.root] = true }, false
	for node in pairs(fixed) do
		local step = node
		while not anchored[step] do
			if not fixed[step] then changed = true end
			anchored[step] = true
			step = parent[step]
		end
	end
	local best, tie = search(graph, fixed, mode, calculate, checkpoint)
	if changed then
		local other, otherTie = search(graph, anchored, mode, calculate, checkpoint)
		if other and (not best or other.gain > best.gain or other.gain == best.gain and
			(otherTie > tie or otherTie == tie and other.count < best.count)) then return other end
	end
	return best
end
