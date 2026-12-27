# Roblox Studio Asset Specification

This document defines the exact instance names, hierarchy paths, property contracts, and lighting rules for assets authored in **Roblox Studio Team Create** (`Project Horror`, historical verified save reference: **version `46`**; current shared Studio state is unverified pending Phase 0 recovery).

> [!IMPORTANT]
> See [TEAM_WORKFLOW.md](TEAM_WORKFLOW.md) and [PHASE_0_READINESS.md](PHASE_0_READINESS.md) for asset ownership and integration workflow. Do not alter rig, anchor, marker, audio, or UI contracts without engineering verification and joint lead coordination, and retain existing gameplay-critical assets until replacements are verified in isolation.

---

## 1. Lighting & Atmosphere (`Lighting`)

- **`LightingStyle`**: `Enum.LightingStyle.Realistic` (Unified Lighting equivalent of `Future`).
- **Base Ambient / Exposure**: `Ambient = Color3.fromRGB(8, 8, 12)`, `OutdoorAmbient = Color3.fromRGB(4, 4, 6)`, `ExposureCompensation = -0.35`, `Atmosphere.Density = 0.3`.
- **Single-Shadow Rule**: Under `Realistic` lighting, **only** the player's `CoreSpotLight` should have `Shadows = true`. Keep `Shadows = false` on all static room ceiling/lamp/lantern lights to prevent shadow-map flicker and light culling.

---

## 2. Procedural Room Templates (`ReplicatedStorage/RoomTemplates`)

[src/server/RoomGenerator.luau](../src/server/RoomGenerator.luau) clones templates from `ReplicatedStorage.RoomTemplates`.

### Current Templates
```
ReplicatedStorage
└── RoomTemplates (Folder)
    ├── BunkerAirlock        (18 × 12 × 24, straight, Atomic)
    ├── RustyWoodHallway     (14 × 12 × 32, straight, Atomic)
    ├── LShapedCabinStudy    (37.5 × 12 × 30, 90° turn, Atomic)
    ├── FloodedSublevel      (18 × 12 × 28, catwalk + standing water, Atomic)
    ├── GeneratorSwitchRoom  (24 × 12 × 26, dual diesel generators, Atomic)
    └── ToadMakerSafeRoom    (Optional authored override; runtime fallback built-in)
```

### Mandatory Contracts
1. **`ModelStreamingMode`**: Must be `Enum.ModelStreamingMode.Atomic`.
2. **Flush Bounds & Pivot**:
   - `PrimaryPart = nil`, `WorldPivot = CFrame.new(0, -0.5, 0)`.
   - Floor, wall, and ceiling solids must end **flush** at `Entrance` and `Exit` (`Z = ±length/2`). Extending parts past `Entrance`/`Exit` causes `GetPartBoundsInBox` overlap halts in `RoomGenerator`.
3. **Anchors (`Entrance` & `Exit`)**:
   - Transparent, non-collidable, anchored `Part`s (`Size = Vector3.new(4, 7, 1)`, centered at `Y = 3.5` when floor top is `0`).
   - Straight rooms use `Entrance.LookVector = (0, 0, +1)` and `Exit.LookVector = (0, 0, -1)` so `targetEntranceCF = prevExitCF * CFrame.Angles(0, math.pi, 0)` chains smoothly.
   - Doorways must stay `>= 6` studs wide and `>= 9` studs tall so players and `MainNPC_Stalker` never snag.
4. **Optional Survey Dressing Attributes**:
   - Add `SurveyMount` `Attachment` (`4` studs above floor, `-Z` toward walkway) to explicitly position `SurveyGallery` cabinets, or set boolean attribute `SurveyDressing = false` to opt a template out.
   - Set `SafeRoom = true` on `ToadMakerSafeRoom` templates.

