--!strict
--[[
  SprintSoundService  –  Server-authoritative sprint footstep noise emitter.

  Monitors horizontal velocity of active DungeonEntered players (no client
  remote needed, zero exploit surface). When speed >= SPRINT_SPEED_THRESHOLD
  (WalkSpeed is 14 base / 22 sprint), emits throttled FOOTSTEP_SPRINT events
  into SoundEventBus so MainNPC_Stalker can hear sprinting through rooms.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local SoundEventBus = require(script.Parent.SoundEventBus)

local SprintSoundService = {}

local SPRINT_SPEED_THRESHOLD = 17.5
local EMIT_INTERVAL = 0.42
local POLL_INTERVAL = 0.12

function SprintSoundService.start(): () -> ()
	local lastEmit: { [Player]: number } = {}
	local elapsed = 0

	local hbConn = RunService.Heartbeat:Connect(function(dt: number)
		elapsed += dt
		if elapsed < POLL_INTERVAL then
			return
		end
		elapsed = 0

		local now = os.clock()
		for _, player in Players:GetPlayers() do
			if
				player:GetAttribute("DungeonEntered") ~= true
				or player:GetAttribute("SittingOut") == true
				or player:GetAttribute("IsHiding") == true
				or player:GetAttribute("InSafeRoom") == true
			then
				continue
			end

			local char = player.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if not hrp or not hrp:IsA("BasePart") or not hum or hum.Health <= 0 then
				continue
			end

			local vel = hrp.AssemblyLinearVelocity
			local horizSpeed = math.sqrt(vel.X * vel.X + vel.Z * vel.Z)
			if horizSpeed >= SPRINT_SPEED_THRESHOLD then
				if (now - (lastEmit[player] or 0)) >= EMIT_INTERVAL then
					lastEmit[player] = now
					SoundEventBus.emit(hrp.Position, SoundEventBus.LOUDNESS.FOOTSTEP_SPRINT, "sprint_footstep", player)
				end
			end
		end
	end)

	local removingConn = Players.PlayerRemoving:Connect(function(player: Player)
		lastEmit[player] = nil
	end)

	return function()
		hbConn:Disconnect()
		removingConn:Disconnect()
		table.clear(lastEmit)
	end
end

return SprintSoundService
