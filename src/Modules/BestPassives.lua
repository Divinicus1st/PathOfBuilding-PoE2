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
			local remoteParent = parent.intuitiveLeapLikesAffecting and parent.intuitiveLeapLikesAffecting[1] and #parent.path > 1
			if not remoteParent and (leap or #path <= budget and (not node.pathRoot or (node.pathRoot.allocMode or 0) == 0)) then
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

-- A passive's marginal value can change substantially in a larger allocation.
-- Re-evaluate the least valuable removable tip and all replacements next to
-- the remaining tree, including links outside the original shortest paths.
local function refine(best, spec, parents, roots, evaluate, checkpoint)
	local nodes = best.nodes
	local rounds = math.min(best.count, 8)
	for round = 1, rounds do
		local progress = 0.75 + 0.25 * (round - 1) / rounds
		local selected = sortedNodes(nodes)
		local internal = { }
		for _, node in ipairs(selected) do
			internal[parents[node]] = true
		end
		local remove
		for _, node in ipairs(selected) do
			if not internal[node] then
				nodes[node] = nil
				local score, defence = evaluate(nodes)
				nodes[node] = true
				if not remove or better(score, defence, remove) then
					remove = { node = node, score = score, defence = defence }
				end
				checkpoint(progress)
			end
		end
		nodes[remove.node] = nil
		local candidates = { }
		for _, node in ipairs(roots) do
			candidates[node] = spec
		end
		for _, node in ipairs(selected) do
			if node ~= remove.node and not (parents[node] == spec and #node.path > 1) then
				for _, other in ipairs(node.linked) do
					if parents[other] and not candidates[other] then
						candidates[other] = node
					end
				end
			end
		end
		local replacement
		for _, node in ipairs(sortedNodes(candidates)) do
			if not nodes[node] and node ~= remove.node then
				nodes[node] = true
				local score, defence = evaluate(nodes)
				nodes[node] = nil
				if better(score, defence, best) then
					best.score, best.defence = score, defence
					replacement = node
				end
				checkpoint(progress)
			end
		end
		if not replacement then
			nodes[remove.node] = true
			break
		end
		nodes[replacement] = true
		parents[replacement] = candidates[replacement]
	end
end

return function(spec, granted, budget, evaluate, checkpoint)
	if budget <= 0 then
		return { }, 0
	end
	local children, parents, total = getBranches(spec, granted, budget)
	local limit = budget <= 15 and 12 or 4
	local processed = 0

	-- Tree knapsack. Choose how many points to spend in each child branch.
	-- The parent has already been paid for once, no matter how many children win.
	local function solve(node, points)
		local plans = { }
		local cost = node == spec and 0 or 1
		local power = node.power or { }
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
				checkpoint(0.35 * processed / total)
			end
			processed = processed + 1
		end
		return plans
	end

	-- Standalone scores are only estimates. Score the actual combinations with
	-- PoB's calculator so interacting passives can change the winning allocation.
	local plans = solve(spec, budget)
	local best = { score = 0, defence = 0, nodes = { }, count = 0 }
	for cost, list in ipairs(plans) do
		for index, plan in ipairs(list) do
			local nodes = { }
			collect(plan, nodes)
			local score, defence = evaluate(nodes)
			if better(score, defence, best) or (best.count > 0 and cost > best.count and score == best.score and defence == best.defence) then
				best = { score = score, defence = defence, nodes = nodes, count = cost }
			end
			checkpoint(0.35 + 0.4 * (cost - 1 + index / #list) / #plans)
		end
	end
	refine(best, spec, parents, children[spec], evaluate, checkpoint)
	return best.nodes, best.count
end