### 2B. Modular Grid Prefabs (`ServerStorage/BunkerPrefabs` ↔ `assets/BunkerPrefabs/*.rbxm`)
Verified Checkpoints 1–4 grid prefabs live in `ServerStorage/BunkerPrefabs` (synced from `assets/BunkerPrefabs/` via Rojo) and are enforced on load by `src/server/BunkerGrid/PrefabValidator.luau`:
- **Dimensions (`BunkerGrid/Config.luau`):** `CELL = 32`, `WALL_H = 12`, `WALL_T = 1`, `DOOR_W = 8`, `DOOR_H = 9`, `HALL_W = 16`, `ROOM_COUNT = 10`.
- **Mandatory Hierarchy per Model (`ModelStreamingMode = Atomic`):**
  - `PrimaryPart = Floor` (`BasePart`, `Size = (32, 1, 32)` at `(0, -0.5, 0)`, walkable top `Y = 0`).
  - All collidable structural parts strictly inside `[-16, +16]` with zero intra-tile wall overlap.
  - **5 Hallways:** `HallDeadEnd` (`N`, `PlayerSpawn` on start tile only), `HallCorner` (`N+E`), `HallStraight` (`N+S`, `MonsterSpawn`), `HallT` (`N+E+W`, `MonsterSpawn`), `HallCross` (`N+E+S+W`, `MonsterSpawn`); hallways never contain `ScareSpawn`.
  - **10 Active Single-Door Rooms (North `-Z` opening):** `Room_Mirror` (retains abandoned chair/table/mirror atmosphere), `Room_ModelSlot` (`ModelSlot` marker), `Room_Exit` (`Exit` marker `-Z` facing into room + clear lever zone), `Room_Safe` (`SafeRoom = true`, `SurveyDressing = false`, no `ScareSpawn`), `Room_Storage`, `Room_Fuse`, `Room_Flooded`, `Room_Study`, `Room_Generator`, `Room_Archive`. Non-safe rooms each contain interior `ScareSpawn`.

