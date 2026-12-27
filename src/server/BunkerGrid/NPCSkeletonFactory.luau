--!strict
--[[
  NPCSkeletonFactory  –  Modular, unique-bone-name skeleton builders matching
  Tardes' Google Drive concept art, wired directly for zero-code Blender skin swaps.

  Concept-matched silhouettes:
    1. MainNPC_Stalker  – Armless pale humanoid torso on 6 spider legs (unique bones).
    2. RoomInstanceNPC  – Pitch-black spindly crouching silhouette, tall conical black hood, pale face.
    3. ToadPassiveNPC   – Pale Surinam-toad with porous back cavities & long bony forelimbs.
    4. DeerIntroRig     – Spotted slender deer body with uncanny pale humanoid face.
    5. CallerNPC        – Synergy caller/facehugger entity (spawns >= 3 clues, screams to summon Stalker).

  All decorative limbs are Anchored = false, CanCollide = false, Massless = true,
  and welded to HumanoidRootPart via WeldConstraint (or Anchored = true for static NPCs).
  Swap any Blender rig by dropping it into ServerStorage/NPCSkins/<NpcId>.
]]

local AssetRegistry = require(script.Parent.AssetRegistry)
local MonsterSkinApplier = require(script.Parent.MonsterSkinApplier)

local NPCSkeletonFactory = {}

