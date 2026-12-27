--!strict
--[[
  StunGunService  –  Single-charge CS2-style stun gun (TARDES Game specs overview).

  Pick up Object_StunGun from LootAnchor/PropAnchor markers -> grants 1 charge
  (`StunCharges` attribute on Player). Pressing [Q] / firing client remote runs
  a server-validated aim raycast: if it hits MainNPC_Stalker within range, stuns
  Stalker for 4.5s (giving a teammate caught by CallerNPC precious time!).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local InteractionRouter = require(script.Parent.Parent.InteractionRouter)
local ObjectLibrary = require(script.Parent.ObjectLibrary)
local SoundEventBus = require(script.Parent.Parent.SoundEventBus)

local StunGunService = {}

local MAX_STUN_RANGE = 38
local STUN_DURATION = 4.5

local function ensureRemote(): RemoteEvent
	local folder = ReplicatedStorage:FindFirstChild("MatchRemotes")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "MatchRemotes"
		folder.Parent = ReplicatedStorage
	end
	local ev = folder:FindFirstChild("FireStunGun")
	if ev and ev:IsA("RemoteEvent") then
		return ev
	end
	local created = Instance.new("RemoteEvent")
	created.Name = "FireStunGun"
	created.Parent = folder
	return created
end

export type StunGunHandle = {
	spawned: number,
	destroy: () -> (),
}

function StunGunService.install(
	rooms: { Model },
	count: number,
	seed: number,
	onStunStalker: (durationSeconds: number) -> ()
): StunGunHandle
	local fireEv = ensureRemote()
	local rng = Random.new(seed + 5511)
	local unregisters: { () -> () } = {}
	local owned: { Instance } = {}

	local candidates: { BasePart } = {}
	for _, rm in rooms do
		if rm:GetAttribute("SafeRoom") == true then
			continue
		end
		for _, c in rm:GetChildren() do
			if c:IsA("BasePart") and (c.Name:sub(1, 11) == "LootAnchor_" or c.Name:sub(1, 11) == "PropAnchor_") then
				table.insert(candidates, c)
			end
		end
	end

	for i = #candidates, 2, -1 do
		local j = rng:NextInteger(1, i)
		candidates[i], candidates[j] = candidates[j], candidates[i]
	end

	local spawned = 0
	for i = 1, math.min(count, #candidates) do
		local anchor = candidates[i]
		local gun = ObjectLibrary.buildStunGun()
		gun:PivotTo(anchor.CFrame * CFrame.new(0, 0.1, 0))
		gun.Parent = anchor.Parent
		table.insert(owned, gun)

		local target = gun.PrimaryPart :: BasePart
		local mount = Instance.new("Attachment")
		mount.Name = "PromptMount"
		mount.Parent = target

		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = "Take Stun Gun (1 Charge)"
		prompt.ObjectText = "Single-Shot Taser"
		prompt.HoldDuration = 0.25
		prompt.MaxActivationDistance = 7
		prompt.RequiresLineOfSight = true
		prompt.Parent = mount

		table.insert(
			unregisters,
			InteractionRouter.register(prompt, {
				targetPart = target,
				onTriggered = function(player: Player)
					if gun:GetAttribute("Collected") == true then
						return
					end
					gun:SetAttribute("Collected", true)
					prompt.Enabled = false
					local cur = player:GetAttribute("StunCharges")
					player:SetAttribute("StunCharges", (if typeof(cur) == "number" then cur else 0) + 1)
					SoundEventBus.emit(target.Position, SoundEventBus.LOUDNESS.PICKUP_CLINK, "stungun_pickup", player)
					gun:Destroy()
				end,
			})
		)
		spawned += 1
	end

	local fireConn = fireEv.OnServerEvent:Connect(function(player: Player, aimDir: any)
		if player:GetAttribute("DungeonEntered") ~= true or player:GetAttribute("IsHiding") == true then
			return
		end
		local charges = player:GetAttribute("StunCharges")
		if typeof(charges) ~= "number" or charges < 1 then
			return
		end
		if typeof(aimDir) ~= "Vector3" or aimDir.Magnitude < 0.1 then
			return
		end

		local char = player.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		if not hrp or not hrp:IsA("BasePart") then
			return
		end

		-- Consume the single charge regardless of miss (matches "one aimshot" rule)
		player:SetAttribute("StunCharges", charges - 1)
		SoundEventBus.emit(hrp.Position, SoundEventBus.LOUDNESS.EXIT_LEVER, "stungun_shot", player)

		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { char }
		local hit = Workspace:Raycast(hrp.Position + Vector3.new(0, 1.5, 0), aimDir.Unit * MAX_STUN_RANGE, params)
		if hit and hit.Instance then
			local npcs = Workspace:FindFirstChild("NPCs")
			local stalker = npcs and npcs:FindFirstChild("MainNPC_Stalker")
			if stalker and hit.Instance:IsDescendantOf(stalker) then
				onStunStalker(STUN_DURATION)
				fireEv:FireClient(player, true)
				return
			end
		end
		fireEv:FireClient(player, false)
	end)

	return {
		spawned = spawned,
		destroy = function()
			fireConn:Disconnect()
			for _, u in unregisters do
				u()
			end
			for _, item in owned do
				if item.Parent then
					item:Destroy()
				end
			end
		end,
	}
end

return StunGunService