### 2C. Frozen Greybox Skeleton & Skin-Swap Contract (`SkinContract.luau` v1.0.0)
Before authoring room or monster art kits, lock these dimensions and exact names (`ServerStorage/ThemeSkins/<ThemeId>/` and `ServerStorage/MonsterSkins/<SkinId>/`):
- **Locked Grid:** `CELL = 32`, `WALL_H = 12`, `WALL_T = 1`, `DOOR_W = 8`, `DOOR_H = 9`, `HALL_W = 16`. Never resize modules or move doorway openings.
- **Collision & Lighting Rules:** Skeleton parts own **all** collision. `RoomSkinApplier` / `MonsterSkinApplier` force `CanCollide = false`, `CanQuery = false`, `CanTouch = false` on cloned art (and `Massless = true`, `Anchored = false` welded via `WeldConstraint` on monster skins) and `Shadows = false` on all static lights (single-shadow rule for player's `CoreSpotLight`).
- **Art Kit Lookup Order (`ServerStorage/ThemeSkins/<ThemeId>/`, e.g. `Bunker`, `Sanatorium`, `Manor`):**
  1. Room override: `<PrefabName>_<PartName>`
  2. Exact structural part name: `Floor`, `Ceiling`, `Wall_North_L/R/Lintel`, `Wall_South`, `Wall_East`, `Wall_West`, `Post_NW/NE/SW/SE`, `Wall_{N|E|S|W}_Closed`, `Wall_{N|E|S|W}_Door_{L|R|Lintel}`, `Arm{N|E|S|W}_{Ceiling|WallL|WallR|WallN|WallS}`
  3. Reusable `SkinKey` attribute (smallest kit for Creative Lead): `Floor_32`, `Ceiling_32`, `Ceiling_Hall_16x16`, `Ceiling_Hall_16x8`, `Hall_Post`, `Wall_Solid_32`, `Wall_Door_32_L`, `Wall_Door_32_R`, `Wall_Door_32_Lintel`, `Wall_Solid_14`, `Wall_Door_14_L`, `Wall_Door_14_R`, `Wall_Door_14_Lintel`, `Wall_Hall_Arm_8`
- **Theme `Props/` Subfolder:** Every prop `Model`/`BasePart` must declare `FootprintSize: Vector3` (bottom-center pivot at `Y = 0`) and fit without overhanging `8×9` doorways.
- **Skeleton Anchor Markers (non-collidable transparent `Part`s):**
  - `PropAnchor_<n>` (`FootprintSize: Vector3`, `SlotType: "Wall" | "Corner" | "Center"`)
  - `LootAnchor_<n>` (`Tier: "Low" | "Med" | "High"`)
  - `HidingSpot_<n>` (`HideType: "Closet" | "Desk" | "Crate"`)
  - `LightAnchor_<n>` (`ZoneRequired: boolean`)
- **Placeholder Isolation:** Decorative greybox props live inside each prefab's `PlaceholderArt` folder (`CanCollide = false`) so skins hide/replace them cleanly without changing collision or navmesh.
- **Monster Skin Folder (`ServerStorage/MonsterSkins/<SkinId>/`):** Mesh children matching rig part names (`HumanoidRootPart`, `SpineTorso`, `Shoulders`, `SkullHead`, or `_L`/`_R` suffix matching onto duplicate `Leg`/`LongArm`/`Antler`/`EmberEye` parts; defaults to `HumanoidRootPart`) sized strictly inside `DOOR_W = 8` × `DOOR_H = 9`. Optional animation folder `ReplicatedStorage/NPCModels/StalkerAnimations` (or `Animations` child on rig) holds `idle`, `walk`, `chase`, `attack`, `stun` `Animation` instances.
- **Selecting Cleanest Blender NPC Copy:** When multiple imported character copies exist, run `MonsterSkinApplier.selectCleanestRig(candidates)` to score `PrimaryPart`, `Humanoid`, `Animator`, weld integrity, `Anchored = false`, `Massless = true`, `CanCollide = false`, duplicate names, and doorway bounding-box fit — automatically rejecting broken/fragile imports.
- **Oversized Custom Room Integration (e.g., Nuclear Generator Room):** Keep `CELL = 32` locked. `RoomPool.luau` already reserves `Room_NuclearGenerator` (`footprint = Vector2.new(2, 2)`, `minStage = 3`, `weight = 0` until imported). Either fit the room shell inside `32 × 12 × 32` **or** import it as `64×64` (`2×2` grid cells) and activate its `weight` once placed and validated in `ServerStorage/BunkerPrefabs`.

### 2D. Drop-In Blender Object & NPC Skin Folders (`AssetRegistry.luau`)
No code changes are required when Blender models arrive — drop them into `ServerStorage` using exact IDs (missing or invalid assets fall back cleanly to built-in greybox skeletons):
- **`ServerStorage/ObjectSkins/<ObjectId>`:** `Object_Battery`, `Object_StunGun`, `Object_Fuse`, `Object_DoorKey`, `Object_LockedDoor`, `Object_CrankGenerator`, `Object_VentGrate`, `Object_HideCloset`, `Object_HideDesk`, `Object_HideToilet`, `Object_HideWallCrack`, `Object_Letter`, `Object_WallDrawing`.
- **`ServerStorage/NPCSkins/<NpcId>` (or legacy `MonsterSkins/`):**
  - `MainNPC_Stalker` — Armless pale flesh torso on **6 spider legs** (`Pelvis`, `SpineTorso`, `ShoulderStump_L/R`, `HeadMaw`, `MouthCavity`, `SpiderLeg_1..6`, `SpiderTibia_1..6`; `NPCSkeletonFactory.buildStalkerSkeleton()` scores **100/100** with unique bones & `Animator`).
  - `RoomInstanceNPC` — Pitch-black spindly crouching silhouette, tall conical black hood (`HoodCone_1..5`), stark pale face (`PaleFace`, `Eye_L/R`, `Arm_L/R`, `Leg_L/R`).
  - `ToadPassiveNPC` — Pale Surinam-toad (`FlatBody`, `BackPore_1..9`, `Forelimb_L/R`, `HindLeg_L/R`, `Eye_L/R`).
  - `DeerIntroRig` — Spotted slender deer body (`Body`, `Belly`, `Spot_1..6`, `Leg_FL/FR/BL/BR`, `Neck`, `Tail`) with uncanny pale humanoid face (`HumanFace`, `Mouth`, `Eye_L/R`).
  - `CallerNPC` — FNAF-style synergy caller (`Torso`, `Head`, `ThroatSac`, `Claw_L/R`, `Leg_L/R`, `Eye_L/R`; spawns once `>= callerMinClues` collected, relocates if Stalker `< 48` studs).

---

## 3. NPC Character Models (`ReplicatedStorage/NPCModels`)

```
ReplicatedStorage
└── NPCModels (Folder)
    ├── ToadPassiveNPC    (Sculpted mossy toad, PrimaryPart = HumanoidRootPart, Anchored = true)
    ├── RoomInstanceNPC   (Gaunt shadow entity, PrimaryPart = HumanoidRootPart, Anchored = true)
    └── MainNPC_Stalker   (Antlered skull stalker rig with Humanoid)
```

### `MainNPC_Stalker` Rig Contract
- Must include a `Humanoid` (`WalkSpeed = 12`, `AutoRotate = true`, `DisplayDistanceType = None`).
- `PrimaryPart = HumanoidRootPart` (`Anchored = false`, `CanCollide = true`, `Transparency = 1`).
- All decorative limbs/head/antler parts must be `Anchored = false`, `CanCollide = false`, `Massless = true`, and welded to `HumanoidRootPart` via `WeldConstraint`s so `NPCManager` can enforce `SetNetworkOwner(nil)` and drive smooth `PathfindingService` + `Humanoid:MoveTo` chases.

---

## 4. Authored Workspace Instances (`Workspace`)

```
Workspace
├── ForestCabinOpening (Model — synced from src/server/ForestCabin/Opening.rbxmx)
│   ├── ForestStart (SpawnLocation at 0, 79.9, -254)
│   ├── Blackpine Wood (Folder with Survey stake parts)
│   ├── Wardens Cottage (CellarKey + CellarHatch with Prompt)
│   └── Survey Vault (SurveyLift with Prompt)
├── DeerIntroRig (Model at 4.2, 82.0, -221.0 beside Blackpine trail)
├── BunkerEntrance (BasePart at -6, 88.5, -172.5; optional child PointLight "BunkerLight")
├── ExitLever_A / ExitLever_B (Optional authored levers; runtime industrial pedestals built if absent)
└── ExitDoor (Optional authored door with BlastLeaf BasePart; runtime steel bulkhead built if absent)
```

### `DeerIntroRig` Rig Contract
- `PrimaryPart = HumanoidRootPart` (`Anchored = true`, `CanCollide = false`, `Transparency = 1`).
- Child parts must be `Anchored = false`, `Massless = true`, welded to `HumanoidRootPart` via `WeldConstraint`s so `PrologueManager`'s `TweenService` bolt moves the entire deer model smoothly.

### `ExitDoor`, `ExitLever_A` & `ExitLever_B` Contracts
- If authored in `Workspace`, `ExitLever_A` and `ExitLever_B` must be anchored `BasePart`s with child `ProximityPrompt` named `Prompt` (`RequiresLineOfSight = true`, `MaxActivationDistance = 7`).
- `ExitDoor` should contain a child `BasePart` named `BlastLeaf` (or be a single `BasePart`), which `ExitGate` tweens upward `7.2` studs on unlock. *(If absent, `ExitGate.luau` constructs a steel bulkhead and twin lever pedestals dynamically at `lastRoom.Exit`.)*

---

## 5. Audio Hook Specifications (`Workspace/Sounds`)

```
Workspace
└── Sounds (Folder)
    ├── LeafRustle        (rbxassetid://9116146300 | Volume = 0.75 | Speed = 1.00)
    ├── DeerScreech       (rbxassetid://320108415  | Volume = 0.90 | Speed = 0.85)
    ├── ToadCroak         (rbxassetid://6276863875 | Volume = 0.50 | Speed = 1.05 — cloned per toad 3D)
    └── StalkerTelegraph  (rbxassetid://9044407584 | Volume = 0.95 | Speed = 0.90)
```

> [!NOTE]
> `NPCManager` clones `ToadCroak` onto each spawned `ToadPassiveNPC.PrimaryPart` with `RollOffMode = InverseTapered` (`4–24` studs) rather than playing it globally from `Workspace.Sounds`.

---

## 6. User Interface Contracts (`StarterGui`)

```
StarterGui
└── GameHUD (ScreenGui)
    └── FlashlightButton (TextButton | Pos: 1, -110, 1, -96 | Size: 0, 100, 0, 52)
```

- `FlashlightController` binds `GameHUD.FlashlightButton.Activated` directly; on touch devices when absent, it creates a `FlashlightHUD_Fallback` (`ResetOnSpawn = true`).
- `ObjectiveHUD`, `PrologueUI`, and `SpectatorHUD` are instantiated cleanly on `PlayerGui` (with prior-instance cleanup on init so overlays never stack).

---

## 7. Pre-Game Dark Forest Lobby Place (`lobby.project.json`)

- **Runtime Container (`Workspace.LobbyMap`, `ModelStreamingMode = Persistent`):** Built procedurally by `src/server/Lobby/LobbyScene.luau` with zero shadow-casting decorative lights (`Shadows = false`), double boundary tree rings (`R = 85..98`), perimeter cliff mounds, and invisible collision walls (`R = 90`).
- **Zone A (`FrogShopkeeper`):** Animated `HeadRig` (`Head`, `EyeOrb_L/R`, `Pupil_L/R`, `Eyelid_L/R`, `Tongue`), `Throat`, `ShopStall/Counter/BrowseShopPrompt` (`ButtonX` / tap), and spatial `FrogCroak` (`rbxassetid://6276863875`).
- **Zone B (`QueuePad_1..3`):** `PadBase`, `PadGlow` (state-tinted: dim idle, amber filling, green full, red launch countdown), and `PadBillboard` (`CountLabel`, `NamesLabel`).
- **Remotes (`ReplicatedStorage/LobbyRemotes`) & DataStore (`PlayerData_v1`):**
  - `RequestPurchase` (`RemoteFunction`), `RequestEquip` (`RemoteEvent`), `ShopDataReply`, `PurchaseResult`, `QueueUpdate`, `QueueNotice`.
  - Key `"Player_<userId>"` stores `{ Coins, OwnedCharacterSkins, OwnedWeaponSkins, EquippedCharacterSkin, EquippedWeaponSkin }`.
