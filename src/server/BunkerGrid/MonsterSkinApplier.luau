--!strict
--[[
  MonsterSkinApplier  –  Welds Creative Lead mesh kits from
  ServerStorage/MonsterSkins/<SkinId>/ onto the invisible Stalker skeleton rig
  while leaving Humanoid, HumanoidRootPart, hitbox, AI, and pathfinding untouched.
]]

local ServerStorage = game:GetService("ServerStorage")

local Config = require(script.Parent.Config)
local SkinContract = require(script.Parent.SkinContract)

local MonsterSkinApplier = {}

export type RigValidationReport = {
	name: string,
	ok: boolean,
	score: number, -- higher is cleaner / fewer issues
	partCount: number,
	unweldedParts: { string },
	duplicateNames: { string },
	errors: { string },
	warnings: { string },
}

-- Evaluates an NPC character rig (e.g. multiple Blender imports / copies) and
-- scores structural health so we always pick the most issueless model.
function MonsterSkinApplier.validateRig(model: Model): RigValidationReport
	local errors: { string } = {}
	local warnings: { string } = {}
	local unwelded: { string } = {}
	local duplicateNames: { string } = {}
	local nameCounts: { [string]: number } = {}
	local score = 100
	local partCount = 0

	local rootPart = model.PrimaryPart or model:FindFirstChild("HumanoidRootPart")
	if not rootPart or not rootPart:IsA("BasePart") then
		table.insert(errors, "Missing PrimaryPart / HumanoidRootPart")
		score -= 60
	elseif rootPart.Anchored then
		table.insert(warnings, "PrimaryPart is Anchored (cannot chase with Humanoid)")
		score -= 20
	end

	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		table.insert(errors, "Missing Humanoid")
		score -= 50
	elseif not humanoid:FindFirstChildOfClass("Animator") then
		table.insert(warnings, "Missing Animator (will auto-create at runtime)")
		score -= 3
	end

	local _, bboxSize = model:GetBoundingBox()
	if bboxSize.X > Config.DOOR_W - 0.5 or bboxSize.Z > Config.DOOR_W - 0.5 then
		table.insert(
			errors,
			string.format(
				"Bounding box XZ (%.2f x %.2f) risks clipping DOOR_W=%d",
				bboxSize.X,
				bboxSize.Z,
				Config.DOOR_W
			)
		)
		score -= 35
	end
	if bboxSize.Y > Config.DOOR_H - 0.25 then
		table.insert(
			errors,
			string.format("Bounding box height (%.2f) risks clipping DOOR_H=%d", bboxSize.Y, Config.DOOR_H)
		)
		score -= 35
	end

	for _, desc in model:GetDescendants() do
		if desc:IsA("BasePart") then
			partCount += 1
			nameCounts[desc.Name] = (nameCounts[desc.Name] or 0) + 1
			if rootPart and desc ~= rootPart then
				if desc.Anchored then
					table.insert(errors, desc.Name .. " is Anchored (will freeze/break movement)")
					score -= 20
				end
				if desc.CanCollide then
					table.insert(warnings, desc.Name .. " has CanCollide=true (should be false on decorative limbs)")
					score -= 5
				end
				if not desc.Massless then
					table.insert(warnings, desc.Name .. " is not Massless")
					score -= 2
				end
				local hasJoint = desc:FindFirstChildOfClass("WeldConstraint") ~= nil
					or desc:FindFirstChildOfClass("Motor6D") ~= nil
					or desc:FindFirstChildOfClass("Weld") ~= nil
				if not hasJoint then
					-- Also check if any WeldConstraint/Motor6D elsewhere targets this part
					local linked = false
					for _, j in model:GetDescendants() do
						if
							(j:IsA("WeldConstraint") or j:IsA("Motor6D") or j:IsA("Weld"))
							and (j.Part0 == desc or j.Part1 == desc)
						then
							linked = true
							break
						end
					end
					if not linked then
						table.insert(unwelded, desc.Name)
						table.insert(errors, desc.Name .. " has no WeldConstraint/Motor6D (fragile/floating)")
						score -= 25
					end
				end
			end
		elseif desc:IsA("Light") and desc.Shadows then
			table.insert(warnings, desc.Name .. " has Shadows=true (violates single-shadow rule)")
			score -= 5
		end
	end

	for n, cnt in nameCounts do
		if cnt > 1 then
			table.insert(duplicateNames, string.format("%s(x%d)", n, cnt))
			table.insert(
				warnings,
				string.format("Duplicate part name %s (x%d) — rename _L/_R for Motor6D rigging", n, cnt)
			)
			score -= 1 * (cnt - 1)
		end
	end
	table.sort(duplicateNames)

	if partCount == 0 then
		table.insert(errors, "Rig has zero BaseParts")
		score -= 100
	end

	return {
		name = model.Name,
		ok = #errors == 0,
		score = score,
		partCount = partCount,
		unweldedParts = unwelded,
		duplicateNames = duplicateNames,
		errors = errors,
		warnings = warnings,
	}
end

