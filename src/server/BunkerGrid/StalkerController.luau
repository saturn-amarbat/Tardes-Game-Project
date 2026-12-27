--!strict
--[[
  StalkerController  –  BunkerGrid Stalker AI wrapping StalkerNavigator (AGENT 2.0 x 7.0).

  Upgrades over legacy NPCManager.luau:
    - Uses StalkerNavigator (SetNetworkOwner(nil), Blocked event, stuck recovery,
      correct 2.0 radius / 7.0 height for MainNPC_Stalker 2.81 x 6.39 x 1.57).
    - Full FSM: Patrol -> Investigate (SoundEventBus) -> Stalk -> Chase -> Attack -> Stun.
    - Respects IsHiding (immune unless HidingWitnessed == true), InSafeRoom immunity,
      FlashlightOn 1.75x stealth factor, StalkerTelegraph, and proximity flicker.
    - Drives optional Animator tracks (idle/walk/chase/attack/stun) if Animation IDs
      exist on skeleton or ReplicatedStorage/NPCModels/StalkerAnimations.
    - Supports MonsterSkinApplier mesh swaps without altering hitbox or AI.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local MonsterSkinApplier = require(script.Parent.MonsterSkinApplier)
local SoundEventBus = require(script.Parent.Parent.SoundEventBus)
local StageConfig = require(script.Parent.StageConfig)
local StalkerNavigator = require(script.Parent.StalkerNavigator)

local StalkerController = {}

export type StalkerState = "Patrol" | "Investigate" | "Stalk" | "Chase" | "Attack" | "Stun"

export type ControllerHandle = {
	stalker: Model,
	getState: () -> StalkerState,
	stun: (durationSeconds: number) -> (),
	wasWitnessed: (player: Player, spotPos: Vector3) -> boolean,
	destroy: () -> (),
}

local PATROL_SPEED = 10
local INVESTIGATE_SPEED = 12.5
local STALK_SPEED = 14
local CHASE_SPEED = 20

local CHASE_DETECT_RANGE = 22
local STALK_DETECT_RANGE = 36
local TELEGRAPH_RANGE = 30
local PROXIMITY_FLICKER_RANGE = 38
local HEARING_THRESHOLD = 4.5
local INVESTIGATE_DURATION = 7.0
local ATTACK_RANGE = 3.6
local ATTACK_COOLDOWN = 6.0
local ATTACK_DAMAGE = 35
local POST_ATTACK_STUN = 2.6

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

local function loadAnimationTracks(stalker: Model): { [string]: AnimationTrack }
	local tracks: { [string]: AnimationTrack } = {}
	local humanoid = stalker:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return tracks
	end
	local animator = humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = humanoid
	end

	local sources = { stalker:FindFirstChild("Animations") }
	local npcFolder = ReplicatedStorage:FindFirstChild("NPCModels")
	if npcFolder then
		table.insert(sources, npcFolder:FindFirstChild("StalkerAnimations"))
	end

	for _, animName in { "idle", "walk", "chase", "attack", "stun" } do
		for _, src in sources do
			if src then
				local animObj = src:FindFirstChild(animName)
				if animObj and animObj:IsA("Animation") and animObj.AnimationId ~= "" then
					local ok, track = pcall(function()
						return animator:LoadAnimation(animObj)
					end)
					if ok and track then
						tracks[animName] = track
						break
					end
				end
			end
		end
	end

	return tracks
end

function StalkerController.create(opts: {
	container: Instance,
	npcFolder: Folder,
	spawnCF: CFrame,
	patrolPoints: { Vector3 },
	stage: number,
	skinId: string?,
	runId: string,
}): ControllerHandle
	local npcModels = ReplicatedStorage:FindFirstChild("NPCModels")
	local template = npcModels and npcModels:FindFirstChild("MainNPC_Stalker")
	local stalker: Model

	if template and template:IsA("Model") then
		stalker = template:Clone()
	else
		-- Minimal rig fallback matching MainNPC_Stalker bbox so tests never crash
		stalker = Instance.new("Model")
		stalker.Name = "MainNPC_Stalker"
		local hrp = Instance.new("Part")
		hrp.Name = "HumanoidRootPart"
		hrp.Size = Vector3.new(2.8, 6.4, 1.6)
		hrp.Anchored = false
		hrp.CanCollide = true
		hrp.Transparency = 0.25
		hrp.Color = Color3.fromRGB(24, 18, 28)
		hrp.Parent = stalker
		stalker.PrimaryPart = hrp
		local hum = Instance.new("Humanoid")
		hum.WalkSpeed = PATROL_SPEED
		hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		hum.Parent = stalker
	end

	-- Validate rig & harden fragile non-root parts before navigation starts
	local rigReport = MonsterSkinApplier.validateRig(stalker)
	if not rigReport.ok then
		warn(
			string.format(
				"[StalkerController] Rig '%s' health score=%d issues:\n  - %s",
				rigReport.name,
				rigReport.score,
				table.concat(rigReport.errors, "\n  - ")
			)
		)
	end
	local rootPart = stalker.PrimaryPart or stalker:FindFirstChild("HumanoidRootPart")
	for _, desc in stalker:GetDescendants() do
		if desc:IsA("BasePart") and desc ~= rootPart then
			desc.CanCollide = false
			desc.Massless = true
		end
	end

	stalker.Name = "MainNPC_Stalker"
	stalker:PivotTo(opts.spawnCF)
	stalker.Parent = opts.npcFolder

	if opts.skinId and opts.skinId ~= "Default" then
		MonsterSkinApplier.apply(stalker, opts.skinId)
	end

	local stageDef = StageConfig.get(opts.stage)
	local aggroMult = stageDef.enemyAggroMult
	local speedMult = stageDef.stalkerSpeedMult
	local humanoid = stalker:FindFirstChildOfClass("Humanoid")

	local nav = StalkerNavigator.create({
		stalker = stalker,
		container = opts.container,
		runId = opts.runId,
		walkSpeed = PATROL_SPEED * speedMult,
	})
	nav.start()

	local tracks = loadAnimationTracks(stalker)
	local currentAnim: string? = nil
	local function playAnim(name: string)
		if currentAnim == name then
			return
		end
		if currentAnim and tracks[currentAnim] then
			tracks[currentAnim]:Stop(0.15)
		end
		currentAnim = name
		local t = tracks[name]
		if t then
			t:Play(0.15)
		end
	end

	local flickerRemote = ensureFlickerRemote()
	local sounds = Workspace:FindFirstChild("Sounds")
	local telegraphSound = sounds and sounds:FindFirstChild("StalkerTelegraph") :: Sound?

	local patrolPoints = if #opts.patrolPoints > 0 then opts.patrolPoints else { opts.spawnCF.Position }
	local patrolIdx = 1
	local state: StalkerState = "Patrol"
	local telegraphPlayed = false
	local nextAttack = 0
	local stunUntil = 0
	local investigatePos: Vector3? = nil
	local investigateUntil = 0
	local lastFlicker: { [Player]: number } = {}
	local destroyed = false

	local losParams = RaycastParams.new()
	losParams.FilterType = Enum.RaycastFilterType.Exclude
	losParams.RespectCanCollide = true

	local function hasLineOfSight(origin: Vector3, targetPos: Vector3): boolean
		local exclude: { Instance } = { opts.npcFolder }
		for _, p in Players:GetPlayers() do
			if p.Character then
				table.insert(exclude, p.Character)
			end
		end
		losParams.FilterDescendantsInstances = exclude
		local vec = targetPos - origin
		return vec.Magnitude < 2.0 or Workspace:Raycast(origin, vec, losParams) == nil
	end

	local unsubSound = SoundEventBus.subscribe(function(event: SoundEventBus.SoundEvent)
		if destroyed or state == "Chase" or state == "Stun" or state == "Attack" then
			return
		end
		local pos = stalker:GetPivot().Position
		local intensity = SoundEventBus.computeIntensity(event, pos, nil)
		if intensity * aggroMult >= HEARING_THRESHOLD then
			investigatePos = event.position
			investigateUntil = os.clock() + INVESTIGATE_DURATION
			if state == "Patrol" then
				state = "Investigate"
			end
		end
	end)

	local function stun(duration: number)
		stunUntil = math.max(stunUntil, os.clock() + duration)
		state = "Stun"
		nav.setTarget(nil, true)
		playAnim("stun")
	end

	local function wasWitnessed(player: Player, spotPos: Vector3): boolean
		if destroyed or state == "Stun" or player:GetAttribute("InSafeRoom") == true then
			return false
		end
		local stalkerPos = stalker:GetPivot().Position
		local dist = (spotPos - stalkerPos).Magnitude
		return dist <= STALK_DETECT_RANGE * aggroMult and hasLineOfSight(stalkerPos, spotPos)
	end

	local hbConn = RunService.Heartbeat:Connect(function()
		if destroyed or not stalker.Parent then
			return
		end

		local now = os.clock()
		local stalkerPos = stalker:GetPivot().Position

		if now < stunUntil then
			state = "Stun"
			nav.setTarget(nil, true)
			playAnim("stun")
			return
		elseif state == "Stun" or state == "Attack" then
			state = "Patrol"
		end

		local nearestDist = math.huge
		local nearestEffective = math.huge
		local nearestPlayer: Player? = nil

		for _, player in Players:GetPlayers() do
			if
				player:GetAttribute("DungeonEntered") ~= true
				or player:GetAttribute("SittingOut") == true
				or player:GetAttribute("InSafeRoom") == true
			then
				continue
			end
			if player:GetAttribute("IsHiding") == true and player:GetAttribute("HidingWitnessed") ~= true then
				continue
			end
			local char = player.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			if not hrp or not hrp:IsA("BasePart") then
				continue
			end
			local d = (hrp.Position - stalkerPos).Magnitude
			local lightOn = player:GetAttribute("FlashlightOn") == true
			local lightMult = if lightOn then 1.0 else 1.75
			local effective = d * lightMult / aggroMult
			if effective < nearestEffective then
				nearestEffective = effective
				nearestDist = d
				nearestPlayer = player
			end
			if lightOn and d <= PROXIMITY_FLICKER_RANGE and (now - (lastFlicker[player] or 0)) >= 4.5 then
				lastFlicker[player] = now
				flickerRemote:FireClient(player, 0.75, 0.55, 0)
			end
		end

		-- Attack check
		if nearestPlayer and nearestDist < ATTACK_RANGE and now >= nextAttack then
			local hum = nearestPlayer.Character and nearestPlayer.Character:FindFirstChildOfClass("Humanoid")
			if hum and hum.Health > 0 then
				nextAttack = now + ATTACK_COOLDOWN
				state = "Attack"
				playAnim("attack")
				hum:TakeDamage(ATTACK_DAMAGE)
				telegraphPlayed = false
				investigatePos = nil
				stun(POST_ATTACK_STUN)
				return
			end
		end

		-- FSM state resolution
		if nearestEffective < CHASE_DETECT_RANGE then
			state = "Chase"
			investigatePos = nil
		elseif nearestEffective < STALK_DETECT_RANGE then
			if state ~= "Chase" then
				state = "Stalk"
			end
		elseif investigatePos and now < investigateUntil then
			state = "Investigate"
			if (stalkerPos - investigatePos).Magnitude < 4.5 then
				investigatePos = nil
				state = "Patrol"
			end
		else
			state = "Patrol"
			telegraphPlayed = false
			investigatePos = nil
		end

		if state == "Chase" and not telegraphPlayed and nearestDist < TELEGRAPH_RANGE then
			telegraphPlayed = true
			if telegraphSound then
				telegraphSound:Play()
			end
		end

		local baseSpeed = if state == "Chase"
			then CHASE_SPEED
			elseif state == "Stalk" then STALK_SPEED
			elseif state == "Investigate" then INVESTIGATE_SPEED
			else PATROL_SPEED
		if humanoid then
			humanoid.WalkSpeed = baseSpeed * speedMult
		end

		local goalPos: Vector3
		if state == "Patrol" then
			goalPos = patrolPoints[patrolIdx]
			if (stalkerPos - goalPos).Magnitude < 4.5 then
				patrolIdx = (patrolIdx % #patrolPoints) + 1
				goalPos = patrolPoints[patrolIdx]
			end
			playAnim("walk")
		elseif state == "Investigate" and investigatePos then
			goalPos = investigatePos
			playAnim("walk")
		else
			local hrp = nearestPlayer
				and nearestPlayer.Character
				and nearestPlayer.Character:FindFirstChild("HumanoidRootPart")
			goalPos = if hrp and hrp:IsA("BasePart") then hrp.Position else stalkerPos
			playAnim(if state == "Chase" then "chase" else "walk")
		end

		nav.setTarget(goalPos, false)
	end)

	return {
		stalker = stalker,
		getState = function()
			return state
		end,
		stun = stun,
		wasWitnessed = wasWitnessed,
		destroy = function()
			if destroyed then
				return
			end
			destroyed = true
			hbConn:Disconnect()
			unsubSound()
			nav.destroy()
			if stalker.Parent then
				stalker:Destroy()
			end
		end,
	}
end

return StalkerController
