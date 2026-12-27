--!strict
--[[
  HidingService  –  Server-authoritative hiding spots (closets/desks/crates)
  placed at HidingSpot_* anchors inside BunkerGrid skeletons.

  Rules:
    - Registered via InteractionRouter (distance + DungeonEntered validation).
    - Sets Player attributes: IsHiding (bool) and HidingWitnessed (bool).
    - If MainNPC_Stalker had direct line-of-sight when the player entered,
      HidingWitnessed is set true so clever hiding breaks LoS before entering.
    - Cleans up safely on PlayerRemoving, Humanoid.Died, or destroy().
]]

local Players = game:GetService("Players")

local InteractionRouter = require(script.Parent.InteractionRouter)
local ObjectLibrary = require(script.Parent.BunkerGrid.ObjectLibrary)
local SkinContract = require(script.Parent.BunkerGrid.SkinContract)
local SoundEventBus = require(script.Parent.SoundEventBus)

local HidingService = {}

type ActiveHide = {
	spot: BasePart,
	savedCFrame: CFrame,
	savedWalkSpeed: number,
	savedJumpPower: number,
	savedUseJumpPower: boolean,
	savedTransparency: { [BasePart]: number },
}

export type HidingHandle = {
	spotCount: number,
	destroy: () -> (),
}

local activeByPlayer: { [Player]: ActiveHide } = {}

local function buildFallbackProp(anchor: BasePart, hideType: string, parent: Instance): (Model, BasePart)
	local m = ObjectLibrary.buildHideProp(hideType)
	local bottomCF = anchor.CFrame * CFrame.new(0, -anchor.Size.Y * 0.5, 0)
	m:PivotTo(bottomCF)
	for _, desc in m:GetDescendants() do
		if desc:IsA("BasePart") then
			desc.Anchored = true
			desc.CanCollide = false -- skeleton owns collision; keeps navmesh clean
			desc.CanTouch = false
		end
	end
	local body = (m.PrimaryPart or m:FindFirstChildWhichIsA("BasePart", true)) :: BasePart
	m.PrimaryPart = body
	m.Parent = parent
	return m, body
end

local function restorePlayer(player: Player)
	local state = activeByPlayer[player]
	if not state then
		return
	end
	activeByPlayer[player] = nil
	player:SetAttribute("IsHiding", false)
	player:SetAttribute("HidingWitnessed", false)

	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")

	for part, origTrans in state.savedTransparency do
		if part.Parent then
			part.Transparency = origTrans
		end
	end

	if hrp and hrp:IsA("BasePart") then
		hrp.Anchored = false
		hrp.CFrame = state.savedCFrame
	end
	if hum then
		hum.WalkSpeed = state.savedWalkSpeed
		if state.savedUseJumpPower then
			hum.JumpPower = state.savedJumpPower
		end
	end
end

function HidingService.isHiding(player: Player): boolean
	return activeByPlayer[player] ~= nil
end

function HidingService.exitPlayer(player: Player)
	if activeByPlayer[player] then
		local state = activeByPlayer[player]
		local pos = if state.spot.Parent then state.spot.Position else Vector3.zero
		restorePlayer(player)
		SoundEventBus.emit(pos, SoundEventBus.LOUDNESS.HIDING_DOOR, "hiding_exit", player)
	end
end

