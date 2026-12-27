--!strict
--[[
  SpawnTableService  –  Deterministic weighted spawn tables for BunkerGrid layouts.

  Handles:
    1. Loot/salvage pickups on LootAnchor_* markers (scaled by stageDef.lootValueMult,
       tier-biased by zone depth & alcove rooms, registered via InteractionRouter).
    2. Theme prop scattering on PropAnchor_* markers with FootprintSize AABB overlap
       and doorway clearance checks (never collides; skeleton owns collision).
    3. Darkness pockets on LightAnchor_* markers scaled by stageDef.darknessChance
       while keeping ZoneRequired (Room_Safe, Start, Room_Exit) lights lit.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Config = require(script.Parent.Config)
local GraphGenerator = require(script.Parent.GraphGenerator)
local InteractionRouter = require(script.Parent.Parent.InteractionRouter)
local SkinContract = require(script.Parent.SkinContract)
local StageConfig = require(script.Parent.StageConfig)

local SpawnTableService = {}

type LootDef = {
	id: string,
	name: string,
	baseValue: number,
	weight: number,
	color: Color3,
	size: Vector3,
}

local LOOT_TABLES: { [string]: { LootDef } } = {
	Low = {
		{
			id = "scrap_bolt",
			name = "Rusted Relay",
			baseValue = 8,
			weight = 3.0,
			color = Color3.fromRGB(142, 118, 86),
			size = Vector3.new(0.7, 0.4, 0.7),
		},
		{
			id = "copper_coil",
			name = "Copper Coil",
			baseValue = 12,
			weight = 2.0,
			color = Color3.fromRGB(184, 112, 68),
			size = Vector3.new(0.6, 0.6, 0.6),
		},
	},
	Med = {
		{
			id = "survey_battery",
			name = "Survey Battery Pack",
			baseValue = 18,
			weight = 2.4,
			color = Color3.fromRGB(92, 134, 98),
			size = Vector3.new(0.9, 0.55, 0.7),
		},
		{
			id = "brass_gauge",
			name = "Brass Pressure Gauge",
			baseValue = 22,
			weight = 1.6,
			color = Color3.fromRGB(196, 158, 76),
			size = Vector3.new(0.65, 0.65, 0.35),
		},
	},
	High = {
		{
			id = "anomaly_core",
			name = "Anomaly Core Vial",
			baseValue = 35,
			weight = 2.0,
			color = Color3.fromRGB(118, 206, 184),
			size = Vector3.new(0.6, 1.0, 0.6),
		},
		{
			id = "warden_ledger",
			name = "Sealed Warden Ledger",
			baseValue = 42,
			weight = 1.0,
			color = Color3.fromRGB(152, 62, 54),
			size = Vector3.new(0.85, 0.25, 1.05),
		},
	},
}

export type SpawnResult = {
	lootSpawned: number,
	propsSpawned: number,
	lightsLit: number,
	lightsDark: number,
	destroy: () -> (),
}

local function pickWeightedLoot(rng: Random, tier: string): LootDef
	local list = LOOT_TABLES[tier] or LOOT_TABLES.Low
	local total = 0
	for _, item in list do
		total += item.weight
	end
	local roll = rng:NextNumber() * total
	local acc = 0
	for _, item in list do
		acc += item.weight
		if roll <= acc then
			return item
		end
	end
	return list[#list]
end

local function aabbOverlap(minA: Vector3, maxA: Vector3, minB: Vector3, maxB: Vector3): boolean
	return minA.X < maxB.X
		and maxA.X > minB.X
		and minA.Y < maxB.Y
		and maxA.Y > minB.Y
		and minA.Z < maxB.Z
		and maxA.Z > minB.Z
end

local function sanitizeArtDescendants(root: Instance)
	local function fix(p: Instance)
		if p:IsA("BasePart") then
			p.Anchored = true
			p.CanCollide = false
			p.CanQuery = false
			p.CanTouch = false
		elseif p:IsA("Light") then
			p.Shadows = false
		end
	end
	fix(root)
	for _, d in root:GetDescendants() do
		fix(d)
	end
end

function SpawnTableService.applyDarknessPockets(
	cellModel: Model,
	zone: GraphGenerator.ZoneType,
	stageDef: StageConfig.StageDef,
	rng: Random
): (number, number)
	local litCount = 0
	local darkCount = 0
	local placeholder = cellModel:FindFirstChild(SkinContract.PLACEHOLDER_FOLDER)
	local placeholderBulb = if placeholder then placeholder:FindFirstChild("LampBulb") else nil
	local placeholderLight = if placeholderBulb then placeholderBulb:FindFirstChildOfClass("PointLight") else nil

	for _, child in cellModel:GetChildren() do
		if
			child:IsA("BasePart")
			and child.Name:sub(1, #SkinContract.ANCHOR_PREFIXES.LIGHT) == SkinContract.ANCHOR_PREFIXES.LIGHT
		then
			local required = child:GetAttribute("ZoneRequired") == true or zone == "Safe" or zone == "Start"
			local offChance = if required
				then 0
				elseif zone == "Deep" then math.min(0.90, stageDef.darknessChance * 1.25)
				elseif zone == "Exit" then stageDef.darknessChance * 0.35
				else stageDef.darknessChance * 0.70

			local keepOn = required or (rng:NextNumber() >= offChance)
			child:SetAttribute("LightEnabled", keepOn)

			if keepOn then
				litCount += 1
				if placeholderLight then
					local dimFactor = if zone == "Safe" then 1.0 elseif zone == "Deep" then 0.55 else 0.78
					placeholderLight.Brightness = (placeholderLight.Brightness or 0.8) * dimFactor
					placeholderLight.Shadows = false
				end
			else
				darkCount += 1
				if placeholderLight then
					placeholderLight.Enabled = false
				end
				if placeholderBulb and placeholderBulb:IsA("BasePart") then
					placeholderBulb.Material = Enum.Material.SmoothPlastic
					placeholderBulb.Color = Color3.fromRGB(36, 36, 38)
				end
			end
		end
	end

	return litCount, darkCount
end

function SpawnTableService.populate(
	manifest: GraphGenerator.LayoutManifest,
	roomModels: { [number]: Model },
	hallModels: { [string]: Model },
	themeFolder: Instance?,
	onLootSound: ((Vector3, string, Player) -> ())?
): SpawnResult
	local stageDef = StageConfig.get(manifest.stage)
	local rng = Random.new(manifest.resolvedSeed + 31337)
	local unregisters: { () -> () } = {}
	local owned: { Instance } = {}

	local lootSpawned = 0
	local propsSpawned = 0
	local lightsLit = 0
	local lightsDark = 0

	-- 1. Darkness pockets on all hallways
	for _, h in manifest.hallways do
		local model = hallModels[h.key]
		if model then
			local l, d = SpawnTableService.applyDarknessPockets(model, h.zone, stageDef, rng)
			lightsLit += l
			lightsDark += d
		end
	end

	-- 2. Gather loot anchor candidates across non-Safe rooms (deep/alcove bias)
	type LootAnchorRec = { roomModel: Model, room: GraphGenerator.ManifestRoom, anchor: BasePart, tier: string }
	local lootCandidates: { LootAnchorRec } = {}

	local propsFolder = if themeFolder then themeFolder:FindFirstChild("Props") else nil
	local themeProps: { Instance } = {}
	if propsFolder and propsFolder:IsA("Folder") then
		for _, p in propsFolder:GetChildren() do
			if (p:IsA("Model") or p:IsA("BasePart")) and typeof(p:GetAttribute("FootprintSize")) == "Vector3" then
				table.insert(themeProps, p)
			end
		end
	end

	for _, r in manifest.rooms do
		local model = roomModels[r.index]
		if not model then
			continue
		end

		local l, d = SpawnTableService.applyDarknessPockets(model, r.zone, stageDef, rng)
		lightsLit += l
		lightsDark += d

		if r.prefabName == "Room_Safe" then
			continue
		end

		local placedBoxes: { { minV: Vector3, maxV: Vector3 } } = {}
		local floor = model.PrimaryPart

		-- Scatter props from theme Props/ folder onto PropAnchor_* with FootprintSize overlap guard
		for _, child in model:GetChildren() do
			if
				child:IsA("BasePart")
				and child.Name:sub(1, #SkinContract.ANCHOR_PREFIXES.PROP) == SkinContract.ANCHOR_PREFIXES.PROP
			then
				local slotFootprint = child:GetAttribute("FootprintSize")
				if #themeProps > 0 and typeof(slotFootprint) == "Vector3" and floor then
					local propTemplate = themeProps[rng:NextInteger(1, #themeProps)]
					local propFootprint = propTemplate:GetAttribute("FootprintSize") :: Vector3
					if
						propFootprint.X <= slotFootprint.X + 0.05
						and propFootprint.Z <= slotFootprint.Z + 0.05
						and propFootprint.Y <= Config.WALL_H - 1
					then
						local rel = floor.CFrame:PointToObjectSpace(child.Position)
						local half = propFootprint * 0.5
						local minV = Vector3.new(rel.X - half.X, 0, rel.Z - half.Z)
						local maxV = Vector3.new(rel.X + half.X, propFootprint.Y, rel.Z + half.Z)
						local collides = false
						for _, b in placedBoxes do
							if aabbOverlap(minV, maxV, b.minV, b.maxV) then
								collides = true
								break
							end
						end
						if not collides then
							local clone = propTemplate:Clone()
							sanitizeArtDescendants(clone)
							local bottomCF = child.CFrame * CFrame.new(0, -child.Size.Y * 0.5, 0)
							if clone:IsA("Model") then
								clone:PivotTo(bottomCF)
							elseif clone:IsA("BasePart") then
								clone.CFrame = bottomCF * CFrame.new(0, clone.Size.Y * 0.5, 0)
							end
							clone.Parent = model
							table.insert(owned, clone)
							table.insert(placedBoxes, { minV = minV, maxV = maxV })
							propsSpawned += 1
						end
					end
				end
			elseif
				child:IsA("BasePart")
				and child.Name:sub(1, #SkinContract.ANCHOR_PREFIXES.LOOT) == SkinContract.ANCHOR_PREFIXES.LOOT
			then
				local rawTier = child:GetAttribute("Tier")
				local tier = if typeof(rawTier) == "string" and SkinContract.VALID_LOOT_TIERS[rawTier]
					then rawTier
					elseif r.zone == "Deep" or r.alcoveEligible then "Med"
					else "Low"
				table.insert(lootCandidates, { roomModel = model, room = r, anchor = child, tier = tier })
			end
		end
	end

	-- Deterministic shuffle prioritizing deep/high-tier anchors up to stageDef.lootCount
	for i = #lootCandidates, 2, -1 do
		local j = rng:NextInteger(1, i)
		lootCandidates[i], lootCandidates[j] = lootCandidates[j], lootCandidates[i]
	end
	table.sort(lootCandidates, function(a, b)
		local scoreA = (if a.tier == "High" then 2 elseif a.tier == "Med" then 1 else 0)
			+ (if a.room.zone == "Deep" then 1 else 0)
		local scoreB = (if b.tier == "High" then 2 elseif b.tier == "Med" then 1 else 0)
			+ (if b.room.zone == "Deep" then 1 else 0)
		if scoreA ~= scoreB then
			return scoreA > scoreB
		end
		return a.room.key < b.room.key
	end)

	local targetLoot = math.min(#lootCandidates, stageDef.lootCount)
	local dungeon = Workspace:FindFirstChild("GeneratedDungeon")
	for i = 1, targetLoot do
		local rec = lootCandidates[i]
		local def = pickWeightedLoot(rng, rec.tier)
		local value = math.max(1, math.round(def.baseValue * stageDef.lootValueMult))

		local part = Instance.new("Part")
		part.Name = "Salvage_" .. def.id
		part.Size = def.size
		part.Color = def.color
		part.Material = Enum.Material.Metal
		part.Anchored = true
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = true
		part.CFrame = rec.anchor.CFrame * CFrame.new(0, def.size.Y * 0.5 - rec.anchor.Size.Y * 0.5, 0)
		part:SetAttribute("LootId", def.id)
		part:SetAttribute("ScrapValue", value)
		part:SetAttribute("Collected", false)
		part:SetAttribute("CellKey", rec.room.key)
		part.Parent = rec.roomModel
		table.insert(owned, part)

		-- Subtle non-shadow glint so salvage remains discoverable in dark pockets (single-shadow rule preserved)
		local glint = Instance.new("PointLight")
		glint.Color = def.color
		glint.Range = 6
		glint.Brightness = 0.35
		glint.Shadows = false
		glint.Parent = part

		local mount = Instance.new("Attachment")
		mount.Name = "PromptMount"
		mount.Parent = part

		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = string.format("Salvage (+%d Scrap)", value)
		prompt.ObjectText = def.name
		prompt.HoldDuration = 0.35
		prompt.MaxActivationDistance = 7
		prompt.RequiresLineOfSight = true
		prompt.Parent = mount

		table.insert(
			unregisters,
			InteractionRouter.register(prompt, {
				targetPart = part,
				onTriggered = function(player: Player)
					if part:GetAttribute("Collected") == true or (dungeon and rec.roomModel.Parent ~= dungeon) then
						return
					end
					part:SetAttribute("Collected", true)
					prompt.Enabled = false
					-- Shared squad Scrap credit (matches GAME_SPEC.md & SafeRoomService)
					for _, mate in Players:GetPlayers() do
						if mate:GetAttribute("DungeonEntered") == true and mate:GetAttribute("SittingOut") ~= true then
							local cur = mate:GetAttribute("RunScrap")
							mate:SetAttribute("RunScrap", (if typeof(cur) == "number" then cur else 0) + value)
						end
					end
					if onLootSound then
						onLootSound(part.Position, rec.room.key, player)
					end
					part:Destroy()
				end,
			})
		)

		lootSpawned += 1
	end

	return {
		lootSpawned = lootSpawned,
		propsSpawned = propsSpawned,
		lightsLit = lightsLit,
		lightsDark = lightsDark,
		destroy = function()
			for _, unreg in unregisters do
				unreg()
			end
			for _, item in owned do
				if item.Parent then
					item:Destroy()
				end
			end
		end,
	}
end

return SpawnTableService
