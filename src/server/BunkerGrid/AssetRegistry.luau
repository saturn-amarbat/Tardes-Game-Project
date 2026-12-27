--!strict
--[[
  AssetRegistry  –  Single modular source of truth for all swappable Tardes assets
  (rooms, props/objects, NPCs, and themes).

  Design goal: Coupled cleanly, NEVER fragile.
    - When a Blender MeshPart/Model kit is dropped into:
        ServerStorage/ThemeSkins/<ThemeId>/<Key>
        ServerStorage/ObjectSkins/<ObjectId>
        ServerStorage/NPCSkins/<NpcId>
      it automatically replaces the built-in placeholder without ANY code edit.
    - If a drop-in model is missing or fails validation, AssetRegistry logs a
      concise warning and falls back to the built-in clean greybox skeleton.
]]

local ServerStorage = game:GetService("ServerStorage")

local SkinContract = require(script.Parent.SkinContract)

local AssetRegistry = {}

AssetRegistry.OBJECT_SKINS_FOLDER = "ObjectSkins"
AssetRegistry.NPC_SKINS_FOLDER = "NPCSkins"

export type AssetKind = "Object" | "NPC" | "Theme"

export type AssetSpec = {
	id: string,
	kind: AssetKind,
	folder: string,
	description: string,
	envelope: Vector3, -- max expected W, H, D bounding box for clearance safety
}

AssetRegistry.OBJECTS = table.freeze({
	Object_Battery = {
		id = "Object_Battery",
		kind = "Object",
		folder = AssetRegistry.OBJECT_SKINS_FOLDER,
		description = "Partial-charge flashlight battery pickup (+35%)",
		envelope = Vector3.new(1.2, 0.9, 1.2),
	},
	Object_StunGun = {
		id = "Object_StunGun",
		kind = "Object",
		folder = AssetRegistry.OBJECT_SKINS_FOLDER,
		description = "Single-charge CS2-style stun gun pickup (4.5s Stalker stun)",
		envelope = Vector3.new(1.4, 0.9, 1.8),
	},
	Object_Fuse = {
		id = "Object_Fuse",
		kind = "Object",
		folder = AssetRegistry.OBJECT_SKINS_FOLDER,
		description = "Proximity-glow ceramic fuse (dim until player <= 14 studs)",
		envelope = Vector3.new(1.0, 1.0, 1.0),
	},
	Object_DoorKey = {
		id = "Object_DoorKey",
		kind = "Object",
		folder = AssetRegistry.OBJECT_SKINS_FOLDER,
		description = "Color-coded key (Amber / Crimson / Cobalt) matching LockedDoor",
		envelope = Vector3.new(1.0, 0.8, 1.0),
	},
	Object_LockedDoor = {
		id = "Object_LockedDoor",
		kind = "Object",
		folder = AssetRegistry.OBJECT_SKINS_FOLDER,
		description = "Color-coded security door sealing an 8x9 room doorway",
		envelope = Vector3.new(8.0, 9.0, 1.2),
	},
	Object_CrankGenerator = {
		id = "Object_CrankGenerator",
		kind = "Object",
		folder = AssetRegistry.OBJECT_SKINS_FOLDER,
		description = "Stage 3+ noisy crank generator objective (emits loud SoundEventBus clanks)",
		envelope = Vector3.new(5.5, 5.2, 4.0),
	},
	Object_VentGrate = {
		id = "Object_VentGrate",
		kind = "Object",
		folder = AssetRegistry.OBJECT_SKINS_FOLDER,
		description = "Wall vent portal connecting two distant rooms (players only)",
		envelope = Vector3.new(4.2, 3.6, 1.0),
	},
	Object_HideCloset = {
		id = "Object_HideCloset",
		kind = "Object",
		folder = AssetRegistry.OBJECT_SKINS_FOLDER,
		description = "Steel locker hiding spot",
		envelope = Vector3.new(3.6, 7.0, 2.8),
	},
	Object_HideDesk = {
		id = "Object_HideDesk",
		kind = "Object",
		folder = AssetRegistry.OBJECT_SKINS_FOLDER,
		description = "Wooden desk under-hide spot",
		envelope = Vector3.new(4.6, 3.4, 3.2),
	},
	Object_HideToilet = {
		id = "Object_HideToilet",
		kind = "Object",
		folder = AssetRegistry.OBJECT_SKINS_FOLDER,
		description = "Toilet stall hiding spot (per design doc)",
		envelope = Vector3.new(3.8, 7.0, 3.8),
	},
	Object_HideWallCrack = {
		id = "Object_HideWallCrack",
		kind = "Object",
		folder = AssetRegistry.OBJECT_SKINS_FOLDER,
		description = "Narrow wall crack squeeze-in hiding spot",
		envelope = Vector3.new(3.2, 7.2, 1.6),
	},
	Object_Letter = {
		id = "Object_Letter",
		kind = "Object",
		folder = AssetRegistry.OBJECT_SKINS_FOLDER,
		description = "Lore letter prop skeleton",
		envelope = Vector3.new(1.0, 0.4, 1.2),
	},
	Object_WallDrawing = {
		id = "Object_WallDrawing",
		kind = "Object",
		folder = AssetRegistry.OBJECT_SKINS_FOLDER,
		description = "Uncanny wall scribble / drawing frame",
		envelope = Vector3.new(2.8, 2.8, 0.4),
	},
})

