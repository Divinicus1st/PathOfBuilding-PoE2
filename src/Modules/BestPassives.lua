-- Path of Building
--
-- Suggest a connected set of passives without changing the active spec.
-- Scores are ordered lexicographically: no amount of defence outweighs a DPS gain.
-- For a single selected stat the secondary score is always zero.
local function better(score, defence, other)
	return score > other.score or score == other.score and defence > other.defence
end

local function byId(a, b)
	return a.id < b.id
end

local function sortedNodes(set)
	local list = { }
	for node in pairs(set) do
		table.insert(list, node)
	end
	table.sort(list, byId)
	return list
end

local function isRemote(node)
	return node.intuitiveLeapLikesAffecting and node.intuitiveLeapLikesAffecting[1] and #node.path > 1
end

-- Turn the spec's existing shortest paths into branches sharing a virtual root.
-- Empty travel nodes belong here even though PowerBuilder skips their calculations.
local function getBranches(spec, granted, budget)
	local children = { [spec] = { } }
	local parents, count = { }, 0
	for id, node in pairs(spec.nodes) do
		local path = node.path
		if not node.alloc and not granted[id] and not node.ascendancyName and not node.isFreeAllocate
			and not node.isMultipleChoiceOption and node.type ~= "Mastery" and path and #path > 0 then
			local leap = node.intuitiveLeapLikesAffecting and node.intuitiveLeapLikesAffecting[1]
			local parent = leap and spec or path[2] or spec
			-- A passive allocated remotely is not a new starting point.
			if not isRemote(parent) and (leap or #path <= budget and (not node.pathRoot or (node.pathRoot.allocMode or 0) == 0)) then
				children[parent] = children[parent] or { }
				table.insert(children[parent], node)
				parents[node] = parent
				count = count + 1
			end
		end
	end
	for _, list in pairs(children) do
		table.sort(list, byId)
	end
	return children, parents, count
end

-- Keep a short list per point cost. A pair of back references is enough to
-- reconstruct a whole allocation, without copying sets in the inner loop.
local function insertPlan(list, left, right, limit)
	local score = left.score + right.score
	local defence = left.defence + right.defence
	if #list == limit and not better(score, defence, list[limit]) then
		return
	end
	local pos = #list + 1
	while pos > 1 and better(score, defence, list[pos - 1]) do
		pos = pos - 1
	end
	table.insert(list, pos, { score = score, defence = defence, left = left, right = right })
	list[limit + 1] = nil
end

local function collect(plan, nodes)
	if plan.left then
		collect(plan.left, nodes)
		collect(plan.right, nodes)
	elseif plan.node then
		nodes[plan.node] = true
	end
end

-- Look for links from a branch to another part of the current proposal.
-- A route back to a descendant would leave the whole branch disconnected.
local function findLinks(start, limit, spec, nodes, parents, cut, visit)
	local queue = { start }
	local distance, previous = { [start] = 0 }, { }
	for _, node in ipairs(queue) do
		local anchor
		if parents[node] == spec then
			anchor = spec
		else
			for _, other in ipairs(node.linked) do
				if parents[other] and not distance[other] and not isRemote(other) then
					if nodes[other] then
						local ancestor = other
						while ancestor ~= spec and ancestor ~= start and not cut[ancestor] do
							ancestor = parents[ancestor]
						end
						if ancestor == spec then
							anchor = other
						end
					elseif distance[node] < limit then
						distance[other] = distance[node] + 1
						previous[other] = node
						table.insert(queue, other)
					end
				end
			end
		end
		if anchor then
			visit(node, anchor, previous, distance[node])
		end
	end
end

-- A shortest route from the original build can be wasteful once a second
-- branch is selected. Compare detours against the same starting allocation
-- before committing the best one, so node ID order doesn't decide which side
-- of a loop we keep.
local function reroute(best, spec, parents, evaluate, checkpoint, progress)
	local nodes, count = best.nodes, best.count
	local uses = { }
	for node in pairs(nodes) do
		local parent = parents[node]
		uses[parent] = (uses[parent] or 0) + 1
	end
	local replacement
	for _, start in ipairs(sortedNodes(nodes)) do
		-- Only remove the chain up to the nearest shared junction.
		local cut, length = { }, 0
		local parent = parents[start]
		while parent ~= spec and uses[parent] == 1 do
			cut[parent] = true
			length = length + 1
			parent = parents[parent]
		end
		if length > 0 then
			findLinks(start, length, spec, nodes, parents, cut, function(node, anchor, previous, cost)
				local trial, links = { }, { }
				for old in pairs(nodes) do
					if not cut[old] then
						trial[old] = true
					end
				end
				while node do
					trial[node] = true
					links[node] = anchor
					anchor, node = node, previous[node]
				end
				local score, defence = evaluate(trial)
				local size = count - length + cost
				if better(score, defence, best) or (score == best.score and defence == best.defence and size < best.count) then
					best.nodes, best.count = trial, size
					best.score, best.defence = score, defence
					replacement = links
				end
				checkpoint(progress)
			end)
		end
		checkpoint(progress)
	end
	if replacement then
		for node, anchor in pairs(replacement) do
			parents[node] = anchor
		end
	end
	return replacement ~= nil
end

-- A junction in the shortest-path tree may be bypassed by other selected
-- branches. Check reachability through the actual links before spending its point.
local function connected(nodes, count, roots, parents)
	local seen, queue = { }, { }
	for _, node in ipairs(roots) do
		if nodes[node] then
			seen[node] = true
			table.insert(queue, node)
		end
	end
	for _, node in ipairs(queue) do
		if not isRemote(node) then
			for _, other in ipairs(node.linked) do
				if nodes[other] and not seen[other] then
					seen[other] = true
					if parents then
						parents[other] = node
					end
					table.insert(queue, other)
				end
			end
		end
	end
	return #queue == count
end

-- Include the original starting points as well as neighbours unlocked by
-- the proposed allocation. Remotely allocated nodes cannot extend a path.
local function adjacent(nodes, eligible, roots)
	local candidates = { }
	for _, node in ipairs(roots) do
		if not nodes[node] then
			candidates[node] = true
		end
	end
	for node in pairs(nodes) do
		if not isRemote(node) then
			for _, other in ipairs(node.linked) do
				if eligible[other] and not nodes[other] then
					candidates[other] = true
				end
			end
		end
	end
	return sortedNodes(candidates)
end

-- Compare all accessible additions against the original score, even when
-- trying to replace a node. A swap must improve the whole allocation.
local function addBest(best, eligible, roots, removed, evaluate, checkpoint, from, to)
	local nodes, replacement = best.nodes
	local list = adjacent(nodes, eligible, roots)
	for i, node in ipairs(list) do
		if node ~= removed then
			nodes[node] = true
			local score, defence = evaluate(nodes)
			nodes[node] = nil
			if better(score, defence, best) then
				best.score, best.defence = score, defence
				replacement = node
			end
			checkpoint(from + (to - from) * (i / #list))
		end
	end
	if replacement then
		nodes[replacement] = true
		return true
	end
end

local function refine(best, budget, eligible, roots, evaluate, checkpoint, from, to)
	local nodes = best.nodes
	local swapLimit = 8
	local swaps, progress = 0, from
	-- A removal can create another round of additions. Re-estimate the work
	-- left at each round instead of exhausting the progress range too early.
	local function nextRound()
		local remaining = budget - best.count + swapLimit - swaps + 1
		return progress + (to - progress) / remaining
	end
	while true do
		while best.count < budget do
			local finish = nextRound()
			local added = addBest(best, eligible, roots, nil, evaluate, checkpoint, progress, finish)
			progress = finish
			if not added then
				break
			end
			best.count = best.count + 1
		end
		-- Recheck after each change. An addition can complete a loop, and
		-- removing one travel node can make another one indispensable.
		local remove
		local finish = nextRound()
		local split = swaps == swapLimit and finish or progress + (finish - progress) * 0.2
		for i, node in ipairs(sortedNodes(nodes)) do
			nodes[node] = nil
			if connected(nodes, best.count - 1, roots) then
				local score, defence = evaluate(nodes)
				if not remove or better(score, defence, remove) then
					remove = { node = node, score = score, defence = defence }
				end
			end
			nodes[node] = true
			checkpoint(progress + (split - progress) * (i / best.count))
		end
		if not remove then
			break
		end
		nodes[remove.node] = nil
		if not better(best.score, best.defence, remove) then
			-- Keep the freed point even if there is no useful replacement.
			best.count = best.count - 1
			best.score, best.defence = remove.score, remove.defence
			progress = split
		elseif swaps < swapLimit and addBest(best, eligible, roots, remove.node, evaluate, checkpoint, split, finish) then
			swaps = swaps + 1
			progress = finish
		else
			nodes[remove.node] = true
			break
		end
	end
end

-- Taking some green nodes can change both the shortest paths and the initial
-- power estimates. Keep the remaining plan if it still wins on the current build.
local function reconsider(best, previous, budget, eligible, roots, evaluate)
	local nodes, count = { }, 0
	for node in pairs(previous) do
		if not node.alloc then
			if not eligible[node] then
				return
			end
			nodes[node] = true
			count = count + 1
		end
	end
	if count > 0 and count <= budget and connected(nodes, count, roots) then
		local score, defence = evaluate(nodes)
		if better(score, defence, best) or (score == best.score and defence == best.defence and count == best.count) then
			best.nodes, best.count = nodes, count
			best.score, best.defence = score, defence
			return true
		end
	end
end

local function planLimit(budget)
	-- Spread roughly the same number of full calculations over the point costs.
	return math.max(4, math.min(24, math.floor(480 / budget)))
end

local function makePlans(spec, children, budget, checkpoint, powers)
	local limit = planLimit(budget)
	local processed = 0
	-- Tree knapsack. Choose how many points to spend in each child branch.
	-- The parent has already been paid for once, no matter how many children win.
	local function solve(node, points)
		local plans = { }
		local cost = node == spec and 0 or 1
		local power = powers and powers[node] or node.power or { }
		plans[cost] = { { node = node ~= spec and node or nil, score = power.singleStat or 0, defence = power.singleDefence or 0 } }
		for _, child in ipairs(children[node] or { }) do
			if points <= cost then
				break
			end
			local branch = solve(child, points - cost)
			-- Descending costs ensure the same child cannot be selected twice.
			for used = math.min(#plans, points - 1), cost, -1 do
				for extra = 1, math.min(#branch, points - used) do
					local size = used + extra
					plans[size] = plans[size] or { }
					for _, left in ipairs(plans[used]) do
						for _, right in ipairs(branch[extra]) do
							insertPlan(plans[size], left, right, limit)
						end
					end
				end
				checkpoint(processed)
			end
			processed = processed + 1
		end
		return plans
	end
	return solve(spec, budget)
end

-- Removing just one leaf can never pay for a branch behind several travel
-- nodes. Cut whole subtrees from a spanning tree of the current selection.
-- For each cost, also try combining a cut with the best smaller refund.
local function refund(best, points, roots, evaluate, report)
	local parent, cuts = { }, { }
	if not connected(best.nodes, best.count, roots, parent) then
		return
	end
	local ordered = sortedNodes(best.nodes)
	for _, node in ipairs(ordered) do
		local ancestor = node
		while ancestor do
			local cut = cuts[ancestor] or { }
			if #cut > points then
				break
			end
			cut[#cut + 1] = node
			cuts[ancestor] = cut
			ancestor = parent[ancestor]
		end
	end
	local kept = { [0] = best }
	for cost = 1, points do
		for i, node in ipairs(ordered) do
			local cut = cuts[node]
			local base = kept[cost - #cut]
			if base and base.nodes[node] then
				local nodes = copyTable(base.nodes, true)
				local overlap = false
				for _, other in ipairs(cut) do
					if not nodes[other] then
						overlap = true
						break
					end
					nodes[other] = nil
				end
				if not overlap then
					local score, defence = evaluate(nodes)
					if not kept[cost] or better(score, defence, kept[cost]) then
						kept[cost] = { nodes = nodes, score = score, defence = defence }
					end
				end
			end
			report((cost - 1 + i / #ordered) / points)
		end
	end
	return kept[points]
end

-- Rebuild short paths from the retained nodes. Score each path on this
-- nearly finished build, so changes in the value of damage, speed, etc.
-- feed into the same branch planner as the original search.
local function refill(best, spec, eligible, roots, points, evaluate, report)
	local base = refund(best, points, roots, evaluate, function(p) report(0.15 * p) end)
	if not base then
		return
	end
	local starts = adjacent(base.nodes, eligible, roots)
	local children = { [spec] = starts }
	local queue, paths, powers = { }, { }, { }
	for _, node in ipairs(starts) do
		table.insert(queue, node)
		paths[node] = { node }
	end
	for _, node in ipairs(queue) do
		if #paths[node] < points and not isRemote(node) then
			for _, other in ipairs(node.linked) do
				if eligible[other] and not base.nodes[other] and not paths[other] then
					paths[other] = { other, unpack(paths[node]) }
					table.insert(queue, other)
					children[node] = children[node] or { }
					table.insert(children[node], other)
				end
			end
		end
	end
	for i, node in ipairs(queue) do
		local path = paths[node]
		local trial = copyTable(base.nodes, true)
		for _, other in ipairs(path) do
			trial[other] = true
		end
		local score, defence = evaluate(trial)
		local before = powers[path[2]] or base
		powers[node] = { score = score, defence = defence,
			singleStat = score - before.score, singleDefence = defence - before.defence }
		report(0.15 + 0.75 * (i / #queue))
	end
	local plans = makePlans(spec, children, points, function() report(0.9) end, powers)
	local retained = best.count - points
	local changed = false
	for cost, list in ipairs(plans) do
		for i, plan in ipairs(list) do
			local nodes = copyTable(base.nodes, true)
			collect(plan, nodes)
			local score, defence = evaluate(nodes)
			if better(score, defence, best) then
				best.nodes, best.count = nodes, retained + cost
				best.score, best.defence = score, defence
				changed = true
			end
			report(0.9 + 0.1 * ((cost - 1 + i / #list) / #plans))
		end
	end
	return changed
end

return function(spec, granted, budget, evaluate, checkpoint, previous, reference)
	if budget <= 0 then
		return { }, 0
	end
	local children, parents, total = getBranches(spec, granted, budget)
	local shortlist = budget <= 15 and 12 or 4
	local limit = planLimit(budget)
	local refillPoints = 4
	-- Large budgets spend most of their time evaluating neighbours during
	-- refinement. Small ones spend more time scoring the initial shortlist.
	local planEnd = math.min(0.10, budget / 1000)
	local refineEnd = budget > refillPoints and 0.75 or 1
	local scoreEnd = planEnd + (refineEnd * 0.93 - planEnd) * limit / (limit + budget / 4)

	-- Standalone scores are only estimates. Score the actual combinations with
	-- PoB's calculator so interacting passives can change the winning allocation.
	local plans = makePlans(spec, children, budget, function(processed)
		checkpoint(planEnd * processed / total)
	end)
	local best = { score = 0, defence = 0, nodes = { }, count = 0 }
	local narrow = best
	local function wins(candidate, other)
		return better(candidate.score, candidate.defence, other) or (other.count > 0 and candidate.count > other.count
			and candidate.score == other.score and candidate.defence == other.defence)
	end
	for cost, list in ipairs(plans) do
		for index, plan in ipairs(list) do
			local nodes = { }
			collect(plan, nodes)
			local score, defence = evaluate(nodes)
			local candidate = { score = score, defence = defence, nodes = nodes, count = cost }
			if wins(candidate, best) then
				best = candidate
			end
			if index <= shortlist and wins(candidate, narrow) then
				narrow = candidate
			end
			checkpoint(planEnd + (scoreEnd - planEnd) * ((cost - 1 + index / #list) / #plans))
		end
	end
	local roots = children[spec]
	local function improve(plan, links, from, to, prior)
		local function report(progress)
			checkpoint(from + (to - from) * progress)
		end
		local function tryRoutes(start)
			local changed = false
			for pass = 0, 3 do
				if not reroute(plan, spec, links, evaluate, report, start + 0.005 * pass) then
					break
				end
				changed = true
			end
			return changed
		end
		tryRoutes(0)
		refine(plan, budget, links, roots, evaluate, report, 0.02, 0.97)
		local changed = prior and reconsider(plan, prior, budget, links, roots, evaluate)
		-- Swaps can open a better route between two branches. Rebuild the
		-- parent links from the selected nodes before trying whole paths again.
		connected(plan.nodes, plan.count, roots, links)
		if tryRoutes(0.97) or changed then
			refine(plan, budget, links, roots, evaluate, report, 0.99, 1)
		end
	end
	-- A wider shortlist can have a better initial winner but a worse local
	-- optimum. If the starting plans differ, finish both before comparing.
	if narrow ~= best and narrow.count > 0 then
		local middle = (scoreEnd + refineEnd) / 2
		improve(narrow, copyTable(parents, true), scoreEnd, middle)
		improve(best, parents, middle, refineEnd, previous)
		if better(narrow.score, narrow.defence, best) then
			best = narrow
		end
	else
		improve(best, parents, scoreEnd, refineEnd, previous)
	end
	if best.count > refillPoints and refill(best, spec, parents, roots, refillPoints, evaluate, function(progress)
		checkpoint(refineEnd + (0.96 - refineEnd) * progress)
	end) then
		refine(best, budget, parents, roots, evaluate, checkpoint, 0.96, 1)
	end
	-- Compare both finished plans with the same live calculator. A class-start
	-- plan may improve the current result, but must never lower its score.
	if reference then
		reconsider(best, reference, budget, parents, roots, evaluate)
	end
	return best.nodes, best.count
end
