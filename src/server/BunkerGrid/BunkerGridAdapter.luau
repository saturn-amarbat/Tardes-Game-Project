--!strict
--[[
  BunkerGridAdapter  –  Live compatibility adapter between BunkerGrid v3 and
  Tardes' existing MatchScaleManager / ClueSystem / MaintenanceBay / SurveyGallery /
  SafeRoomService / ObjectivePickups / ExitGate / SquadFall contracts.

  Wires all modular systems cleanly (coupled via contracts, never fragile):
    - AssetRegistry (empty drop-in folders for Blender Theme/Object/NPC skins)
    - GraphGenerator (6 archetypes, loops, cross-room vents, soft-lock-proof colored locks, S3+ generators)
    - RoomSkinApplier (zero-collision art kits, PlaceholderArt fallback)
    - SpawnTableService (shared-squad salvage glints + darkness pockets)
    - LockedDoorService (Amber/Crimson/Cobalt doors + keys + vents + noisy crank generators)
    - StunGunService (single-charge CS2-style taser)
    - Battery pickups (Object_Battery, +35% partial charge)
    - NPCSkeletonFactory (Drive art-matched skeletons when no drop-in mesh exists)
    - StalkerController (6-legged/legacy Stalker + SoundEventBus hearing + stun)
    - CallerNPCService (Balloon Boy / Facehugger synergy spawning >= 3 clues)
    - HidingService (Closet / Desk / Toilet / WallCrack)
    - SprintSoundService (server velocity footsteps)
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local AssetRegistry = require(script.Parent.AssetRegistry)
local CallerNPCService = require(script.Parent.CallerNPCService)
local Config = require(script.Parent.Config)
local DoorResolver = require(script.Parent.DoorResolver)
local GraphGenerator = require(script.Parent.GraphGenerator)
local HidingService = require(script.Parent.Parent.HidingService)
local InteractionRouter = require(script.Parent.Parent.InteractionRouter)
local LockedDoorService = require(script.Parent.LockedDoorService)
local NPCSkeletonFactory = require(script.Parent.NPCSkeletonFactory)
local ObjectLibrary = require(script.Parent.ObjectLibrary)
local PrefabLibrary = require(script.Parent.PrefabLibrary)
local ReachabilityValidator = require(script.Parent.ReachabilityValidator)
local RoomSkinApplier = require(script.Parent.RoomSkinApplier)
local SoundEventBus = require(script.Parent.Parent.SoundEventBus)
local SpawnTableService = require(script.Parent.SpawnTableService)
local SprintSoundService = require(script.Parent.Parent.SprintSoundService)
local StageConfig = require(script.Parent.StageConfig)
local StalkerController = require(script.Parent.StalkerController)
local StalkerNavigator = require(script.Parent.StalkerNavigator)
local StunGunService = require(script.Parent.StunGunService)

local BunkerGridAdapter = {}

local ORIGIN = CFrame.new(0, 38, -160)
local PARTIAL_BATTERY_RECHARGE = 35

export type BuildResult = {
	rooms: { Model },
	hallways: { [string]: Model },
	startHall: Model?,
	manifest: GraphGenerator.LayoutManifest,
	spawnResult: SpawnTableService.SpawnResult,
	hidingHandle: HidingService.HidingHandle,
	interactablesHandle: LockedDoorService.MapInteractablesHandle,
	stunGunHandle: StunGunService.StunGunHandle,
	callerHandle: CallerNPCService.CallerHandle,
	stalker: StalkerController.ControllerHandle?,
	destroy: () -> (),
}

local activeDestroy: (() -> ())? = nil

local function makeCellResolver(origin: CFrame): (Vector3) -> string?
	return function(worldPos: Vector3): string?
		local localPos = origin:PointToObjectSpace(worldPos)
		local gx = math.floor((localPos.X + Config.CELL * 0.5) / Config.CELL)
		local gz = math.floor((localPos.Z + Config.CELL * 0.5) / Config.CELL)
		return DoorResolver.cellKey(gx, gz)
	end
end

local function ensureFlickerRemote(): RemoteEvent
	local remotes = ReplicatedStorage:FindFirstChild("FlashlightRemotes")
	if not remotes then
		remotes = Instance.new("Folder")
		remotes.Name = "FlashlightRemotes"
		remotes.Parent = ReplicatedStorage
	end
	local ev = remotes:FindFirstChild("FlickerRequest")
	if ev and ev:IsA("RemoteEvent") then
		return ev
	end
	local created = Instance.new("RemoteEvent")
	created.Name = "FlickerRequest"
	created.Parent = remotes
	return created
end

local function replicateManifestSummary(manifest: GraphGenerator.LayoutManifest)
	local matchRemotes = ReplicatedStorage:FindFirstChild("MatchRemotes")
	if not matchRemotes then
		return
	end
	local compactHalls: { { k: string, p: string, r: number, z: string } } = {}
	for _, h in manifest.hallways do
		table.insert(compactHalls, { k = h.key, p = h.prefabName, r = h.rotSteps, z = h.zone })
	end
	local compactRooms: { { i: number, k: string, p: string, r: number, z: string } } = {}
	for _, rm in manifest.rooms do
		table.insert(compactRooms, { i = rm.index, k = rm.key, p = rm.prefabName, r = rm.rotSteps, z = rm.zone })
	end

	local payload = {
		seed = manifest.seed,
		resolvedSeed = manifest.resolvedSeed,
		stage = manifest.stage,
		archetype = manifest.archetype,
		themeId = manifest.themeId,
		cellSize = manifest.cellSize,
		hallways = compactHalls,
		rooms = compactRooms,
		vents = manifest.stats.ventCount,
		locks = manifest.stats.lockedDoorCount,
		generators = manifest.stats.generatorCount,
	}

	local ok, encoded = pcall(function()
		return HttpService:JSONEncode(payload)
	end)
	if ok then
		matchRemotes:SetAttribute("LayoutManifest", encoded)
	end
	matchRemotes:SetAttribute("Stage", manifest.stage)
	matchRemotes:SetAttribute("Archetype", manifest.archetype)
	matchRemotes:SetAttribute("ThemeId", manifest.themeId)
	matchRemotes:SetAttribute("MazeSeed", manifest.resolvedSeed)
end

local function spawnBatteryPickups(rooms: { Model }, count: number, rng: Random): (() -> (), number)
	local owned: { Instance } = {}
	local unregisters: { () -> () } = {}
	local anchors: { BasePart } = {}

	for _, rm in rooms do
		if rm:GetAttribute("SafeRoom") == true then
			continue
		end
		for _, c in rm:GetChildren() do
			if c:IsA("BasePart") and c.Name:sub(1, 11) == "PropAnchor_" then
				table.insert(anchors, c)
			end
		end
	end
	for i = #anchors, 2, -1 do
		local j = rng:NextInteger(1, i)
		anchors[i], anchors[j] = anchors[j], anchors[i]
	end

	local spawned = 0
	for i = 1, math.min(count, #anchors) do
		local anchor = anchors[i]
		local bat = ObjectLibrary.buildBattery()
		bat:PivotTo(anchor.CFrame * CFrame.new(0, 0.05, 0))
		bat.Parent = anchor.Parent
		table.insert(owned, bat)

		local target = bat.PrimaryPart :: BasePart
		local mount = Instance.new("Attachment")
		mount.Name = "PromptMount"
		mount.Parent = target

		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = string.format("Take Battery (+%d%%)", PARTIAL_BATTERY_RECHARGE)
		prompt.ObjectText = "Partial Cell"
		prompt.HoldDuration = 0.2
		prompt.MaxActivationDistance = 7
		prompt.RequiresLineOfSight = true
		prompt.Parent = mount

		table.insert(
			unregisters,
			InteractionRouter.register(prompt, {
				targetPart = target,
				onTriggered = function(player: Player)
					if bat:GetAttribute("Collected") == true then
						return
					end
					bat:SetAttribute("Collected", true)
					prompt.Enabled = false
					local shopRemotes = ReplicatedStorage:FindFirstChild("ShopRemotes")
					local ev = shopRemotes and shopRemotes:FindFirstChild("BatteryGiftReceived")
					if ev and ev:IsA("RemoteEvent") then
						ev:FireClient(player, PARTIAL_BATTERY_RECHARGE)
					end
					SoundEventBus.emit(target.Position, SoundEventBus.LOUDNESS.PICKUP_CLINK, "battery_pickup", player)
					bat:Destroy()
				end,
			})
		)
		spawned += 1
	end

	return function()
		for _, u in unregisters do
			u()
		end
		for _, item in owned do
			if item.Parent then
				item:Destroy()
			end
		end
	end,
		spawned
end

local function spawnAmbientToads(rooms: { Model }, npcFolder: Folder, rng: Random)
	local npcModels = ReplicatedStorage:FindFirstChild("NPCModels")
	local template = npcModels and npcModels:FindFirstChild("ToadPassiveNPC")
	local dropIn = AssetRegistry.findDropInAsset(AssetRegistry.NPC_SKINS_FOLDER, "ToadPassiveNPC")
	local count = rng:NextInteger(2, 3)
	local earlyEnd = math.max(1, math.floor(#rooms / 3))
	local sounds = Workspace:FindFirstChild("Sounds")
	local templateCroak = sounds and sounds:FindFirstChild("ToadCroak") :: Sound?

	for i = 1, count do
		local room = rooms[((i - 1) % earlyEnd) + 1]
		if not room or room:GetAttribute("SafeRoom") == true then
			continue
		end
		local pt = ReachabilityValidator.findWalkablePoint(
			room,
			Vector3.new(rng:NextInteger(-5, 5), 0, rng:NextInteger(-5, 5))
		)
		if not pt then
			continue
		end

		local toad: Model
		if dropIn and dropIn:IsA("Model") then
			toad = dropIn:Clone()
		elseif template and template:IsA("Model") then
			toad = template:Clone()
		else
			toad = NPCSkeletonFactory.buildToadSkeleton()
		end

		toad.Name = "ToadPassiveNPC"
		toad:PivotTo(CFrame.new(pt))
		toad.Parent = npcFolder

		if templateCroak and toad.PrimaryPart then
			local croak = templateCroak:Clone()
			croak.Volume = 0.32
			croak.RollOffMode = Enum.RollOffMode.InverseTapered
			croak.RollOffMinDistance = 4
			croak.RollOffMaxDistance = 24
			croak.Parent = toad.PrimaryPart
			task.spawn(function()
				while toad.Parent do
					task.wait(8 + math.random() * 5)
					if not toad.Parent or not toad.PrimaryPart then
						break
					end
					local pos = toad.PrimaryPart.Position
					for _, p in Players:GetPlayers() do
						local hrp = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
						if
							p:GetAttribute("DungeonEntered") == true
							and hrp
							and hrp:IsA("BasePart")
							and (hrp.Position - pos).Magnitude <= 28
						then
							croak.PlaybackSpeed = 0.95 + math.random() * 0.15
							croak:Play()
							break
						end
					end
				end
			end)
		end
	end
end

local function spawnScareEntities(rooms: { Model }, npcFolder: Folder, rng: Random): { RBXScriptConnection }
	local conns: { RBXScriptConnection } = {}
	local npcModels = ReplicatedStorage:FindFirstChild("NPCModels")
	local template = npcModels and npcModels:FindFirstChild("RoomInstanceNPC")
	local dropIn = AssetRegistry.findDropInAsset(AssetRegistry.NPC_SKINS_FOLDER, "RoomInstanceNPC")
	local flickerRemote = ensureFlickerRemote()

	for _, room in rooms do
		if room:GetAttribute("SafeRoom") == true then
			continue
		end
		local scareMarker = room:FindFirstChild("ScareSpawn", true)
		if not scareMarker or not scareMarker:IsA("BasePart") or rng:NextNumber() > 0.45 then
			continue
		end

		local npc: Model
		if dropIn and dropIn:IsA("Model") then
			npc = dropIn:Clone()
		elseif template and template:IsA("Model") then
			npc = template:Clone()
		else
			npc = NPCSkeletonFactory.buildRoomInstanceSkeleton()
		end

		npc.Name = "RoomInstanceNPC"
		npc:PivotTo(scareMarker.CFrame + Vector3.yAxis * 1.0)
		npc.Parent = npcFolder

		local lastScare = 0
		local conn: RBXScriptConnection? = nil
		conn = RunService.Heartbeat:Connect(function()
			if not npc.Parent then
				if conn then
					conn:Disconnect()
				end
				return
			end
			local now = os.clock()
			if now - lastScare < 30 then
				return
			end
			local pos = npc:GetPivot().Position
			for _, p in Players:GetPlayers() do
				if p:GetAttribute("IsHiding") == true or p:GetAttribute("InSafeRoom") == true then
					continue
				end
				local hrp = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
				if hrp and hrp:IsA("BasePart") and (hrp.Position - pos).Magnitude < 6 then
					lastScare = now
					flickerRemote:FireClient(p, 1.5, 0.7, 12)
					SoundEventBus.emit(pos, SoundEventBus.LOUDNESS.JUMPSCARE, "jumpscare", p)
					task.spawn(function()
						local body = npc.PrimaryPart
						if not body then
							return
						end
						body.Transparency = 0
						task.wait(0.15)
						if npc.PrimaryPart then
							npc.PrimaryPart.Transparency = 0.5
						end
					end)
					break
				end
			end
		end)
		if conn then
			table.insert(conns, conn)
		end
	end

	return conns
end

function BunkerGridAdapter.destroy()
	if activeDestroy then
		local fn = activeDestroy
		activeDestroy = nil
		fn()
	end
end

function BunkerGridAdapter.build(stage: number?, seed: number?, originOverride: CFrame?): BuildResult
	BunkerGridAdapter.destroy()
	AssetRegistry.ensureEmptyDropInFolders()

	local origin = originOverride or ORIGIN
	local stageDef = StageConfig.get(stage or 1)
	local prefabFolder = PrefabLibrary.ensureUpToDate()
	local manifest = GraphGenerator.generate(stageDef.stage, seed)
	local rng = Random.new(manifest.resolvedSeed + 9001)

	local dungeonFolder = Workspace:FindFirstChild("GeneratedDungeon")
	if not dungeonFolder then
		dungeonFolder = Instance.new("Folder")
		dungeonFolder.Name = "GeneratedDungeon"
		dungeonFolder.Parent = Workspace
	else
		dungeonFolder:ClearAllChildren()
	end

	dungeonFolder:SetAttribute("BunkerGridActive", true)
	dungeonFolder:SetAttribute("Stage", manifest.stage)
	dungeonFolder:SetAttribute("Archetype", manifest.archetype)
	dungeonFolder:SetAttribute("MazeSeed", manifest.resolvedSeed)
	dungeonFolder:SetAttribute("ThemeId", manifest.themeId)
	dungeonFolder:SetAttribute("UsedFallback", manifest.usedFallback)
	Workspace:SetAttribute(
		"MazeVariation",
		string.format("BunkerGrid S%d | %s | %s", manifest.stage, manifest.archetype, manifest.themeId)
	)

	local prefabByModel: { [Model]: string } = {}
	local hallModels: { [string]: Model } = {}
	local startHall: Model? = nil

	for _, h in manifest.hallways do
		local template = prefabFolder:FindFirstChild(h.prefabName)
		assert(template ~= nil and template:IsA("Model"), "Missing hallway prefab: " .. h.prefabName)
		local clone = template:Clone()
		clone.Name = string.format("Hall_%s_%s", h.key, h.prefabName)
		clone.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
		clone:SetAttribute("GridKey", h.key)
		clone:SetAttribute("ZoneType", h.zone)
		clone:PivotTo(DoorResolver.cellCFrame(origin, h.gx, h.gz, h.rotSteps))
		clone.Parent = dungeonFolder
		hallModels[h.key] = clone
		prefabByModel[clone] = h.prefabName
		if h.role == "start" then
			startHall = clone
		end
	end

	local roomModelsByIndex: { [number]: Model } = {}
	local orderedRooms: { Model } = {}

	for _, r in manifest.rooms do
		local template = prefabFolder:FindFirstChild(r.prefabName)
		assert(template ~= nil and template:IsA("Model"), "Missing room prefab: " .. r.prefabName)
		local clone = template:Clone()
		clone.Name = string.format("Room_%02d_%s", r.index, r.prefabName)
		clone.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
		clone:SetAttribute("GridKey", r.key)
		clone:SetAttribute("ZoneType", r.zone)
		clone:SetAttribute("RoomIndex", r.index)
		clone:PivotTo(DoorResolver.cellCFrame(origin, r.gx, r.gz, r.rotSteps))
		clone.Parent = dungeonFolder
		roomModelsByIndex[r.index] = clone
		table.insert(orderedRooms, clone)
		prefabByModel[clone] = r.prefabName
	end

	local themeFolder, skinnedCount, fallbackCount =
		RoomSkinApplier.applyToContainer(dungeonFolder, prefabByModel, manifest.themeId)

	SoundEventBus.setManifest(manifest, makeCellResolver(origin))
	replicateManifestSummary(manifest)

	local spawnResult = SpawnTableService.populate(
		manifest,
		roomModelsByIndex,
		hallModels,
		themeFolder,
		function(pos: Vector3, cellKey: string, player: Player)
			SoundEventBus.emit(pos, SoundEventBus.LOUDNESS.PICKUP_CLINK, "loot_salvage", player, cellKey)
		end
	)

	local interactablesHandle = LockedDoorService.install(manifest, roomModelsByIndex, manifest.resolvedSeed)
	local destroyBatteries, batteryCount = spawnBatteryPickups(orderedRooms, stageDef.batteryCount, rng)

	local npcFolder = Workspace:FindFirstChild("NPCs")
	if not npcFolder then
		npcFolder = Instance.new("Folder")
		npcFolder.Name = "NPCs"
		npcFolder.Parent = Workspace
	else
		npcFolder:ClearAllChildren()
	end

	spawnAmbientToads(orderedRooms, npcFolder :: Folder, rng)
	local scareConns = spawnScareEntities(orderedRooms, npcFolder :: Folder, rng)

	local patrolPoints: { Vector3 } = {}
	for _, h in manifest.hallways do
		if h.role ~= "start" then
			local model = hallModels[h.key]
			local pt = model and ReachabilityValidator.findWalkablePoint(model)
			if pt then
				table.insert(patrolPoints, pt)
			end
		end
	end

	local spineLike = {
		startKey = manifest.startKey,
		hallways = manifest.hallwaysByKey :: any,
		hallwayList = manifest.hallways :: any,
		sockets = {} :: any,
		stats = {
			totalHallwayCells = manifest.stats.totalHallways,
			reachableHallwayCells = manifest.stats.reachableHallways,
			totalRoomSockets = manifest.stats.totalRooms,
			reachableRoomSockets = manifest.stats.reachableRooms,
			reservedAlcoveCandidates = 0,
			maxSocketDist = manifest.stats.maxDist,
			uniqueOccupiedCoords = manifest.stats.totalHallways + manifest.stats.totalRooms,
			duplicateCoords = manifest.stats.duplicateCoords,
			disconnectedCells = 0,
			nonReciprocalEdges = manifest.stats.nonReciprocalEdges,
			qualifyingChaseLoops = manifest.stats.loopCount,
		},
	}

	local spawnCandidate =
		StalkerNavigator.selectEligibleMonsterSpawn(spineLike :: any, dungeonFolder, manifest.resolvedSeed)
	local stalkerSpawnPos = if spawnCandidate
		then spawnCandidate.worldPosition + Vector3.new(0, 3.2, 0)
		elseif #patrolPoints > 0 then patrolPoints[#patrolPoints] + Vector3.new(0, 3.2, 0)
		else origin.Position + Vector3.new(Config.CELL, 3.7, 0)

	local stalkerHandle = StalkerController.create({
		container = dungeonFolder,
		npcFolder = npcFolder :: Folder,
		spawnCF = CFrame.new(stalkerSpawnPos),
		patrolPoints = patrolPoints,
		stage = manifest.stage,
		skinId = Config.DEFAULT_MONSTER_SKIN,
		runId = string.format("stage%d_seed%d", manifest.stage, manifest.resolvedSeed),
	})

	local stunGunHandle =
		StunGunService.install(orderedRooms, stageDef.stunGunCount, manifest.resolvedSeed, stalkerHandle.stun)
	local callerHandle = CallerNPCService.start({
		stage = manifest.stage,
		rooms = orderedRooms,
		npcFolder = npcFolder :: Folder,
		getStalkerPos = function()
			return if stalkerHandle.stalker.Parent then stalkerHandle.stalker:GetPivot().Position else nil
		end,
	})
	local hidingHandle = HidingService.install(dungeonFolder, stalkerHandle.wasWitnessed)
	local stopSprintSound = SprintSoundService.start()

	local function destroy()
		stopSprintSound()
		hidingHandle.destroy()
		callerHandle.destroy()
		stunGunHandle.destroy()
		destroyBatteries()
		interactablesHandle.destroy()
		stalkerHandle.destroy()
		spawnResult.destroy()
		for _, conn in scareConns do
			conn:Disconnect()
		end
		SoundEventBus.clear()
		local mr = ReplicatedStorage:FindFirstChild("MatchRemotes")
		if mr then
			mr:SetAttribute("GeneratorsRequired", 0)
			mr:SetAttribute("GeneratorsDone", 0)
		end
	end
	activeDestroy = destroy

	print(
		string.format(
			"[BunkerGridAdapter] S%d '%s' | seed=%d | theme=%s (%d/%d) | %dh+%dr | loops=%d vents=%d locks=%d gens=%d | loot=%d bats=%d stun=%d hide=%d | lights=%d/%d",
			manifest.stage,
			manifest.archetype,
			manifest.resolvedSeed,
			manifest.themeId,
			skinnedCount,
			fallbackCount,
			manifest.stats.totalHallways,
			manifest.stats.totalRooms,
			manifest.stats.loopCount,
			interactablesHandle.vents,
			interactablesHandle.lockedDoors,
			interactablesHandle.generators,
			spawnResult.lootSpawned,
			batteryCount,
			stunGunHandle.spawned,
			hidingHandle.spotCount,
			spawnResult.lightsLit,
			spawnResult.lightsDark
		)
	)

	return {
		rooms = orderedRooms,
		hallways = hallModels,
		startHall = startHall,
		manifest = manifest,
		spawnResult = spawnResult,
		hidingHandle = hidingHandle,
		interactablesHandle = interactablesHandle,
		stunGunHandle = stunGunHandle,
		callerHandle = callerHandle,
		stalker = stalkerHandle,
		destroy = destroy,
	}
end

return BunkerGridAdapter
