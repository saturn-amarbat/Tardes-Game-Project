--!strict
--[[
  DungeonLighting  –  Enforces canonical STUDIO_ASSET_SPEC.md darkness inside
  the bunker regardless of bright lobby Lighting defaults saved in Studio.

  Saves original Ambient / OutdoorAmbient / ExposureCompensation / ClockTime /
  Atmosphere.Density / LobbyCC.Enabled / SunRays.Enabled and restores them
  cleanly whenever the player exits the dungeon (returns to Lobby/Forest).
]]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")

local DungeonLighting = {}

local BUNKER_AMBIENT = Color3.fromRGB(8, 8, 12)
local BUNKER_OUTDOOR_AMBIENT = Color3.fromRGB(4, 4, 6)
local BUNKER_EXPOSURE = -0.35
local BUNKER_CLOCK_TIME = 0
local BUNKER_ATMO_DENSITY = 0.30

local initialized = false
local active = false
local saved: {
	ambient: Color3,
	outdoorAmbient: Color3,
	exposure: number,
	clockTime: number,
	fogEnd: number,
	atmoDensity: number?,
	lobbyCcEnabled: boolean?,
	sunRaysEnabled: boolean?,
}? =
	nil

local function applyBunker()
	if active then
		return
	end
	local atmo = Lighting:FindFirstChildOfClass("Atmosphere")
	local lobbyCc = Lighting:FindFirstChild("LobbyCC")
	local sunRays = Lighting:FindFirstChildOfClass("SunRaysEffect")

	saved = {
		ambient = Lighting.Ambient,
		outdoorAmbient = Lighting.OutdoorAmbient,
		exposure = Lighting.ExposureCompensation,
		clockTime = Lighting.ClockTime,
		fogEnd = Lighting.FogEnd,
		atmoDensity = if atmo then atmo.Density else nil,
		lobbyCcEnabled = if lobbyCc and lobbyCc:IsA("ColorCorrectionEffect") then lobbyCc.Enabled else nil,
		sunRaysEnabled = if sunRays then sunRays.Enabled else nil,
	}

	Lighting.Ambient = BUNKER_AMBIENT
	Lighting.OutdoorAmbient = BUNKER_OUTDOOR_AMBIENT
	Lighting.ExposureCompensation = BUNKER_EXPOSURE
	Lighting.ClockTime = BUNKER_CLOCK_TIME
	Lighting.FogEnd = 100000
	if atmo then
		atmo.Density = BUNKER_ATMO_DENSITY
	end
	if lobbyCc and lobbyCc:IsA("ColorCorrectionEffect") then
		lobbyCc.Enabled = false
	end
	if sunRays then
		sunRays.Enabled = false
	end
	active = true
end

local function restoreDefaults()
	if not active or not saved then
		return
	end
	local s = saved
	saved = nil
	active = false

	Lighting.Ambient = s.ambient
	Lighting.OutdoorAmbient = s.outdoorAmbient
	Lighting.ExposureCompensation = s.exposure
	Lighting.ClockTime = s.clockTime
	Lighting.FogEnd = s.fogEnd

	local atmo = Lighting:FindFirstChildOfClass("Atmosphere")
	if atmo and s.atmoDensity ~= nil then
		atmo.Density = s.atmoDensity
	end
	local lobbyCc = Lighting:FindFirstChild("LobbyCC")
	if lobbyCc and lobbyCc:IsA("ColorCorrectionEffect") and s.lobbyCcEnabled ~= nil then
		lobbyCc.Enabled = s.lobbyCcEnabled
	end
	local sunRays = Lighting:FindFirstChildOfClass("SunRaysEffect")
	if sunRays and s.sunRaysEnabled ~= nil then
		sunRays.Enabled = s.sunRaysEnabled
	end
end

function DungeonLighting.init()
	if initialized then
		return
	end
	initialized = true

	local player = Players.LocalPlayer
	local function sync()
		if player:GetAttribute("DungeonEntered") == true then
			applyBunker()
		else
			restoreDefaults()
		end
	end

	player:GetAttributeChangedSignal("DungeonEntered"):Connect(sync)
	sync()
end

return DungeonLighting