function HidingService.install(container: Instance, wasWitnessedFn: ((Player, Vector3) -> boolean)?): HidingHandle
	local owned: { Instance } = {}
	local unregisters: { () -> () } = {}
	local spotOccupant: { [BasePart]: Player? } = {}
	local spotPrompts: { [BasePart]: ProximityPrompt } = {}
	local spotCount = 0

	local function clearOccupant(player: Player)
		for spot, occ in spotOccupant do
			if occ == player then
				spotOccupant[spot] = nil
				local p = spotPrompts[spot]
				if p and p.Parent then
					p.ActionText = "Hide"
					p.RequiresLineOfSight = true
					p.Enabled = true
				end
			end
		end
		restorePlayer(player)
	end

	for _, model in container:GetChildren() do
		if not model:IsA("Model") or model:GetAttribute("SafeRoom") == true then
			continue
		end
		for _, child in model:GetChildren() do
			if
				child:IsA("BasePart")
				and child.Name:sub(1, #SkinContract.ANCHOR_PREFIXES.HIDING) == SkinContract.ANCHOR_PREFIXES.HIDING
			then
				local rawType = child:GetAttribute("HideType")
				local hideType = if typeof(rawType) == "string" and SkinContract.VALID_HIDE_TYPES[rawType]
					then rawType
					else "Closet"

				local propModel, promptPart = buildFallbackProp(child, hideType, model)
				table.insert(owned, propModel)

				local mount = Instance.new("Attachment")
				mount.Name = "PromptMount"
				mount.Position = Vector3.new(0, 0.2, -1.2)
				mount.Parent = promptPart

				local prompt = Instance.new("ProximityPrompt")
				prompt.ActionText = "Hide"
				prompt.ObjectText = if hideType == "Desk"
					then "Under Desk"
					elseif hideType == "Toilet" then "Toilet Stall"
					elseif hideType == "WallCrack" then "Wall Crack"
					else "Steel Locker"
				prompt.HoldDuration = 0.25
				prompt.MaxActivationDistance = 7
				prompt.RequiresLineOfSight = true
				prompt.Parent = mount
				spotPrompts[promptPart] = prompt

				table.insert(
					unregisters,
					InteractionRouter.register(prompt, {
						targetPart = promptPart,
						onTriggered = function(player: Player)
							local occ = spotOccupant[promptPart]
							if occ == player then
								spotOccupant[promptPart] = nil
								prompt.ActionText = "Hide"
								prompt.RequiresLineOfSight = true
								HidingService.exitPlayer(player)
								return
							end
							if occ ~= nil or activeByPlayer[player] ~= nil then
								return
							end

							local char = player.Character
							local hrp = char and char:FindFirstChild("HumanoidRootPart")
							local hum = char and char:FindFirstChildOfClass("Humanoid")
							if not char or not hrp or not hrp:IsA("BasePart") or not hum or hum.Health <= 0 then
								return
							end

							local witnessed = if wasWitnessedFn
								then wasWitnessedFn(player, promptPart.Position)
								else false
							local savedTrans: { [BasePart]: number } = {}
							for _, d in char:GetDescendants() do
								if d:IsA("BasePart") and d ~= hrp then
									savedTrans[d] = d.Transparency
									d.Transparency = 1
								end
							end

							activeByPlayer[player] = {
								spot = promptPart,
								savedCFrame = hrp.CFrame,
								savedWalkSpeed = hum.WalkSpeed,
								savedJumpPower = hum.JumpPower,
								savedUseJumpPower = hum.UseJumpPower,
								savedTransparency = savedTrans,
							}
							spotOccupant[promptPart] = player
							prompt.ActionText = "Exit"
							prompt.RequiresLineOfSight = false

							hum.WalkSpeed = 0
							if hum.UseJumpPower then
								hum.JumpPower = 0
							end
							hrp.Anchored = true
							hrp.CFrame = child.CFrame * CFrame.new(0, 2.5, 0)

							player:SetAttribute("IsHiding", true)
							player:SetAttribute("HidingWitnessed", witnessed)
							player:SetAttribute("FlashlightOn", false)
							SoundEventBus.emit(
								promptPart.Position,
								SoundEventBus.LOUDNESS.HIDING_DOOR,
								"hiding_enter",
								player
							)
						end,
						onPlayerLost = function(player: Player)
							if spotOccupant[promptPart] == player then
								clearOccupant(player)
							end
						end,
					})
				)

				spotCount += 1
			end
		end
	end

	local removingConn = Players.PlayerRemoving:Connect(clearOccupant)

	return {
		spotCount = spotCount,
		destroy = function()
			removingConn:Disconnect()
			for _, unreg in unregisters do
				unreg()
			end
			for p in activeByPlayer do
				restorePlayer(p)
			end
			for _, item in owned do
				if item.Parent then
					item:Destroy()
				end
			end
		end,
	}
end

return HidingService
