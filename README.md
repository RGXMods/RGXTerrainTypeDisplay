# RGX | Terrain Type Display (WoW Forever)

**Forever-only addon. Requires [RGX-Framework](https://gitlab.dicematrix.cloud/rgxmods/warcraft/RGX-Framework) and the World of Warcraft: Forever client (Interface 16001).**

WoW Forever's biome system is gear itemization: many items, mostly trinkets, have their power amplified when worn in a matching biome — a Marsh trinket in the Swamp of Sorrows, a Snowy item in Winterspring, a City item in Stormwind. Blizzard describes a biome as "a group of zones, dungeons, raids, and battlegrounds that share the same terrain type", and there is no in-game signal for which biome you are currently in. RGX | Terrain Type Display puts the answer on screen: one small, movable frame showing every biome active where you stand, updated the moment you cross a zone or subzone border.

```
┌──────────────────────────────────────────────┐
│ RGX | TERRAIN                                │
│ Forest + Mountain + Snowy                    │
│ Dun Morogh                                   │
└──────────────────────────────────────────────┘
```

## Features

- **All active biomes, not just one.** Forever zones are multi-biome (Dun Morogh is Forest, Mountain *and* Snowy; Undercity is Wasteland, Haunted, City and Underground). The frame shows the full list, colour-coded by the primary biome.
- **The full Forever biome taxonomy:** Forest, Marsh, Wasteland, Desert, Snowy, Mountain, Haunted, Underground, Volcanic, City.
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
| `/ttd clear` | Remove the binding for the place you are standing in |
| `/ttd preview <biome>` | Show a biome for 10 seconds (handy for checking colours) |
| `/ttd help` | List commands in chat |

Biome words accept the guide naming variants too: `grassland` = Forest, `swamp` = Marsh, `cavern` = Underground, `ice`/`snow` = Snowy, `sand` = Desert, `jungle` = Forest, `lava`/`fire` = Volcanic.

## How detection works (and its limits)

Forever exposes **no biome API** to addons. In the pinned Forever 1.60.1 client UI source (`Gethe/wow-ui-source` @ `733304d`, the 1.60.1.70450 build) there is no Terrain/Biome namespace in the generated API documentation at all — every Forever biome addon therefore works the same way this one does:

1. Where you are, from `C_Map` / `GetZoneText()` / `GetSubZoneText()`.
2. Matched against a shipped zone → biome(s) table. **Subzone beats zone**, because cities and special areas inside a zone often differ (Booty Bay is Forest/City inside Stranglethorn Vale, for example).
3. Your own `/ttd set` bindings beat the shipped table.
4. A conservative name-keyword guess (`Molten …` → Volcanic, `Frozen …` → Snowy) covers places missing from the table, and is labelled a guess in `/ttd debug`.
5. `IsSwimming` / `IsFlying` are shown as a separate state line, never confused with a biome.

Limits, honestly:

- The shipped table matches **English place names**. On a non-English client the names differ and the table mostly will not match — use `/ttd set` / `/ttd setzone` to bind places you frequent. (A locale-independent area-ID table generated from the client DB2s is planned; see the GitLab issue.)
- The table is transcribed from public Forever guides for patch 1.60.1 (below). Blizzard patches can add or re-biome areas; bindings are the self-repair tool until the table is refreshed. Volcanic currently has no confirmed areas in the guides (one Volcanic item, no mapped location yet) — it appears only via keyword guess or your own bindings, which is correct until a Volcanic area is confirmed.
- Sub-biome precision is zone/subzone-level. Standing in a forest clearing inside a Desert zone still reads the zone's biomes unless that clearing is its own named subzone — bind it with `/ttd set` if it matters.

## Competitor research (Dec 2026)

"TTD" in WoW addon land usually means Time-To-Die, and no terrain-display addon existed under that name — this one is named for the job, on purpose. The Forever biome-display field is three addons, all built on the same no-API reality:

- **Biome Ahead** (lahume-wow/BiomeInfo) — the fullest: foldable window, per-biome/per-spec equipment auto-swap lists, monster/family synergy tables. Detection: `C_Map.GetAreaInfo` name→biome index over hardcoded area IDs, subzone over zone, `IsSwimming`/`IsMounted` polled at 0.5s with debounce.
- **BiomeBadges** (Gotxiko/BiomeBadges, CurseForge 1850757) — display-pure: biome icons down the minimap edge (Edit-Mode placed), weather badge opposite. English-name zone table from the conquestcapped area-bonus guide plus wago.tools-generated area IDs (build 1.60.1.71139) for language independence.
- **Biome Trinkets** (worlund/biome-trinkets) — item-centric marks in a trinket-menu addon and tooltips, next-boss card, pre-pull warnings. Area lists generated from the 1.60.1.71309 DB tables — the most maintainable data pipeline of the three.

What this addon takes from them: subzone>zone priority, multi-biome lists, debounced swim state, user overrides over shipped data, and the area-ID generation roadmap. Where it differs: one quiet combat-readable text frame instead of a window to manage, minimap-edge icons, or a trinket-menu dependency — and biome lines only, no gear swapping. If you want auto-swap, install Biome Ahead alongside; nothing here conflicts.

Data sources for the shipped table: [Wowhead — Biomes Overview Guide](https://www.wowhead.com/forever/guide/biomes-overview-guide) (patch 1.60.1, updated 2026-12-03) and conquestcapped's WoW Forever Area Bonuses guide (2026-12-02), cross-checked against the tables above. Game facts are re-expressed in this addon's own format; no competitor code or generated files are included.

## Installation

1. Install **RGX-Framework** (required, SHA / release line shown in its TOC).
2. Install this addon into the Forever client's `Interface\AddOns\RGXTerrainTypeDisplay\` folder.
3. In game: `/ttd` for options. Drag the frame anywhere; `/ttd set <biomes>` wherever the table is wrong.

## Options

- **Enable Addon** — show/hide the frame.
- **Show Zone / Subzone Line** — the small place-name line under the biomes.
- **Lock Frame** — stop dragging.
- **Scale / Opacity** — frame size and background strength.

## Development

- Contract-first on RGX-Framework: `rgx_get_contract` → `rgx_generate_addon` → `rgx_validate_addon` → `rgx_audit_lua` (see `docs/DECLARATIVE-API.md` in RGX-Framework). Lua 5.1 syntax only.
- Offline detection tests: `lua5.1 tests/detect_test.lua` from the addon root (stubs RGX entry points, exercises the pure Terrain module and the `/ttd set` path).
- Interface 16001 is derived from the installed Forever client's `.build.info` (1.60.1 → `1*10000 + 60*100 + 1`). Re-derive before every release; never guess an uninstalled flavour.
- GitLab (`rgxmods/warcraft/RGXTerrainTypeDisplay`) is authoritative; the GitHub `RGXMods/RGXTerrainTypeDisplay` repository is the downstream mirror only.

## Support

Found a place with the wrong biomes? Stand there, run `/ttd debug`, and open an issue with its output — or bind it yourself with `/ttd set` and tell us what you bound.
