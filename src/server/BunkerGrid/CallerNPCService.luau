--!strict
--[[
  CallerNPCService  –  FNAF Balloon Boy / Facehugger pair-synergy side entity
  matching TARDES Game specs overview.

  Rules implemented verbatim from design doc:
    - Activates ONLY once squad collects >= stageDef.callerMinClues journals/clues.
    - Fairness relocation: if MainNPC_Stalker is within 48 studs of the target,
      CallerNPC teleports to a farther room instead of dog-piling.
    - Slower chase speed (11 vs player base 14 / sprint 22), latches when close
      (<= 4.5 studs) and opens the client timing mini-game ("stop line in green tape").
    - On FAIL (or timeout): emits loud SoundEventBus scream summoning MainNPC_Stalker!
    - On PASS: detaches, retreats to a distant room on cooldown (25s).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local NPCSkeletonFactory = require(script.Parent.NPCSkeletonFactory)
local SoundEventBus = require(script.Parent.Parent.SoundEventBus)
local StageConfig = require(script.Parent.StageConfig)

local CallerNPCService = {}

local FAIRNESS_STALKER_DIST = 48
local LATCH_RANGE = 4.6
local DETECT_RANGE = 30
local RETREAT_COOLDOWN = 25

local function ensureRemote(name: string): RemoteEvent
	local folder = ReplicatedStorage:FindFirstChild("MatchRemotes")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "MatchRemotes"
		folder.Parent = ReplicatedStorage
	end
	local ev = folder:FindFirstChild(name)
	if ev and ev:IsA("RemoteEvent") then
		return ev
	end
	local created = Instance.new("RemoteEvent")
	created.Name = name
	created.Parent = folder
	return created
end

export type CallerHandle = {
	destroy: () -> (),
	forceActivate: () -> (),
	getState: () -> string,
}

function CallerNPCService.start(opts: {
	stage: number,
	rooms: { Model },
	npcFolder: Folder,
	getStalkerPos: () -> Vector3?,
}): CallerHandle
	local stageDef = StageConfig.get(opts.stage)
	local startEv = ensureRemote("CallerMinigameStart")
	local resultEv = ensureRemote("CallerMinigameResult")

	local spawnPositions: { Vector3 } = {}
	for _, rm in opts.rooms do
		if rm:GetAttribute("SafeRoom") ~= true and rm.PrimaryPart then
			table.insert(spawnPositions, rm.PrimaryPart.Position + Vector3.new(0, 2.5, 0))
		end
	end

	local active = false
	local destroyed = false
	local caller: Model? = nil
	local latchedPlayer: Player? = nil
	local cooldownUntil = 0
	local state = "Dormant"

	local function pickDistantSpawn(avoidPos: Vector3?): Vector3?
		if #spawnPositions == 0 then
			return nil
		end
		if not avoidPos then
			return spawnPositions[#spawnPositions]
		end
		local bestPos = spawnPositions[1]
		local bestDist = -1
		for _, pos in spawnPositions do
			local d = (pos - avoidPos).Magnitude
			if d > bestDist then
				bestDist = d
				bestPos = pos
			end
		end
		return bestPos
	end

	local function spawnEntity()
		if caller or destroyed or #spawnPositions == 0 then
			return
		end
		local model = NPCSkeletonFactory.buildCallerSkeleton()
		local pos = pickDistantSpawn(opts.getStalkerPos()) or spawnPositions[#spawnPositions]
		model:PivotTo(CFrame.new(pos))
		model.Parent = opts.npcFolder
		caller = model
		active = true
		state = "Roam"

		for _, desc in model:GetDescendants() do
			if desc:IsA("BasePart") and not desc.Anchored then
				pcall(function()
					desc:SetNetworkOwner(nil)
				end)
			end
		end
	end

	local function releaseLatch(success: boolean, player: Player)
		if latchedPlayer ~= player then
			return
		end
		local char = player.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		local pos = if hrp and hrp:IsA("BasePart") then hrp.Position else Vector3.zero

		if success then
			latchedPlayer = nil
			player:SetAttribute("CallerLatched", false)
			if hum and hum.Health > 0 then
				hum.WalkSpeed = 14
			end
			cooldownUntil = os.clock() + RETREAT_COOLDOWN
			state = "Cooldown"
			local away = pickDistantSpawn(pos)
			if caller and away then
				caller:PivotTo(CFrame.new(away))
			end
		else
			-- Failed timing task -> scream calls MainNPC_Stalker straight over!
			SoundEventBus.emit(pos, SoundEventBus.LOUDNESS.EXIT_LEVER * 1.4, "caller_scream", player)
			-- Player retries immediately on client until green tape hit or rescued
		end
	end

	local resultConn = resultEv.OnServerEvent:Connect(function(player: Player, success: any)
		if typeof(success) ~= "boolean" then
			return
		end
		releaseLatch(success, player)
	end)

	local clueConn: RBXScriptConnection? = nil
	task.spawn(function()
		local mr = ReplicatedStorage:WaitForChild("MatchRemotes", 10)
		local clues = mr and mr:WaitForChild("CollectedClues", 10)
		if clues and stageDef.callerEnabled then
			local function check()
				if not active and not destroyed and #clues:GetChildren() >= stageDef.callerMinClues then
					spawnEntity()
				end
			end
			clueConn = clues.ChildAdded:Connect(check)
			check()
		end
	end)

	local hbConn = RunService.Heartbeat:Connect(function(dt: number)
		if destroyed or not active or not caller or not caller.Parent then
			return
		end
		local now = os.clock()
		if now < cooldownUntil then
			state = "Cooldown"
			return
		end

		if latchedPlayer then
			state = "Latched"
			local hrp = latchedPlayer.Character and latchedPlayer.Character:FindFirstChild("HumanoidRootPart")
			if
				not hrp
				or not hrp:IsA("BasePart")
				or latchedPlayer.Parent ~= Players
				or latchedPlayer:GetAttribute("InSafeRoom") == true
			then
				latchedPlayer:SetAttribute("CallerLatched", false)
				latchedPlayer = nil
				cooldownUntil = now + 10
				state = "Cooldown"
			else
				caller:PivotTo(hrp.CFrame * CFrame.new(0, 0.2, -1.5))
			end
			return
		end

		local cPos = caller:GetPivot().Position
		local stalkerPos = opts.getStalkerPos()
		local nearest: Player? = nil
		local nearestDist = math.huge

		for _, p in Players:GetPlayers() do
			if
				p:GetAttribute("DungeonEntered") ~= true
				or p:GetAttribute("SittingOut") == true
				or p:GetAttribute("InSafeRoom") == true
				or p:GetAttribute("IsHiding") == true
			then
				continue
			end
			local hrp = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
			if hrp and hrp:IsA("BasePart") then
				local d = (hrp.Position - cPos).Magnitude
				if d < nearestDist then
					nearestDist = d
					nearest = p
				end
			end
		end

		if nearest and nearestDist <= DETECT_RANGE then
			local hrp = nearest.Character and nearest.Character:FindFirstChild("HumanoidRootPart") :: BasePart
			-- Fairness check: never dog-pile right next to MainNPC_Stalker!
			if stalkerPos and (stalkerPos - hrp.Position).Magnitude < FAIRNESS_STALKER_DIST then
				local relocate = pickDistantSpawn(stalkerPos)
				if relocate then
					caller:PivotTo(CFrame.new(relocate))
				end
				state = "Relocated"
				return
			end

			state = "Approach"
			local hum = caller:FindFirstChildOfClass("Humanoid")
			if hum then
				hum.WalkSpeed = 11
				hum:MoveTo(hrp.Position)
			else
				local dir = hrp.Position - cPos
				if dir.Magnitude > 0.1 then
					caller:PivotTo(CFrame.lookAt(cPos + dir.Unit * math.min(11 * dt, dir.Magnitude), hrp.Position))
				end
			end

			if nearestDist <= LATCH_RANGE then
				latchedPlayer = nearest
				nearest:SetAttribute("CallerLatched", true)
				local pHum = nearest.Character and nearest.Character:FindFirstChildOfClass("Humanoid")
				if pHum then
					pHum.WalkSpeed = 4
				end
				SoundEventBus.emit(hrp.Position, SoundEventBus.LOUDNESS.EXIT_LEVER * 1.15, "caller_latch", nearest)
				startEv:FireClient(nearest)
				state = "Latched"
			end
		else
			state = "Roam"
		end
	end)

	local removingConn = Players.PlayerRemoving:Connect(function(p: Player)
		if latchedPlayer == p then
			latchedPlayer = nil
			state = "Roam"
		end
	end)

	return {
		forceActivate = spawnEntity,
		getState = function()
			return state
		end,
		destroy = function()
			if destroyed then
				return
			end
			destroyed = true
			hbConn:Disconnect()
			resultConn:Disconnect()
			removingConn:Disconnect()
			if clueConn then
				clueConn:Disconnect()
			end
			if latchedPlayer then
				latchedPlayer:SetAttribute("CallerLatched", false)
				latchedPlayer = nil
			end
			if caller and caller.Parent then
				caller:Destroy()
				caller = nil
			end
		end,
	}
end

return CallerNPCService
