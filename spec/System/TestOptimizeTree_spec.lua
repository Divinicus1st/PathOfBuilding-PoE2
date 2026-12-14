describe("Optimize tree", function()
	local optimize = LoadModule("Modules/OptimizeTree")
	local spec, env, start
	local function node(kind, label, allocated)
		local n = {
			id = #spec.nodes + 1, type = kind, alloc = allocated ~= false,
			linked = { }, modKey = label or "", sd = { label },
		}
		spec.nodes[n.id] = n
		if n.alloc then spec.allocNodes[n.id] = n end
		return n
	end
	local function travel(allocated)
		local n = node("Normal", nil, allocated)
		n.isAttribute = true
		return n
	end
	local function link(...)
		local path = { ... }
		for i = 2, #path do
			local a, b = path[i-1], path[i]
			table.insert(a.linked, b)
			table.insert(b.linked, a)
		end
	end
	local function search()
		return optimize(spec, env, function() end)
	end
	before_each(function()
		spec = { nodes = { }, allocNodes = { }, hashOverrides = { }, ignoredNodes = { } }
		env = { grantedPassives = { }, radiusJewelList = { } }
		start = node("ClassStart")
	end)

	it("keeps locked destinations and shares a new junction between branches", function()
		local a, b, c = node("Notable"), node("Keystone"), node("Socket")
		local joint = travel(false)
		for _, destination in ipairs({ a, b, c }) do
			link(start, travel(), travel(), destination)
			link(joint, destination)
		end
		link(start, joint)
		local plan = search()
		assert.are.equal(5, plan.saved)
		assert.is_true(plan.add[joint])
		assert.is_false(joint.alloc)
		for n in pairs(plan.remove) do
			assert.is_true(n.isAttribute)
			assert.is_true(n.alloc)
		end
	end)

	it("can move a whole chain to the other side without losing any minor bonus", function()
		local goal = node("Notable")
		local a, b = node("Normal", "cast"), node("Normal", "cold")
		local x, y = node("Normal", "cold", false), node("Normal", "cast", false)
		link(start, travel(), travel(), a, b, goal)
		link(start, x, y, goal)
		local plan = search()
		assert.are.equal(2, plan.saved)
		assert.is_true(plan.remove[a] and plan.remove[b] and plan.add[x] and plan.add[y])
	end)

	it("rejects different bonuses, different jewel effects and mismatched quantities", function()
		local goal = node("Notable")
		local a, b, c = node("Normal", "8%"), node("Normal", "6%", false), node("Normal", "8%", false)
		link(start, travel(), a, goal)
		link(start, b, goal)
		assert.is_nil(search())
		b.modKey = a.modKey
		assert.is_nil(search())
		b.sd = a.sd
		env.radiusJewelList = { { nodes = { [b.id] = true } } }
		assert.is_nil(search())
		env.radiusJewelList = { }
		b.linked, goal.linked = { start }, { a }
		link(b, c, goal)
		assert.is_nil(search())
	end)

	it("preserves weapon set anchors, remote allocations and special travel choices", function()
		local anchor, weapon, remote, special = travel(), travel(), travel(), travel()
		weapon.allocMode = 1
		remote.intuitiveLeapLikesAffecting = { start }
		spec.hashOverrides[special.id] = { dn = "Special effect" }
		link(start, anchor, weapon)
		link(start, special)
		assert.is_nil(search())
	end)

	it("does not offer an equal cost swap or use an unallocated notable as travel", function()
		local goal = node("Notable")
		link(start, travel(), travel(), goal)
		link(start, travel(false), travel(false), goal)
		link(start, node("Notable", nil, false), goal)
		assert.is_nil(search())
	end)

	it("previews a refund and supports cancelling and undoing the entire change", function()
		newBuild()
		local s, tab = build.spec, build.treeTab
		s:SelectClass(s.tree.classNameMap.Sorceress)
		local target
		for _, n in pairs(s.nodes) do
			if n.isAttribute and n.path and (not target or #n.path < #target.path) then target = n end
		end
		s.attributeIndex = 3
		s:AllocNode(target)
		s:ResetUndo()
		build.buildFlag = true
		runCallback("OnFrame")
		-- Automatic level selection can queue another calculation after allocating.
		runCallback("OnFrame")
		local before, attribute = s:CountAllocNodes(), target.dn
		local button = tab.controls.optimizeTree
		local function preview()
			button:Click()
			repeat tab:UpdateTravelSearch() until not tab.travel or tab.travel.plan
			assert.are.equal("Apply", button:GetProperty("label"))
			assert.are.equal(before, s:CountAllocNodes())
		end
		preview()
		tab:Draw({ x = 0, y = 0, width = 1280, height = 720 }, { { type = "KeyDown", key = "ESCAPE" } })
		assert.is_nil(tab.travel)
		preview()
		s:AddUndoState()
		button:Click()
		assert.are.equal(before, s:CountAllocNodes())
		preview()
		local saved = tab.travel.plan.saved
		button:Click()
		assert.are.equal(before - saved, s:CountAllocNodes())
		assert.is_nil(s.hashOverrides[target.id])
		s:Undo()
		assert.are.equal(before, s:CountAllocNodes())
		assert.are.equal(attribute, s.nodes[target.id].dn)
		s:Redo()
		assert.are.equal(before - saved, s:CountAllocNodes())
	end)
end)