AssetRegistry.NPCS = table.freeze({
	MainNPC_Stalker = {
		id = "MainNPC_Stalker",
		kind = "NPC",
		folder = AssetRegistry.NPC_SKINS_FOLDER,
		description = "Armless pale torso on 6 spider legs (primary lethal hunter)",
		envelope = Vector3.new(7.5, 8.75, 7.5),
	},
	RoomInstanceNPC = {
		id = "RoomInstanceNPC",
		kind = "NPC",
		folder = AssetRegistry.NPC_SKINS_FOLDER,
		description = "Crouching pitch-black spindly entity with tall conical black hood & pale face",
		envelope = Vector3.new(4.5, 8.5, 4.5),
	},
	ToadPassiveNPC = {
		id = "ToadPassiveNPC",
		kind = "NPC",
		folder = AssetRegistry.NPC_SKINS_FOLDER,
		description = "Pale Surinam-toad specimen with porous back cavities & long bony forelimbs",
		envelope = Vector3.new(2.5, 2.0, 3.0),
	},
	DeerIntroRig = {
		id = "DeerIntroRig",
		kind = "NPC",
		folder = AssetRegistry.NPC_SKINS_FOLDER,
		description = "Spotted slender deer with uncanny pale humanoid face (forest omen)",
		envelope = Vector3.new(3.5, 8.0, 6.5),
	},
	CallerNPC = {
		id = "CallerNPC",
		kind = "NPC",
		folder = AssetRegistry.NPC_SKINS_FOLDER,
		description = "Synergy side-threat (spawns at >=3 clues; timing minigame; screams to summon Stalker)",
		envelope = Vector3.new(3.0, 4.5, 3.0),
	},
})

local warnedMissing: { [string]: boolean } = {}

local function getFolder(rootName: string): Instance?
	return ServerStorage:FindFirstChild(rootName)
end

function AssetRegistry.findDropInAsset(folderName: string, assetId: string): Instance?
	local root = getFolder(folderName)
	if not root then
		return nil
	end
	local match = root:FindFirstChild(assetId)
	if match and (match:IsA("Model") or match:IsA("BasePart")) then
		return match
	end
	-- Also allow legacy MonsterSkins folder fallback for NPCs
	if folderName == AssetRegistry.NPC_SKINS_FOLDER then
		local legacy = getFolder(SkinContract.MONSTER_SKINS_FOLDER)
		local legacyMatch = legacy and legacy:FindFirstChild(assetId)
		if legacyMatch and (legacyMatch:IsA("Model") or legacyMatch:IsA("BasePart")) then
			return legacyMatch
		end
	end
	return nil
end

function AssetRegistry.resolveObjectVisual(objectId: string, fallbackBuilder: () -> Model): (Model, boolean)
	local dropIn = AssetRegistry.findDropInAsset(AssetRegistry.OBJECT_SKINS_FOLDER, objectId)
	if dropIn then
		local clone = dropIn:Clone()
		local model: Model
		if clone:IsA("Model") then
			model = clone
		else
			model = Instance.new("Model")
			model.Name = objectId
			clone.Parent = model
			if clone:IsA("BasePart") then
				model.PrimaryPart = clone
			end
		end
		-- Enforce non-colliding static art rule (interaction target owns hitboxes)
		for _, desc in model:GetDescendants() do
			if desc:IsA("BasePart") then
				desc.Anchored = true
				desc.CanCollide = false
				desc.CanTouch = false
			elseif desc:IsA("Light") then
				desc.Shadows = false
			end
		end
		if not model.PrimaryPart then
			local firstPart = model:FindFirstChildWhichIsA("BasePart", true)
			if firstPart then
				model.PrimaryPart = firstPart
			end
		end
		model:SetAttribute("AssetId", objectId)
		model:SetAttribute("UsingDropInSkin", true)
		return model, true
	end

	local built = fallbackBuilder()
	built:SetAttribute("AssetId", objectId)
	built:SetAttribute("UsingDropInSkin", false)
	return built, false
end

function AssetRegistry.ensureEmptyDropInFolders()
	for _, folderName in
		{
			SkinContract.THEME_SKINS_FOLDER,
			SkinContract.MONSTER_SKINS_FOLDER,
			AssetRegistry.OBJECT_SKINS_FOLDER,
			AssetRegistry.NPC_SKINS_FOLDER,
		}
	do
		if not ServerStorage:FindFirstChild(folderName) then
			local f = Instance.new("Folder")
			f.Name = folderName
			f.Parent = ServerStorage
		end
	end
end

function AssetRegistry.reportStatus(): string
	local parts: { string } = {}
	for id, spec in AssetRegistry.OBJECTS do
		local found = AssetRegistry.findDropInAsset(spec.folder, id) ~= nil
		table.insert(parts, string.format("%s=%s", id, if found then "SKIN" else "SKELETON"))
	end
	for id, spec in AssetRegistry.NPCS do
		local found = AssetRegistry.findDropInAsset(spec.folder, id) ~= nil
		table.insert(parts, string.format("%s=%s", id, if found then "SKIN" else "SKELETON"))
	end
	table.sort(parts)
	return table.concat(parts, "\n")
end

function AssetRegistry.warnOnce(key: string, message: string)
	if not warnedMissing[key] then
		warnedMissing[key] = true
		warn("[AssetRegistry] " .. message)
	end
end

return AssetRegistry
