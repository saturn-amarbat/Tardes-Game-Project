--!strict
--[[
  GraphGeneratorTest  –  Automated 100-seed x Stages 1-7 (700 maps!) validator
  for BunkerGrid v3: loops, archetypes, cross-room vents, soft-lock-proof color
  locked doors, Stage 3+ crank generators, ObjectLibrary, and NPCSkeletonFactory.

  Invoke explicitly from Studio Command Bar / MCP:
    require(game.ServerScriptService.Server.BunkerGrid.GraphGeneratorTest).runAll()
]]

local DoorResolver = require(script.Parent.DoorResolver)
local GraphGenerator = require(script.Parent.GraphGenerator)
local NPCSkeletonFactory = require(script.Parent.NPCSkeletonFactory)
local ObjectLibrary = require(script.Parent.ObjectLibrary)
local SkinContract = require(script.Parent.SkinContract)
local StageConfig = require(script.Parent.StageConfig)

local GraphGeneratorTest = {}

local STAGES = { 1, 2, 3, 4, 5, 6, 7 } -- All 6 main stages + Stage 7 endless!
local NAMED_SEEDS = { 1, 2, 42, 100, 7419, 12345, 20261126, 99999 }
local SEED_COUNT = 100

local function verifyManifest(m: GraphGenerator.LayoutManifest, stageDef: StageConfig.StageDef)
	assert(
		m.stats.duplicateCoords == 0,
		string.format("S%d seed=%d duplicateCoords=%d", m.stage, m.seed, m.stats.duplicateCoords)
	)
	assert(
		m.stats.nonReciprocalEdges == 0,
		string.format("S%d seed=%d nonReciprocal=%d", m.stage, m.seed, m.stats.nonReciprocalEdges)
	)
	assert(
		m.stats.reachableHallways == m.stats.totalHallways,
		string.format("S%d seed=%d unreachable halls", m.stage, m.seed)
	)
	assert(
		m.stats.reachableRooms == m.stats.totalRooms,
		string.format("S%d seed=%d unreachable rooms", m.stage, m.seed)
	)
	assert(
		m.stats.totalRooms == stageDef.roomCount or m.usedFallback,
		string.format("S%d seed=%d rooms=%d", m.stage, m.seed, m.stats.totalRooms)
	)
	assert(
		m.stats.loopCount >= stageDef.minLoops or m.usedFallback,
		string.format("S%d seed=%d loops=%d < %d", m.stage, m.seed, m.stats.loopCount, stageDef.minLoops)
	)

	assert(#m.rooms >= 3, "Expected >= 3 rooms")
	assert(m.rooms[1].category == "Standard", "rooms[1] must be Standard")
	local exitRoom = m.rooms[#m.rooms]
	assert(exitRoom.prefabName == "Room_Exit", "last room must be Room_Exit")
	assert(exitRoom.dist >= stageDef.minExitDistance or m.usedFallback, "exitDist < minExitDistance")

	local safeCount = 0
	for _, r in m.rooms do
		if r.prefabName == "Room_Safe" then
			safeCount += 1
		end
		assert(GraphGenerator.hopDistance(m, r.key, r.parentKey) == 1, "Room <-> parent hop != 1")
		assert(GraphGenerator.hopDistance(m, r.key, r.key) == 0, "Self hop != 0")
	end
	assert(safeCount == 1, "Expected 1 Room_Safe")

	-- Verify soft-lock-proof locked doors: NO key may sit in ANY locked room, SafeRoom, or Exit!
	local lockedSet: { [number]: boolean } = {}
	for _, lk in m.lockedDoors do
		lockedSet[lk.lockedRoomIndex] = true
	end
	for _, lk in m.lockedDoors do
		local keyRoom = m.rooms[lk.keyRoomIndex]
		assert(keyRoom ~= nil, "Missing key room")
		assert(
			not lockedSet[lk.keyRoomIndex],
			string.format("S%d seed=%d CYCLIC LOCK key in locked room %d!", m.stage, m.seed, lk.keyRoomIndex)
		)
		assert(
			keyRoom.prefabName ~= "Room_Safe" and keyRoom.prefabName ~= "Room_Exit",
			"Key must not spawn in Safe/Exit"
		)
	end

	-- Verify vent shortcuts satisfy hopDistance >= 3
	for _, v in m.ventLinks do
		assert(v.roomAIndex ~= v.roomBIndex, "Vent cannot self-link")
		assert(v.hopDistance >= 3, "Vent shortcut too short: " .. tostring(v.hopDistance))
	end

	-- Verify Stage 3+ generators placed outside Safe/Exit/Room_01
	if stageDef.requiresGenerator and not m.usedFallback then
		assert(#m.generatorRoomIndices >= 1, string.format("S%d seed=%d missing crank generator", m.stage, m.seed))
		for _, gi in m.generatorRoomIndices do
			local rm = m.rooms[gi]
			assert(
				rm ~= nil and rm.index ~= 1 and rm.prefabName ~= "Room_Safe" and rm.prefabName ~= "Room_Exit",
				"Invalid generator room"
			)
		end
	end

	for _, h in m.hallways do
		local resolved = DoorResolver.resolveHallway(h.mask)
		assert(resolved ~= nil and resolved.prefabName == h.prefabName, "DoorResolver mismatch: " .. h.key)
	end
end

function GraphGeneratorTest.runSkinContractChecks(): boolean
	local requiredNames = {
		"Floor",
		"Ceiling",
		"Wall_North_L",
		"Wall_North_R",
		"Wall_North_Lintel",
		"Wall_South",
		"Wall_East",
		"Wall_West",
		"Post_NW",
		"Post_NE",
		"Post_SW",
		"Post_SE",
		"Wall_N_Closed",
		"Wall_E_Closed",
		"Wall_S_Closed",
		"Wall_W_Closed",
		"Wall_N_Door_L",
		"Wall_N_Door_R",
		"Wall_N_Door_Lintel",
		"ArmN_Ceiling",
		"ArmN_WallL",
		"ArmN_WallR",
		"ArmE_Ceiling",
		"ArmE_WallN",
		"ArmE_WallS",
	}
	for _, name in requiredNames do
		assert(SkinContract.getSkinKey(name) ~= nil, "Missing SkinKey: " .. name)
	end
	print(string.format("[GraphGeneratorTest] SkinContract coverage PASS (%d structural names).", #requiredNames))
	return true
end

function GraphGeneratorTest.runAssetAndNpcSkeletonChecks(): boolean
	local builtObjects = {
		(ObjectLibrary.buildBattery()),
		(ObjectLibrary.buildStunGun()),
		(ObjectLibrary.buildProximityFuse()),
		(ObjectLibrary.buildDoorKey("Amber")),
		(ObjectLibrary.buildLockedDoor("Crimson")),
		(ObjectLibrary.buildCrankGenerator()),
		(ObjectLibrary.buildVentGrate()),
		(ObjectLibrary.buildHideProp("Closet")),
		(ObjectLibrary.buildHideProp("Desk")),
		(ObjectLibrary.buildHideProp("Toilet")),
		(ObjectLibrary.buildHideProp("WallCrack")),
		(ObjectLibrary.buildLetter()),
		(ObjectLibrary.buildWallDrawing()),
	}
	for _, m in builtObjects do
		assert(m.PrimaryPart ~= nil, "Object missing PrimaryPart: " .. m.Name)
		m:Destroy()
	end

	local builtNpcs = {
		NPCSkeletonFactory.buildStalkerSkeleton(),
		NPCSkeletonFactory.buildRoomInstanceSkeleton(),
		NPCSkeletonFactory.buildToadSkeleton(),
		NPCSkeletonFactory.buildDeerSkeleton(),
		NPCSkeletonFactory.buildCallerSkeleton(),
	}
	for _, npc in builtNpcs do
		assert(npc.PrimaryPart ~= nil, "NPC missing PrimaryPart: " .. npc.Name)
		-- Verify unique bone names (zero duplicates in new skeletons!)
		local seen: { [string]: boolean } = {}
		for _, c in npc:GetChildren() do
			if c:IsA("BasePart") then
				assert(not seen[c.Name], npc.Name .. " duplicate bone: " .. c.Name)
				seen[c.Name] = true
			end
		end
		npc:Destroy()
	end
	print(
		string.format(
			"[GraphGeneratorTest] Object/NPC Skeleton checks PASS (%d objects, %d NPCs).",
			#builtObjects,
			#builtNpcs
		)
	)
	return true
end

function GraphGeneratorTest.runMatrix(): (number, number)
	local totalChecked = 0
	local fallbackCount = 0

	for _, stage in STAGES do
		local stageDef = StageConfig.get(stage)
		local stageFallbacks = 0
		local archSeen: { [string]: boolean } = {}

		for i = 1, SEED_COUNT do
			local seed = if i <= #NAMED_SEEDS then NAMED_SEEDS[i] else (i * 1337 + 7)
			local m1 = GraphGenerator.generate(stage, seed)
			local m2 = GraphGenerator.generate(stage, seed)

			verifyManifest(m1, stageDef)
			assert(
				m1.signature == m2.signature and m1.resolvedSeed == m2.resolvedSeed,
				string.format("Non-deterministic layout S%d seed=%d", stage, seed)
			)
			archSeen[m1.archetype] = true

			if m1.usedFallback then
				fallbackCount += 1
				stageFallbacks += 1
			end
			totalChecked += 1
		end

		local archCount = 0
		for _ in archSeen do
			archCount += 1
		end
		print(
			string.format(
				"[GraphGeneratorTest] Stage %d: %d/%d PASS (fallbacks=%d, archetypes=%d).",
				stage,
				SEED_COUNT,
				SEED_COUNT,
				stageFallbacks,
				archCount
			)
		)
	end

	print(
		string.format(
			"[GraphGeneratorTest] COMPLETE: %d/%d layouts valid, %d fallbacks.",
			totalChecked,
			totalChecked,
			fallbackCount
		)
	)
	return totalChecked, fallbackCount
end

function GraphGeneratorTest.runAll(): boolean
	GraphGeneratorTest.runSkinContractChecks()
	GraphGeneratorTest.runAssetAndNpcSkeletonChecks()
	local total, fallbacks = GraphGeneratorTest.runMatrix()
	assert(total == SEED_COUNT * #STAGES, "Unexpected layout check count")
	assert(fallbacks == 0, string.format("Expected 0 fallbacks, got %d", fallbacks))
	return true
end

return GraphGeneratorTest
