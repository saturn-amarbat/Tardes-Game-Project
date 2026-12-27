--!strict
--[[
  CallerMinigameUI  –  Timing-bar escape mini-game for CallerNPC synergy latch.

  Stop the moving needle inside the green tape zone ([Space] or tap/click button).
  Miss -> Caller screams on SoundEventBus, drawing MainNPC_Stalker straight over!
  Hit  -> Shakes off CallerNPC cleanly.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Typography = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Typography"))

local CallerMinigameUI = {}

function CallerMinigameUI.init()
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui
	local matchRemotes = ReplicatedStorage:WaitForChild("MatchRemotes", 10)
	if not matchRemotes then
		return
	end
	local startEv = matchRemotes:WaitForChild("CallerMinigameStart", 10)
	local resultEv = matchRemotes:WaitForChild("CallerMinigameResult", 10)
	if not startEv or not startEv:IsA("RemoteEvent") or not resultEv or not resultEv:IsA("RemoteEvent") then
		return
	end

	local old = playerGui:FindFirstChild("CallerMinigameUI")
	if old then
		old:Destroy()
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "CallerMinigameUI"
	gui.ResetOnSpawn = false
	gui.Enabled = false
	gui.DisplayOrder = 25
	gui.Parent = playerGui

	local panel = Instance.new("Frame")
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.fromScale(0.5, 0.68)
	panel.Size = UDim2.fromOffset(360, 124)
	panel.BackgroundColor3 = Color3.fromRGB(16, 18, 17)
	panel.BackgroundTransparency = 0.08
	panel.Parent = gui
	Instance.new("UICorner", panel).CornerRadius = UDim.new(0, 8)
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(224, 152, 62)
	stroke.Thickness = 1.5
	stroke.Parent = panel

	local title = Instance.new("TextLabel")
	title.Size = UDim2.new(1, -24, 0, 26)
	title.Position = UDim2.fromOffset(12, 10)
	title.BackgroundTransparency = 1
	title.Font = Typography.Fonts.UIBold
	title.TextSize = 14
	title.TextColor3 = Typography.Colors.ParchmentGold
	title.Text = "CALLER ATTACHED — STOP IN GREEN ZONE"
	title.Parent = panel

	local track = Instance.new("Frame")
	track.Position = UDim2.fromOffset(22, 48)
	track.Size = UDim2.new(1, -44, 0, 22)
	track.BackgroundColor3 = Color3.fromRGB(32, 34, 34)
	track.BorderSizePixel = 0
	track.Parent = panel
	Instance.new("UICorner", track).CornerRadius = UDim.new(0, 4)

	local zone = Instance.new("Frame")
	zone.Name = "GreenTape"
	zone.Position = UDim2.fromScale(0.42, 0)
	zone.Size = UDim2.fromScale(0.20, 1)
	zone.BackgroundColor3 = Color3.fromRGB(72, 198, 108)
	zone.BorderSizePixel = 0
	zone.Parent = track

	local needle = Instance.new("Frame")
	needle.Name = "Needle"
	needle.AnchorPoint = Vector2.new(0.5, 0.5)
	needle.Position = UDim2.fromScale(0.1, 0.5)
	needle.Size = UDim2.new(0, 6, 1, 8)
	needle.BackgroundColor3 = Color3.fromRGB(248, 244, 232)
	needle.BorderSizePixel = 0
	needle.Parent = track

	local hitBtn = Instance.new("TextButton")
	hitBtn.AnchorPoint = Vector2.new(0.5, 1)
	hitBtn.Position = UDim2.new(0.5, 0, 1, -12)
	hitBtn.Size = UDim2.fromOffset(180, 32)
	hitBtn.BackgroundColor3 = Color3.fromRGB(54, 118, 72)
	hitBtn.Font = Typography.Fonts.UIBold
	hitBtn.TextSize = 13
	hitBtn.TextColor3 = Typography.Colors.Bone
	hitBtn.Text = "RELEASE  [SPACE]"
	hitBtn.Parent = panel
	Instance.new("UICorner", hitBtn).CornerRadius = UDim.new(0, 6)

	local running = false
	local needleX = 0.05
	local dir = 1
	local zoneStart = 0.40
	local zoneWidth = 0.20

	local function randomizeZone()
		zoneWidth = 0.18
		zoneStart = math.random(20, 62) / 100
		zone.Position = UDim2.fromScale(zoneStart, 0)
		zone.Size = UDim2.fromScale(zoneWidth, 1)
	end

	local function attempt()
		if not running then
			return
		end
		local hit = needleX >= zoneStart and needleX <= (zoneStart + zoneWidth)
		resultEv:FireServer(hit)
		if hit then
			running = false
			gui.Enabled = false
		else
			title.Text = "MISSED — IT SCREAMED! TRY AGAIN"
			stroke.Color = Color3.fromRGB(214, 58, 52)
			randomizeZone()
			task.delay(0.6, function()
				if running then
					title.Text = "CALLER ATTACHED — STOP IN GREEN ZONE"
					stroke.Color = Color3.fromRGB(224, 152, 62)
				end
			end)
		end
	end

	hitBtn.Activated:Connect(attempt)
	UserInputService.InputBegan:Connect(function(input: InputObject, gp: boolean)
		if gp or not running then
			return
		end
		if input.KeyCode == Enum.KeyCode.Space then
			attempt()
		end
	end)

	RunService.RenderStepped:Connect(function(dt: number)
		if not running then
			return
		end
		needleX += dir * dt * 1.15
		if needleX >= 0.98 then
			needleX = 0.98
			dir = -1
		elseif needleX <= 0.02 then
			needleX = 0.02
			dir = 1
		end
		needle.Position = UDim2.fromScale(needleX, 0.5)
	end)

	startEv.OnClientEvent:Connect(function()
		running = true
		needleX = 0.05
		dir = 1
		title.Text = "CALLER ATTACHED — STOP IN GREEN ZONE"
		stroke.Color = Color3.fromRGB(224, 152, 62)
		randomizeZone()
		gui.Enabled = true
	end)

	player:GetAttributeChangedSignal("CallerLatched"):Connect(function()
		if player:GetAttribute("CallerLatched") ~= true then
			running = false
			gui.Enabled = false
		end
	end)
end

return CallerMinigameUI
