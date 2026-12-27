--!strict
--[[
  StunGunController  –  Single-charge CS2-style stun gun HUD + [Q] aim-shot trigger.
  Shows a compact pill ONLY while player carries StunCharges >= 1 (touch-friendly).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Typography = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Typography"))

local StunGunController = {}

function StunGunController.init()
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui
	local matchRemotes = ReplicatedStorage:WaitForChild("MatchRemotes", 10)
	if not matchRemotes then
		return
	end
	local fireEv = matchRemotes:WaitForChild("FireStunGun", 10)
	if not fireEv or not fireEv:IsA("RemoteEvent") then
		return
	end

	local old = playerGui:FindFirstChild("StunGunHUD")
	if old then
		old:Destroy()
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "StunGunHUD"
	gui.ResetOnSpawn = false
	gui.Enabled = false
	gui.Parent = playerGui

	local btn = Instance.new("TextButton")
	btn.AnchorPoint = Vector2.new(1, 1)
	btn.Size = UDim2.fromOffset(118, 38)
	btn.Position = UDim2.new(1, -86, 1, -28)
	btn.BackgroundColor3 = Color3.fromRGB(22, 34, 42)
	btn.BackgroundTransparency = 0.14
	btn.Font = Typography.Fonts.UIBold
	btn.TextSize = 12
	btn.TextColor3 = Color3.fromRGB(162, 224, 255)
	btn.Text = "TASER [Q] ×1"
	btn.Parent = gui
	Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 8)
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(98, 178, 224)
	stroke.Transparency = 0.25
	stroke.Parent = btn

	local toast = Instance.new("TextLabel")
	toast.AnchorPoint = Vector2.new(0.5, 0.5)
	toast.Position = UDim2.fromScale(0.5, 0.36)
	toast.Size = UDim2.fromOffset(280, 34)
	toast.BackgroundTransparency = 1
	toast.Font = Typography.Fonts.UIBold
	toast.TextSize = 16
	toast.TextTransparency = 1
	toast.Parent = gui

	local function refresh()
		local charges = player:GetAttribute("StunCharges")
		local count = if typeof(charges) == "number" then charges else 0
		gui.Enabled = player:GetAttribute("DungeonEntered") == true and count > 0
		btn.Text = string.format("TASER [Q] ×%d", count)
	end

	local function fire()
		if player:GetAttribute("IsHiding") == true then
			return
		end
		local charges = player:GetAttribute("StunCharges")
		if typeof(charges) ~= "number" or charges < 1 then
			return
		end
		local cam = Workspace.CurrentCamera
		if cam then
			fireEv:FireServer(cam.CFrame.LookVector)
		end
	end

	btn.Activated:Connect(fire)
	UserInputService.InputBegan:Connect(function(input: InputObject, gp: boolean)
		if gp then
			return
		end
		if input.KeyCode == Enum.KeyCode.Q then
			fire()
		end
	end)

	fireEv.OnClientEvent:Connect(function(hit: boolean)
		gui.Enabled = true
		toast.Text = if hit then "STALKER STUNNED — 4.5s!" else "TASER MISSED — EMPTY"
		toast.TextColor3 = if hit then Color3.fromRGB(118, 232, 168) else Color3.fromRGB(224, 112, 92)
		toast.TextTransparency = 0
		task.delay(1.8, function()
			toast.TextTransparency = 1
			refresh()
		end)
	end)

	player:GetAttributeChangedSignal("StunCharges"):Connect(refresh)
	player:GetAttributeChangedSignal("DungeonEntered"):Connect(refresh)
	refresh()
end

return StunGunController
