# RGX | Terrain Indicator — WoW Forever Biome Tracker & HUD

**A compact, persistent WoW Forever biome indicator and terrain-buff HUD.** Requires [RGX-Framework](https://gitlab.dicematrix.cloud/rgxmods/warcraft/RGX-Framework) and the Forever client (Interface 16001).

World of Warcraft Forever items, trinkets, rings, and cloaks gain amplified area bonuses in matching biomes and Day/Night/Water conditions, but the game does not show which biome you are currently standing in. **RGX | Terrain Indicator** works as a lightweight biome tracker that places one small buff-style tile on screen per active zone, subzone, dungeon, or raid biome (plus optional Day, Night, and Water tiles). Each tile identifies the biome and confirms that biome-synergy gear and trinket bonuses keyed to it are eligible there.

There are no notifications, zone-title banners, equipment lists, or gear-swap gimmicks. A standard suite minimap button opens options; the biome HUD is the whole product.

```
┌──────────────────────────────────────────────┐
│ [tree] Forest & Grassland  [cracks] Wasteland │
└──────────────────────────────────────────────┘
```

## Release notes

### v1.1.7

- Clarified the addon description and help text for WoW Forever biome tracking and terrain bonuses.

### v1.1.6

- Added purple CurseForge artwork to the addon list and options header.

### v1.1.5

- The AddOns list uses the shared framework mark and the panel header uses the square mark. Round art stays on the minimap button and chat icon.

### v1.1.4

- Replaced the round minimap art on the AddOns list and panel icon.

### v1.1.3

- Reduced the options preview banner height; the sample tiles scale to fit without dead space.

### v1.1.2

- Added the minimap button tooltip: left-click opens options, drag moves the icon.

### v1.1.1

- Fixed the blank Day tile by using a Day icon present in the Forever client data.

### v1.1.0

- Added Night, Day and Water environment tiles next to the biome tiles, driven by `RGXEnvironment` (or a direct `IsDayTime`/`IsSwimming` fallback).
- Added a Conditions tab to switch the environment tiles individually.
- Added the suite minimap icon with a **Show minimap icon** option in General.

### v1.0.2

- The in-game title now renders "Terrain Indicator" in white; the pink T and I initials are gone.

### v1.0.1

- Restored the pink T and I initials in the in-game addon title.

### v1.0.0

- Added a compact, locked-by-default HUD for WoW Forever biomes and terrain-dependent gear eligibility.
- Added live tile previews, 12 display presets, and profiles in Blizzard Settings.
- Added Ctrl+left-drag to move the HUD and Alt+left-click to open Settings.

## HUD

- **One tile per active biome**, including multi-biome zones and instances.
- **Icons and text** by default: Blizzard zone artwork at 18×18, full biome names, biome-colored text.
- **Compact dimensions:** 4px padding and spacing, 12–28px icons, 8–16px text.
- **Top-center default position**, saved across reloads.
- **Locked by default.** Ctrl + left-drag anywhere on the HUD to move it, or unlock it for ordinary dragging and corner scaling. Alt + left-click the HUD to open options.
- **Horizontal layout** wraps tiles within available width; **Vertical** uses one tile per row.
- **50–200% scale** affects icons, text and spacing together. The unlocked corner handle scales the whole HUD, so it never leaves blank width.
- **Background opacity** affects backgrounds only — icons and text stay fully opaque.
- **Unknown terrain hides the HUD** instead of claiming a biome.
- **Tile tooltips** show the full biome name and its equipment-bonus eligibility.

### Display styles

All styles use the same renderer and can be changed live:

- Icons and text (default)
- Icons only
- Text only
- Horizontal wrapping or vertical stacking
- Optional biome colors, backgrounds and borders

## Options

`/ttd` opens the shared RGX settings panel.

- **General — Indicator and Chat:** Enable the HUD and toggle the icon-prefixed welcome message with help and version.
- **General — Position:** Lock the frame, enter Move / Resize, or restore HUD defaults.
- **Version changelog:** click the version text in the panel header to open the release notes.
- **Display — Icons:** Show biome icons and Icon size.
- **Display — Labels:** Show biome names, Text size and Biome-colored text.
- **Display — Arrangement:** Horizontal or Vertical orientation, detection/name tile order and overall scale.
- **Display — Tile style:** Tile background, Tile borders and Background opacity.
- **Live preview:** the banner uses the actual active biome list and the same tile code, sizes and order as the HUD. Overall scale is deliberately not previewed.
- **Profiles:** create, switch, copy, rename, reset and delete profiles through the shared RGX profile manager. The paginated Presets card applies a display style to the current profile without changing the HUD's position, overall scale, or lock state.
- **Debug:** the bug icon beside the version opens the Debug Options page, with a master switch and a two-column grid of diagnostic scopes.

Restore HUD defaults resets display settings and frame geometry. It does not delete custom biome bindings.

## Detection

Forever exposes **no current-biome API** and no direct current-area-ID API. Terrain Indicator therefore resolves several independent location identities and uses the most specific known place:

1. Named subzone/minimap location.
2. Instance name and instance ID from `GetInstanceInfo()`.
3. Current `C_Map` UI map and a bounded parent-map chain for nested dungeons and floors.
4. Real zone and zone text.
5. Localized AreaTable matches: `C_Map.GetAreaInfo(areaID)` maps the generated area data into the client's language.

If none of the reported places match known data or a custom binding, the HUD stays hidden.

Instance IDs, UI map IDs and area IDs are different identifier domains and are never interchanged. Named-wing bindings override exact-map bindings, which override instance and zone bindings.

The DB2 area table adds Volcanic areas that early public guides had not confirmed. The original English guide table remains as a primary-biome ordering supplement, not as the sole source of truth.
When RGX-Framework exposes its shared Forever biome resolver, the HUD uses that
lookup. The bundled data supports older compatible Framework releases.

API evidence is pinned to Forever UI source `Gethe/wow-ui-source@733304ddcbc8d5253be566457fd2e95f59985d76`: `ZoneScriptDocumentation.lua`, `InstanceDocumentation.lua:103,170`, `MapDocumentation.lua:49,312,696-707`, and `MapConstantsDocumentation.lua:90-105`.

## Custom biome bindings

Use these when a wing, subzone, instance or new area needs a correction:

| Command | Effect |
|---|---|
| `/ttd set <biomes>` | Bind the current named wing/subzone, or exact map when no named subzone exists |
| `/ttd setmap <biomes>` | Bind the exact current UI map/floor |
| `/ttd setinstance <biomes>` | Bind the whole current dungeon/raid by instance ID |
| `/ttd setzone <biomes>` | Bind the whole current zone |
| `/ttd clear` | Remove the current location's binding |
| `/ttd debug` | Print all current location signals, map parents, matched area and winning source |

Biome names: `forest`, `marsh`, `wasteland`, `desert`, `snowy`, `mountain`, `haunted`, `underground`, `volcanic`, `city`.

Accepted aliases include `grassland`, `swamp`, `cavern`, `ice`, `snow`, `sand`, `jungle`, `town` and `lava`.

## Installation

1. Install **RGX-Framework** (minimum version declared in the TOC).
2. Copy `RGXTerrainTypeDisplay` into the Forever client's `Interface\AddOns\` directory.
3. Enable it in the AddOns list.
4. Use `/ttd` for options. Unlock the HUD only when you want to move or resize it.

The repository and folder retain the `RGXTerrainTypeDisplay` development identity; the player-facing product name is **RGX | Terrain Indicator**. SavedVariables remain `RGXTerrainTypeDisplayDB` so upgrades do not wipe settings.

## Data and icon sources

- [Wowhead — Biomes Overview Guide](https://www.wowhead.com/forever/guide/biomes-overview-guide), patch 1.60.1.
- conquestcapped's WoW Forever Area Bonuses guide.
- wago.tools DB2 `AreaGroupMember` and `AreaTable` exports for build **1.60.1.71309**, independently transformed by `tools/generate_area_data.py` into 122 area mappings.
- Terrain icons are Blizzard's own in-game zone textures (`Interface\Icons\Achievement_Zone_*`). The addon ships one UI glyph (`media/debug-bug.tga`) for Debug.

Competitor research covered Biome Ahead/BiomeInfo, BiomeBadges and Biome Trinkets. Their useful techniques — most-specific place priority, multi-biome lists, instance/map-parent identities, localized area IDs and user overrides — are implemented here in an original compact HUD. Equipment auto-swap, minimap-edge badges and trinket-menu integration are deliberately out of scope.

## Limitations

- The client cannot identify an unnamed room with no matching area, map or instance identity. Use `/ttd debug` and a custom binding rather than guessing.
- Area and biome data can change between builds. Regenerate `data/areas.lua` with fresh wago.tools CSV exports when required.
- Eligibility text is biome-level, not an item-by-item combat evaluation. Terrain Indicator does not inspect or manage equipment.
- Retail and other Classic clients are not supported by this Forever-only addon.

## Development and validation

- Runtime: `RGXTerrainTypeDisplay.lua` plus generated `data/areas.lua`. Icons are client assets, not addon files.
- Detection and layout tests: `lua5.1 tests/detect_test.lua`.
- Syntax: `luac5.1 -p` on all Lua files.
- Framework contract loop: `rgx_get_contract` → `rgx_generate_addon` → `rgx_validate_addon` → `rgx_audit_lua`.
- Shared CI is included from `rgxmods/warcraft/RGX-Framework` at `/.gitlab/ci/addon.yml`.
- GitLab is authoritative; GitHub is a downstream mirror only. Tags/releases require the normal approval flow.

## Support

If a biome is wrong, stand in that location, run `/ttd debug`, and include its output in a GitLab issue. A custom `/ttd set`, `/ttd setmap` or `/ttd setinstance` binding is the immediate local workaround.
