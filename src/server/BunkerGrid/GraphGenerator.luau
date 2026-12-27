--!strict
--[[
  GraphGenerator  –  Pure-data seeded R.E.P.O.-style procedural map generator
  on the locked 32x32 BunkerGrid.

  Algorithm:
    1. Pick seed (attempt-salted deterministically via Random.new).
    2. Place start hallway dead-end at (0, 0) opening East into (1, 0).
    3. Grow connected hallway graph up to stageDef.hallwayTarget (branchRatio
       controls frontier depth vs side branching).
    4. Add reciprocal loopback doors between adjacent non-start hallway pairs
       using stageDef.loopbackChance until >= stageDef.minLoops cycles exist.
    5. Collect unique unoccupied perimeter room sockets; run BFS from (0, 0).
    6. Force-place Room_Exit at >= stageDef.minExitDistance (farthest preferred)
       and Room_Safe within stageDef.safeRoomRange * maxDist.
    7. Fill remaining rooms via weighted RoomPool (alcove rooms prefer stubs;
       guarantees rooms[1] is Standard and rooms[#rooms] is Room_Exit).
    8. Recompute exact 4-bit NESW hallway masks & resolve via DoorResolver.
    9. Validate: 0 overlap, 100% reciprocal edges, 100% BFS reachability,
       minExitDistance, Room_Safe placed, cycle count >= minLoops.
   10. If invalid, discard & retry with next attempt (up to MAX_GEN_ATTEMPTS).
       Deterministic fallback to HallwaySpineV1 only if every attempt fails.
]]

local Config = require(script.Parent.Config)
local DoorResolver = require(script.Parent.DoorResolver)
local HallwaySpineV1 = require(script.Parent.HallwaySpineV1)
local RoomAssignment = require(script.Parent.RoomAssignment)
local RoomPool = require(script.Parent.RoomPool)
local StageConfig = require(script.Parent.StageConfig)

local GraphGenerator = {}

export type ZoneType = "Start" | "Safe" | "Shallow" | "Deep" | "Exit"

export type ManifestHall = {
	gx: number,
	gz: number,
	key: string,
	mask: number,
	prefabName: string,
	rotSteps: number,
	role: string?,
	dist: number,
	zone: ZoneType,
}

export type ManifestRoom = {
	index: number,
	id: string,
	parentKey: string,
	parentGx: number,
	parentGz: number,
	dirFromHall: number,
	gx: number,
	gz: number,
	key: string,
	facingDir: number,
	rotSteps: number,
	prefabName: string,
	category: RoomPool.RoomCategory,
	alcoveEligible: boolean,
	dist: number,
	zone: ZoneType,
}

export type LockedDoorColor = "Amber" | "Crimson" | "Cobalt"

export type VentLink = {
	id: string,
	roomAIndex: number,
	roomAKey: string,
	roomBIndex: number,
	roomBKey: string,
	hopDistance: number,
}

export type LockedDoorSpec = {
	id: string,
	color: LockedDoorColor,
	lockedRoomIndex: number,
	lockedRoomKey: string,
	keyRoomIndex: number,
	keyRoomKey: string,
}

export type ManifestStats = {
	totalHallways: number,
	reachableHallways: number,
	totalRooms: number,
	reachableRooms: number,
	duplicateCoords: number,
	nonReciprocalEdges: number,
	loopCount: number,
	maxDist: number,
	exitDist: number,
	ventCount: number,
	lockedDoorCount: number,
	generatorCount: number,
}

export type LayoutManifest = {
	seed: number,
	resolvedSeed: number,
	attempt: number,
	usedFallback: boolean,
	stage: number,
	archetype: string,
	themeId: string,
	cellSize: number,
	startKey: string,
	hallways: { ManifestHall },
	hallwaysByKey: { [string]: ManifestHall },
	rooms: { ManifestRoom },
	ventLinks: { VentLink },
	lockedDoors: { LockedDoorSpec },
	generatorRoomIndices: { number },
	stats: ManifestStats,
	signature: string,
}

type ArchetypeDef = {
	name: string,
	branchDelta: number,
	loopDelta: number,
}

local ARCHETYPES: { ArchetypeDef } = {
	{ name = "Loopback Labyrinth", branchDelta = 0.08, loopDelta = 0.18 },
	{ name = "Deep Gauntlet", branchDelta = -0.18, loopDelta = -0.10 },
	{ name = "Atrium Branches", branchDelta = 0.22, loopDelta = 0.05 },
	{ name = "Switchback Wing", branchDelta = -0.08, loopDelta = 0.10 },
	{ name = "Twin Ring", branchDelta = 0.00, loopDelta = 0.22 },
	{ name = "Hub & Alcoves", branchDelta = 0.15, loopDelta = -0.05 },
}

local LOCK_COLORS: { LockedDoorColor } = { "Amber", "Crimson", "Cobalt" }

type DraftHall = {
	gx: number,
	gz: number,
	key: string,
	mask: number,
	role: string?,
	dist: number,
}

type CandidateSocket = {
	id: string,
	parentKey: string,
	parentGx: number,
	parentGz: number,
	dirFromHall: number,
	gx: number,
	gz: number,
	key: string,
	facingDir: number,
	alcoveEligible: boolean,
	dist: number,
}

local E = DoorResolver.E

local function countHallEdges(hallways: { [string]: DraftHall }): number
	local doubleCount = 0
	for _, h in hallways do
		for _, d in DoorResolver.ALL_DIRS do
			if bit32.band(h.mask, d) ~= 0 then
				local delta = DoorResolver.DIR_DELTA[d]
				local nKey = DoorResolver.cellKey(h.gx + delta.dx, h.gz + delta.dz)
				if hallways[nKey] ~= nil then
					doubleCount += 1
				end
			end
		end
	end
	return math.floor(doubleCount / 2)
end

local function computeHallBFS(hallways: { [string]: DraftHall }, startKey: string): (number, number)
	for _, h in hallways do
		h.dist = -1
	end
	local startHall = hallways[startKey]
	if not startHall then
		return 0, 0
	end
	startHall.dist = 0
	local queue: { string } = { startKey }
	local head = 1
	local reachable = 0
	local maxDist = 0

	while head <= #queue do
		local curKey = queue[head]
		head += 1
		reachable += 1
		local cur = hallways[curKey]
		if cur.dist > maxDist then
			maxDist = cur.dist
		end
		for _, d in DoorResolver.ALL_DIRS do
			if bit32.band(cur.mask, d) ~= 0 then
				local delta = DoorResolver.DIR_DELTA[d]
				local nKey = DoorResolver.cellKey(cur.gx + delta.dx, cur.gz + delta.dz)
				local nh = hallways[nKey]
				if nh ~= nil and nh.dist == -1 then
					nh.dist = cur.dist + 1
					table.insert(queue, nKey)
				end
			end
		end
	end

	return reachable, maxDist
end

local function shortestHallDistanceWithoutEdge(hallways: { [string]: DraftHall }, keyA: string, keyB: string): number
	local dist: { [string]: number } = { [keyA] = 0 }
	local queue: { string } = { keyA }
	local head = 1
	while head <= #queue do
		local curKey = queue[head]
		head += 1
		if curKey == keyB then
			return dist[curKey]
		end
		local cur = hallways[curKey]
		for _, d in DoorResolver.ALL_DIRS do
			if bit32.band(cur.mask, d) ~= 0 then
				local delta = DoorResolver.DIR_DELTA[d]
				local nKey = DoorResolver.cellKey(cur.gx + delta.dx, cur.gz + delta.dz)
				local nh = hallways[nKey]
				if nh ~= nil and dist[nKey] == nil then
					dist[nKey] = dist[curKey] + 1
					table.insert(queue, nKey)
				end
			end
		end
	end
	return math.huge
end

local function classifyZone(dist: number, maxDist: number, role: string?): ZoneType
	if role == "start" then
		return "Start"
	elseif role == "safe" then
		return "Safe"
	elseif role == "exit" then
		return "Exit"
	end
	local ratio = if maxDist > 0 then dist / maxDist else 0
	return if ratio < 0.45 then "Shallow" else "Deep"
end

local function buildManifestSignature(hallways: { ManifestHall }, rooms: { ManifestRoom }): string
	local parts: { string } = {}
	for _, h in hallways do
		table.insert(parts, string.format("H:%s=%s@r%d", h.key, h.prefabName, h.rotSteps))
	end
	for _, r in rooms do
		table.insert(parts, string.format("R%02d:%s=%s@r%d", r.index, r.key, r.prefabName, r.rotSteps))
	end
	return table.concat(parts, "|")
end

local function tryGenerateAttempt(
	baseSeed: number,
	attempt: number,
	stageDef: StageConfig.StageDef
): (LayoutManifest?, string?)
	local resolvedSeed = baseSeed + (attempt - 1) * 7919
	local rng = Random.new(resolvedSeed)
	local archetype = ARCHETYPES[rng:NextInteger(1, #ARCHETYPES)]
	local effBranchRatio = math.clamp(stageDef.branchRatio + archetype.branchDelta, 0.12, 0.85)
	local effLoopChance = math.clamp(stageDef.loopbackChance + archetype.loopDelta, 0.15, 0.90)

	local hallways: { [string]: DraftHall } = {}
	local hallList: { DraftHall } = {}

	local function addHall(gx: number, gz: number, role: string?): DraftHall
		local key = DoorResolver.cellKey(gx, gz)
		local h: DraftHall = { gx = gx, gz = gz, key = key, mask = 0, role = role, dist = -1 }
		hallways[key] = h
		table.insert(hallList, h)
		return h
	end

	local function connectHalls(a: DraftHall, b: DraftHall, dirAToB: number)
		a.mask = bit32.bor(a.mask, dirAToB)
		b.mask = bit32.bor(b.mask, DoorResolver.OPPOSITE[dirAToB])
	end

	-- Step 2: Start dead-end at (0, 0) opening East into (1, 0)
	local startHall = addHall(0, 0, "start")
	local entryHub = addHall(1, 0, nil)
	connectHalls(startHall, entryHub, E)

	-- Step 3: Grow hallway graph (only non-start cells expand; keep gx >= 1 to protect start dead-end)
	local targetHalls = math.max(stageDef.hallwayTarget, stageDef.roomCount + 2)
	local growTries = 0
	local maxGrowTries = targetHalls * 16

	while #hallList < targetHalls and growTries < maxGrowTries do
		growTries += 1
		local expandIdx: number
		if #hallList <= 3 or rng:NextNumber() < effBranchRatio then
			-- Branch from any non-start cell
			expandIdx = rng:NextInteger(2, #hallList)
		else
			-- Extend near frontier to build depth & satisfy minExitDistance
			local minFrontier = math.max(2, #hallList - 2)
			expandIdx = rng:NextInteger(minFrontier, #hallList)
		end

		local parent = hallList[expandIdx]
		local openDirs: { number } = {}
		for _, d in DoorResolver.ALL_DIRS do
			local delta = DoorResolver.DIR_DELTA[d]
			local nx, nz = parent.gx + delta.dx, parent.gz + delta.dz
			if nx >= 1 and hallways[DoorResolver.cellKey(nx, nz)] == nil then
				table.insert(openDirs, d)
			end
		end
		if #openDirs == 0 then
			continue
		end

		local dir = openDirs[rng:NextInteger(1, #openDirs)]
		local delta = DoorResolver.DIR_DELTA[dir]
		local child = addHall(parent.gx + delta.dx, parent.gz + delta.dz, nil)
		connectHalls(parent, child, dir)
	end

	-- Step 4: Loopbacks (connect adjacent non-start hallway pairs for escape routes)
	type AdjPair = { a: DraftHall, b: DraftHall, dir: number, key: string }
	local function collectUnconnectedPairs(): { AdjPair }
		local pairsList: { AdjPair } = {}
		local seen: { [string]: boolean } = {}
		for i = 2, #hallList do
			local a = hallList[i]
			for _, d in DoorResolver.ALL_DIRS do
				if bit32.band(a.mask, d) == 0 then
					local delta = DoorResolver.DIR_DELTA[d]
					local bKey = DoorResolver.cellKey(a.gx + delta.dx, a.gz + delta.dz)
					local b = hallways[bKey]
					if b ~= nil and b.role ~= "start" then
						local pairId = if a.key < b.key then a.key .. "<>" .. b.key else b.key .. "<>" .. a.key
						if not seen[pairId] then
							seen[pairId] = true
							table.insert(pairsList, { a = a, b = b, dir = d, key = pairId })
						end
					end
				end
			end
		end
		table.sort(pairsList, function(p1, p2)
			return p1.key < p2.key
		end)
		return pairsList
	end

	-- Guarantee at least one 2x2/3x3 loop anchor if random walk stayed purely tree-like
	local adjPairs = collectUnconnectedPairs()
	if #adjPairs < stageDef.minLoops then
		local extra = 0
		while #adjPairs < stageDef.minLoops and extra < 6 do
			extra += 1
			local addedLoopHall = false
			for i = 2, #hallList do
				local a = hallList[i]
				for _, d in DoorResolver.ALL_DIRS do
					local delta = DoorResolver.DIR_DELTA[d]
					local nx, nz = a.gx + delta.dx, a.gz + delta.dz
					if nx >= 1 and hallways[DoorResolver.cellKey(nx, nz)] == nil then
						-- Prefer empty spots that touch >= 2 existing non-start hallways
						local touches = 0
						for _, nd in DoorResolver.ALL_DIRS do
							local ndelta = DoorResolver.DIR_DELTA[nd]
							local nKey = DoorResolver.cellKey(nx + ndelta.dx, nz + ndelta.dz)
							local nh = hallways[nKey]
							if nh ~= nil and nh.role ~= "start" then
								touches += 1
							end
						end
						if touches >= 2 then
							local bridge = addHall(nx, nz, nil)
							connectHalls(a, bridge, d)
							addedLoopHall = true
							break
						end
					end
				end
				if addedLoopHall then
					break
				end
			end
			if not addedLoopHall then
				break
			end
			adjPairs = collectUnconnectedPairs()
		end
	end

	-- Shuffle pairs deterministically, then force minLoops longest-cycle pairs first
	for i = #adjPairs, 2, -1 do
		local j = rng:NextInteger(1, i)
		adjPairs[i], adjPairs[j] = adjPairs[j], adjPairs[i]
	end
	table.sort(adjPairs, function(p1, p2)
		local d1 = shortestHallDistanceWithoutEdge(hallways, p1.a.key, p1.b.key)
		local d2 = shortestHallDistanceWithoutEdge(hallways, p2.a.key, p2.b.key)
		if d1 ~= d2 then
			return d1 > d2
		end
		return p1.key < p2.key
	end)

	local currentLoops = countHallEdges(hallways) - #hallList + 1
	for _, pair in adjPairs do
		if bit32.band(pair.a.mask, pair.dir) ~= 0 then
			continue
		end
		if currentLoops < stageDef.minLoops or rng:NextNumber() <= effLoopChance then
			connectHalls(pair.a, pair.b, pair.dir)
			currentLoops += 1
		end
	end

	-- Compute BFS hallway distances before picking room sockets
	local reachableHalls, maxHallDist = computeHallBFS(hallways, startHall.key)
	if reachableHalls ~= #hallList then
		return nil, "disconnected_hallways"
	end
	if currentLoops < stageDef.minLoops then
		return nil, string.format("insufficient_loops(%d<%d)", currentLoops, stageDef.minLoops)
	end

	-- Step 5: Collect unique unoccupied room sockets around non-start hallways
	local candidatesByCoord: { [string]: CandidateSocket } = {}
	for i = 2, #hallList do
		local h = hallList[i]
		local hallDeg = DoorResolver.countDoors(h.mask)
		for _, d in DoorResolver.ALL_DIRS do
			if bit32.band(h.mask, d) == 0 then
				local delta = DoorResolver.DIR_DELTA[d]
				local rx, rz = h.gx + delta.dx, h.gz + delta.dz
				local rKey = DoorResolver.cellKey(rx, rz)
				if hallways[rKey] == nil then
					local sockDist = h.dist + 1
					local existing = candidatesByCoord[rKey]
					if existing == nil or sockDist > existing.dist then
						candidatesByCoord[rKey] = {
							id = "",
							parentKey = h.key,
							parentGx = h.gx,
							parentGz = h.gz,
							dirFromHall = d,
							gx = rx,
							gz = rz,
							key = rKey,
							facingDir = DoorResolver.OPPOSITE[d],
							alcoveEligible = (hallDeg == 1),
							dist = sockDist,
						}
					end
				end
			end
		end
	end

	local sockets: { CandidateSocket } = {}
	for _, s in candidatesByCoord do
		table.insert(sockets, s)
	end
	table.sort(sockets, function(a, b)
		if a.dist ~= b.dist then
			return a.dist < b.dist
		end
		return a.key < b.key
	end)
	for i, s in sockets do
		s.id = string.format("S%02d", i)
	end

	if #sockets < stageDef.roomCount then
		return nil, string.format("insufficient_sockets(%d<%d)", #sockets, stageDef.roomCount)
	end

	local maxSocketDist = 0
	for _, s in sockets do
		if s.dist > maxSocketDist then
			maxSocketDist = s.dist
		end
	end
	if maxSocketDist < stageDef.minExitDistance then
		return nil, string.format("max_dist_too_short(%d<%d)", maxSocketDist, stageDef.minExitDistance)
	end

	-- Step 6: Force-place Room_Exit & Room_Safe
	local assignedByKey: { [string]: { socket: CandidateSocket, prefabName: string, category: RoomPool.RoomCategory } } =
		{}
	local countsByName: { [string]: number } = {}

	local function assignSocket(sock: CandidateSocket, prefabName: string, category: RoomPool.RoomCategory)
		assignedByKey[sock.key] = { socket = sock, prefabName = prefabName, category = category }
		countsByName[prefabName] = (countsByName[prefabName] or 0) + 1
	end

	local exitCandidates: { CandidateSocket } = {}
	for _, s in sockets do
		if s.dist == maxSocketDist then
			table.insert(exitCandidates, s)
		end
	end
	local exitSock = exitCandidates[rng:NextInteger(1, #exitCandidates)]
	assignSocket(exitSock, "Room_Exit", "Special")

	local safeCandidates: { CandidateSocket } = {}
	for _, s in sockets do
		if assignedByKey[s.key] == nil then
			local ratio = s.dist / maxSocketDist
			if ratio >= stageDef.safeRoomRange.X - 1e-6 and ratio <= stageDef.safeRoomRange.Y + 1e-6 then
				table.insert(safeCandidates, s)
			end
		end
	end
	if #safeCandidates == 0 then
		-- Pick closest unassigned socket to midpoint of safeRoomRange
		local targetRatio = (stageDef.safeRoomRange.X + stageDef.safeRoomRange.Y) * 0.5
		local bestDelta = math.huge
		local bestSock: CandidateSocket? = nil
		for _, s in sockets do
			if assignedByKey[s.key] == nil then
				local dRatio = math.abs((s.dist / maxSocketDist) - targetRatio)
				if dRatio < bestDelta then
					bestDelta = dRatio
					bestSock = s
				end
			end
		end
		if bestSock then
			table.insert(safeCandidates, bestSock)
		end
	end
	if #safeCandidates == 0 then
		return nil, "no_safe_candidate"
	end
	local safeSock = safeCandidates[rng:NextInteger(1, #safeCandidates)]
	assignSocket(safeSock, "Room_Safe", "Special")

	-- Guarantee nearest remaining socket becomes a Standard room so rooms[1] is always Standard
	local nearestPool: { CandidateSocket } = {}
	for _, s in sockets do
		if assignedByKey[s.key] == nil then
			table.insert(nearestPool, s)
		end
	end
	table.sort(nearestPool, function(a, b)
		if a.dist ~= b.dist then
			return a.dist < b.dist
		end
		return a.id < b.id
	end)
	local firstRoomEntry = RoomPool.pickWeighted(rng, stageDef.stage, countsByName, true, false)
	if not firstRoomEntry then
		return nil, "no_standard_room_entry"
	end
	assignSocket(nearestPool[1], firstRoomEntry.prefabName, firstRoomEntry.category)

	-- Step 7: Fill remaining room slots using weighted RoomPool (alcoves preferred for rare special rooms)
	local remainingSlots = stageDef.roomCount - 3
	if remainingSlots > 0 then
		local pool: { CandidateSocket } = {}
		for _, s in sockets do
			if assignedByKey[s.key] == nil then
				table.insert(pool, s)
			end
		end
		for i = #pool, 2, -1 do
			local j = rng:NextInteger(1, i)
			pool[i], pool[j] = pool[j], pool[i]
		end
		-- Put alcove-eligible sockets first so Room_Mirror / Room_ModelSlot grab dead-ends when present
		table.sort(pool, function(a, b)
			if a.alcoveEligible ~= b.alcoveEligible then
				return a.alcoveEligible
			end
			return a.id < b.id
		end)

		local pickedSockets: { CandidateSocket } = {}
		for i = 1, math.min(remainingSlots, #pool) do
			table.insert(pickedSockets, pool[i])
		end

		for _, s in pickedSockets do
			local entry: RoomPool.RoomEntry? = nil
			if s.alcoveEligible and rng:NextNumber() < 0.70 then
				entry = RoomPool.pickWeighted(rng, stageDef.stage, countsByName, false, true)
			end
			if not entry then
				entry = RoomPool.pickWeighted(rng, stageDef.stage, countsByName, false, false)
			end
			if not entry then
				return nil, "room_pool_empty"
			end
			assignSocket(s, entry.prefabName, entry.category)
		end
	end

	-- Open parent hallway doors ONLY for assigned room sockets
	for _, rec in assignedByKey do
		local parentHall = hallways[rec.socket.parentKey]
		parentHall.mask = bit32.bor(parentHall.mask, rec.socket.dirFromHall)
	end

	-- Step 8: Resolve all hallway prefabs & validate strict invariants
	local occupied: { [string]: string } = {}
	local duplicateCoords = 0
	local manifestHalls: { ManifestHall } = {}
	local hallsByKey: { [string]: ManifestHall } = {}

	table.sort(hallList, function(a, b)
		if a.dist ~= b.dist then
			return a.dist < b.dist
		end
		return a.key < b.key
	end)

	for _, h in hallList do
		if occupied[h.key] ~= nil then
			duplicateCoords += 1
		else
			occupied[h.key] = "hall"
		end
		local resolved = DoorResolver.resolveHallway(h.mask)
		if not resolved then
			return nil, string.format("unresolvable_mask(%s=%d)", h.key, h.mask)
		end
		local mh: ManifestHall = {
			gx = h.gx,
			gz = h.gz,
			key = h.key,
			mask = h.mask,
			prefabName = resolved.prefabName,
			rotSteps = resolved.rotSteps,
			role = h.role,
			dist = h.dist,
			zone = classifyZone(h.dist, maxHallDist, h.role),
		}
		table.insert(manifestHalls, mh)
		hallsByKey[h.key] = mh
	end

	local nonExitRooms: { ManifestRoom } = {}
	local exitRoom: ManifestRoom? = nil
	local roomByKey: { [string]: ManifestRoom } = {}

	for _, rec in assignedByKey do
		local s = rec.socket
		if occupied[s.key] ~= nil then
			duplicateCoords += 1
		else
			occupied[s.key] = s.id
		end
		local rotSteps = DoorResolver.resolveRoomRotation(s.facingDir)
		if rotSteps == nil then
			return nil, "invalid_room_rotation"
		end
		local roleTag: string? = if rec.prefabName == "Room_Safe"
			then "safe"
			elseif rec.prefabName == "Room_Exit" then "exit"
			else nil
		local mr: ManifestRoom = {
			index = 0,
			id = s.id,
			parentKey = s.parentKey,
			parentGx = s.parentGx,
			parentGz = s.parentGz,
			dirFromHall = s.dirFromHall,
			gx = s.gx,
			gz = s.gz,
			key = s.key,
			facingDir = s.facingDir,
			rotSteps = rotSteps,
			prefabName = rec.prefabName,
			category = rec.category,
			alcoveEligible = s.alcoveEligible,
			dist = s.dist,
			zone = classifyZone(s.dist, maxSocketDist, roleTag),
		}
		roomByKey[s.key] = mr
		if rec.prefabName == "Room_Exit" then
			exitRoom = mr
		else
			table.insert(nonExitRooms, mr)
		end
	end

	table.sort(nonExitRooms, function(a, b)
		if a.dist ~= b.dist then
			return a.dist < b.dist
		end
		return a.id < b.id
	end)

	local orderedRooms: { ManifestRoom } = {}
	for i, r in nonExitRooms do
		r.index = i
		table.insert(orderedRooms, r)
	end
	if not exitRoom then
		return nil, "missing_exit_room"
	end
	exitRoom.index = #orderedRooms + 1
	table.insert(orderedRooms, exitRoom)

	-- Step 9: Reciprocal edge & BFS reachability validation
	local nonReciprocal = 0
	for _, mh in manifestHalls do
		for _, d in DoorResolver.ALL_DIRS do
			if bit32.band(mh.mask, d) ~= 0 then
				local delta = DoorResolver.DIR_DELTA[d]
				local nKey = DoorResolver.cellKey(mh.gx + delta.dx, mh.gz + delta.dz)
				local nh = hallsByKey[nKey]
				local nr = roomByKey[nKey]
				if nh ~= nil then
					if bit32.band(nh.mask, DoorResolver.OPPOSITE[d]) == 0 then
						nonReciprocal += 1
					end
				elseif nr ~= nil then
					if nr.parentKey ~= mh.key or nr.dirFromHall ~= d then
						nonReciprocal += 1
					end
				else
					nonReciprocal += 1
				end
			end
		end
	end

	local reachableRooms = 0
	for _, r in orderedRooms do
		local parent = hallsByKey[r.parentKey]
		if parent and parent.dist >= 0 and bit32.band(parent.mask, r.dirFromHall) ~= 0 then
			reachableRooms += 1
		end
	end

	local finalLoops = countHallEdges(hallways) - #manifestHalls + 1

	if duplicateCoords > 0 then
		return nil, "duplicate_coords"
	elseif nonReciprocal > 0 then
		return nil, "non_reciprocal_edges"
	elseif reachableRooms ~= #orderedRooms or #orderedRooms ~= stageDef.roomCount then
		return nil, "unreachable_or_wrong_room_count"
	elseif orderedRooms[1].category ~= "Standard" then
		return nil, "room1_not_standard"
	elseif exitRoom.dist < stageDef.minExitDistance then
		return nil, "exit_too_close"
	elseif finalLoops < stageDef.minLoops then
		return nil, "loop_validation_failed"
	end

	local themeId = StageConfig.pickTheme(stageDef, rng)
	local sig = buildManifestSignature(manifestHalls, orderedRooms)

	local manifest: LayoutManifest = {
		seed = baseSeed,
		resolvedSeed = resolvedSeed,
		attempt = attempt,
		usedFallback = false,
		stage = stageDef.stage,
		archetype = archetype.name,
		themeId = themeId,
		cellSize = Config.CELL,
		startKey = startHall.key,
		hallways = manifestHalls,
		hallwaysByKey = hallsByKey,
		rooms = orderedRooms,
		ventLinks = {},
		lockedDoors = {},
		generatorRoomIndices = {},
		stats = {
			totalHallways = #manifestHalls,
			reachableHallways = reachableHalls,
			totalRooms = #orderedRooms,
			reachableRooms = reachableRooms,
			duplicateCoords = duplicateCoords,
			nonReciprocalEdges = nonReciprocal,
			loopCount = finalLoops,
			maxDist = maxSocketDist,
			exitDist = exitRoom.dist,
			ventCount = 0,
			lockedDoorCount = 0,
			generatorCount = 0,
		},
		signature = sig,
	}

	-- Step 10: Wire cross-room escape vents (players only; hopDistance >= 3)
	if stageDef.ventLinks > 0 and #orderedRooms >= 4 then
		local usedVent: { [number]: boolean } = {}
		local shallowList: { ManifestRoom } = {}
		local deepList: { ManifestRoom } = {}
		for _, r in orderedRooms do
			if r.dist <= math.ceil(maxSocketDist * 0.55) then
				table.insert(shallowList, r)
			else
				table.insert(deepList, r)
			end
		end
		for i = #shallowList, 2, -1 do
			local j = rng:NextInteger(1, i)
			shallowList[i], shallowList[j] = shallowList[j], shallowList[i]
		end
		for i = #deepList, 2, -1 do
			local j = rng:NextInteger(1, i)
			deepList[i], deepList[j] = deepList[j], deepList[i]
		end
		for _, deepR in deepList do
			if #manifest.ventLinks >= stageDef.ventLinks then
				break
			end
			if usedVent[deepR.index] then
				continue
			end
			for _, shallowR in shallowList do
				if not usedVent[shallowR.index] and shallowR.index ~= deepR.index then
					local hops = GraphGenerator.hopDistance(manifest, shallowR.key, deepR.key)
					if hops >= 3 and hops < math.huge then
						usedVent[deepR.index] = true
						usedVent[shallowR.index] = true
						table.insert(manifest.ventLinks, {
							id = string.format("Vent_%d", #manifest.ventLinks + 1),
							roomAIndex = shallowR.index,
							roomAKey = shallowR.key,
							roomBIndex = deepR.index,
							roomBKey = deepR.key,
							hopDistance = hops,
						})
						break
					end
				end
			end
		end
		manifest.stats.ventCount = #manifest.ventLinks
	end

	-- Step 11: Color-coded locked doors with guaranteed soft-lock-free key placement
	if stageDef.lockedDoorCount > 0 then
		local lockCandidates: { ManifestRoom } = {}
		for _, r in orderedRooms do
			if r.index ~= 1 and RoomPool.isLockable(r.prefabName) then
				table.insert(lockCandidates, r)
			end
		end
		table.sort(lockCandidates, function(a, b)
			local pa = if a.alcoveEligible then 2 elseif a.category == "Special" then 1 else 0
			local pb = if b.alcoveEligible then 2 elseif b.category == "Special" then 1 else 0
			if pa ~= pb then
				return pa > pb
			end
			return a.dist > b.dist
		end)

		-- Reserve ALL locked room indices BEFORE placing any key to guarantee zero cyclic locks
		local lockedIdxSet: { [number]: boolean } = {}
		local targetLocks = math.min(stageDef.lockedDoorCount, #lockCandidates, #LOCK_COLORS)
		for i = 1, targetLocks do
			lockedIdxSet[lockCandidates[i].index] = true
		end
		for i = 1, targetLocks do
			local lockedRm = lockCandidates[i]
			-- Key must spawn strictly in an UNLOCKED, non-Exit, non-Safe room (prefer dist <= lockedRm.dist)
			local keyCandidates: { ManifestRoom } = {}
			for _, r in orderedRooms do
				if
					r.index ~= lockedRm.index
					and r.prefabName ~= "Room_Safe"
					and r.prefabName ~= "Room_Exit"
					and not lockedIdxSet[r.index]
				then
					table.insert(keyCandidates, r)
				end
			end
			if #keyCandidates == 0 then
				lockedIdxSet[lockedRm.index] = nil
				break
			end
			local bestKeyRm: ManifestRoom? = nil
			local earlier: { ManifestRoom } = {}
			for _, k in keyCandidates do
				if k.dist <= lockedRm.dist then
					table.insert(earlier, k)
				end
			end
			local pickPool = if #earlier > 0 then earlier else keyCandidates
			bestKeyRm = pickPool[rng:NextInteger(1, #pickPool)]
			if bestKeyRm then
				table.insert(manifest.lockedDoors, {
					id = string.format("Lock_%d", i),
					color = LOCK_COLORS[i],
					lockedRoomIndex = lockedRm.index,
					lockedRoomKey = lockedRm.key,
					keyRoomIndex = bestKeyRm.index,
					keyRoomKey = bestKeyRm.key,
				})
			end
		end
		manifest.stats.lockedDoorCount = #manifest.lockedDoors
	end

	-- Step 12: Stage 3+ noisy crank generator room selection (prefer Room_Generator, never Safe/Exit)
	if stageDef.requiresGenerator and stageDef.generatorCount > 0 then
		local genCandidates: { ManifestRoom } = {}
		for _, r in orderedRooms do
			if r.prefabName ~= "Room_Safe" and r.prefabName ~= "Room_Exit" and r.index ~= 1 then
				table.insert(genCandidates, r)
			end
		end
		table.sort(genCandidates, function(a, b)
			local pa = if a.prefabName == "Room_Generator" then 1 else 0
			local pb = if b.prefabName == "Room_Generator" then 1 else 0
			if pa ~= pb then
				return pa > pb
			end
			return a.dist > b.dist
		end)
		for i = 1, math.min(stageDef.generatorCount, #genCandidates) do
			table.insert(manifest.generatorRoomIndices, genCandidates[i].index)
		end
		manifest.stats.generatorCount = #manifest.generatorRoomIndices
	end

	-- Refresh signature with gameplay features so identical seeds stay 100% deterministic
	local featureParts = { manifest.signature, "A:" .. manifest.archetype }
	for _, v in manifest.ventLinks do
		table.insert(featureParts, string.format("V:%d-%d", v.roomAIndex, v.roomBIndex))
	end
	for _, lk in manifest.lockedDoors do
		table.insert(featureParts, string.format("L:%s@%d<K%d", lk.color, lk.lockedRoomIndex, lk.keyRoomIndex))
	end
	for _, gi in manifest.generatorRoomIndices do
		table.insert(featureParts, string.format("G:%d", gi))
	end
	manifest.signature = table.concat(featureParts, "|")

	return manifest, nil
end

local function buildFallbackManifest(seed: number, stageDef: StageConfig.StageDef): LayoutManifest
	local spine = HallwaySpineV1.buildAndValidate()
	local assignment = RoomAssignment.assign(spine, seed)
	local rng = Random.new(seed)

	local halls: { ManifestHall } = {}
	local hallsByKey: { [string]: ManifestHall } = {}
	local draftHalls: { [string]: DraftHall } = {}

	for _, cell in spine.hallwayList do
		local resolved = DoorResolver.resolveHallway(cell.mask)
		assert(resolved ~= nil, "GraphGenerator fallback: unresolvable mask")
		draftHalls[cell.key] = {
			gx = cell.gx,
			gz = cell.gz,
			key = cell.key,
			mask = cell.mask,
			role = cell.role,
			dist = cell.dist,
		}
		local mh: ManifestHall = {
			gx = cell.gx,
			gz = cell.gz,
			key = cell.key,
			mask = cell.mask,
			prefabName = resolved.prefabName,
			rotSteps = resolved.rotSteps,
			role = cell.role,
			dist = cell.dist,
			zone = classifyZone(cell.dist, spine.stats.maxSocketDist, cell.role),
		}
		table.insert(halls, mh)
		hallsByKey[cell.key] = mh
	end

	table.sort(halls, function(a, b)
		if a.dist ~= b.dist then
			return a.dist < b.dist
		end
		return a.key < b.key
	end)

	local rooms: { ManifestRoom } = {}
	local exitDist = 0
	for _, r in assignment.orderedRooms do
		local roleTag: string? = if r.prefabName == "Room_Safe"
			then "safe"
			elseif r.prefabName == "Room_Exit" then "exit"
			else nil
		if r.prefabName == "Room_Exit" then
			exitDist = r.socket.socketDist
		end
		table.insert(rooms, {
			index = r.index,
			id = r.socket.id,
			parentKey = r.socket.parentKey,
			parentGx = r.socket.parentGx,
			parentGz = r.socket.parentGz,
			dirFromHall = r.socket.dirFromHall,
			gx = r.socket.roomGx,
			gz = r.socket.roomGz,
			key = r.socket.roomKey,
			facingDir = r.socket.roomFacingDir,
			rotSteps = r.rotSteps,
			prefabName = r.prefabName,
			category = r.category,
			alcoveEligible = r.socket.alcoveEligible,
			dist = r.socket.socketDist,
			zone = classifyZone(r.socket.socketDist, spine.stats.maxSocketDist, roleTag),
		})
	end

	local loops = countHallEdges(draftHalls) - #halls + 1
	local themeId = StageConfig.pickTheme(stageDef, rng)
	return {
		seed = seed,
		resolvedSeed = seed,
		attempt = Config.MAX_GEN_ATTEMPTS + 1,
		usedFallback = true,
		stage = stageDef.stage,
		archetype = "Fallback Spine",
		themeId = themeId,
		cellSize = Config.CELL,
		startKey = spine.startKey,
		hallways = halls,
		hallwaysByKey = hallsByKey,
		rooms = rooms,
		ventLinks = {},
		lockedDoors = {},
		generatorRoomIndices = {},
		stats = {
			totalHallways = #halls,
			reachableHallways = spine.stats.reachableHallwayCells,
			totalRooms = #rooms,
			reachableRooms = spine.stats.reachableRoomSockets,
			duplicateCoords = spine.stats.duplicateCoords,
			nonReciprocalEdges = spine.stats.nonReciprocalEdges,
			loopCount = loops,
			maxDist = spine.stats.maxSocketDist,
			exitDist = exitDist,
			ventCount = 0,
			lockedDoorCount = 0,
			generatorCount = 0,
		},
		signature = buildManifestSignature(halls, rooms),
	}
end

function GraphGenerator.generate(stage: number?, seed: number?): LayoutManifest
	local stageDef = StageConfig.get(stage or 1)
	local baseSeed = if typeof(seed) == "number" then math.floor(seed) else Random.new():NextInteger(100000, 9999999)

	for attempt = 1, Config.MAX_GEN_ATTEMPTS do
		local manifest, reason = tryGenerateAttempt(baseSeed, attempt, stageDef)
		if manifest ~= nil then
			return manifest
		end
		if attempt == Config.MAX_GEN_ATTEMPTS then
			warn(
				string.format(
					"[GraphGenerator] Stage %d seed=%d failed %d attempts (last=%s) — falling back to HallwaySpineV1",
					stageDef.stage,
					baseSeed,
					attempt,
					tostring(reason)
				)
			)
		end
	end

	return buildFallbackManifest(baseSeed, stageDef)
end

-- Computes BFS hop distance between any two cells (hallways or rooms) on the manifest.
-- Used by SoundEventBus so enemies hear sounds attenuated through rooms & doors.
function GraphGenerator.hopDistance(manifest: LayoutManifest, keyA: string, keyB: string): number
	if keyA == keyB then
		return 0
	end
	local roomParent: { [string]: string } = {}
	for _, r in manifest.rooms do
		roomParent[r.key] = r.parentKey
	end

	local startHall = if manifest.hallwaysByKey[keyA] then keyA else roomParent[keyA]
	local goalHall = if manifest.hallwaysByKey[keyB] then keyB else roomParent[keyB]
	if not startHall or not goalHall then
		return math.huge
	end

	local extraHops = (if startHall ~= keyA then 1 else 0) + (if goalHall ~= keyB then 1 else 0)
	if startHall == goalHall then
		return extraHops
	end

	local dist: { [string]: number } = { [startHall] = 0 }
	local queue: { string } = { startHall }
	local head = 1
	while head <= #queue do
		local curKey = queue[head]
		head += 1
		local cur = manifest.hallwaysByKey[curKey]
		for _, d in DoorResolver.ALL_DIRS do
			if bit32.band(cur.mask, d) ~= 0 then
				local delta = DoorResolver.DIR_DELTA[d]
				local nKey = DoorResolver.cellKey(cur.gx + delta.dx, cur.gz + delta.dz)
				if manifest.hallwaysByKey[nKey] ~= nil and dist[nKey] == nil then
					if nKey == goalHall then
						return dist[curKey] + 1 + extraHops
					end
					dist[nKey] = dist[curKey] + 1
					table.insert(queue, nKey)
				end
			end
		end
	end
	return math.huge
end

return GraphGenerator
