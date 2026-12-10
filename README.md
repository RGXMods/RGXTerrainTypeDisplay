# RGX | Terrain Type Display (WoW Forever)

**Forever-only addon. Requires [RGX-Framework](https://gitlab.dicematrix.cloud/rgxmods/warcraft/RGX-Framework) and the World of Warcraft: Forever client (Interface 16001).**

WoW Forever's biome system is gear itemization: many items, mostly trinkets, have their power amplified when worn in a matching biome — a Marsh trinket in the Swamp of Sorrows, a Snowy item in Winterspring, a City item in Stormwind. Blizzard describes a biome as "a group of zones, dungeons, raids, and battlegrounds that share the same terrain type", and there is no in-game signal for which biome you are currently in. RGX | Terrain Type Display puts the answer on screen: one small, movable frame showing every biome active where you stand, updated the moment you cross a zone or subzone border.

```
┌──────────────────────────────────────────────┐
│         [Forest] [Mountain] [Snowy]          │
│         Forest + Mountain + Snowy            │
│                  Dun Morogh                  │
└──────────────────────────────────────────────┘
```

## Features

- **All active biomes, not just one.** Forever zones are multi-biome (Dun Morogh is Forest, Mountain *and* Snowy; Undercity is Wasteland, Haunted, City and Underground). The frame shows an original icon for every active biome, colour-coded by the primary biome.
- **Top-center by default.** Drag the icon row anywhere and lock it in place; an existing saved position is never reset by an update.
- **The full Forever biome taxonomy:** Forest, Marsh, Wasteland, Desert, Snowy, Mountain, Haunted, Underground, Volcanic, City — each with its own 64×64 TGA icon.
- **Instant updates** on zone/subzone changes, plus a 0.5s poll for border crossings the events miss.
- **Swimming / Flying overlay** — the one live terrain signal the client exposes (`IsSwimming` / `IsFlying`), debounced so wading at a shoreline does not flicker the display.
- **Movable, lockable, scalable frame** with an opacity control. Position, scale and settings persist.
- **User bindings override everything:** if the shipped table is wrong or missing a place, bind it yourself in-game (`/ttd set`) and it wins over the shipped data, forever (saved).
- **Minimap button** (opens options) and a branded options panel through RGX-Framework.

## Commands

| Command | What it does |
|---|---|
| `/ttd` | Open the options panel |
| `/ttd debug` | Print exactly what the client reports here: zone, subzone, map ID, resolved biomes and which layer decided |
| `/ttd set <biomes>` | Bind the current **subzone** (e.g. `/ttd set haunted, underground`) |
| `/ttd setzone <biomes>` | Bind the whole current **zone** |
| `/ttd setmap <biomes>` | Bind the exact current **UI map/floor** (useful for unnamed wings) |
| `/ttd setinstance <biomes>` | Bind the whole current **dungeon/raid** by its instance ID |
| `/ttd clear` | Remove the binding for the place you are standing in |
| `/ttd preview <biome>` | Show a biome for 10 seconds (handy for checking colours) |
| `/ttd help` | List commands in chat |

Biome words accept the guide naming variants too: `grassland` = Forest, `swamp` = Marsh, `cavern` = Underground, `ice`/`snow` = Snowy, `sand` = Desert, `jungle` = Forest, `lava`/`fire` = Volcanic.

## How detection works (and its limits)

Forever exposes **no biome API** to addons. In the pinned Forever 1.60.1 client UI source (`Gethe/wow-ui-source` @ `733304d`, the 1.60.1.70450 build) there is no Terrain/Biome namespace in the generated API documentation at all — every Forever biome addon therefore works the same way this one does:

1. Collect every useful identity: `GetRealZoneText()`, `GetZoneText()`, `GetSubZoneText()`, `GetMinimapZoneText()`, `GetInstanceInfo()` (instance name and ID), and `C_Map.GetBestMapForUnit()` plus a bounded `C_Map.GetMapInfo()` parent-chain walk. These are different identifier domains: an instance ID, a UI map ID and an area ID are never interchanged.
2. Match the **most specific known place first**: subzone/minimap name, instance, current map, real zone, then parent maps. Blackrock Depths therefore does not collapse into Blackrock Mountain, and an instance alias such as “Sunken Temple” still finds “The Temple of Atal'Hakkar”.
3. Merge in `data/areas.lua`, generated from the Forever DB2 `AreaGroupMember` and `AreaTable` exports. `C_Map.GetAreaInfo(areaID)` supplies each area's localized name, making the data locale-independent. This also adds DB2-backed Volcanic areas that early guides had not confirmed.
4. Your own bindings beat shipped data: named subzone/wing > exact UI map > instance > zone. `/ttd set` picks a named subzone when available and the exact map otherwise; the explicit `setmap`, `setinstance` and `setzone` forms remove ambiguity.
5. A conservative name-keyword guess covers unknown places, and `IsSwimming` / `IsFlying` remain separate debounced state text — never biomes. `/ttd debug` prints every identity, the map chain, matched area and winning source.

Limits, honestly:

- The English guide table is supplemented by 122 DB2-backed areas from build **1.60.1.71309**. New patches can still add areas or change area groups; regenerate `data/areas.lua` with `tools/generate_area_data.py` and fresh wago.tools CSVs.
- The client has no current-area-ID or biome API. Localized area names are matched to the names the location APIs report, so an unnamed room with no matching area/map/instance identity cannot be inferred. Bind that wing with `/ttd set`, `/ttd setmap` or `/ttd setinstance` and check `/ttd debug`.
- Multi-floor and nested maps are handled by parent traversal, but a whole-raid binding should not be used for a wing that differs from the rest of the raid. Use the wing's named subzone or exact UI map instead.

## Competitor research (Dec 2026)

"TTD" in WoW addon land usually means Time-To-Die, and no terrain-display addon existed under that name — this one is named for the job, on purpose. The Forever biome-display field is three addons, all built on the same no-API reality:

- **Biome Ahead** (lahume-wow/BiomeInfo) — the fullest: foldable window, per-biome/per-spec equipment auto-swap lists, monster/family synergy tables. Detection: `C_Map.GetAreaInfo` name→biome index over hardcoded area IDs, subzone over zone, `IsSwimming`/`IsMounted` polled at 0.5s with debounce.
- **BiomeBadges** (Gotxiko/BiomeBadges, CurseForge 1850757) — display-pure: biome icons down the minimap edge (Edit-Mode placed), weather badge opposite. English-name zone table from the conquestcapped area-bonus guide plus wago.tools-generated area IDs (build 1.60.1.71139) for language independence.
- **Biome Trinkets** (worlund/biome-trinkets) — item-centric marks in a trinket-menu addon and tooltips, next-boss card, pre-pull warnings. Area lists generated from the 1.60.1.71309 DB tables — the most maintainable data pipeline of the three.

What this addon takes from them: most-specific-place priority, multi-biome lists, debounced swim state, instance/map-parent identities, user overrides, and generated area-ID data. Where it differs: one quiet top-center combat-readable icon row instead of a window to manage, minimap-edge icons, or a trinket-menu dependency — and biome lines only, no gear swapping. If you want auto-swap, install Biome Ahead alongside; nothing here conflicts.

Data sources: [Wowhead — Biomes Overview Guide](https://www.wowhead.com/forever/guide/biomes-overview-guide) (patch 1.60.1, updated 2026-12-03), conquestcapped's WoW Forever Area Bonuses guide (2026-12-02), and wago.tools DB2 `AreaGroupMember`/`AreaTable` exports for build 1.60.1.71309. Game facts are re-expressed by this addon's own generator; no competitor code, generated files or artwork are included. The ten biome icons are original Pillow-drawn shapes from `tools/generate_icons.py`.

## Installation

1. Install **RGX-Framework** (required, SHA / release line shown in its TOC).
2. Install this addon into the Forever client's `Interface\AddOns\RGXTerrainTypeDisplay\` folder.
3. In game: `/ttd` for options. Drag the frame anywhere; `/ttd set <biomes>` wherever the table is wrong.

## Options

- **Show terrain icons** — show/hide the HUD.
- **Show current location** — the small place-name line under the icons.
- **Lock icons in place** — stop dragging.
- **Scale / Opacity** — frame size and background strength.

## Development

- Contract-first on RGX-Framework: `rgx_get_contract` → `rgx_generate_addon` → `rgx_validate_addon` → `rgx_audit_lua` (see `docs/DECLARATIVE-API.md` in RGX-Framework). Lua 5.1 syntax only.
- Offline detection tests: `lua5.1 tests/detect_test.lua` from the addon root (stubs RGX entry points, exercises the pure Terrain module and the `/ttd set` path).
- Interface 16001 is derived from the installed Forever client's `.build.info` (1.60.1 → `1*10000 + 60*100 + 1`). Re-derive before every release; never guess an uninstalled flavour.
- GitLab (`rgxmods/warcraft/RGXTerrainTypeDisplay`) is authoritative; the GitHub `RGXMods/RGXTerrainTypeDisplay` repository is the downstream mirror only.

## Support

Found a place with the wrong biomes? Stand there, run `/ttd debug`, and open an issue with its output — or bind it yourself with `/ttd set` and tell us what you bound.
