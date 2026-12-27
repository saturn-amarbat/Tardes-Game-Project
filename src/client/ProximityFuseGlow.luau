--!strict
--[[
  ProximityFuseGlow  –  Per TARDES Game specs overview: fuses stay dim across
  the room and only softly glow warm amber when the player gets close (<= 14 studs).
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local ProximityFuseGlow = {}

local GLOW_RANGE = 14
local POLL_INTERVAL = 0.15

function ProximityFuseGlow.init()
	local player = Players.LocalPlayer
	local elapsed = 0

	RunService.Heartbeat:Connect(function(dt: number)
		elapsed += dt
		if elapsed < POLL_INTERVAL then
			return
		end
		elapsed = 0

		local dungeon = Workspace:FindFirstChild("GeneratedDungeon")
		local char = player.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		if not dungeon or not hrp or not hrp:IsA("BasePart") then
			return
		end

		local pPos = hrp.Position
		for _, desc in dungeon:GetDescendants() do
			if (desc:IsA("Model") or desc:IsA("BasePart")) and desc:GetAttribute("ProximityGlow") == true then
				local core = desc:FindFirstChild("ProximityGlowCore", true)
				local light = desc:FindFirstChild("ProximityGlowLight", true)
				local anchor = if desc:IsA("BasePart")
					then desc
					else desc.PrimaryPart or (if core and core:IsA("BasePart") then core else nil)
				if anchor then
					local d = (anchor.Position - pPos).Magnitude
					local alpha = math.clamp(1 - (d / GLOW_RANGE), 0, 1)
					if core and core:IsA("BasePart") then
						core.Transparency = 0.82 - alpha * 0.68
					end
					if light and light:IsA("PointLight") then
						light.Brightness = alpha * 0.95
						light.Enabled = alpha > 0.02
					end
				end
			end
		end
	end)
end

return ProximityFuseGlow
