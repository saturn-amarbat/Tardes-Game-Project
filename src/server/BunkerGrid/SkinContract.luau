--!strict
--[[
  SkinContract  –  Frozen greybox skeleton <-> art kit naming & validation contract
  for Tardes 32x32 modular room/hallway skins and Stalker monster skins.

  Rules:
    - Collision lives strictly on skeleton parts; cloned art descendants NEVER collide.
    - Static lights inside skins MUST keep Shadows = false (single-shadow rule for
      the player's CoreSpotLight under Realistic lighting).
    - Room skins fit strictly inside [-CELL/2, +CELL/2] XZ and [0, WALL_H] Y with
      no overhang into the 8x9 doorway clearance volume.
]]

local Config = require(script.Parent.Config)

local SkinContract = {}

SkinContract.CONTRACT_VERSION = "1.0.0"

SkinContract.THEME_SKINS_FOLDER = "ThemeSkins"
SkinContract.MONSTER_SKINS_FOLDER = "MonsterSkins"
SkinContract.PLACEHOLDER_FOLDER = "PlaceholderArt"

SkinContract.ANCHOR_PREFIXES = table.freeze({
	PROP = "PropAnchor_",
	LOOT = "LootAnchor_",
	HIDING = "HidingSpot_",
	LIGHT = "LightAnchor_",
})

SkinContract.VALID_SLOT_TYPES = table.freeze({
	Wall = true,
	Corner = true,
	Center = true,
})

SkinContract.VALID_LOOT_TIERS = table.freeze({
	Low = true,
	Med = true,
	High = true,
})

SkinContract.VALID_HIDE_TYPES = table.freeze({
	Closet = true,
	Desk = true,
	Crate = true,
	Toilet = true,
	WallCrack = true,
})

SkinContract.DEFAULT_MONSTER_PARTS = table.freeze({
	"HumanoidRootPart",
	"SpineTorso",
	"Shoulders",
	"SkullHead",
	"Leg",
	"LongArm",
	"Antler",
	"EmberEye",
})

export type ThemeValidationResult = {
	themeId: string,
	ok: boolean,
	entryCount: number,
	errors: { string },
}

export type MonsterSkinValidationResult = {
	skinId: string,
	ok: boolean,
	partCount: number,
	errors: { string },
}

-- Canonical mapping from skeleton structural part name -> reusable SkinKey.
-- Theme folders can supply either:
--   1. Exact room override: <PrefabName>_<PartName>
--   2. Exact part match:    <PartName>
--   3. Reusable SkinKey:    <SkinKey>  (lowest count for Creative Lead)
function SkinContract.getSkinKey(partName: string): string?
	if partName == "Floor" then
		return "Floor_32"
	elseif partName == "Ceiling" then
		return "Ceiling_32"
	elseif partName:sub(1, 5) == "Post_" then
		return "Hall_Post"
	elseif partName == "Wall_South" or partName == "Wall_East" or partName == "Wall_West" then
		return "Wall_Solid_32"
	elseif partName == "Wall_North_L" then
		return "Wall_Door_32_L"
	elseif partName == "Wall_North_R" then
		return "Wall_Door_32_R"
	elseif partName == "Wall_North_Lintel" then
		return "Wall_Door_32_Lintel"
	elseif partName:match("^Wall_[NESW]_Closed$") then
		return "Wall_Solid_14"
	elseif partName:match("^Wall_[NESW]_Door_L$") then
		return "Wall_Door_14_L"
	elseif partName:match("^Wall_[NESW]_Door_R$") then
		return "Wall_Door_14_R"
	elseif partName:match("^Wall_[NESW]_Door_Lintel$") then
		return "Wall_Door_14_Lintel"
	elseif partName:match("^Arm[NESW]_Ceiling$") then
		return "Ceiling_Hall_16x8"
	elseif partName:match("^Arm[NESW]_Wall[LRNS]$") then
		return "Wall_Hall_Arm_8"
	end
	return nil
end

function SkinContract.isStructuralName(partName: string): boolean
	return SkinContract.getSkinKey(partName) ~= nil
end

function SkinContract.resolveSkinKey(part: BasePart): string?
	local attr = part:GetAttribute("SkinKey")
	if typeof(attr) == "string" and attr ~= "" then
		return attr
	end
	return SkinContract.getSkinKey(part.Name)
end

function SkinContract.isHallwayCeilingCenter(model: Model, part: BasePart): boolean
	if part.Name ~= "Ceiling" then
		return false
	end
	return model.Name:sub(1, 5) == "Hall_" or model.Name:sub(1, 4) == "Hall"
end

function SkinContract.lookupThemeAsset(themeFolder: Instance, prefabName: string, part: BasePart): Instance?
	local roomOverride = themeFolder:FindFirstChild(prefabName .. "_" .. part.Name)
	if roomOverride and (roomOverride:IsA("Model") or roomOverride:IsA("BasePart")) then
		return roomOverride
	end

	local exactPart = themeFolder:FindFirstChild(part.Name)
	if exactPart and (exactPart:IsA("Model") or exactPart:IsA("BasePart")) then
		return exactPart
	end

	local skinKey = SkinContract.resolveSkinKey(part)
	if skinKey then
		if skinKey == "Ceiling_32" and part.Size.X < Config.CELL - 1 then
			local hallCenter = themeFolder:FindFirstChild("Ceiling_Hall_16x16")
			if hallCenter and (hallCenter:IsA("Model") or hallCenter:IsA("BasePart")) then
				return hallCenter
			end
		end
		local byKey = themeFolder:FindFirstChild(skinKey)
		if byKey and (byKey:IsA("Model") or byKey:IsA("BasePart")) then
			return byKey
		end
	end

	return nil
end

local function computeBounds(inst: Instance): (CFrame?, Vector3?)
	if inst:IsA("Model") then
		local cf, size = inst:GetBoundingBox()
		return cf, size
	elseif inst:IsA("BasePart") then
		return inst.CFrame, inst.Size
	end
	return nil, nil
end

function SkinContract.validateTheme(themeFolder: Instance): ThemeValidationResult
	local errors: { string } = {}
	local entryCount = 0
	local maxXZ = Config.CELL + 1.0
	local maxY = Config.WALL_H + 2.0

	for _, child in themeFolder:GetChildren() do
		if child:IsA("Model") or child:IsA("BasePart") then
			entryCount += 1
			local _, size = computeBounds(child)
			if size then
				if size.X > maxXZ or size.Z > maxXZ then
					table.insert(
						errors,
						string.format(
							"%s exceeds cell footprint (%.2f x %.2f > %.2f)",
							child.Name,
							size.X,
							size.Z,
							maxXZ
						)
					)
				end
				if size.Y > maxY then
					table.insert(errors, string.format("%s exceeds max height (%.2f > %.2f)", child.Name, size.Y, maxY))
				end
			end

			for _, desc in child:GetDescendants() do
				if desc:IsA("Light") and desc.Shadows then
					table.insert(
						errors,
						string.format("%s.%s has Shadows=true (violates single-shadow rule)", child.Name, desc.Name)
					)
				end
			end
		elseif child.Name == "Props" and child:IsA("Folder") then
			for _, prop in child:GetChildren() do
				if prop:IsA("Model") or prop:IsA("BasePart") then
					entryCount += 1
					local fp = prop:GetAttribute("FootprintSize")
					if typeof(fp) ~= "Vector3" then
						table.insert(
							errors,
							string.format("Props.%s missing Vector3 FootprintSize attribute", prop.Name)
						)
					end
					for _, desc in prop:GetDescendants() do
						if desc:IsA("Light") and desc.Shadows then
							table.insert(errors, string.format("Props.%s.%s has Shadows=true", prop.Name, desc.Name))
						end
					end
				end
			end
		end
	end

	return {
		themeId = themeFolder.Name,
		ok = #errors == 0,
		entryCount = entryCount,
		errors = errors,
	}
end

function SkinContract.validateMonsterSkin(skinFolder: Instance): MonsterSkinValidationResult
	local errors: { string } = {}
	local partCount = 0

	for _, child in skinFolder:GetChildren() do
		if child:IsA("Model") or child:IsA("BasePart") then
			partCount += 1
			local _, size = computeBounds(child)
			-- Warn/error if mesh vastly exceeds Stalker skeleton clearance envelope (8W x 9H doorway)
			if size then
				if size.X > Config.DOOR_W - 0.5 or size.Z > Config.DOOR_W - 0.5 then
					table.insert(
						errors,
						string.format(
							"%s width/depth (%.2f x %.2f) risks clipping DOOR_W=%d",
							child.Name,
							size.X,
							size.Z,
							Config.DOOR_W
						)
					)
				end
				if size.Y > Config.DOOR_H - 0.25 then
					table.insert(
						errors,
						string.format("%s height (%.2f) risks clipping DOOR_H=%d", child.Name, size.Y, Config.DOOR_H)
					)
				end
			end
			for _, desc in child:GetDescendants() do
				if desc:IsA("Light") and desc.Shadows then
					table.insert(
						errors,
						string.format("%s.%s has Shadows=true (violates single-shadow rule)", child.Name, desc.Name)
					)
				end
			end
		end
	end

	if partCount == 0 then
		table.insert(errors, "Monster skin folder contains no Model or BasePart meshes")
	end

	return {
		skinId = skinFolder.Name,
		ok = #errors == 0,
		partCount = partCount,
		errors = errors,
	}
end

return SkinContract
