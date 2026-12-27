--!strict
--[[
  RoomPool  –  Weighted room module registry for BunkerGrid GraphGenerator.

  Supports multi-cell footprint declarations (e.g. Vector2.new(2, 2) reserved
  for the Creative Lead's upcoming Nuclear Generator Room) while keeping every
  current module locked to CELL = 32 (1x1 grid footprint).
]]

local RoomPool = {}

export type RoomCategory = "Standard" | "Special"

export type RoomEntry = {
	prefabName: string,
	category: RoomCategory,
	weight: number,
	minStage: number,
	maxPerMap: number,
	alcovePreferred: boolean,
	lockable: boolean,
	ventEligible: boolean,
	footprint: Vector2, -- grid cells (W x D); 1x1 = 32x32 studs, 2x2 = 64x64 studs
	tags: { string },
}

RoomPool.ENTRIES = table.freeze({
	-- Required structural anchors placed explicitly by GraphGenerator
	{
		prefabName = "Room_Exit",
		category = "Special",
		weight = 0,
		minStage = 1,
		maxPerMap = 1,
		alcovePreferred = false,
		lockable = false,
		ventEligible = true,
		footprint = Vector2.new(1, 1),
		tags = { "exit" },
	},
	{
		prefabName = "Room_Safe",
		category = "Special",
		weight = 0,
		minStage = 1,
		maxPerMap = 1,
		alcovePreferred = false,
		lockable = false,
		ventEligible = true,
		footprint = Vector2.new(1, 1),
		tags = { "safe" },
	},

	-- Rare special alcove rooms (great candidates for color-locked doors & high loot!)
	{
		prefabName = "Room_Mirror",
		category = "Special",
		weight = 0.85,
		minStage = 1,
		maxPerMap = 1,
		alcovePreferred = true,
		lockable = true,
		ventEligible = true,
		footprint = Vector2.new(1, 1),
		tags = { "special", "alcove", "loot_high" },
	},
	{
		prefabName = "Room_ModelSlot",
		category = "Special",
		weight = 0.85,
		minStage = 1,
		maxPerMap = 1,
		alcovePreferred = true,
		lockable = true,
		ventEligible = true,
		footprint = Vector2.new(1, 1),
		tags = { "special", "alcove", "loot_high" },
	},

	-- Common rooms (frequent)
	{
		prefabName = "Room_Storage",
		category = "Standard",
		weight = 3.0,
		minStage = 1,
		maxPerMap = 3,
		alcovePreferred = false,
		lockable = true,
		ventEligible = true,
		footprint = Vector2.new(1, 1),
		tags = { "common", "loot", "hiding" },
	},
	{
		prefabName = "Room_Fuse",
		category = "Standard",
		weight = 2.5,
		minStage = 1,
		maxPerMap = 2,
		alcovePreferred = false,
		lockable = true,
		ventEligible = true,
		footprint = Vector2.new(1, 1),
		tags = { "common", "objective" },
	},
	{
		prefabName = "Room_Study",
		category = "Standard",
		weight = 2.5,
		minStage = 1,
		maxPerMap = 2,
		alcovePreferred = false,
		lockable = true,
		ventEligible = true,
		footprint = Vector2.new(1, 1),
		tags = { "common", "clue", "hiding" },
	},
	{
		prefabName = "Room_Archive",
		category = "Standard",
		weight = 2.0,
		minStage = 1,
		maxPerMap = 2,
		alcovePreferred = false,
		lockable = true,
		ventEligible = true,
		footprint = Vector2.new(1, 1),
		tags = { "common", "clue", "loot" },
	},

	-- Uncommon / Landmark rooms
	{
		prefabName = "Room_Generator",
		category = "Standard",
		weight = 1.6,
		minStage = 1,
		maxPerMap = 2,
		alcovePreferred = false,
		lockable = true,
		ventEligible = true,
		footprint = Vector2.new(1, 1),
		tags = { "uncommon", "objective", "generator" },
	},
	{
		prefabName = "Room_Flooded",
		category = "Standard",
		weight = 1.25,
		minStage = 1,
		maxPerMap = 2,
		alcovePreferred = false,
		lockable = false,
		ventEligible = true,
		footprint = Vector2.new(1, 1),
		tags = { "uncommon", "hazard" },
	},
	-- Placeholder slot for the Creative Lead's huge Nuclear Generator Room (Blender import pending).
	-- Currently disabled (weight=0) so existing 1x1 grid stays clean; flip weight > 0 once
	-- ServerStorage/BunkerPrefabs/Room_NuclearGenerator is imported and validated!
	{
		prefabName = "Room_NuclearGenerator",
		category = "Special",
		weight = 0,
		minStage = 3,
		maxPerMap = 1,
		alcovePreferred = false,
		lockable = false,
		ventEligible = true,
		footprint = Vector2.new(2, 2),
		tags = { "landmark", "generator", "loot_high" },
	},
}) :: { RoomEntry }

local BY_NAME: { [string]: RoomEntry } = {}
for _, entry in RoomPool.ENTRIES do
	BY_NAME[entry.prefabName] = entry
end

function RoomPool.getEntry(prefabName: string): RoomEntry?
	return BY_NAME[prefabName]
end

function RoomPool.isSpecial(prefabName: string): boolean
	local entry = BY_NAME[prefabName]
	return entry ~= nil and entry.category == "Special"
end

function RoomPool.isLockable(prefabName: string): boolean
	local entry = BY_NAME[prefabName]
	return entry ~= nil and entry.lockable == true
end

function RoomPool.pickWeighted(
	rng: Random,
	stage: number,
	countsByName: { [string]: number },
	filterStandardOnly: boolean,
	filterAlcoveOnly: boolean
): RoomEntry?
	local eligible: { RoomEntry } = {}
	local totalWeight = 0

	for _, entry in RoomPool.ENTRIES do
		if entry.weight <= 0 or entry.minStage > stage then
			continue
		end
		if filterStandardOnly and entry.category ~= "Standard" then
			continue
		end
		if filterAlcoveOnly and not entry.alcovePreferred then
			continue
		end
		if entry.footprint.X ~= 1 or entry.footprint.Y ~= 1 then
			continue
		end
		local used = countsByName[entry.prefabName] or 0
		if used >= entry.maxPerMap then
			continue
		end
		table.insert(eligible, entry)
		totalWeight += entry.weight
	end

	-- Relax maxPerMap cap only if pool is exhausted on huge deep stages
	if #eligible == 0 and not filterAlcoveOnly then
		for _, entry in RoomPool.ENTRIES do
			if entry.weight <= 0 or entry.minStage > stage or entry.footprint.X ~= 1 or entry.footprint.Y ~= 1 then
				continue
			end
			if filterStandardOnly and entry.category ~= "Standard" then
				continue
			end
			table.insert(eligible, entry)
			totalWeight += entry.weight
		end
	end

	if #eligible == 0 or totalWeight <= 0 then
		return nil
	end

	local roll = rng:NextNumber() * totalWeight
	local acc = 0
	for _, entry in eligible do
		acc += entry.weight
		if roll <= acc then
			return entry
		end
	end
	return eligible[#eligible]
end

return RoomPool
