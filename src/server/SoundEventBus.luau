--!strict
--[[
  SoundEventBus  –  Server-side sound propagation over the BunkerGrid room graph.

  Enemies hear footsteps, doors, levers, salvage clinks, jumpscares, and clicks
  attenuated by both Euclidean distance AND BFS room-hop count (0.72^hops).
]]

local BunkerGridConfig = require(script.Parent.BunkerGrid.Config)
local GraphGenerator = require(script.Parent.BunkerGrid.GraphGenerator)

local SoundEventBus = {}

export type SoundEvent = {
	position: Vector3,
	cellKey: string?,
	loudness: number,
	sourcePlayer: Player?,
	kind: string,
	timestamp: number,
}

export type Listener = (event: SoundEvent) -> ()

SoundEventBus.LOUDNESS = table.freeze({
	FLASHLIGHT_CLICK = 12,
	PICKUP_CLINK = 20,
	FOOTSTEP_WALK = 10,
	FOOTSTEP_SPRINT = 34,
	HIDING_DOOR = 18,
	JUMPSCARE = 40,
	EXIT_LEVER = 52,
})

local listeners: { [number]: Listener } = {}
local nextListenerId = 0
local activeManifest: GraphGenerator.LayoutManifest? = nil
local resolveCellKeyFn: ((Vector3) -> string?)? = nil

function SoundEventBus.setManifest(manifest: GraphGenerator.LayoutManifest?, cellResolver: ((Vector3) -> string?)?)
	activeManifest = manifest
	resolveCellKeyFn = cellResolver
end

function SoundEventBus.subscribe(listener: Listener): () -> ()
	nextListenerId += 1
	local id = nextListenerId
	listeners[id] = listener
	return function()
		listeners[id] = nil
	end
end

function SoundEventBus.emit(
	position: Vector3,
	loudness: number,
	kind: string,
	sourcePlayer: Player?,
	cellKeyOverride: string?
)
	if loudness <= 0 then
		return
	end
	local cellKey = cellKeyOverride or (if resolveCellKeyFn then resolveCellKeyFn(position) else nil)
	local event: SoundEvent = {
		position = position,
		cellKey = cellKey,
		loudness = loudness,
		sourcePlayer = sourcePlayer,
		kind = kind,
		timestamp = os.clock(),
	}
	for _, fn in listeners do
		fn(event)
	end
end

-- Computes audible intensity at listenerPos/listenerCellKey.
-- Combines BFS room-hop attenuation (doors/walls muffle sound) with distance falloff.
function SoundEventBus.computeIntensity(event: SoundEvent, listenerPos: Vector3, listenerCellKey: string?): number
	local dist = (event.position - listenerPos).Magnitude
	local distAtten = 1 / (1 + (dist / 28) ^ 2)

	local hopAtten = 1.0
	if activeManifest then
		local keyA = event.cellKey or (if resolveCellKeyFn then resolveCellKeyFn(event.position) else nil)
		local keyB = listenerCellKey or (if resolveCellKeyFn then resolveCellKeyFn(listenerPos) else nil)
		if keyA and keyB then
			local hops = GraphGenerator.hopDistance(activeManifest, keyA, keyB)
			if hops == math.huge then
				return 0
			end
			hopAtten = math.pow(BunkerGridConfig.SOUND_HOP_FALLOFF, hops)
		end
	end

	return event.loudness * distAtten * hopAtten
end

function SoundEventBus.clear()
	table.clear(listeners)
	activeManifest = nil
	resolveCellKeyFn = nil
end

return SoundEventBus
