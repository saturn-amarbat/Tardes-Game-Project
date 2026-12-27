--!strict
--[[
  LockedDoorService  –  Places color-coded security doors (Amber/Crimson/Cobalt)
  sealing designated room doorways, paired with matching keys guaranteed to spawn
  strictly in unlocked earlier rooms (zero cyclic soft-locks).

  Also installs cross-room Vent portals (`Object_VentGrate`) for player-only
  escape shortcuts and Stage 3+ noisy Crank Generators (`Object_CrankGenerator`).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local GraphGenerator = require(script.Parent.GraphGenerator)
local InteractionRouter = require(script.Parent.Parent.InteractionRouter)
local ObjectLibrary = require(script.Parent.ObjectLibrary)
local SoundEventBus = require(script.Parent.Parent.SoundEventBus)
local TeleportManager = require(script.Parent.Parent.TeleportManager)

local LockedDoorService = {}

export type MapInteractablesHandle = {
	lockedDoors: number,
	vents: number,
	generators: number,
	generatorsComplete: () -> boolean,
	destroy: () -> (),
}

function LockedDoorService.install(
	manifest: GraphGenerator.LayoutManifest,
	roomModelsByIndex: { [number]: Model },
	seed: number
): MapInteractablesHandle
	local rng = Random.new(seed + 8821)
	local unregisters: { () -> () } = {}
	local owned: { Instance } = {}

	-- ── 1. Color-coded locked doors + guaranteed reachable keys ──────────────
	local heldKeys: { [string]: boolean } = {}
	local lockedCount = 0

	for _, spec in manifest.lockedDoors do
		local lockedRoom = roomModelsByIndex[spec.lockedRoomIndex]
		local keyRoom = roomModelsByIndex[spec.keyRoomIndex]
		local entrance = lockedRoom and lockedRoom:FindFirstChild("Entrance")
		if not lockedRoom or not keyRoom or not entrance or not entrance:IsA("BasePart") then
			continue
		end

		local doorModel = ObjectLibrary.buildLockedDoor(spec.color)
		doorModel:PivotTo(entrance.CFrame * CFrame.new(0, -entrance.Size.Y * 0.5, 0))
		doorModel.Parent = lockedRoom
		table.insert(owned, doorModel)

		local doorPart = doorModel.PrimaryPart :: BasePart
		local doorMount = Instance.new("Attachment")
		doorMount.Name = "PromptMount"
		doorMount.Position = Vector3.new(0, 0, -0.8)
		doorMount.Parent = doorPart

		local doorPrompt = Instance.new("ProximityPrompt")
		doorPrompt.ActionText = string.format("Requires %s Key", spec.color)
		doorPrompt.ObjectText = spec.color .. " Security Door"
		doorPrompt.HoldDuration = 0.25
		doorPrompt.MaxActivationDistance = 7.5
		doorPrompt.RequiresLineOfSight = false
		doorPrompt.Parent = doorMount

		local unlocked = false
		table.insert(
			unregisters,
			InteractionRouter.register(doorPrompt, {
				targetPart = doorPart,
				onTriggered = function(player: Player)
					if unlocked then
						return
					end
					if not heldKeys[spec.color] then
						SoundEventBus.emit(
							doorPart.Position,
							SoundEventBus.LOUDNESS.FLASHLIGHT_CLICK,
							"door_locked",
							player
						)
						return
					end
					unlocked = true
					doorPrompt.Enabled = false
					SoundEventBus.emit(doorPart.Position, SoundEventBus.LOUDNESS.HIDING_DOOR, "door_unlock", player)
					local slideInfo = TweenInfo.new(0.85, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
					for _, d in doorModel:GetDescendants() do
						if d:IsA("BasePart") then
							d.CanCollide = false
							TweenService:Create(d, slideInfo, { CFrame = d.CFrame * CFrame.new(0, 9.0, 0) }):Play()
						end
					end
				end,
			})
		)

		-- Place matching colored key inside keyRoom
		local keyAnchor = keyRoom:FindFirstChild("LootAnchor_1")
			or keyRoom:FindFirstChild("PropAnchor_1")
			or keyRoom:FindFirstChild("Entrance")
		local keyCF = if keyAnchor and keyAnchor:IsA("BasePart")
			then keyAnchor.CFrame * CFrame.new(rng:NextNumber(-1.2, 1.2), 0.25, rng:NextNumber(-1.2, 1.2))
			else keyRoom:GetPivot() * CFrame.new(0, 1.0, 0)

		local keyModel = ObjectLibrary.buildDoorKey(spec.color)
		keyModel:PivotTo(keyCF)
		keyModel.Parent = keyRoom
		table.insert(owned, keyModel)

		local keyPart = keyModel.PrimaryPart :: BasePart
		local keyMount = Instance.new("Attachment")
		keyMount.Name = "PromptMount"
		keyMount.Parent = keyPart

		local keyPrompt = Instance.new("ProximityPrompt")
		keyPrompt.ActionText = string.format("Take %s Key", spec.color)
		keyPrompt.ObjectText = spec.color .. " Access Key"
		keyPrompt.HoldDuration = 0.2
		keyPrompt.MaxActivationDistance = 7
		keyPrompt.RequiresLineOfSight = true
		keyPrompt.Parent = keyMount

		table.insert(
			unregisters,
			InteractionRouter.register(keyPrompt, {
				targetPart = keyPart,
				onTriggered = function(player: Player)
					if keyModel:GetAttribute("Collected") == true then
						return
					end
					keyModel:SetAttribute("Collected", true)
					keyPrompt.Enabled = false
					heldKeys[spec.color] = true
					doorPrompt.ActionText = string.format("Unlock (%s Key)", spec.color)
					SoundEventBus.emit(keyPart.Position, SoundEventBus.LOUDNESS.PICKUP_CLINK, "door_key_pickup", player)
					keyModel:Destroy()
				end,
			})
		)

		lockedCount += 1
	end

	-- ── 2. Cross-room escape vents (players only; Stalker cannot use) ────────
	local ventCount = 0
	local ventCooldown: { [Player]: number } = {}

	for _, link in manifest.ventLinks do
		local roomA = roomModelsByIndex[link.roomAIndex]
		local roomB = roomModelsByIndex[link.roomBIndex]
		if not roomA or not roomB or not roomA.PrimaryPart or not roomB.PrimaryPart then
			continue
		end

		local cfA = roomA.PrimaryPart.CFrame * CFrame.new(-14.6, 0.5, 10.0) * CFrame.Angles(0, -math.pi / 2, 0)
		local cfB = roomB.PrimaryPart.CFrame * CFrame.new(-14.6, 0.5, 10.0) * CFrame.Angles(0, -math.pi / 2, 0)

		local ventA = ObjectLibrary.buildVentGrate()
		ventA:PivotTo(cfA)
		ventA.Parent = roomA
		table.insert(owned, ventA)

		local ventB = ObjectLibrary.buildVentGrate()
		ventB:PivotTo(cfB)
		ventB.Parent = roomB
		table.insert(owned, ventB)

		local function wireVent(src: Model, destCF: CFrame, label: string)
			local target = src.PrimaryPart :: BasePart
			local mount = Instance.new("Attachment")
			mount.Name = "PromptMount"
			mount.Position = Vector3.new(0, 0, -0.7)
			mount.Parent = target

			local prompt = Instance.new("ProximityPrompt")
			prompt.ActionText = "Crawl Through Vent"
			prompt.ObjectText = label
			prompt.HoldDuration = 0.5
			prompt.MaxActivationDistance = 7
			prompt.RequiresLineOfSight = true
			prompt.Parent = mount

			table.insert(
				unregisters,
				InteractionRouter.register(prompt, {
					targetPart = target,
					onTriggered = function(player: Player)
						local now = os.clock()
						if (ventCooldown[player] or 0) > now or player:GetAttribute("IsHiding") == true then
							return
						end
						ventCooldown[player] = now + 3.0
						SoundEventBus.emit(target.Position, SoundEventBus.LOUDNESS.HIDING_DOOR, "vent_crawl", player)
						TeleportManager.teleportPlayer(player, destCF * CFrame.new(0, 2.5, -2.5))
					end,
				})
			)
		end

		wireVent(ventA, cfB, string.format("Vent %s → Deep", link.id))
		wireVent(ventB, cfA, string.format("Vent %s → Return", link.id))
		ventCount += 1
	end

	-- ── 3. Stage 3+ Noisy Crank Generators (emits rhythmic loud clanks!) ─────
	local genCount = 0
	local gensFinished = 0
	local matchRemotes = ReplicatedStorage:FindFirstChild("MatchRemotes")
	if not matchRemotes then
		local created = Instance.new("Folder")
		created.Name = "MatchRemotes"
		created.Parent = ReplicatedStorage
		matchRemotes = created
	end
	if matchRemotes then
		matchRemotes:SetAttribute("GeneratorsRequired", #manifest.generatorRoomIndices)
		matchRemotes:SetAttribute("GeneratorsDone", 0)
	end

	for idx, rIdx in manifest.generatorRoomIndices do
		local rm = roomModelsByIndex[rIdx]
		if not rm or not rm.PrimaryPart then
			continue
		end

		local genModel = ObjectLibrary.buildCrankGenerator()
		genModel:PivotTo(rm.PrimaryPart.CFrame * CFrame.new(0, 0.5, 6.0))
		genModel.Parent = rm
		table.insert(owned, genModel)

		local target = genModel.PrimaryPart :: BasePart
		local progress = 0
		local done = false

		local mount = Instance.new("Attachment")
		mount.Name = "PromptMount"
		mount.Position = Vector3.new(-2.2, 2.0, 0)
		mount.Parent = target

		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = "Crank Generator (0%)"
		prompt.ObjectText = string.format("Backup Generator %d", idx)
		prompt.HoldDuration = 1.6
		prompt.MaxActivationDistance = 8
		prompt.RequiresLineOfSight = true
		prompt.Parent = mount

		table.insert(
			unregisters,
			InteractionRouter.register(prompt, {
				targetPart = target,
				onHoldBegan = function(player: Player)
					if not done then
						SoundEventBus.emit(
							target.Position,
							SoundEventBus.LOUDNESS.EXIT_LEVER,
							"generator_crank",
							player
						)
					end
				end,
				onTriggered = function(player: Player)
					if done then
						return
					end
					progress = math.min(4, progress + 1)
					local bar = genModel:FindFirstChild("ChargeBar_" .. progress)
					if bar and bar:IsA("BasePart") then
						bar.Color = Color3.fromRGB(96, 232, 128)
					end
					SoundEventBus.emit(
						target.Position,
						SoundEventBus.LOUDNESS.EXIT_LEVER * 1.1,
						"generator_pulse",
						player
					)
					if progress >= 4 then
						done = true
						gensFinished += 1
						if matchRemotes then
							matchRemotes:SetAttribute("GeneratorsDone", gensFinished)
						end
						prompt.Enabled = false
						local beacon = genModel:FindFirstChild("StatusBeacon")
						if beacon and beacon:IsA("BasePart") then
							beacon.Color = Color3.fromRGB(96, 232, 128)
							local bl = beacon:FindFirstChildOfClass("PointLight")
							if bl then
								bl.Color = Color3.fromRGB(96, 232, 128)
							end
						end
					else
						prompt.ActionText = string.format("Crank Generator (%d%%)", progress * 25)
					end
				end,
			})
		)
		genCount += 1
	end
	if matchRemotes then
		matchRemotes:SetAttribute("GeneratorsRequired", genCount)
		matchRemotes:SetAttribute("GeneratorsDone", 0)
	end

	return {
		lockedDoors = lockedCount,
		vents = ventCount,
		generators = genCount,
		generatorsComplete = function(): boolean
			return gensFinished >= genCount
		end,
		destroy = function()
			for _, u in unregisters do
				u()
			end
			for _, item in owned do
				if item.Parent then
					item:Destroy()
				end
			end
			table.clear(ventCooldown)
		end,
	}
end

return LockedDoorService