-- Given multiple candidate character Models (e.g. Blender imports with copies),
-- picks the healthiest/most issueless rig by score (breaking ties deterministically by name).
function MonsterSkinApplier.selectCleanestRig(
	candidates: { Model }
): (Model?, RigValidationReport?, { RigValidationReport })
	local reports: { RigValidationReport } = {}
	local bestModel: Model? = nil
	local bestReport: RigValidationReport? = nil

	for _, m in candidates do
		local rep = MonsterSkinApplier.validateRig(m)
		table.insert(reports, rep)
		if
			bestReport == nil
			or rep.score > bestReport.score
			or (rep.score == bestReport.score and rep.name < bestReport.name)
		then
			bestModel = m
			bestReport = rep
		end
	end

	return bestModel, bestReport, reports
end

local function findBoneForSkinPart(skeleton: Model, rootPart: BasePart, skinPartName: string): BasePart
	local exact = skeleton:FindFirstChild(skinPartName)
	if exact and exact:IsA("BasePart") then
		return exact
	end

	-- Support _L / _R suffix matching when skeleton still has duplicate un-suffixed limb names
	local baseName, side = skinPartName:match("^(.+)_([LR])$")
	if baseName and side then
		local matches: { BasePart } = {}
		for _, c in skeleton:GetChildren() do
			if c:IsA("BasePart") and c.Name == baseName then
				table.insert(matches, c)
			end
		end
		if #matches == 1 then
			return matches[1]
		elseif #matches >= 2 then
			table.sort(matches, function(a, b)
				local ax = rootPart.CFrame:PointToObjectSpace(a.Position).X
				local bx = rootPart.CFrame:PointToObjectSpace(b.Position).X
				return ax < bx
			end)
			return if side == "L" then matches[1] else matches[#matches]
		end
	end

	return rootPart
end

local function enforceSkinPartRules(part: BasePart)
	part.Anchored = false
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Massless = true
end

function MonsterSkinApplier.getSkinFolder(skinId: string): Instance?
	local root = ServerStorage:FindFirstChild(SkinContract.MONSTER_SKINS_FOLDER)
	if not root then
		return nil
	end
	local skin = root:FindFirstChild(skinId)
	if skin and (skin:IsA("Folder") or skin:IsA("Model")) then
		return skin
	end
	return nil
end

function MonsterSkinApplier.apply(skeleton: Model, skinId: string): boolean
	local rootPart = skeleton.PrimaryPart or skeleton:FindFirstChild("HumanoidRootPart")
	if not rootPart or not rootPart:IsA("BasePart") then
		warn("[MonsterSkinApplier] Skeleton missing PrimaryPart/HumanoidRootPart")
		return false
	end

	local skinFolder = MonsterSkinApplier.getSkinFolder(skinId)
	if not skinFolder then
		return false
	end

	local check = SkinContract.validateMonsterSkin(skinFolder)
	if not check.ok then
		warn(
			string.format(
				"[MonsterSkinApplier] Skin '%s' contract warnings:\n  - %s",
				skinId,
				table.concat(check.errors, "\n  - ")
			)
		)
	end

	-- Remove any previous attached skin folder
	local oldSkin = skeleton:FindFirstChild("MonsterSkin")
	if oldSkin then
		oldSkin:Destroy()
	end

	-- Hide existing skeleton visuals without touching PrimaryPart collision/hitbox
	for _, desc in skeleton:GetDescendants() do
		if desc:IsA("BasePart") and desc ~= rootPart then
			desc.Transparency = 1
		end
	end

	local container = Instance.new("Folder")
	container.Name = "MonsterSkin"
	container.Parent = skeleton

	local attachedCount = 0
	for _, child in skinFolder:GetChildren() do
		if child:IsA("Model") or child:IsA("BasePart") then
			local anchorPart = findBoneForSkinPart(skeleton, rootPart, child.Name)

			local clone = child:Clone()
			if clone:IsA("Model") then
				clone:PivotTo(anchorPart.CFrame)
				for _, desc in clone:GetDescendants() do
					if desc:IsA("BasePart") then
						enforceSkinPartRules(desc)
						local weld = Instance.new("WeldConstraint")
						weld.Part0 = anchorPart
						weld.Part1 = desc
						weld.Parent = desc
					elseif desc:IsA("Light") then
						desc.Shadows = false
					end
				end
			elseif clone:IsA("BasePart") then
				clone.CFrame = anchorPart.CFrame
				enforceSkinPartRules(clone)
				for _, desc in clone:GetDescendants() do
					if desc:IsA("BasePart") then
						enforceSkinPartRules(desc)
					elseif desc:IsA("Light") then
						desc.Shadows = false
					end
				end
				local weld = Instance.new("WeldConstraint")
				weld.Part0 = anchorPart
				weld.Part1 = clone
				weld.Parent = clone
			end

			clone.Parent = container
			attachedCount += 1
		end
	end

	skeleton:SetAttribute("MonsterSkinId", skinId)
	return attachedCount > 0
end

return MonsterSkinApplier