local function makeBone(
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	mat: Enum.Material,
	root: BasePart,
	dynamic: boolean
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = mat
	p.Anchored = not dynamic
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent

	if dynamic then
		local wc = Instance.new("WeldConstraint")
		wc.Part0 = root
		wc.Part1 = p
		wc.Parent = p
	end
	return p
end

local function makeRoot(model: Model, size: Vector3, dynamic: boolean): Part
	local hrp = Instance.new("Part")
	hrp.Name = "HumanoidRootPart"
	hrp.Size = size
	hrp.CFrame = CFrame.new(0, size.Y * 0.5, 0)
	hrp.Transparency = 1
	hrp.Anchored = not dynamic
	hrp.CanCollide = dynamic
	hrp.CanQuery = true
	hrp.CanTouch = false
	hrp.Parent = model
	model.PrimaryPart = hrp
	return hrp
end

-- 1. MainNPC_Stalker: armless pale flesh torso rising out of 6 arachnid spider legs
function NPCSkeletonFactory.buildStalkerSkeleton(): Model
	local m = Instance.new("Model")
	m.Name = "MainNPC_Stalker"
	local root = makeRoot(m, Vector3.new(2.8, 6.4, 1.6), true)

	local flesh = Color3.fromRGB(168, 134, 126)
	local darkFlesh = Color3.fromRGB(98, 66, 62)
	local maw = Color3.fromRGB(48, 16, 18)

	local hum = Instance.new("Humanoid")
	hum.WalkSpeed = 10
	hum.AutoRotate = true
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	hum.Parent = m
	local animator = Instance.new("Animator")
	animator.Parent = hum

	makeBone(m, "Pelvis", Vector3.new(1.8, 0.9, 1.4), CFrame.new(0, 2.2, 0), darkFlesh, Enum.Material.Slate, root, true)
	makeBone(m, "SpineTorso", Vector3.new(1.5, 2.1, 1.0), CFrame.new(0, 3.6, 0), flesh, Enum.Material.Slate, root, true)
	makeBone(
		m,
		"ShoulderStump_L",
		Vector3.new(0.85, 0.65, 0.75),
		CFrame.new(-1.05, 4.35, 0) * CFrame.Angles(0, 0, 0.25),
		flesh,
		Enum.Material.Slate,
		root,
		true
	)
	makeBone(
		m,
		"ShoulderStump_R",
		Vector3.new(0.85, 0.65, 0.75),
		CFrame.new(1.05, 4.35, 0) * CFrame.Angles(0, 0, -0.25),
		flesh,
		Enum.Material.Slate,
		root,
		true
	)
	makeBone(
		m,
		"HeadMaw",
		Vector3.new(0.82, 1.28, 0.9),
		CFrame.new(0, 5.25, -0.1),
		flesh,
		Enum.Material.Slate,
		root,
		true
	)
	makeBone(
		m,
		"MouthCavity",
		Vector3.new(0.52, 0.36, 0.25),
		CFrame.new(0, 4.95, -0.46),
		maw,
		Enum.Material.SmoothPlastic,
		root,
		true
	)

	-- 6 spider legs radiating around Pelvis (fits cleanly inside 8W x 9H doorways)
	local legAngles = { -2.4, -1.6, -0.8, 0.8, 1.6, 2.4 }
	for i, ang in legAngles do
		local dir = Vector3.new(math.sin(ang), 0, math.cos(ang))
		local upperPos = Vector3.new(0, 2.35, 0) + dir * 1.45
		local upperCF = CFrame.lookAt(upperPos, upperPos + dir) * CFrame.Angles(0.55, 0, 0)
		makeBone(
			m,
			"SpiderLeg_" .. i,
			Vector3.new(0.28, 0.32, 2.2),
			upperCF,
			darkFlesh,
			Enum.Material.Slate,
			root,
			true
		)
		local lowerPos = Vector3.new(0, 1.2, 0) + dir * 2.55
		local lowerCF = CFrame.lookAt(lowerPos, lowerPos + dir) * CFrame.Angles(-1.18, 0, 0)
		makeBone(m, "SpiderTibia_" .. i, Vector3.new(0.18, 0.2, 2.4), lowerCF, flesh, Enum.Material.Slate, root, true)
	end

	local dropIn = AssetRegistry.findDropInAsset(AssetRegistry.NPC_SKINS_FOLDER, "MainNPC_Stalker")
	if dropIn then
		MonsterSkinApplier.apply(m, dropIn.Name)
	end
	m:SetAttribute("SkeletonId", "MainNPC_Stalker")
	return m
end

-- 2. RoomInstanceNPC: pitch-black spindly crouching silhouette, conical hood & pale human face
function NPCSkeletonFactory.buildRoomInstanceSkeleton(): Model
	local m = Instance.new("Model")
	m.Name = "RoomInstanceNPC"
	local root = makeRoot(m, Vector3.new(2.0, 5.2, 1.8), false)

	local voidBlack = Color3.fromRGB(10, 10, 12)
	local paleFace = Color3.fromRGB(218, 212, 206)

	makeBone(
		m,
		"Torso",
		Vector3.new(0.95, 2.2, 0.65),
		CFrame.new(0, 2.5, 0.3) * CFrame.Angles(0.45, 0, 0),
		voidBlack,
		Enum.Material.SmoothPlastic,
		root,
		false
	)
	-- Tall pointed conical black hood built from stacked tapering segments
	for s = 1, 5 do
		local w = math.max(0.16, 1.05 - (s - 1) * 0.21)
		makeBone(
			m,
			"HoodCone_" .. s,
			Vector3.new(w, 0.65, w),
			CFrame.new(0, 3.9 + (s - 1) * 0.56, -0.25 + (s - 1) * 0.14) * CFrame.Angles(-0.28, 0, 0),
			voidBlack,
			Enum.Material.Fabric,
			root,
			false
		)
	end
	makeBone(
		m,
		"PaleFace",
		Vector3.new(0.72, 0.78, 0.26),
		CFrame.new(0, 3.65, -0.68),
		paleFace,
		Enum.Material.SmoothPlastic,
		root,
		false
	)
	for _, side in { { "L", -0.18 }, { "R", 0.18 } } do
		makeBone(
			m,
			"Eye_" .. side[1],
			Vector3.new(0.15, 0.15, 0.1),
			CFrame.new(side[2], 3.74, -0.82),
			voidBlack,
			Enum.Material.SmoothPlastic,
			root,
			false
		)
		makeBone(
			m,
			"Arm_" .. side[1],
			Vector3.new(0.18, 3.0, 0.18),
			CFrame.new(side[2] * 3.1, 1.9, -0.45) * CFrame.Angles(0.25, 0, if side[1] == "L" then 0.15 else -0.15),
			voidBlack,
			Enum.Material.SmoothPlastic,
			root,
			false
		)
		makeBone(
			m,
			"Leg_" .. side[1],
			Vector3.new(0.22, 3.2, 0.22),
			CFrame.new(side[2] * 3.0, 1.25, -0.8) * CFrame.Angles(-0.85, 0, 0),
			voidBlack,
			Enum.Material.SmoothPlastic,
			root,
			false
		)
	end

	m:SetAttribute("SkeletonId", "RoomInstanceNPC")
	return m
end

-- 3. ToadPassiveNPC: pale Surinam-toad with porous back cavities & long bony forelimbs
function NPCSkeletonFactory.buildToadSkeleton(): Model
	local m = Instance.new("Model")
	m.Name = "ToadPassiveNPC"
	local root = makeRoot(m, Vector3.new(1.5, 0.7, 1.9), false)

	local paleSkin = Color3.fromRGB(204, 194, 168)
	local poreDark = Color3.fromRGB(64, 42, 28)

	makeBone(
		m,
		"FlatBody",
		Vector3.new(1.2, 0.42, 1.35),
		CFrame.new(0, 0.28, 0),
		paleSkin,
		Enum.Material.Pebble,
		root,
		false
	)
	makeBone(
		m,
		"Head",
		Vector3.new(0.85, 0.34, 0.52),
		CFrame.new(0, 0.26, -0.78),
		paleSkin,
		Enum.Material.Pebble,
		root,
		false
	)
	local poreIdx = 0
	for px = -1, 1 do
		for pz = -1, 1 do
			poreIdx += 1
			makeBone(
				m,
				"BackPore_" .. poreIdx,
				Vector3.new(0.2, 0.08, 0.2),
				CFrame.new(px * 0.3, 0.5, pz * 0.32),
				poreDark,
				Enum.Material.Slate,
				root,
				false
			)
		end
	end
	for _, side in { { "L", -1 }, { "R", 1 } } do
		makeBone(
			m,
			"Forelimb_" .. side[1],
			Vector3.new(0.18, 0.16, 0.95),
			CFrame.new(side[2] * 0.65, 0.16, -0.75) * CFrame.Angles(0, side[2] * 0.22, 0),
			paleSkin,
			Enum.Material.Pebble,
			root,
			false
		)
		makeBone(
			m,
			"HindLeg_" .. side[1],
			Vector3.new(0.36, 0.26, 0.85),
			CFrame.new(side[2] * 0.72, 0.18, 0.65) * CFrame.Angles(0, -side[2] * 0.45, 0),
			paleSkin,
			Enum.Material.Pebble,
			root,
			false
		)
		makeBone(
			m,
			"Eye_" .. side[1],
			Vector3.new(0.11, 0.11, 0.11),
			CFrame.new(side[2] * 0.28, 0.42, -0.88),
			poreDark,
			Enum.Material.SmoothPlastic,
			root,
			false
		)
	end

	m:SetAttribute("SkeletonId", "ToadPassiveNPC")
	return m
end

-- 4. DeerIntroRig: spotted slender deer with uncanny pale humanoid face
function NPCSkeletonFactory.buildDeerSkeleton(): Model
	local m = Instance.new("Model")
	m.Name = "DeerIntroRig"
	local root = makeRoot(m, Vector3.new(2.0, 5.4, 4.6), false)

	local coat = Color3.fromRGB(112, 68, 48)
	local belly = Color3.fromRGB(204, 194, 184)
	local humanPale = Color3.fromRGB(202, 168, 172)

	makeBone(m, "Body", Vector3.new(1.5, 1.45, 3.2), CFrame.new(0, 3.1, 0), coat, Enum.Material.Fabric, root, false)
	makeBone(m, "Belly", Vector3.new(1.2, 0.5, 2.7), CFrame.new(0, 2.38, 0), belly, Enum.Material.Fabric, root, false)
	makeBone(
		m,
		"Neck",
		Vector3.new(0.75, 1.6, 0.85),
		CFrame.new(0, 4.15, -1.45) * CFrame.Angles(-0.22, 0, 0),
		coat,
		Enum.Material.Fabric,
		root,
		false
	)
	makeBone(
		m,
		"HumanFace",
		Vector3.new(0.88, 1.15, 0.82),
		CFrame.new(0, 5.05, -1.78),
		humanPale,
		Enum.Material.SmoothPlastic,
		root,
		false
	)
	makeBone(
		m,
		"Mouth",
		Vector3.new(0.32, 0.32, 0.14),
		CFrame.new(0, 4.78, -2.18),
		Color3.fromRGB(58, 18, 22),
		Enum.Material.SmoothPlastic,
		root,
		false
	)
	for _, s in { { "FL", -0.5, -1.1 }, { "FR", 0.5, -1.1 }, { "BL", -0.5, 1.2 }, { "BR", 0.5, 1.2 } } do
		makeBone(
			m,
			"Leg_" .. s[1],
			Vector3.new(0.28, 2.4, 0.28),
			CFrame.new(s[2], 1.2, s[3]),
			coat,
			Enum.Material.Fabric,
			root,
			false
		)
	end
	for _, sx in { -0.2, 0.2 } do
		makeBone(
			m,
			if sx < 0 then "Eye_L" else "Eye_R",
			Vector3.new(0.16, 0.14, 0.1),
			CFrame.new(sx, 5.18, -2.18),
			Color3.fromRGB(22, 24, 30),
			Enum.Material.SmoothPlastic,
			root,
			false
		)
	end
	for i = 1, 6 do
		makeBone(
			m,
			"Spot_" .. i,
			Vector3.new(0.12, 0.22, 0.26),
			CFrame.new(if i % 2 == 0 then 0.78 else -0.78, 3.25 + (i % 3) * 0.22, -0.8 + i * 0.3),
			belly,
			Enum.Material.Fabric,
			root,
			false
		)
	end
	makeBone(
		m,
		"Tail",
		Vector3.new(0.25, 0.75, 0.25),
		CFrame.new(0, 2.9, 1.65) * CFrame.Angles(0.35, 0, 0),
		belly,
		Enum.Material.Fabric,
		root,
		false
	)

	m:SetAttribute("SkeletonId", "DeerIntroRig")
	return m
end

-- 5. CallerNPC: FNAF Balloon Boy / Facehugger synergy entity
function NPCSkeletonFactory.buildCallerSkeleton(): Model
	local m = Instance.new("Model")
	m.Name = "CallerNPC"
	local root = makeRoot(m, Vector3.new(1.8, 3.4, 1.8), true)

	local bodyCol = Color3.fromRGB(72, 62, 66)
	local sacCol = Color3.fromRGB(224, 146, 56)

	local hum = Instance.new("Humanoid")
	hum.WalkSpeed = 11
	hum.AutoRotate = true
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	hum.Parent = m
	local animator = Instance.new("Animator")
	animator.Parent = hum

	makeBone(m, "Torso", Vector3.new(1.1, 1.4, 0.9), CFrame.new(0, 1.5, 0), bodyCol, Enum.Material.Slate, root, true)
	makeBone(m, "Head", Vector3.new(0.9, 0.9, 0.9), CFrame.new(0, 2.55, -0.1), bodyCol, Enum.Material.Slate, root, true)
	local sac = makeBone(
		m,
		"ThroatSac",
		Vector3.new(0.68, 0.56, 0.58),
		CFrame.new(0, 2.08, -0.45),
		sacCol,
		Enum.Material.Neon,
		root,
		true
	)
	local glow = Instance.new("PointLight")
	glow.Color = sacCol
	glow.Range = 8
	glow.Brightness = 0.55
	glow.Shadows = false
	glow.Parent = sac

	for _, side in { { "L", -1 }, { "R", 1 } } do
		makeBone(
			m,
			"Claw_" .. side[1],
			Vector3.new(0.24, 1.6, 0.24),
			CFrame.new(side[2] * 0.72, 1.5, -0.35) * CFrame.Angles(0.55, 0, side[2] * 0.2),
			bodyCol,
			Enum.Material.Slate,
			root,
			true
		)
		makeBone(
			m,
			"Leg_" .. side[1],
			Vector3.new(0.32, 1.1, 0.32),
			CFrame.new(side[2] * 0.38, 0.55, 0),
			bodyCol,
			Enum.Material.Slate,
			root,
			true
		)
		makeBone(
			m,
			"Eye_" .. side[1],
			Vector3.new(0.18, 0.14, 0.12),
			CFrame.new(side[2] * 0.22, 2.66, -0.54),
			Color3.fromRGB(255, 224, 108),
			Enum.Material.Neon,
			root,
			true
		)
	end

	local dropIn = AssetRegistry.findDropInAsset(AssetRegistry.NPC_SKINS_FOLDER, "CallerNPC")
	if dropIn then
		MonsterSkinApplier.apply(m, dropIn.Name)
	end
	m:SetAttribute("SkeletonId", "CallerNPC")
	return m
end

return NPCSkeletonFactory
