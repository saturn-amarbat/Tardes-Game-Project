--!strict
--[[
  RoomSkinApplier  –  Applies Creative Lead art kits (ServerStorage/ThemeSkins/<ThemeId>)
  onto locked 32x32 greybox skeleton modules.

  Rules enforced:
    - If no theme folder exists, PlaceholderArt stays visible so Engineering can
      test gameplay immediately with greybox boxes.
    - Collision NEVER moves off the skeleton: every cloned art descendant is forced
      to Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false.
    - Static lights inside art skins are forced to Shadows = false (single-shadow rule).
    - Swapping whole theme (Bunker / Sanatorium / Manor) = swap themeId, zero code change.
]]

local ServerStorage = game:GetService("ServerStorage")

local SkinContract = require(script.Parent.SkinContract)

local RoomSkinApplier = {}

export type ApplyStats = {
	themeId: string,
	appliedTheme: boolean,
	partsSkinned: number,
	partsFallback: number,
}

local validatedCache: { [Instance]: boolean } = {}

local function enforceArtPhysics(inst: Instance)
	local function sanitize(obj: Instance)
		if obj:IsA("BasePart") then
			obj.Anchored = true
			obj.CanCollide = false
			obj.CanQuery = false
			obj.CanTouch = false
		elseif obj:IsA("Light") then
			obj.Shadows = false
		end
	end
	sanitize(inst)
	for _, desc in inst:GetDescendants() do
		sanitize(desc)
	end
end

function RoomSkinApplier.getThemeFolder(themeId: string): Instance?
	local root = ServerStorage:FindFirstChild(SkinContract.THEME_SKINS_FOLDER)
	if not root then
		return nil
	end
	local theme = root:FindFirstChild(themeId)
	if theme and (theme:IsA("Folder") or theme:IsA("Model")) then
		return theme
	end
	return nil
end

function RoomSkinApplier.applyToCell(cellModel: Model, prefabName: string, themeFolder: Instance?): ApplyStats
	local stats: ApplyStats = {
		themeId = if themeFolder then themeFolder.Name else "Greybox",
		appliedTheme = false,
		partsSkinned = 0,
		partsFallback = 0,
	}

	if not themeFolder then
		return stats
	end

	-- Validate theme once per folder instance and log warnings without crashing live runs
	if not validatedCache[themeFolder] then
		validatedCache[themeFolder] = true
		local check = SkinContract.validateTheme(themeFolder)
		if not check.ok then
			warn(
				string.format(
					"[RoomSkinApplier] Theme '%s' contract warnings:\n  - %s",
					check.themeId,
					table.concat(check.errors, "\n  - ")
				)
			)
		end
	end

	local oldSkin = cellModel:FindFirstChild("Skin")
	if oldSkin then
		oldSkin:Destroy()
	end

	local skinFolder = Instance.new("Folder")
	skinFolder.Name = "Skin"

	for _, child in cellModel:GetChildren() do
		if child:IsA("BasePart") and SkinContract.isStructuralName(child.Name) then
			local template = SkinContract.lookupThemeAsset(themeFolder, prefabName, child)
			if template then
				local clone = template:Clone()
				clone.Name = child.Name .. "_Art"
				enforceArtPhysics(clone)
				if clone:IsA("Model") then
					clone:PivotTo(child.CFrame)
				elseif clone:IsA("BasePart") then
					clone.CFrame = child.CFrame
				end
				clone.Parent = skinFolder
				-- Hide skeleton part while keeping its exact collision box active
				child.Transparency = 1
				stats.partsSkinned += 1
			else
				stats.partsFallback += 1
			end
		end
	end

	if stats.partsSkinned > 0 then
		skinFolder.Parent = cellModel
		stats.appliedTheme = true
		-- Remove placeholder decorative geometry once a real theme skin attaches
		local placeholder = cellModel:FindFirstChild(SkinContract.PLACEHOLDER_FOLDER)
		if placeholder then
			placeholder:Destroy()
		end
		cellModel:SetAttribute("ThemeId", themeFolder.Name)
	else
		skinFolder:Destroy()
	end

	return stats
end

function RoomSkinApplier.applyToContainer(
	container: Instance,
	prefabByModel: { [Model]: string },
	themeId: string
): (Instance?, number, number)
	local themeFolder = RoomSkinApplier.getThemeFolder(themeId)
	local totalSkinned = 0
	local totalFallback = 0

	for model, prefabName in prefabByModel do
		if model.Parent == container then
			local res = RoomSkinApplier.applyToCell(model, prefabName, themeFolder)
			totalSkinned += res.partsSkinned
			totalFallback += res.partsFallback
		end
	end

	return themeFolder, totalSkinned, totalFallback
end

function RoomSkinApplier.clearCache()
	table.clear(validatedCache)
end

return RoomSkinApplier
