--!strict
--[[
  ObjectLibrary  –  Clean modular skeleton builders for every interactive object
  & prop in Tardes (battery, stun gun, proximity-glow fuse, color-coded keys &
  locked doors, Stage 3+ crank generator, vent grates, varied hiding spots,
  letters, and uncanny wall drawings).

  Every builder routes through AssetRegistry.resolveObjectVisual so Creative Lead
  Blender models dropped into ServerStorage/ObjectSkins/<AssetId> swap in
  seamlessly with ZERO code changes.
]]

local AssetRegistry = require(script.Parent.AssetRegistry)

local ObjectLibrary = {}

ObjectLibrary.LOCK_COLORS = table.freeze({
	Amber = Color3.fromRGB(238, 174, 52),
	Crimson = Color3.fromRGB(204, 52, 52),
	Cobalt = Color3.fromRGB(64, 134, 224),
})

local function part(
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	mat: Enum.Material,
	collide: boolean?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = mat
	p.Anchored = true
	p.CanCollide = collide == true
	p.CanQuery = true
	p.CanTouch = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function makeModel(name: string): Model
	local m = Instance.new("Model")
	m.Name = name
	return m
end

function ObjectLibrary.buildBattery(): Model
	local model = AssetRegistry.resolveObjectVisual("Object_Battery", function()
		local m = makeModel("Object_Battery")
		local body = part(
			m,
			"CellBody",
			Vector3.new(0.48, 0.72, 0.48),
			CFrame.new(0, 0.36, 0),
			Color3.fromRGB(36, 48, 42),
			Enum.Material.Metal
		)
		part(
			m,
			"CopperCap",
			Vector3.new(0.5, 0.16, 0.5),
			CFrame.new(0, 0.64, 0),
			Color3.fromRGB(196, 132, 62),
			Enum.Material.Metal
		)
		part(
			m,
			"Terminal",
			Vector3.new(0.18, 0.08, 0.18),
			CFrame.new(0, 0.76, 0),
			Color3.fromRGB(196, 202, 206),
			Enum.Material.Metal
		)
		local strip = part(
			m,
			"ChargeStrip",
			Vector3.new(0.5, 0.12, 0.08),
			CFrame.new(0, 0.38, -0.22),
			Color3.fromRGB(116, 224, 152),
			Enum.Material.Neon
		)
		local glow = Instance.new("PointLight")
		glow.Color = Color3.fromRGB(116, 224, 152)
		glow.Range = 5
		glow.Brightness = 0.35
		glow.Shadows = false
		glow.Parent = strip
		m.PrimaryPart = body
		return m
	end)
	return model
end

function ObjectLibrary.buildStunGun(): Model
	local model = AssetRegistry.resolveObjectVisual("Object_StunGun", function()
		local m = makeModel("Object_StunGun")
		local body = part(
			m,
			"Receiver",
			Vector3.new(0.28, 0.34, 1.05),
			CFrame.new(0, 0.35, 0),
			Color3.fromRGB(48, 54, 58),
			Enum.Material.Metal
		)
		part(
			m,
			"Grip",
			Vector3.new(0.24, 0.42, 0.28),
			CFrame.new(0, 0.14, 0.28) * CFrame.Angles(0.2, 0, 0),
			Color3.fromRGB(28, 30, 32),
			Enum.Material.SmoothPlastic
		)
		part(
			m,
			"YellowShell",
			Vector3.new(0.32, 0.18, 0.62),
			CFrame.new(0, 0.42, -0.14),
			Color3.fromRGB(224, 186, 48),
			Enum.Material.SmoothPlastic
		)
		for _, sx in { -0.09, 0.09 } do
			part(
				m,
				"Prong",
				Vector3.new(0.05, 0.05, 0.28),
				CFrame.new(sx, 0.38, -0.62),
				Color3.fromRGB(172, 228, 255),
				Enum.Material.Neon
			)
		end
		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(122, 210, 255)
		light.Range = 6
		light.Brightness = 0.42
		light.Shadows = false
		light.Parent = body
		m.PrimaryPart = body
		return m
	end)
	return model
end

-- Proximity-glow fuse: dim at distance, gently pulses warm amber when player <= 14 studs
function ObjectLibrary.buildProximityFuse(): Model
	local model = AssetRegistry.resolveObjectVisual("Object_Fuse", function()
		local m = makeModel("Object_Fuse")
		local tube = part(
			m,
			"CeramicTube",
			Vector3.new(0.28, 0.72, 0.28),
			CFrame.new(0, 0.36, 0),
			Color3.fromRGB(196, 188, 168),
			Enum.Material.CeramicTiles
		)
		part(
			m,
			"CapTop",
			Vector3.new(0.32, 0.14, 0.32),
			CFrame.new(0, 0.68, 0),
			Color3.fromRGB(176, 134, 62),
			Enum.Material.Metal
		)
		part(
			m,
			"CapBot",
			Vector3.new(0.32, 0.14, 0.32),
			CFrame.new(0, 0.07, 0),
			Color3.fromRGB(176, 134, 62),
			Enum.Material.Metal
		)
		local core = part(
			m,
			"ProximityGlowCore",
			Vector3.new(0.18, 0.36, 0.18),
			CFrame.new(0, 0.38, 0),
			Color3.fromRGB(255, 194, 92),
			Enum.Material.Neon
		)
		core.Transparency = 0.75
		local pl = Instance.new("PointLight")
		pl.Name = "ProximityGlowLight"
		pl.Color = Color3.fromRGB(255, 194, 92)
		pl.Range = 7
		pl.Brightness = 0
		pl.Shadows = false
		pl.Parent = core
		m.PrimaryPart = tube
		return m
	end)
	model:SetAttribute("ProximityGlow", true)
	return model
end

function ObjectLibrary.buildDoorKey(colorName: string): Model
	local col = ObjectLibrary.LOCK_COLORS[colorName] or ObjectLibrary.LOCK_COLORS.Amber
	local model = AssetRegistry.resolveObjectVisual("Object_DoorKey", function()
		local m = makeModel("Object_DoorKey_" .. colorName)
		local bow = part(m, "KeyBow", Vector3.new(0.42, 0.1, 0.42), CFrame.new(0, 0.25, 0.24), col, Enum.Material.Metal)
		part(m, "KeyShaft", Vector3.new(0.1, 0.08, 0.62), CFrame.new(0, 0.25, -0.2), col, Enum.Material.Metal)
		part(m, "KeyTooth1", Vector3.new(0.18, 0.08, 0.08), CFrame.new(0.1, 0.25, -0.34), col, Enum.Material.Metal)
		part(m, "KeyTooth2", Vector3.new(0.14, 0.08, 0.08), CFrame.new(0.08, 0.25, -0.46), col, Enum.Material.Metal)
		local pl = Instance.new("PointLight")
		pl.Color = col
		pl.Range = 6
		pl.Brightness = 0.55
		pl.Shadows = false
		pl.Parent = bow
		m.PrimaryPart = bow
		return m
	end)
	model:SetAttribute("KeyColor", colorName)
	return model
end

function ObjectLibrary.buildLockedDoor(colorName: string): Model
	local col = ObjectLibrary.LOCK_COLORS[colorName] or ObjectLibrary.LOCK_COLORS.Amber
	local model = AssetRegistry.resolveObjectVisual("Object_LockedDoor", function()
		local m = makeModel("Object_LockedDoor_" .. colorName)
		local leaf = part(
			m,
			"DoorLeaf",
			Vector3.new(7.8, 8.9, 0.6),
			CFrame.new(0, 4.45, 0),
			Color3.fromRGB(48, 52, 54),
			Enum.Material.DiamondPlate,
			true
		)
		part(m, "StripeBand", Vector3.new(7.85, 0.65, 0.66), CFrame.new(0, 4.6, 0), col, Enum.Material.SmoothPlastic)
		local lockLamp =
			part(m, "LockBeacon", Vector3.new(0.7, 0.7, 0.8), CFrame.new(2.7, 4.6, 0), col, Enum.Material.Neon)
		local pl = Instance.new("PointLight")
		pl.Color = col
		pl.Range = 10
		pl.Brightness = 0.75
		pl.Shadows = false
		pl.Parent = lockLamp
		m.PrimaryPart = leaf
		return m
	end)
	model:SetAttribute("KeyColor", colorName)
	return model
end

function ObjectLibrary.buildCrankGenerator(): Model
	local model = AssetRegistry.resolveObjectVisual("Object_CrankGenerator", function()
		local m = makeModel("Object_CrankGenerator")
		local base = part(
			m,
			"Base",
			Vector3.new(4.8, 0.5, 3.2),
			CFrame.new(0, 0.25, 0),
			Color3.fromRGB(44, 48, 46),
			Enum.Material.DiamondPlate
		)
		part(
			m,
			"EngineBlock",
			Vector3.new(3.8, 2.6, 2.4),
			CFrame.new(0, 1.8, 0),
			Color3.fromRGB(82, 62, 48),
			Enum.Material.CorrodedMetal
		)
		part(
			m,
			"ExhaustStack",
			Vector3.new(0.45, 2.2, 0.45),
			CFrame.new(1.4, 3.6, 0.6),
			Color3.fromRGB(52, 48, 46),
			Enum.Material.Metal
		)
		part(
			m,
			"CrankWheel",
			Vector3.new(0.35, 1.4, 1.4),
			CFrame.new(-2.1, 2.0, 0),
			Color3.fromRGB(196, 148, 56),
			Enum.Material.Metal
		)
		-- 4 charge bars lighting up green as players crank 0% -> 100%
		for i = 1, 4 do
			local bar = part(
				m,
				"ChargeBar_" .. i,
				Vector3.new(0.55, 0.28, 0.14),
				CFrame.new(-1.0 + (i - 1) * 0.68, 2.55, -1.24),
				Color3.fromRGB(122, 42, 42),
				Enum.Material.Neon
			)
			bar:SetAttribute("BarIndex", i)
		end
		local lamp = part(
			m,
			"StatusBeacon",
			Vector3.new(0.5, 0.5, 0.5),
			CFrame.new(-1.2, 3.35, 0),
			Color3.fromRGB(224, 96, 48),
			Enum.Material.Neon
		)
		local pl = Instance.new("PointLight")
		pl.Name = "BeaconLight"
		pl.Color = Color3.fromRGB(224, 96, 48)
		pl.Range = 12
		pl.Brightness = 0.7
		pl.Shadows = false
		pl.Parent = lamp
		m.PrimaryPart = base
		return m
	end)
	return model
end

function ObjectLibrary.buildVentGrate(): Model
	local model = AssetRegistry.resolveObjectVisual("Object_VentGrate", function()
		local m = makeModel("Object_VentGrate")
		local frame = part(
			m,
			"VentFrame",
			Vector3.new(3.8, 3.0, 0.35),
			CFrame.new(0, 1.7, 0),
			Color3.fromRGB(56, 62, 60),
			Enum.Material.CorrodedMetal
		)
		part(
			m,
			"VentVoid",
			Vector3.new(3.2, 2.4, 0.4),
			CFrame.new(0, 1.7, 0),
			Color3.fromRGB(10, 12, 12),
			Enum.Material.SmoothPlastic
		)
		for i = -2, 2 do
			part(
				m,
				"Slat_" .. (i + 3),
				Vector3.new(3.2, 0.14, 0.46),
				CFrame.new(0, 1.7 + i * 0.42, 0),
				Color3.fromRGB(78, 84, 82),
				Enum.Material.Metal
			)
		end
		local led = part(
			m,
			"VentLed",
			Vector3.new(0.26, 0.26, 0.2),
			CFrame.new(1.5, 3.0, -0.22),
			Color3.fromRGB(118, 214, 184),
			Enum.Material.Neon
		)
		local pl = Instance.new("PointLight")
		pl.Color = Color3.fromRGB(118, 214, 184)
		pl.Range = 6
		pl.Brightness = 0.32
		pl.Shadows = false
		pl.Parent = led
		m.PrimaryPart = frame
		return m
	end)
	return model
end

function ObjectLibrary.buildHideProp(hideType: string): Model
	local objectId = if hideType == "Desk"
		then "Object_HideDesk"
		elseif hideType == "Toilet" then "Object_HideToilet"
		elseif hideType == "WallCrack" then "Object_HideWallCrack"
		else "Object_HideCloset"

	local model = AssetRegistry.resolveObjectVisual(objectId, function()
		local m = makeModel("HideProp_" .. hideType)
		if hideType == "Desk" then
			local top = part(
				m,
				"Body",
				Vector3.new(4.4, 0.35, 2.8),
				CFrame.new(0, 2.85, 0),
				Color3.fromRGB(82, 56, 38),
				Enum.Material.WoodPlanks
			)
			for _, sx in { -2.0, 2.0 } do
				part(
					m,
					"SidePanel",
					Vector3.new(0.32, 2.75, 2.5),
					CFrame.new(sx, 1.38, 0),
					Color3.fromRGB(68, 46, 32),
					Enum.Material.Wood
				)
			end
			m.PrimaryPart = top
		elseif hideType == "Toilet" then
			local stall = part(
				m,
				"Body",
				Vector3.new(3.4, 6.4, 3.4),
				CFrame.new(0, 3.2, 0),
				Color3.fromRGB(72, 78, 74),
				Enum.Material.CorrodedMetal
			)
			part(
				m,
				"PorcelainBowl",
				Vector3.new(1.5, 1.4, 1.8),
				CFrame.new(0, 0.7, 0.4),
				Color3.fromRGB(204, 206, 198),
				Enum.Material.CeramicTiles
			)
			part(
				m,
				"StallGap",
				Vector3.new(2.4, 0.14, 0.14),
				CFrame.new(0, 1.0, -1.72),
				Color3.fromRGB(16, 18, 18),
				Enum.Material.SmoothPlastic
			)
			m.PrimaryPart = stall
		elseif hideType == "WallCrack" then
			local seam = part(
				m,
				"Body",
				Vector3.new(2.6, 6.8, 0.6),
				CFrame.new(0, 3.4, 0),
				Color3.fromRGB(14, 14, 16),
				Enum.Material.Slate
			)
			for _, sx in { -1.15, 1.15 } do
				part(
					m,
					"CrackEdge",
					Vector3.new(0.55, 6.8, 0.9),
					CFrame.new(sx, 3.4, -0.1),
					Color3.fromRGB(62, 60, 56),
					Enum.Material.Concrete
				)
			end
			m.PrimaryPart = seam
		else
			local locker = part(
				m,
				"Body",
				Vector3.new(3.2, 6.6, 2.4),
				CFrame.new(0, 3.3, 0),
				Color3.fromRGB(54, 62, 58),
				Enum.Material.CorrodedMetal
			)
			part(
				m,
				"DoorSeam",
				Vector3.new(0.12, 5.8, 0.12),
				CFrame.new(0, 3.3, -1.24),
				Color3.fromRGB(22, 24, 24),
				Enum.Material.Metal
			)
			for i = 1, 3 do
				part(
					m,
					"Louver_" .. i,
					Vector3.new(1.8, 0.12, 0.12),
					CFrame.new(0, 5.0 + i * 0.28, -1.24),
					Color3.fromRGB(20, 22, 22),
					Enum.Material.Metal
				)
			end
			m.PrimaryPart = locker
		end
		return m
	end)
	return model
end

function ObjectLibrary.buildLetter(): Model
	local model = AssetRegistry.resolveObjectVisual("Object_Letter", function()
		local m = makeModel("Object_Letter")
		local sheet = part(
			m,
			"PaperSheet",
			Vector3.new(0.7, 0.04, 0.92),
			CFrame.new(0, 0.04, 0),
			Color3.fromRGB(224, 208, 174),
			Enum.Material.SmoothPlastic
		)
		part(
			m,
			"InkStamp",
			Vector3.new(0.22, 0.045, 0.14),
			CFrame.new(0.14, 0.042, 0.24),
			Color3.fromRGB(132, 34, 34),
			Enum.Material.SmoothPlastic
		)
		m.PrimaryPart = sheet
		return m
	end)
	return model
end

function ObjectLibrary.buildWallDrawing(): Model
	local model = AssetRegistry.resolveObjectVisual("Object_WallDrawing", function()
		local m = makeModel("Object_WallDrawing")
		local canvas = part(
			m,
			"ScribblePanel",
			Vector3.new(2.4, 2.2, 0.06),
			CFrame.new(0, 1.1, 0),
			Color3.fromRGB(204, 192, 168),
			Enum.Material.Fabric
		)
		part(
			m,
			"CharcoalMark",
			Vector3.new(1.2, 1.4, 0.07),
			CFrame.new(0, 1.1, -0.01) * CFrame.Angles(0, 0, 0.15),
			Color3.fromRGB(36, 22, 20),
			Enum.Material.Slate
		)
		m.PrimaryPart = canvas
		return m
	end)
	return model
end

return ObjectLibrary
