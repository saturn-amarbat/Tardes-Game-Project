--!strict
--[[
  StageConfig  –  Single tunable table for all 6 main stages + endless mode
  (Stage 7+) matching TARDES Game specs overview.

  Features scaled per stage:
    - roomCount (Stage 1 starts tight at 7; grows up to 14)
    - hallwayTarget, branchRatio, loopbackChance, minLoops
    - ventLinks (cross-room player escape shortcuts)
    - lockedDoorCount (color-coded Amber/Crimson/Cobalt doors + matching keys)
    - requiresGenerator (Stage 3+ noisy crank generator win condition!)
    - callerEnabled (FNAF-style CallerNPC pair synergy, activates at >=3 clues)
    - darknessChance, stalkerSpeedMult, enemyAggroMult, lootCount, lootValueMult
    - themePool (Bunker / Sanatorium / Manor)
]]

local StageConfig = {}

export type StageDef = {
	stage: number,
	endless: boolean,
	roomCount: number,
	hallwayTarget: number,
	branchRatio: number,
	loopbackChance: number,
	minLoops: number,
	minExitDistance: number,
	safeRoomRange: Vector2,
	ventLinks: number,
	lockedDoorCount: number,
	requiresGenerator: boolean,
	generatorCount: number,
	callerEnabled: boolean,
	callerMinClues: number,
	batteryCount: number,
	stunGunCount: number,
	darknessChance: number,
	stalkerCount: number,
	stalkerSpeedMult: number,
	enemyAggroMult: number,
	lootCount: number,
	lootValueMult: number,
	rewardMultiplier: number,
	scrapQuota: number, -- 0 = Keys/Fuses (+Generator on S3+) only
	themePool: { string },
}

local PRESETS: { [number]: StageDef } = {
	[1] = {
		stage = 1,
		endless = false,
		roomCount = 7,
		hallwayTarget = 11,
		branchRatio = 0.35,
		loopbackChance = 0.45,
		minLoops = 1,
		minExitDistance = 5,
		safeRoomRange = Vector2.new(0.35, 0.65),
		ventLinks = 1,
		lockedDoorCount = 1,
		requiresGenerator = false,
		generatorCount = 0,
		callerEnabled = true,
		callerMinClues = 3,
		batteryCount = 2,
		stunGunCount = 1,
		darknessChance = 0.35,
		stalkerCount = 1,
		stalkerSpeedMult = 1.0,
		enemyAggroMult = 1.0,
		lootCount = 5,
		lootValueMult = 1.0,
		rewardMultiplier = 1.0,
		scrapQuota = 0,
		themePool = { "Bunker" },
	},
	[2] = {
		stage = 2,
		endless = false,
		roomCount = 9,
		hallwayTarget = 14,
		branchRatio = 0.42,
		loopbackChance = 0.55,
		minLoops = 1,
		minExitDistance = 6,
		safeRoomRange = Vector2.new(0.40, 0.60),
		ventLinks = 1,
		lockedDoorCount = 1,
		requiresGenerator = false,
		generatorCount = 0,
		callerEnabled = true,
		callerMinClues = 3,
		batteryCount = 2,
		stunGunCount = 1,
		darknessChance = 0.45,
		stalkerCount = 1,
		stalkerSpeedMult = 1.05,
		enemyAggroMult = 1.08,
		lootCount = 7,
		lootValueMult = 1.25,
		rewardMultiplier = 1.35,
		scrapQuota = 0,
		themePool = { "Bunker", "Sanatorium" },
	},
	[3] = {
		stage = 3,
		endless = false,
		roomCount = 10,
		hallwayTarget = 16,
		branchRatio = 0.48,
		loopbackChance = 0.58,
		minLoops = 2,
		minExitDistance = 6,
		safeRoomRange = Vector2.new(0.40, 0.60),
		ventLinks = 2,
		lockedDoorCount = 2,
		requiresGenerator = true,
		generatorCount = 1,
		callerEnabled = true,
		callerMinClues = 3,
		batteryCount = 3,
		stunGunCount = 1,
		darknessChance = 0.55,
		stalkerCount = 1,
		stalkerSpeedMult = 1.10,
		enemyAggroMult = 1.16,
		lootCount = 9,
		lootValueMult = 1.50,
		rewardMultiplier = 1.75,
		scrapQuota = 0,
		themePool = { "Bunker", "Sanatorium", "Manor" },
	},
	[4] = {
		stage = 4,
		endless = false,
		roomCount = 12,
		hallwayTarget = 18,
		branchRatio = 0.52,
		loopbackChance = 0.62,
		minLoops = 2,
		minExitDistance = 7,
		safeRoomRange = Vector2.new(0.40, 0.60),
		ventLinks = 2,
		lockedDoorCount = 2,
		requiresGenerator = true,
		generatorCount = 1,
		callerEnabled = true,
		callerMinClues = 2,
		batteryCount = 3,
		stunGunCount = 2,
		darknessChance = 0.62,
		stalkerCount = 1,
		stalkerSpeedMult = 1.15,
		enemyAggroMult = 1.24,
		lootCount = 10,
		lootValueMult = 1.80,
		rewardMultiplier = 2.20,
		scrapQuota = 0,
		themePool = { "Sanatorium", "Manor" },
	},
	[5] = {
		stage = 5,
		endless = false,
		roomCount = 13,
		hallwayTarget = 20,
		branchRatio = 0.55,
		loopbackChance = 0.65,
		minLoops = 2,
		minExitDistance = 8,
		safeRoomRange = Vector2.new(0.40, 0.60),
		ventLinks = 3,
		lockedDoorCount = 3,
		requiresGenerator = true,
		generatorCount = 2,
		callerEnabled = true,
		callerMinClues = 2,
		batteryCount = 3,
		stunGunCount = 2,
		darknessChance = 0.68,
		stalkerCount = 1,
		stalkerSpeedMult = 1.20,
		enemyAggroMult = 1.32,
		lootCount = 12,
		lootValueMult = 2.15,
		rewardMultiplier = 2.75,
		scrapQuota = 0,
		themePool = { "Bunker", "Sanatorium", "Manor" },
	},
	[6] = {
		stage = 6,
		endless = false,
		roomCount = 14,
		hallwayTarget = 22,
		branchRatio = 0.60,
		loopbackChance = 0.68,
		minLoops = 3,
		minExitDistance = 8,
		safeRoomRange = Vector2.new(0.40, 0.60),
		ventLinks = 3,
		lockedDoorCount = 3,
		requiresGenerator = true,
		generatorCount = 2,
		callerEnabled = true,
		callerMinClues = 1,
		batteryCount = 4,
		stunGunCount = 2,
		darknessChance = 0.75,
		stalkerCount = 1,
		stalkerSpeedMult = 1.26,
		enemyAggroMult = 1.40,
		lootCount = 14,
		lootValueMult = 2.50,
		rewardMultiplier = 3.50,
		scrapQuota = 0,
		themePool = { "Bunker", "Sanatorium", "Manor" },
	},
}

