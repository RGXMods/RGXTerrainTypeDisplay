# RGX Terrain Indicator

Forever-only compact terrain-buff HUD (`RGX | Terrain Indicator!`, Interface **16001**, TOC version **1.0.0**).
Two runtime Lua files plus original TGA icons, no XML. GitLab project `rgxmods/warcraft/RGXTerrainTypeDisplay` is
authoritative; GitHub is the downstream mirror only.

## Layout

- `RGXTerrainTypeDisplay.toc` — manifest. Owns `## Interface: 16001`, version, title, and
  `SavedVariables: RGXTerrainTypeDisplayDB`. Keep in sync with README facts.
- `data/areas.lua` — generated areaID→biomes game data (wago.tools DB2 build 1.60.1.71309).
  Regenerate with `tools/generate_area_data.py`; do not hand-edit.
- `RGXTerrainTypeDisplay.lua` — pure `Terrain` detection/layout module first, declarative
  `RGXAddon` call, location gathering, shared buff-tile renderer, custom RGX options and slash commands.
  Detection and tile layout stay pure for tests. The live HUD and inline sample share `RenderTiles`.
- `media/icons/*.tga` — ten original 64×64 icons from `tools/generate_icons.py`.
- `tests/detect_test.lua` — offline stub harness (`lua5.1 tests/detect_test.lua`).

## Detection contract (do not regress)

Forever has no biome API (pinned Forever 1.60.1 UI source @ `733304d` has no
Terrain/Biome namespace). Resolution order, highest first:

1. `/ttd preview` (temporary, 10s)
2. User bindings: subzone/wing > exact UI map > instance > zone — stored in
   `db.customZones`, reassign a whole-table copy when changing them.
3. Most-specific known runtime place: subzone/minimap > instance > current map >
   real zone > parent map chain. Never let a parent zone override a known instance.
4. Localized areaID index (C_Map.GetAreaInfo) merged with shipped English rows;
   instance-name aliases cover Sunken Temple, The/Stormwind Stockade, Deadmines and
   Ahn'Qiraj Temple.
5. Word-boundary keyword guess, then Unknown — never invent a biome.

The HUD has no minimap integration, login notifications, zone-title line, equipment manager or separate preview window. It is locked by default; unlock exposes drag/resize chrome. Unknown terrain hides it. Icons are 18px, tiles 26px high with 4px padding/spacing; horizontal wraps, vertical stacks. Scale affects the whole frame, background opacity affects backgrounds only.

Biome keys are canonical: forest, marsh, wasteland, desert, snowy, mountain,
haunted, underground, volcanic, city. Aliases (grassland, swamp, cavern, ice,
sand, jungle, lava...) canonicalise on input only; never store alias keys.

Zone→biome data is public Forever guide fact (Wowhead biomes overview 1.60.1 /
conquestcapped area bonuses, Dec 2026). Re-express in this addon's format with
attribution; never copy a competitor addon's code or generated files.

## Building With RGX-Framework

- Contract first: declarative `RGXAddon(name, opts)` with shipped keys only
  (`docs/DECLARATIVE-API.md` in RGX-Framework). The custom `UI:CreateOptionsPanel`
  is justified by the BLU-family subtitle/icon tabs/inline sample/wrench; it uses
  shared RGX controls and `UI:CreateProfilesPanel`, not a parallel UI framework. MCP loop before UI/event/timer
  code: `rgx_get_contract` -> `rgx_generate_addon` -> `rgx_validate_addon` ->
  `rgx_audit_lua`.
- Forbidden: raw `C_Timer`, manual event frames, `SLASH_` globals, raw aura
  plumbing. Events via `addon:RegisterEvent`, poll via declarative `every`.
- `## RequiredDeps: RGX-Framework`, `## X-RGX-Framework-MinVersion` must match
  the handshake floor / framework version line. TOC SavedVariables name must
  match the declarative `dbName` (derived: `RGXTerrainTypeDisplayDB`).
- Validation before every MR: `luac5.1 -p`, `lua5.1 tests/detect_test.lua`,
  `rgx_audit_lua`, and the shared CI include (`.gitlab-ci.yml`).

## Interface Versions

Ground truth is the installed Forever client's `.build.info`
(`wow_classic_beta`, e.g. `1.60.1.x` → `16001` = major*10000 + minor*100 + patch).
Read it immediately before changing the TOC or releasing. A stale Interface is a bug.

## Working Rules

- Batch reads before editing; ask one question instead of guessing.
- Code wins over docs; list inconsistencies in the final reply.
- Never weaken a test assertion to make a change pass.
- Stay in scope; report which checks ran and which did not.
- Cite WoW API claims with pinned source (client build + file:line), or say memory.
- One fact, one owner file; no new markdown files unless asked.