function StageConfig.get(stage: number): StageDef
	local s = math.max(1, math.floor(stage))
	local preset = PRESETS[s]
	if preset then
		return table.clone(preset)
	end

	-- Stage 7+ Endless Mode
	local extra = s - 6
	return {
		stage = s,
		endless = true,
		roomCount = 14,
		hallwayTarget = math.min(26, 22 + extra),
		branchRatio = math.min(0.70, 0.60 + extra * 0.02),
		loopbackChance = math.min(0.78, 0.68 + extra * 0.02),
		minLoops = 3,
		minExitDistance = math.min(10, 8 + math.floor(extra / 2)),
		safeRoomRange = Vector2.new(0.40, 0.60),
		ventLinks = 3,
		lockedDoorCount = 3,
		requiresGenerator = true,
		generatorCount = math.min(3, 2 + math.floor(extra / 3)),
		callerEnabled = true,
		callerMinClues = 1,
		batteryCount = 4,
		stunGunCount = 2,
		darknessChance = math.min(0.84, 0.75 + extra * 0.02),
		stalkerCount = 1,
		stalkerSpeedMult = math.min(1.42, 1.26 + extra * 0.03),
		enemyAggroMult = math.min(1.65, 1.40 + extra * 0.05),
		lootCount = 14,
		lootValueMult = 2.50 + extra * 0.40,
		rewardMultiplier = 3.50 + extra * 0.65,
		scrapQuota = 0,
		themePool = { "Bunker", "Sanatorium", "Manor" },
	}
end

function StageConfig.pickTheme(stageDef: StageDef, rng: Random): string
	local pool = stageDef.themePool
	if #pool == 0 then
		return "Bunker"
	end
	return pool[rng:NextInteger(1, #pool)]
end

return StageConfig
