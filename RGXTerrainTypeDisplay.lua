--=====================================================================================
-- RGX | Terrain Indicator (WoW Forever only, Interface 16001)
--
-- Shows which Forever biome(s) you are standing in, so biome-synergy gear
-- (mostly trinkets whose effect amplifies in a matching biome) can be chosen
-- deliberately instead of by guesswork.
--
-- Why this exists / how detection works:
-- WoW Forever has no biome API. In the pinned Forever 1.60.1 UI source
-- (Gethe/wow-ui-source@733304ddcbc8d5253be566457fd2e95f59985d76) there is no
-- Terrain/Biome namespace in Blizzard_APIDocumentationGenerated at all, and
-- every shipped Forever biome addon takes the same route: match where you are
-- against curated area data. This addon combines GetRealZoneText, GetZoneText,
-- GetSubZoneText, GetMinimapZoneText, GetInstanceInfo, and the current C_Map
-- parent chain, most-specific place first. data/areas.lua maps AreaTable IDs
-- to biomes; C_Map.GetAreaInfo supplies those IDs' localized names, so the
-- same data works on non-English clients. Exact map/instance/subzone bindings
-- (/ttd setmap, setinstance, set) cover unnamed wings and future corrections.
-- IsSwimming/IsFlying remain debounced overlay states, never biomes.
--
-- Zone -> biome data below is game fact transcribed from the public Forever
-- area-bonus guides (Wowhead "Biomes Overview Guide", patch 1.60.1, updated
-- 2026-12-03; conquestcapped "WoW Forever Area Bonuses", 2026-12-02) and
-- re-expressed in this addon's own table/format. Sources are credited in
-- README.md. Biome names follow the in-game taxonomy used by most Forever
-- addons: forest, marsh, wasteland, desert, snowy, mountain, haunted,
-- underground, volcanic, city. (Some guides call forest "grassland", marsh
-- "swamp" and underground "cavern" -- those spellings are accepted as input
-- aliases everywhere a biome can be typed.)
--
-- Built on the declarative RGXAddon contract (RGX-Framework): no raw event
-- frames, no C_Timer, no SLASH_ globals, no hand-rolled aura plumbing.
--=====================================================================================

local _, addonNS = ...
addonNS = addonNS or {}
local AREA_BIOMES = addonNS.AREA_BIOMES or {}

-- BLU chat format: icon prefix, then a coloured bracketed product tag.
local CHAT_ICON = "|TInterface\\AddOns\\RGX-Framework\\media\\round.tga:16:16:0:0|t"
local RGX_LABEL = "|cff8b1538RGX|r"
local DISPLAY_TITLE = RGX_LABEL
    .. " |cffffffff|| Terrain Indicator|r"
local CHAT_PREFIX = CHAT_ICON .. " - |cffffffff[|r" .. RGX_LABEL .. "|cffffffff]|r"
    .. " |cffffffff|| Terrain Indicator|r"
local DEBUG_ICON = "Interface\\AddOns\\RGXTerrainTypeDisplay\\media\\debug-bug.tga"
local PREVIEW_BANNER_HEIGHT = 80

local DISPLAY_STYLE = {
    showIcons = true, iconSize = 18, showText = true, textSize = 11,
    sortOrder = "detection", layout = "Horizontal", opacity = 90,
    biomeColors = true, showBackground = true, showBorders = true,
}

local DISPLAY_PRESETS = {
    { name = "Standard", style = {} },
    { name = "Icons Only", style = { showText = false } },
    { name = "Names Only", style = { showIcons = false } },
    { name = "Vertical", style = { layout = "Vertical" } },
    { name = "Large Labels", style = { textSize = 16, iconSize = 24 } },
    { name = "Borderless", style = { showBackground = false, showBorders = false } },
    { name = "Compact Icons", style = { showText = false, iconSize = 12 } },
    { name = "Large Icons", style = { showText = false, iconSize = 28 } },
    { name = "Neutral Text", style = { showIcons = false, biomeColors = false } },
    { name = "Stacked Icons", style = { layout = "Vertical", showText = false } },
    { name = "Stacked Names", style = { layout = "Vertical", showIcons = false } },
    { name = "High Contrast", style = { biomeColors = false, textSize = 14, opacity = 100 } },
}

local function setDisplayStyle(db, style)
    for key, default in pairs(DISPLAY_STYLE) do
        local value = style[key]
        if value == nil then value = default end
        db[key] = value
    end
end

local RGX = _G.RGXFramework
if type(RGX) ~= "table" or type(RGX.RequireContract) ~= "function" then
    error("RGXTerrainTypeDisplay requires RGX-Framework 2.17.7 or newer with the RGX contract compatibility handshake. Update RGX-Framework.", 0)
end
RGX:RequireContract("RGXTerrainTypeDisplay", 1, "2.17.7")

-- The bundled lookup keeps the existing minimum Framework release usable.
-- Once the shared resolver is in a published Framework version, raise the
-- minimum and retire the compatibility copy.
local sharedWorldMap = type(RGX.GetWorldMap) == "function" and RGX:GetWorldMap()
if sharedWorldMap and (type(sharedWorldMap.BuildForeverBiomeIndex) ~= "function"
    or type(sharedWorldMap.FindForeverBiomes) ~= "function") then
    sharedWorldMap = nil
end

--------------------------------------------------------------------------------
-- Terrain data + pure resolution logic (no WoW calls in here: testable offline)
--------------------------------------------------------------------------------

local Terrain = addonNS.Terrain or {}
addonNS.Terrain = Terrain

-- key -> { label, color (rrggbb hex, no '#') }
Terrain.BIOMES = {
    forest      = { label = "Forest & Grassland",   color = "58be81" },
    marsh       = { label = "Marsh & Swamp",        color = "6b8e4e" },
    wasteland   = { label = "Wasteland",            color = "c2a15a" },
    desert      = { label = "Desert",               color = "e8c15a" },
    snowy       = { label = "Snowy",                color = "9be8ff" },
    mountain    = { label = "Mountainous",          color = "a98a7a" },
    haunted     = { label = "Haunted",              color = "9d6bc8" },
    underground = { label = "Cavern & Underground", color = "8a8a8a" },
    volcanic    = { label = "Volcanic",             color = "ff6b35" },
    city        = { label = "Stronghold & City",    color = "ffd700" },
}

-- Environment conditions (time of day, water). These are not biomes: they can
-- overlap any biome, and Forever item bonuses key to them directly ("double at
-- Night", "doubled during the Day", "doubled while in or on Water").
Terrain.CONDITIONS = {
    night = { label = "Night", color = "8f9bec", icon = "Interface\\Icons\\Spell_Shadow_Shadowform" },
    day   = { label = "Day",   color = "f2c14e", icon = "Interface\\Icons\\Spell_Holy_DivineIllumination" },
    water = { label = "Water", color = "4fb0e0", icon = "Interface\\Icons\\Ability_Druid_AquaticForm" },
}
Terrain.CONDITION_ORDER = { "night", "day", "water" }

-- Accepted spellings -> canonical key. Covers the naming drift between the
-- Wowhead guide, conquestcapped and the other Forever biome addons, plus the
-- plain-language words players naturally type (/ttd set sand, /ttd set ice).
Terrain.ALIASES = {
    grassland = "forest",
    swamp     = "marsh",
    cavern    = "underground",
    cave      = "underground",
    ice       = "snowy",
    snow      = "snowy",
    frozen    = "snowy",
    sand      = "desert",
    sandy     = "desert",
    jungle    = "forest",
    town      = "city",
    lava      = "volcanic",
    fire      = "volcanic",
}

-- Keyword scan used only as a low-confidence fallback when a place name is
-- not in the tables below (e.g. a Forever-new subzone). First hit wins, in
-- this order. Word-boundary matched, so "Molten" hits volcanic but "device"
-- never hits ice.
Terrain.KEYWORDS = {
    { biome = "volcanic", words = { "volcanic", "molten", "lava", "magma", "caldera" } },
    { biome = "snowy",    words = { "snowy", "snow", "frozen", "glacier", "tundra", "winterspring" } },
    { biome = "marsh",    words = { "marsh", "swamp", "bog", "mire", "wetland", "wetlands" } },
    { biome = "desert",   words = { "desert", "dune", "dunes", "badlands", "badland" } },
    { biome = "haunted",  words = { "haunted", "cursed", "blighted", "plagued" } },
    { biome = "mountain", words = { "mountain", "mountains", "peak", "summit", "highland", "highlands", "crag" } },
    { biome = "city",     words = { "city", "town", "harbor", "harbour", "stronghold" } },
    { biome = "forest",   words = { "forest", "woods", "grove", "woodland", "jungle", "rainforest" } },
    { biome = "wasteland", words = { "wasteland", "waste", "barrens" } },
}

-- Zone name (English, as returned by GetZoneText on an enUS client) -> biomes.
-- Zones are multi-biome: every listed biome counts there. First entry is the
-- primary biome used for the frame colour.
local ZONE_ROWS = {
    -- Eastern Kingdoms
    { "Alterac Mountains",           "mountain", "snowy" },
    { "Arathi Highlands",            "forest", "mountain" },
    { "Badlands",                    "wasteland", "desert", "mountain" },
    { "Blackrock Mountain",          "mountain", "city" },
    { "Blasted Lands",               "wasteland", "desert" },
    { "Booty Bay",                   "forest", "city" },
    { "Burning Steppes",             "wasteland", "mountain" },
    { "Deadwind Pass",               "wasteland", "haunted", "mountain" },
    { "Dun Morogh",                  "forest", "mountain", "snowy" },
    { "Duskwood",                    "forest", "haunted" },
    { "Eastern Plaguelands",         "forest", "wasteland", "haunted" },
    { "Elwynn Forest",               "forest" },
    { "Gilneas",                     "forest", "haunted", "city" },
    { "Hillsbrad Foothills",         "forest", "mountain" },
    { "Ironforge",                   "city", "underground" },
    { "Loch Modan",                  "forest", "mountain" },
    { "Redridge Mountains",          "forest", "mountain" },
    { "Ruins of Gilneas",            "forest", "haunted", "city" },
    { "Ruins of Lordaeron",          "wasteland", "haunted", "city" },
    { "Searing Gorge",               "wasteland", "mountain" },
    { "Silverpine Forest",           "forest", "wasteland", "haunted" },
    { "Stormwind City",              "forest", "city" },
    { "Stranglethorn Vale",          "forest", "mountain" },
    { "Swamp of Sorrows",            "marsh", "forest", "haunted" },
    { "The Hinterlands",             "forest", "mountain" },
    { "Tirisfal Glades",             "forest", "wasteland", "haunted" },
    { "Undercity",                   "wasteland", "haunted", "city", "underground" },
    { "Western Plaguelands",         "forest", "wasteland", "haunted" },
    { "Westfall",                    "forest", "wasteland" },
    { "Wetlands",                    "marsh", "forest" },
    { "City of Dalaran",             "city" },
    -- Kalimdor
    { "Ashenvale",                   "forest" },
    { "Azshara",                     "forest", "mountain" },
    { "Darkshore",                   "marsh", "forest" },
    { "Darkspear Islands",           "forest" },
    { "Darnassus",                   "forest", "city" },
    { "Desolace",                    "wasteland", "desert" },
    { "Dustwallow Marsh",            "marsh", "forest" },
    { "Everlook",                    "city" },
    { "Felwood",                     "forest", "wasteland", "haunted" },
    { "Feralas",                     "marsh", "forest" },
    { "Gadgetzan",                   "city" },
    { "Moonglade",                   "forest" },
    { "Mount Hyjal",                 "forest", "mountain" },
    { "Mulgore",                     "forest", "mountain" },
    { "Orgrimmar",                   "wasteland", "desert", "city" },
    { "Silithus",                    "wasteland", "desert" },
    { "Stonetalon Mountains",        "forest", "mountain" },
    { "Tanaris",                     "wasteland", "desert" },
    { "Teldrassil",                  "forest" },
    { "The Barrens",                 "wasteland", "desert", "mountain" },
    { "Thousand Needles",            "mountain", "desert" },
    { "Thunder Bluff",               "mountain", "city" },
    { "Un'Goro Crater",              "marsh", "forest" },
    { "Winterspring",                "forest", "mountain", "snowy" },
    -- New in Forever
    { "Alcaz Prison",                "city", "underground" },
    { "Blackmaw Hold",               "forest", "mountain", "city", "underground" },
    { "Excavation Site: Wetlands",   "marsh", "forest" },
    { "Krol'dok Stronghold",         "forest", "mountain", "city" },
    { "Riverglades",                 "marsh", "forest" },
    { "Shen'dralas",                 "forest", "wasteland", "haunted" },
    { "Thalanaar",                   "forest" },
    { "The Drowned City",            "marsh", "haunted", "city" },
    { "The Hall of Thanes",          "haunted", "city", "underground" },
    { "The Shaper's Terrace",        "marsh", "forest" },
    { "Valanaar",                    "forest", "city" },
    { "Zephras Isle",                "forest", "mountain" },
    -- Dungeons and raids
    { "Ahn'Qiraj",                   "desert", "city" },
    { "Gates of Ahn'Qiraj",          "desert", "city" },
    { "Ruins of Ahn'Qiraj",          "desert", "city" },
    { "Temple of Ahn'Qiraj",         "desert", "city" },
    { "Blackfathom Deeps",           "city" },
    { "Blackrock Depths",            "city", "underground" },
    { "Blackrock Spire",             "city", "underground" },
    { "Blackwing Lair",              "city", "underground" },
    { "Dire Maul",                   "forest", "haunted", "city" },
    { "Gnomeregan",                  "city", "underground" },
    { "Maraudon",                    "marsh", "haunted", "underground" },
    { "Molten Core",                 "underground" },
    { "Naxxramas",                   "haunted", "city" },
    { "Onyxia's Lair",               "underground" },
    { "Ragefire Chasm",              "underground" },
    { "Razorfen Downs",              "wasteland", "haunted", "city" },
    { "Razorfen Kraul",              "wasteland", "city" },
    { "Scarlet Monastery",          "haunted", "city" },
    { "Scholomance",                 "haunted", "city" },
    { "Shadowfang Keep",             "forest", "haunted", "city" },
    { "Stratholme",                  "wasteland", "haunted", "city" },
    { "The Deadmines",               "city", "underground" },
    { "The Stockade",                "city", "underground" },
    { "The Temple of Atal'Hakkar",   "marsh", "haunted", "city" },
    { "Uldaman",                     "desert", "city", "underground" },
    { "Wailing Caverns",             "marsh", "underground" },
    { "Zul'Farrak",                  "wasteland", "haunted", "desert", "city" },
    { "Zul'Gurub",                   "forest", "haunted", "city" },
    -- Battlegrounds
    { "Alterac Valley",              "forest", "mountain", "snowy" },
    { "Arathi Basin",                "forest", "mountain" },
    { "Warsong Gulch",               "forest", "city" },
}

Terrain.ZONES = {}
for _, row in ipairs(ZONE_ROWS) do
    local list = {}
    for i = 2, #row do list[#list + 1] = row[i] end
    Terrain.ZONES[row[1]] = list
end

-- Subzone rows win over the zone row (cities inside a zone, etc.). Same shape.
local SUBZONE_ROWS = {
    { "Booty Bay",     "forest", "city" },
    { "Everlook",      "city" },
    { "Gadgetzan",     "city" },
    { "Ironforge",     "city", "underground" },
    { "Stormwind City", "forest", "city" },
    { "Undercity",     "wasteland", "haunted", "city", "underground" },
    { "Orgrimmar",     "wasteland", "desert", "city" },
    { "Thunder Bluff", "mountain", "city" },
    { "Darnassus",     "forest", "city" },
    { "Blackrock Mountain", "mountain", "city" },
    { "Molten Core",   "underground" },
    { "Blackwing Lair", "city", "underground" },
}

Terrain.SUBZONES = {}
for _, row in ipairs(SUBZONE_ROWS) do
    local list = {}
    for i = 2, #row do list[#list + 1] = row[i] end
    Terrain.SUBZONES[row[1]] = list
end

-- Names reported by the instance API do not always exactly match a zone name.
-- Keys are NormalizeName values; values are canonical rows in ZONES.
Terrain.PLACE_ALIASES = {
    deadmines         = "The Deadmines",
    stockade          = "The Stockade",
    stormwindstockade = "The Stockade",
    sunkentemple      = "The Temple of Atal'Hakkar",
    ahnqirajtemple    = "Temple of Ahn'Qiraj",
}

-- Normalise only spelling, not meaning: case, leading "The", punctuation and
-- whitespace. This makes instance names such as "The Stockade" and
-- "Stormwind Stockade" safe to alias without substring false positives.
function Terrain.NormalizeName(name)
    if type(name) ~= "string" or name == "" then return nil end
    local key = string.lower(name)
    key = string.gsub(key, "\226\128\153", "'")
    key = string.gsub(key, "\226\128\152", "'")
    key = string.gsub(key, "^%s+", "")
    key = string.gsub(key, "%s+$", "")
    key = string.gsub(key, "^the%s+", "")
    key = string.gsub(key, "[%s%p%c]", "")
    if key == "" then return nil end
    return key
end

Terrain.ZONES_BY_NAME = {}
for name in pairs(Terrain.ZONES) do
    Terrain.ZONES_BY_NAME[Terrain.NormalizeName(name)] = name
end
Terrain.SUBZONES_BY_NAME = {}
for name in pairs(Terrain.SUBZONES) do
    Terrain.SUBZONES_BY_NAME[Terrain.NormalizeName(name)] = name
end

local function MergeBiomes(primary, secondary)
    local result, seen = {}, {}
    for _, list in ipairs({ primary or {}, secondary or {} }) do
        for _, biome in ipairs(list) do
            if Terrain.BIOMES[biome] and not seen[biome] then
                seen[biome] = true
                result[#result + 1] = biome
            end
        end
    end
    return result
end

-- Build localized-name -> area biome data once per session. Forever exposes
-- C_Map.GetAreaInfo(areaID), but no "current area ID" API; matching the names
-- it returns against real/sub/minimap/instance names is the supported route.
function Terrain.BuildAreaNameIndex(getAreaName)
    local index = {}
    if type(getAreaName) ~= "function" then return index end
    for areaID, biomeList in pairs(AREA_BIOMES) do
        local ok, name = pcall(getAreaName, areaID)
        local key = ok and Terrain.NormalizeName(name) or nil
        if key then
            local existing = index[key]
            if existing then
                existing.list = MergeBiomes(existing.list, biomeList)
            else
                index[key] = { list = MergeBiomes(nil, biomeList), areaID = areaID, name = name }
            end
        end
    end
    return index
end

-- Resolve one reported place name. Area data is newer and locale-independent;
-- the shipped English row supplies the familiar primary-biome ordering, then
-- any additional DB2 biomes (notably Volcanic) are appended.
function Terrain.LookupPlace(name, areaIndex)
    local key = Terrain.NormalizeName(name)
    if not key then return nil end
    local canonical = Terrain.PLACE_ALIASES[key]
        or Terrain.SUBZONES_BY_NAME[key]
        or Terrain.ZONES_BY_NAME[key]
    local staticList = canonical and (Terrain.SUBZONES[canonical] or Terrain.ZONES[canonical]) or nil
    local area = areaIndex and areaIndex[key] or nil
    local list = MergeBiomes(staticList, area and area.list)
    if #list == 0 then return nil end
    return list, canonical or (area and area.name) or name, area and area.areaID or nil
end

-- Candidates are supplied most-specific first by the runtime collector.
-- The first known place wins, so a known instance or wing always beats its
-- parent zone (Blackrock Depths must not collapse into Blackrock Mountain).
function Terrain.FindKnownPlace(candidates, areaIndex)
    for _, candidate in ipairs(candidates or {}) do
        local list, name, areaID = Terrain.LookupPlace(candidate.name, areaIndex)
        if list then
            return list, candidate.kind or "place", name, areaID
        end
    end
    return nil
end

local function containsWord(haystackLower, needle)
    local pos = 1
    while true do
        local s, e = string.find(haystackLower, needle, pos, true)
        if not s then return false end
        local before = " "
        if s > 1 then before = string.sub(haystackLower, s - 1, s - 1) end
        local after = string.sub(haystackLower, e + 1, e + 1)
        if not string.match(before, "[%a]") and not string.match(after, "[%a]") then
            return true
        end
        pos = e + 1
    end
end

-- Keyword-scan a place name -> one biome key, or nil.
function Terrain.ClassifyName(name)
    if type(name) ~= "string" or name == "" then return nil end
    local lower = string.lower(name)
    for _, entry in ipairs(Terrain.KEYWORDS) do
        for _, word in ipairs(entry.words) do
            if containsWord(lower, word) then return entry.biome end
        end
    end
    return nil
end

-- Normalise one typed biome word ("Grassland", "ICE", "sand") -> key or nil.
function Terrain.CanonicalBiome(word)
    if type(word) ~= "string" then return nil end
    local w = string.lower(string.gsub(word, "^%s+", ""))
    w = string.gsub(w, "%s+$", "")
    if w == "" then return nil end
    if Terrain.BIOMES[w] then return w end
    return Terrain.ALIASES[w]
end

-- Parse a typed biome list ("forest, mountain" / "grassland ice") ->
-- ordered deduped key list, plus the first unrecognised word (or nil).
function Terrain.ParseBiomeList(text)
    local list, seen, bad = {}, {}, nil
    if type(text) ~= "string" then return list, nil end
    for word in string.gmatch(text, "[^,%s]+") do
        local key = Terrain.CanonicalBiome(word)
        if key and not seen[key] then
            seen[key] = true
            list[#list + 1] = key
        elseif not key and not bad then
            bad = word
        end
    end
    return list, bad
end

-- Resolve the biome list for a place from layered signals.
-- A named wing binding is most specific, then an exact UI map/floor, instance,
-- and zone. `place` is the first known result from the ordered runtime
-- candidates (subzone/minimap/instance/map/parent chain).
function Terrain.Resolve(signals)
    if type(signals) ~= "table" then return {}, "unknown" end
    if signals.preview and Terrain.BIOMES[signals.preview] then
        return { signals.preview }, "preview"
    end
    if type(signals.customSubzone) == "table" and #signals.customSubzone > 0 then
        return signals.customSubzone, "your /ttd set"
    end
    if type(signals.customMap) == "table" and #signals.customMap > 0 then
        return signals.customMap, "your /ttd setmap"
    end
    if type(signals.customInstance) == "table" and #signals.customInstance > 0 then
        return signals.customInstance, "your /ttd setinstance"
    end
    if type(signals.customZone) == "table" and #signals.customZone > 0 then
        return signals.customZone, "your /ttd setzone"
    end
    if type(signals.place) == "table" and #signals.place > 0 then
        return signals.place, signals.placeSource or "place"
    end
    if type(signals.subzone) == "table" and #signals.subzone > 0 then
        return signals.subzone, "subzone"
    end
    if type(signals.zone) == "table" and #signals.zone > 0 then
        return signals.zone, "zone"
    end
    if signals.keyword and Terrain.BIOMES[signals.keyword] then
        return { signals.keyword }, "name guess"
    end
    return {}, "unknown"
end

function Terrain.BiomeColor(key)
    local info = Terrain.BIOMES[key] or Terrain.CONDITIONS[key]
    if not info then return 0.5, 0.5, 0.5 end
    local hex = info.color
    return tonumber(string.sub(hex, 1, 2), 16) / 255,
           tonumber(string.sub(hex, 3, 4), 16) / 255,
           tonumber(string.sub(hex, 5, 6), 16) / 255
end

function Terrain.BiomeLabel(key)
    local info = Terrain.BIOMES[key] or Terrain.CONDITIONS[key]
    return info and info.label or "Unknown"
end

-- Terrain uses Blizzard's own zone artwork rather than addon-drawn macro-style
-- badges. Each path is a base-client achievement texture for a zone that
-- represents that biome, so the icon language matches the rest of the game.
Terrain.ICON_PATHS = {
    forest      = "Interface\\Icons\\Achievement_Zone_ElwynnForest",
    marsh       = "Interface\\Icons\\Achievement_Zone_SwampSorrows_01",
    wasteland   = "Interface\\Icons\\Achievement_Zone_Badlands_01",
    desert      = "Interface\\Icons\\Achievement_Zone_Tanaris_01",
    snowy       = "Interface\\Icons\\Achievement_Zone_Winterspring",
    mountain    = "Interface\\Icons\\Achievement_Zone_AlteracMountains_01",
    haunted     = "Interface\\Icons\\Achievement_Zone_Duskwood",
    underground = "Interface\\Icons\\Achievement_Dungeon_BlackrockCaverns",
    volcanic    = "Interface\\Icons\\Achievement_Zone_BurningSteppes_01",
    city        = "Interface\\Icons\\Achievement_Zone_Ironforge",
}

function Terrain.IconPath(key)
    local condition = Terrain.CONDITIONS[key]
    if condition then return condition.icon end
    return Terrain.ICON_PATHS[key] or "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- Environment signals. The framework module owns the shared detection; the
-- direct API fallback keeps TI working on a framework without it.
function Terrain.DetectEnvironment()
    local active = {}
    local framework = _G.RGXFramework
    local environment = framework and type(framework.GetEnvironment) == "function"
        and framework:GetEnvironment() or nil
    if environment and type(environment.GetActive) == "function" then
        for _, key in ipairs(environment:GetActive()) do active[key] = true end
        return active
    end
    local isDay = nil
    if type(C_DateAndTime) == "table" and type(C_DateAndTime.IsDayTime) == "function" then
        local ok, value = pcall(C_DateAndTime.IsDayTime)
        if ok and type(value) == "boolean" then isDay = value end
    end
    if isDay == nil and type(GetGameTime) == "function" then
        local ok, hour = pcall(GetGameTime)
        if ok and type(hour) == "number" then isDay = hour >= 6 and hour < 18 end
    end
    if isDay == true then active.day = true elseif isDay == false then active.night = true end
    if type(IsSwimming) == "function" then
        local ok, swimming = pcall(IsSwimming)
        if ok and swimming then active.water = true end
    end
    if not active.water and type(IsSubmerged) == "function" then
        local ok, submerged = pcall(IsSubmerged)
        if ok and submerged then active.water = true end
    end
    return active
end

-- Active conditions the player asked to see, in stable order.
function Terrain.EnvironmentConditions(active, db)
    db = db or {}
    if db.showEnvironment == false then return {} end
    local list = {}
    for _, key in ipairs(Terrain.CONDITION_ORDER) do
        local toggle = "env" .. key:sub(1, 1):upper() .. key:sub(2)
        if active and active[key] and db[toggle] ~= false then
            list[#list + 1] = key
        end
    end
    return list
end

-- Detection order communicates layered terrain (instance first, then its
-- region). Name order is an alternative for players who want the list stable
-- between locations. Both the HUD and the options preview use this.
function Terrain.OrderBiomes(list, mode)
    local ordered = {}
    for index, key in ipairs(list or {}) do ordered[index] = key end
    if mode == "name" then
        table.sort(ordered, function(a, b)
            return string.lower(Terrain.BiomeLabel(a)) < string.lower(Terrain.BiomeLabel(b))
        end)
    end
    return ordered
end

-- Debug is modular: the master switch gates all output, and each scope can be
-- selected independently. Scope keys are stable debug categories, not UI text.
Terrain.CHANGELOG = {
    { version = "1.1.7", notes = { "Clarified the addon description and help text for WoW Forever biome tracking and terrain bonuses." } },
    { version = "1.1.6", notes = { "Show the purple CurseForge artwork in the addon list and options header." } },
    {
        version = "1.1.5",
        notes = {
            "The AddOns list uses the shared framework mark; the options panel header uses the square mark. Round art stays on the minimap button and chat icon.",
        },
    },
    {
        version = "1.1.4",
        notes = {
            "Replaced the round minimap art on the AddOns list and panel icon.",
        },
    },
    {
        version = "1.1.3",
        notes = {
            "Minimap icon with a Show minimap icon option, matching the rest of the suite.",
            "HUD shows Night, Day and Water conditions next to the biomes.",
            "New Conditions options switch the environment tiles individually.",
            "Uses RGXEnvironment when available, with direct API fallback.",
        },
    },
    {
        version = "1.0.2",
        notes = {
            "The in-game title renders \"Terrain Indicator\" in white instead of pink initials.",
        },
    },
    {
        version = "1.0.1",
        notes = {
            "Restored the pink T and I initials in the in-game addon title.",
        },
    },
    {
        version = "1.0.0",
        notes = {
            "Compact Forever HUD with Blizzard zone icons and live biome detection.",
            "General, Display, Profiles and Debug pages in one Settings category.",
            "Unlocking and locking never changes HUD position or size.",
            "The corner handle scales the whole HUD without creating blank space.",
            "Welcome message and a clickable version changelog.",
        },
    },
}

Terrain.DEBUG_SCOPES = {
    { key = "core",        label = "Core",             description = "Addon lifecycle, settings and errors." },
    { key = "detection",   label = "Detection",        description = "Zone, instance, map and area resolution." },
    { key = "layout",      label = "Layout",           description = "Frame sizing, wrapping and saved geometry." },
    { key = "render",      label = "Render",           description = "Tile creation, textures, names and colors." },
    { key = "options",     label = "Options",          description = "Panel pages, tabs and control changes." },
    { key = "profiles",    label = "Profiles",         description = "Profile switches and persistence." },
    { key = "commands",    label = "Commands",         description = "Slash command parsing and bindings." },
    { key = "diagnostics", label = "Diagnostics",      description = "Generated report contents and copies." },
}

-- Pure tile layout shared by the live HUD and the inline options sample.
-- `measure(label)` returns text width; the fallback is deliberately conservative
-- for offline tests. Coordinates are top-left pixels, before frame scale.
function Terrain.ComputeLayout(biomes, frameWidth, opts, measure)
    opts = opts or {}
    measure = measure or function(label) return #label * 7 end
    local showIcons = opts.showIcons ~= false
    local showText = opts.showText ~= false
    if not showIcons and not showText then showIcons = true end
    local vertical = opts.layout == "Vertical"
    local top = opts.topOffset or 4
    local iconSize = math.max(12, tonumber(opts.iconSize) or 18)
    local tileHeight = math.max(20, iconSize + 8)
    local stepY = tileHeight + 4
    local width = math.max(40, tonumber(frameWidth) or 260)
    local placements, maxRight = {}, 0
    local x, y, row = 4, top, 0
    for index, biome in ipairs(biomes or {}) do
        local label = Terrain.BiomeLabel(biome)
        local tileWidth = 8
        if showIcons then tileWidth = tileWidth + iconSize end
        if showText then
            if showIcons then tileWidth = tileWidth + 4 end
            -- Safety padding: the label is anchored 4px inside both edges, and
            -- glyph advance can round wider than GetStringWidth, which truncated
            -- the last letters in the compact options preview.
            tileWidth = tileWidth + math.max(0, measure(label)) + 8
        end
        tileWidth = math.ceil(tileWidth)
        if vertical then
            row = index - 1
            x = 4
            y = top + row * stepY
        elseif x > 4 and x + tileWidth > width - 4 then
            row = row + 1
            x = 4
            y = top + row * stepY
        end
        placements[index] = {
            biome = biome, x = x, y = y, row = row,
            width = tileWidth, height = tileHeight,
            showIcons = showIcons, showText = showText,
        }
        maxRight = math.max(maxRight, x + tileWidth + 4)
        if not vertical then
            x = x + tileWidth + 4
        end
    end
    local rows = #placements > 0 and placements[#placements].row + 1 or 0
    local height = top + 4 + math.max(1, rows) * tileHeight + math.max(0, rows - 1) * 4
    return placements, math.max(40, maxRight), height
end

-- The options banner previews the terrain the player is actually standing in.
-- Only when detection has no answer does it fall back to a labelled sample, so
-- the preview can never pass off an invented biome as the live one.
function Terrain.PreviewBiomes(active, sample)
    if type(active) == "table" and #active > 0 then return active, "live" end
    return sample or { "forest", "wasteland" }, "sample"
end

-- The saved width is a wrap limit, not a fixed canvas: the window hugs the
-- tiles it actually shows so a wide past resize never leaves an empty strip.
-- The floor leaves room for the "unlocked" caption above the tiles.
function Terrain.FitWidth(requiredWidth, minWidth)
    local needed = math.max(40, tonumber(requiredWidth) or 40)
    local floor = math.max(40, tonumber(minWidth) or 40)
    return math.max(needed, floor)
end

-- The corner handle scales the window, not its empty width: the frame keeps
-- hugging the tiles and the scale derived from the drag keeps them filling it.
function Terrain.ScaleFromResize(startScale, startWidth, currentWidth)
    local scale = math.max(0.1, tonumber(startScale) or 1)
    local initial = math.max(1, tonumber(startWidth) or 1)
    local current = math.max(1, tonumber(currentWidth) or initial)
    local wanted = scale * (current / initial)
    return math.max(0.5, math.min(2.0, wanted))
end

-- A preview at a large scale can be wider than the panel banner. Cap the
-- preview's own scale so the tiles stay inside the inset canvas instead of
-- clipping at the panel edge. The real HUD keeps the user's scale.
function Terrain.FitPreviewScale(scale, requiredWidth, availableWidth)
    local wanted = math.max(0.1, tonumber(scale) or 1)
    local needed = math.max(1, tonumber(requiredWidth) or 1)
    local available = math.max(40, tonumber(availableWidth) or 40)
    if needed * wanted <= available then return wanted end
    return available / needed
end

--------------------------------------------------------------------------------
-- Addon declaration (RGX-Framework declarative contract)
--------------------------------------------------------------------------------

local function addonHandleSlash(self, msg)
    self:HandleSlash(msg)
end

local addon = RGXAddon "RGXTerrainTypeDisplay" {
    brand   = "ED6B85",
    slash   = { "ttd", "rgxttd", handler = addonHandleSlash },
    minimap = {
        icon = "Interface\\AddOns\\RGX-Framework\\media\\round.tga",
        tooltip = {
            title = "RGX | Terrain Indicator",
            lines = {
                { left = "|cff58be81Left-Click|r", right = "Open options" },
                { left = "|cff4ecdc4Drag|r", right = "Move around the minimap" },
            },
        },
        enabledKey = "minimapIconEnabled",
        defaultAngle = 220,
    },
    title   = "RGX | Terrain Indicator",

    db = {
        enabled       = true,
        lockFrame     = true,
        showIcons     = true,
        iconSize      = 18,
        showText      = true,
        textSize      = 11,
        sortOrder     = "detection",
        layout        = "Horizontal",
        scale         = 100,
        opacity       = 90,
        biomeColors   = true,
        showEnvironment = true,
        envNight      = true,
        envDay        = true,
        envWater      = true,
        showBackground = true,
        showBorders   = true,
        frameWidth     = 260,
        frameHeight    = 34,
        showWelcomeMessage = true,
        minimapIconEnabled = true,
        debugMode     = false,
    },

    every = {
        poll = { 0.5, function(self) self:Refresh() end },
    },

    onInit = function(self)
        self.Terrain = Terrain
        self:EnsureDebugDefaults()
        -- The framework creates the minimap button after this hook; apply the
        -- saved preference on the next tick instead of waiting for a refresh.
        RGX:After(0, function()
            if self.minimapButton and self.minimapButton.SetVisible then
                self.minimapButton:SetVisible(self.db.minimapIconEnabled ~= false)
            end
        end)
        self._customZones = {}
        if type(self.db) == "table" then
            local saved = self.db.customZones
            if type(saved) == "table" then self._customZones = saved end
            -- Manual width is retired: the window always hugs scaled tiles.
            self.db.frameWidthManual = nil
        end

        self:BuildFrame()
        self:BuildOptionsPanel()

        self:RegisterEvent("ZONE_CHANGED",          function() self:Refresh() end, "ttd_zone")
        self:RegisterEvent("ZONE_CHANGED_NEW_AREA", function() self:Refresh() end, "ttd_newarea")
        self:RegisterEvent("ZONE_CHANGED_INDOORS",  function() self:Refresh() end, "ttd_indoors")
        self:RegisterEvent("PLAYER_ENTERING_WORLD", function() self:Refresh() end, "ttd_world")

        self:Refresh()
        self:DebugLog("core", "initialized " .. tostring(_G.RGXFramework.version or "unknown"))
        self:ShowWelcome()
    end,
}

addon.Terrain = Terrain

--------------------------------------------------------------------------------
-- WoW-facing signal gathering (all guarded: Forever client, loading screens)
--------------------------------------------------------------------------------

local function safeCall(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if not ok then return nil end
    return a, b
end

local function addonVersion()
    return safeCall(C_AddOns and C_AddOns.GetAddOnMetadata,
        "RGXTerrainTypeDisplay", "Version")
        or safeCall(_G.GetAddOnMetadata, "RGXTerrainTypeDisplay", "Version")
        or "unknown"
end

local function safeText(value)
    if _G.issecretvalue and _G.issecretvalue(value) then return nil end
    if type(value) ~= "string" or value == "" then return nil end
    return value
end

local function safeNumber(value)
    if _G.issecretvalue and _G.issecretvalue(value) then return nil end
    if type(value) ~= "number" then return nil end
    return value
end

local function safeBoolean(value)
    if _G.issecretvalue and _G.issecretvalue(value) then return nil end
    if type(value) ~= "boolean" then return nil end
    return value
end

local function callText(fn, ...)
    return safeText(safeCall(fn, ...))
end

local function currentInstance()
    local inside, instanceType = safeCall(_G.IsInInstance)
    inside = safeBoolean(inside)
    if inside ~= true then return nil end
    if type(_G.GetInstanceInfo) ~= "function" then
        return { instanceType = safeText(instanceType) }
    end
    -- Forever 1.60.1 InstanceDocumentation.lua:103: name is return 1 and
    -- instanceID (the Map ID, not a uiMapID) is return 8.
    local ok, name, _, _, _, _, _, _, instanceID = pcall(_G.GetInstanceInfo)
    if not ok then return { instanceType = safeText(instanceType) } end
    return {
        name = safeText(name),
        instanceID = safeNumber(instanceID),
        instanceType = safeText(instanceType),
    }
end

local function currentLocation()
    local realZone = callText(_G.GetRealZoneText)
    local zoneText = callText(_G.GetZoneText)
    local subzone = callText(_G.GetSubZoneText)
    local minimap = callText(_G.GetMinimapZoneText)
    local instance = currentInstance() or {}

    local mapID, mapChain = nil, {}
    if type(C_Map) == "table" then
        mapID = safeNumber(safeCall(C_Map.GetBestMapForUnit, "player"))
        local currentID, seen = mapID, {}
        -- Bounded parent walk: Dungeon/Micro/Orphan maps can sit below another
        -- dungeon or zone map. Never confuse these uiMapIDs with instanceID.
        for _ = 1, 8 do
            if not currentID or seen[currentID] then break end
            seen[currentID] = true
            local info = safeCall(C_Map.GetMapInfo, currentID)
            if type(info) ~= "table" then break end
            local row = {
                mapID = currentID,
                name = safeText(info.name),
                mapType = safeNumber(info.mapType),
                parentMapID = safeNumber(info.parentMapID),
            }
            mapChain[#mapChain + 1] = row
            currentID = row.parentMapID
            if currentID == 0 then break end
        end
    end

    -- A repeated parent/instance name is not a useful subzone override.
    if subzone and (subzone == zoneText or subzone == realZone or subzone == instance.name) then
        subzone = nil
    end
    if minimap and (minimap == subzone or minimap == zoneText or minimap == realZone or minimap == instance.name) then
        minimap = nil
    end

    local mapName = mapChain[1] and mapChain[1].name or nil
    local zone = realZone or zoneText or instance.name or mapName

    local candidates, seenNames = {}, {}
    local function add(kind, name)
        local key = Terrain.NormalizeName(name)
        if key and not seenNames[key] then
            seenNames[key] = true
            candidates[#candidates + 1] = { kind = kind, name = name }
        end
    end
    add("subzone", subzone)
    add("minimap", minimap)
    add("instance", instance.name)
    add("map", mapName)
    add("real zone", realZone)
    add("zone", zoneText)
    for index = 2, #mapChain do add("parent map", mapChain[index].name) end

    return {
        zone = zone,
        realZone = realZone,
        zoneText = zoneText,
        subzone = subzone,
        minimap = minimap,
        instanceName = instance.name,
        instanceID = instance.instanceID,
        instanceType = instance.instanceType,
        mapID = mapID,
        mapName = mapName,
        mapChain = mapChain,
        candidates = candidates,
    }
end

local function currentStates()
    local swimming = safeBoolean(safeCall(_G.IsSwimming))
    local flying = safeBoolean(safeCall(_G.IsFlying))
    return swimming == true, flying == true
end

function addon:BuildAreaIndex()
    if self._areaNameIndex then return self._areaNameIndex end
    local function getAreaName(areaID)
        if type(C_Map) ~= "table" then return nil end
        return callText(C_Map.GetAreaInfo, areaID)
    end
    if sharedWorldMap then
        self._areaNameIndex = sharedWorldMap:BuildForeverBiomeIndex(getAreaName)
    else
        self._areaNameIndex = Terrain.BuildAreaNameIndex(getAreaName)
    end
    return self._areaNameIndex
end

function addon:GatherSignals()
    local location = currentLocation()
    local custom = self._customZones or {}
    local namedWing = location.subzone or location.minimap
    local subzoneKey = Terrain.NormalizeName(namedWing)
    local zoneKey = Terrain.NormalizeName(location.zone)
    local areaIndex = self:BuildAreaIndex()
    local place, placeSource, placeName, areaID
    if sharedWorldMap then
        place, placeSource, placeName, areaID = sharedWorldMap:FindForeverBiomes(location.candidates, areaIndex)
    else
        place, placeSource, placeName, areaID = Terrain.FindKnownPlace(location.candidates, areaIndex)
    end

    local signals = {
        customMap = location.mapID and custom["map:" .. location.mapID] or nil,
        customSubzone = (namedWing and (custom[namedWing] or (subzoneKey and custom["sub:" .. subzoneKey]))) or nil,
        customInstance = (location.instanceID and custom["instance:" .. location.instanceID])
            or (location.instanceName and custom[location.instanceName]) or nil,
        customZone = location.zone and (custom[location.zone] or (zoneKey and custom["zone:" .. zoneKey])) or nil,
        place = place,
        placeSource = placeSource,
    }
    if not sharedWorldMap then
        signals.subzone = location.subzone and Terrain.SUBZONES[location.subzone] or nil
        signals.zone = location.zone and Terrain.ZONES[location.zone] or nil
    end

    local swimming, flying = currentStates()
    -- Two consecutive identical readings before a live-state overlay flips.
    if swimming == self._lastSwimRaw then self._stableSwim = swimming end
    self._lastSwimRaw = swimming
    if flying == self._lastFlyRaw then self._stableFly = flying end
    self._lastFlyRaw = flying

    location.signals = signals
    location.swimming = self._stableSwim == true
    location.flying = self._stableFly == true
    location.placeName = placeName
    location.areaID = areaID
    location.areaIndexCount = 0
    for _ in pairs(areaIndex) do location.areaIndexCount = location.areaIndexCount + 1 end
    return location
end

--------------------------------------------------------------------------------
-- Display frame
--------------------------------------------------------------------------------

local ICON_SIZE = 18

function addon:RenderTiles(host, biomes, width, opts)
    opts = opts or {}
    local iconSize = math.max(12, tonumber(opts.iconSize) or ICON_SIZE)
    local textSize = math.max(8, tonumber(opts.textSize) or 11)
    host._tilePool = host._tilePool or {}
    host._measureText = host._measureText or host:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    local font, _, flags = host._measureText:GetFont()
    if font then host._measureText:SetFont(font, textSize, flags) end
    local placements, requiredWidth, requiredHeight = Terrain.ComputeLayout(biomes, width, opts, function(label)
        host._measureText:SetText(label)
        return host._measureText:GetStringWidth() or (#label * 7)
    end)

    for index, placement in ipairs(placements) do
        local tile = host._tilePool[index]
        if not tile then
            tile = CreateFrame("Button", nil, host, "BackdropTemplate")
            tile:SetBackdrop({
                bgFile = "Interface\\Buttons\\WHITE8x8",
                edgeFile = "Interface\\Buttons\\WHITE8x8",
                edgeSize = 1,
            })
            tile._icon = tile:CreateTexture(nil, "ARTWORK")
            tile._label = tile:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            tile._label:SetJustifyH("LEFT")
            tile:SetScript("OnEnter", function(widget)
                if not widget._biome or type(GameTooltip) ~= "table" then return end
                GameTooltip:SetOwner(widget, "ANCHOR_BOTTOM")
                GameTooltip:AddLine(Terrain.BiomeLabel(widget._biome))
                GameTooltip:AddLine("Terrain-dependent equipment bonuses keyed to this biome are eligible here.", 0.75, 0.75, 0.75, true)
                if host._click then
                    GameTooltip:AddLine("Ctrl + left-drag to move; Alt + left-click for options.", 0.75, 0.75, 0.75, true)
                end
                GameTooltip:Show()
            end)
            tile:SetScript("OnLeave", function()
                if type(GameTooltip) == "table" then GameTooltip:Hide() end
            end)
            tile:RegisterForDrag("LeftButton")
            tile:SetScript("OnDragStart", function()
                if host._startDrag then host._startDrag() end
            end)
            tile:SetScript("OnDragStop", function()
                if host._stopDrag then host._stopDrag() end
            end)
            tile:SetScript("OnClick", function(_, button)
                if host._click then host._click(button) end
            end)
            host._tilePool[index] = tile
        end

        tile:ClearAllPoints()
        tile:SetPoint("TOPLEFT", host, "TOPLEFT", placement.x, -placement.y)
        tile:SetSize(placement.width, placement.height)
        tile._biome = placement.biome
        tile._icon:ClearAllPoints()
        tile._icon:SetPoint("LEFT", tile, "LEFT", 4, 0)
        tile._icon:SetSize(iconSize, iconSize)
        tile._icon:SetTexture(Terrain.IconPath(placement.biome))
        tile._icon:SetShown(placement.showIcons)
        local tileFont, _, tileFlags = tile._label:GetFont()
        if tileFont then tile._label:SetFont(tileFont, textSize, tileFlags) end
        tile._label:ClearAllPoints()
        if placement.showIcons then
            tile._label:SetPoint("LEFT", tile._icon, "RIGHT", 4, 0)
        else
            tile._label:SetPoint("LEFT", tile, "LEFT", 4, 0)
        end
        tile._label:SetPoint("RIGHT", tile, "RIGHT", -4, 0)
        tile._label:SetText(placement.showText and Terrain.BiomeLabel(placement.biome) or "")
        if opts.biomeColors == false then
            tile._label:SetTextColor(0.9, 0.9, 0.9)
        else
            tile._label:SetTextColor(Terrain.BiomeColor(placement.biome))
        end
        local backgroundAlpha = opts.showBackground == false and 0 or ((tonumber(opts.opacity) or 90) / 100)
        tile:SetBackdropColor(0.06, 0.07, 0.08, backgroundAlpha)
        tile:SetBackdropBorderColor(0.22, 0.25, 0.28, opts.showBorders == false and 0 or 1)
        tile:Show()
    end
    for index = #placements + 1, #host._tilePool do
        host._tilePool[index]._biome = nil
        host._tilePool[index]:Hide()
    end
    return placements, requiredWidth, requiredHeight
end

-- Keep the tabs and page anchored at the same height for either orientation.
function addon:RefreshSample(force)
    local sample = self._sampleFrame
    if not sample or type(self.db) ~= "table" then return end
    local host = sample.preview or sample
    local sampleWidth = tonumber(sample.GetWidth and sample:GetWidth()) or 280
    if sampleWidth <= 0 then sampleWidth = 280 end
    local opts = {
        showIcons = self.db.showIcons, showText = self.db.showText,
        iconSize = self.db.iconSize, textSize = self.db.textSize,
        layout = self.db.layout, opacity = self.db.opacity,
        biomeColors = self.db.biomeColors,
        showBackground = self.db.showBackground,
        showBorders = self.db.showBorders,
        topOffset = 4,
    }
    local gatheredOk, gathered = pcall(self.GatherSignals, self)
    local active = gatheredOk and Terrain.Resolve(gathered.signals) or nil
    active = active and Terrain.OrderBiomes(active, self.db.sortOrder) or nil
    if active then
        for _, condition in ipairs(Terrain.EnvironmentConditions(Terrain.DetectEnvironment(), self.db)) do
            active[#active + 1] = condition
        end
    end
    local biomes, previewKind = Terrain.PreviewBiomes(active)
    local key = table.concat({
        tostring(opts.showIcons), tostring(opts.showText),
        tostring(opts.iconSize), tostring(opts.textSize),
        tostring(opts.layout), tostring(opts.opacity), tostring(opts.biomeColors),
        tostring(opts.showBackground), tostring(opts.showBorders),
        tostring(self.db.showEnvironment), tostring(self.db.envNight),
        tostring(self.db.envDay), tostring(self.db.envWater),
        tostring(sampleWidth), previewKind,
        table.concat(biomes, ","),
    }, "|")
    if not force and key == self._sampleKey then return end
    self._sampleKey = key

    if self._sampleCaption then
        local source = previewKind == "live" and "Live terrain" or "Example (no terrain detected)"
        self._sampleCaption:SetText("|cff9a9a9a" .. source
            .. " — |r|cffed6b85" .. tostring(opts.layout or "Horizontal") .. "|r")
    end
    -- The overall HUD scale is deliberately not previewed: it scales the whole
    -- window and is not a tile setting. Shrink only when the content needs
    -- more room than the fixed banner gives it.
    local available = math.max(40, sampleWidth - 28)
    local _, requiredWidth, requiredHeight = self:RenderTiles(
        host, biomes, available, opts)
    local topInset, bottomInset = 22, 8
    local availableHeight = PREVIEW_BANNER_HEIGHT - topInset - bottomInset
    local previewScale = math.min(Terrain.FitPreviewScale(1, requiredWidth, available),
        availableHeight / requiredHeight)
    local top = topInset + (availableHeight - requiredHeight * previewScale) / 2
    host:SetScale(previewScale)
    host:ClearAllPoints()
    host:SetPoint("TOP", sample, "TOP", 0, -top / previewScale)
    host:SetSize(requiredWidth, requiredHeight)
end

function addon:BuildPreviewSection(banner)
    banner.preview = CreateFrame("Frame", nil, banner)
    banner.preview:SetSize(1, 1)
    local caption = banner:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    caption:SetPoint("TOPLEFT", banner, "TOPLEFT", 14, -6)
    self._sampleFrame = banner
    self._sampleCaption = caption
    self:RefreshSample(true)
    -- Panel resizing changes the wrap width.
    banner:HookScript("OnSizeChanged", function() self:RefreshSample() end)
    banner:HookScript("OnShow", function() self:RefreshSample(true) end)
    return banner
end

function addon:SaveFramePosition()
    local frame = self._frame
    if not frame or type(self.db) ~= "table" then return end
    frame:StopMovingOrSizing()
    local ratio = UIParent:GetEffectiveScale() / frame:GetEffectiveScale()
    local left = frame:GetLeft() - UIParent:GetCenter() * ratio
    local top = frame:GetTop() - UIParent:GetTop() * ratio
    -- Native moving can choose a different screen anchor on release.
    -- Normalize to the same relative point the saved layout restores.
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "TOP", left, top)
    self.db.framePoint, self.db.frameX, self.db.frameY = "TOPLEFT", left, top
end

function addon:BuildFrame()
    local frame = CreateFrame("Button", "RGXTerrainTypeDisplayFrame", UIParent, "BackdropTemplate")
    local width = type(self.db) == "table" and tonumber(self.db.frameWidth) or 260
    local height = type(self.db) == "table" and tonumber(self.db.frameHeight) or 34
    frame:SetSize(width or 260, height or 34)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetClampedToScreen(true)
    frame:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = 1,
    })
    -- Editing chrome is outside the tile area on purpose: unlocking must not
    -- change the frame's size, position, or the tiles' final layout.
    frame._dragText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    frame._dragText:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 0, -3)
    frame._dragText:SetText("Unlocked — drag tiles to move, corner to scale")
    frame._dragText:SetTextColor(0.35, 0.75, 0.55)

    local moving = false
    frame._startDrag = function()
        if IsAltKeyDown() or (self.db.lockFrame ~= false and not IsControlKeyDown()) then return end
        moving = true
        frame:StartMoving()
    end
    frame._stopDrag = function()
        if not moving then return end
        moving = false
        self:SaveFramePosition()
    end
    frame._click = function(button)
        if button == "LeftButton" and IsAltKeyDown() then self:HandleSlash("") end
    end
    frame:SetScript("OnClick", function(_, button) frame._click(button) end)
    frame:SetScript("OnDragStart", frame._startDrag)
    frame:SetScript("OnDragStop", frame._stopDrag)

    local handle = CreateFrame("Button", nil, frame)
    handle:SetSize(20, 20)
    handle:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, 1)
    handle:SetFrameLevel(frame:GetFrameLevel() + 2)
    handle._texture = handle:CreateTexture(nil, "ARTWORK")
    handle._texture:SetAllPoints()
    handle._texture:SetTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    local drag
    local function updateScale()
        local x, y = GetCursorPosition()
        -- Project onto the original diagonal. Horizontal rows respond mainly
        -- to sideways drags and vertical stacks mainly to up/down drags.
        local distance = ((x - drag.x) * drag.width + (drag.y - y) * drag.height) / drag.diagonal
        local scale = Terrain.ScaleFromResize(drag.scale, drag.diagonal, drag.diagonal + distance)
        local percent = math.floor(scale * 100 + 0.5)
        if percent == self.db.scale then return end

        frame:SetScale(percent / 100)
        local effectiveScale = frame:GetEffectiveScale()
        local offsetX, offsetY = drag.left / effectiveScale, drag.top / effectiveScale
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", UIParent, "TOP", offsetX, offsetY)
        self.db.scale = percent
        self.db.framePoint, self.db.frameX, self.db.frameY = "TOPLEFT", offsetX, offsetY
    end
    local function finishScale()
        drag = nil
        handle:SetScript("OnUpdate", nil)
    end
    handle:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" or self.db.lockFrame ~= false then return end
        local x, y = GetCursorPosition()
        local effectiveScale = frame:GetEffectiveScale()
        local parentScale = UIParent:GetEffectiveScale()
        local parentX = UIParent:GetCenter()
        local width = frame:GetWidth() * effectiveScale
        local height = frame:GetHeight() * effectiveScale
        drag = {
            x = x, y = y, width = width, height = height,
            diagonal = math.sqrt(width * width + height * height),
            scale = frame:GetScale(),
            left = frame:GetLeft() * effectiveScale - parentX * parentScale,
            top = frame:GetTop() * effectiveScale - UIParent:GetTop() * parentScale,
        }
        handle:SetScript("OnUpdate", function()
            if IsMouseButtonDown("LeftButton") then
                updateScale()
            else
                finishScale()
            end
        end)
    end)
    handle:SetScript("OnMouseUp", function(_, button)
        if button ~= "LeftButton" or not drag then return end
        updateScale()
        finishScale()
    end)
    handle:SetScript("OnHide", finishScale)
    frame._resizeHandle = handle

    self._frame = frame
    local fx, fy, fp = nil, nil, nil
    if type(self.db) == "table" then
        fx, fy, fp = self.db.frameX, self.db.frameY, self.db.framePoint
    end
    if type(fx) == "number" and type(fy) == "number" then
        frame:SetPoint(fp or "TOP", UIParent, "TOP", fx, fy)
    else
        frame:SetPoint("TOP", UIParent, "TOP", 0, -24)
    end
end

function addon:ApplyDbToFrame()
    local frame = self._frame
    if not frame or type(self.db) ~= "table" then return end
    frame:SetScale((tonumber(self.db.scale) or 100) / 100)
    local opacity = (tonumber(self.db.opacity) or 90) / 100
    frame:SetBackdropColor(0.03, 0.035, 0.04,
        self.db.showBackground == false and 0 or opacity)
    frame:SetBackdropBorderColor(0.22, 0.25, 0.28,
        self.db.showBorders == false and 0 or 1)
    local unlocked = self.db.lockFrame == false
    if frame._dragText then frame._dragText:SetShown(unlocked) end
    if frame._resizeHandle then frame._resizeHandle:SetShown(unlocked) end
end

function addon:Refresh()
    local frame = self._frame
    if not frame then return end
    if self._sampleFrame then self:RefreshSample() end
    if type(self.db) == "table" and self.db.enabled == false then
        frame:Hide()
        return
    end

    local gathered = self:GatherSignals()
    local list, source = Terrain.Resolve(gathered.signals)
    list = Terrain.OrderBiomes(list, self.db.sortOrder)
    for _, condition in ipairs(Terrain.EnvironmentConditions(Terrain.DetectEnvironment(), self.db)) do
        list[#list + 1] = condition
    end
    local signature = table.concat(list, ",") .. "|" .. tostring(source)
    if signature ~= self._debugSignature then
        self._debugSignature = signature
        self:DebugLog("detection", "biomes=" .. table.concat(list, ", ") .. " source=" .. tostring(source))
    end
    if #list == 0 then
        -- Unknown terrain never produces a false active-biome tile; a known
        -- environment condition (night/day/water) still shows on its own.
        frame:Hide()
        self._lastReport, self._lastList, self._lastSource = gathered, list, source
        return
    end

    frame:Show()
    self:ApplyDbToFrame()
    local opts = {
        showIcons = self.db.showIcons,
        showText = self.db.showText,
        iconSize = self.db.iconSize,
        textSize = self.db.textSize,
        layout = self.db.layout,
        opacity = self.db.opacity,
        biomeColors = self.db.biomeColors,
        showBackground = self.db.showBackground,
        showBorders = self.db.showBorders,
        topOffset = 4,
    }
    local width = tonumber(self.db.frameWidth) or 260
    local _, requiredWidth, requiredHeight = self:RenderTiles(frame, list, width, opts)
    if self._debugRenderSignature ~= signature then
        self._debugRenderSignature = signature
        self:DebugLog("render", "rendered " .. tostring(#list) .. " tile(s) at " ..
            tostring(opts.iconSize) .. "px icon / " .. tostring(opts.textSize) .. "px text")
    end
    -- The window always hugs its tiles, including during a corner drag.
    frame:SetSize(Terrain.FitWidth(requiredWidth, 40),
        math.max(34, requiredHeight))
    local sizeKey = tostring(math.floor(frame:GetWidth() + 0.5)) .. "x" ..
        tostring(math.floor(frame:GetHeight() + 0.5))
    if self._debugSizeKey ~= sizeKey then
        self._debugSizeKey = sizeKey
        self:DebugLog("layout", "frame=" .. sizeKey ..
            " scale=" .. tostring(self.db.scale or 100))
    end
    self._lastReport, self._lastList, self._lastSource = gathered, list, source
end

--------------------------------------------------------------------------------
-- Options, profiles and diagnostics (shared RGX controls)
--------------------------------------------------------------------------------

local function biomeListText(list)
    local parts = {}
    for i, key in ipairs(list or {}) do parts[i] = Terrain.BiomeLabel(key) end
    return table.concat(parts, ", ")
end

function addon:EnsureDebugDefaults()
    if type(self.db) ~= "table" then return end
    if type(self.db.debugScopes) ~= "table" then self.db.debugScopes = {} end
    for _, scope in ipairs(Terrain.DEBUG_SCOPES) do
        if self.db.debugScopes[scope.key] == nil then
            self.db.debugScopes[scope.key] = true
        end
    end
end

function addon:DebugLog(scope, message)
    if type(self.db) ~= "table" or self.db.debugMode ~= true then return end
    local scopes = self.db.debugScopes
    if type(scopes) == "table" and scopes[scope] == false then return end
    self:Print("|cff8a8a8a[" .. tostring(scope) .. "]|r " .. tostring(message))
end

function addon:ShowWelcome()
    if type(self.db) ~= "table" or self.db.showWelcomeMessage == false then return end
    if self._welcomeShown then return end
    self._welcomeShown = true
    print(CHAT_PREFIX .. " Welcome. Use |cffed6b85/ttd|r to open the options panel or |cffed6b85/ttd help|r for more commands.")
    print(CHAT_PREFIX .. " |cffffff00Version:|r |cff8080ff" .. addonVersion() .. "|r")
end

function addon:ChangelogText()
    local lines = { "Terrain Indicator v" .. addonVersion(), "" }
    for _, entry in ipairs(Terrain.CHANGELOG) do
        lines[#lines + 1] = "v" .. entry.version
        for _, note in ipairs(entry.notes) do
            lines[#lines + 1] = "  - " .. note
        end
        lines[#lines + 1] = ""
    end
    return table.concat(lines, "\n")
end

function addon:ShowChangelog()
    local UI = assert(_G.RGXFramework:GetUI())
    local dialog = self._changelogDialog
    if not dialog then
        dialog = UI:CreateConfigDialog(self.panel, {
            name = "RGXTerrainIndicatorChangelog",
            title = "Terrain Indicator changelog",
            width = 540, height = 220,
        })
        dialog:SetPoint("CENTER", UIParent, "CENTER")
        local body = UI:CreateLabel(dialog, {
            text = "", size = "small", width = 500,
        })
        body:SetPoint("TOPLEFT", dialog, "TOPLEFT", 20, -44)
        dialog.body = body
        self._changelogDialog = dialog
    end
    dialog.body:SetText(self:ChangelogText())
    dialog:Show()
end

function addon:ResetDisplayDefaults()
    setDisplayStyle(self.db, DISPLAY_STYLE)
    self.db.enabled = true
    self.db.lockFrame = true
    self.db.scale = 100
    self.db.frameWidth = 260
    self.db.frameHeight = 34
    self.db.framePoint = nil
    self.db.frameX = nil
    self.db.frameY = nil
    if self._frame then
        self._frame:ClearAllPoints()
        self._frame:SetPoint("TOP", UIParent, "TOP", 0, -24)
    end
    self:Refresh()
    if self.panel then
        self.panel:InvalidateAllTabs()
        self.panel:Refresh()
    end
end

function addon:ApplyDisplayPreset(preset)
    setDisplayStyle(self.db, preset.style)
    if self.panel then self.panel:InvalidateAllTabs() end
end

function addon:CreateOptionCardBuilder(frame)
    local UI = assert(_G.RGXFramework:GetUI())
    local Drops = assert(_G.RGXFramework:GetDropdowns())
    local canvas = frame._rgxCanvas or frame
    local columns = { UI:CreateColumns(canvas, 2, { gap = 14 }) }
    local flows, cards = {}, {}
    for index, column in ipairs(columns) do
        flows[index] = UI:CreateFlowLayout(column, { gap = 10 })
    end
    local function addCard(column, title)
        local card = UI:CreateCard(columns[column], { title = title })
        flows[column]:Add(card, { fill = true })
        cards[#cards + 1] = card
        return card
    end
    local function addToggle(card, key, label, default)
        local widget = UI:CreateSwitch(card.content, {
            key = key, label = label, storage = self.db, default = default,
            onChange = function() self:Refresh() end,
        })
        card.flow:Add(widget, { fill = true })
        return widget
    end
    local function addSlider(card, key, label, minValue, maxValue, default, suffix)
        local widget = UI:CreateSlider(card.content, {
            key = key, label = label, storage = self.db,
            min = minValue, max = maxValue, step = 1, default = default,
            suffix = suffix or "%",
            onChange = function() self:Refresh() end,
        })
        card.flow:Add(widget, { fill = true })
        return widget
    end
    local function addDropdown(card, key, label, items)
        local widget = Drops:CreateNestedDropdown(card.content, {
            label = label, width = 220,
            value = self.db[key] or (items[1] and items[1].value),
            items = items,
            onChange = function(value)
                self.db[key] = value
                self:Refresh()
            end,
            triggerStyle = "retail",
            buttonWidth = 220,
        })
        card.flow:Add(widget, { fill = true })
        return widget
    end
    local function addNote(card, text)
        local note = UI:CreateLabel(card.content, {
            text = text, size = "small", color = "muted", wrap = true,
        })
        card.flow:Add(note, { fill = true })
        return note
    end
    local function finish(height)
        for _, card in ipairs(cards) do card:AutoHeight() end
        for _, flow in ipairs(flows) do flow:Apply() end
        frame:SetContentHeight(height)
    end
    return {
        UI = UI, addCard = addCard, addToggle = addToggle,
        addSlider = addSlider, addDropdown = addDropdown,
        addNote = addNote, finish = finish,
    }
end

function addon:BuildGeneralTab(frame)
    local B = self:CreateOptionCardBuilder(frame)
    local UI = B.UI

    local indicator = B.addCard(1, "Indicator")
    B.addToggle(indicator, "enabled", "Enable indicator", true)
    B.addNote(indicator, "The HUD hides when no biome is known. Use Display to change its appearance.")

    local minimap = B.addCard(1, "Minimap")
    local minimapSwitch = UI:CreateSwitch(minimap.content, {
        key = "minimapIconEnabled", label = "Show minimap icon",
        storage = self.db, default = true,
        onChange = function(value)
            if self.minimapButton and self.minimapButton.SetVisible then
                self.minimapButton:SetVisible(value ~= false)
            end
        end,
    })
    minimap.flow:Add(minimapSwitch, { fill = true })
    B.addNote(minimap, "Left-click opens options. Drag to move around the minimap; Ctrl+right-click hides it.")

    local chat = B.addCard(1, "Chat")
    local welcome = UI:CreateSwitch(chat.content, {
        key = "showWelcomeMessage", label = "Show welcome message",
        storage = self.db, default = true,
        onChange = function(value)
            if value then
                self._welcomeShown = false
                self:ShowWelcome()
            end
        end,
    })
    chat.flow:Add(welcome, { fill = true })
    B.addNote(chat, "Shows the addon version and help command once per login.")

    local frameCard = B.addCard(2, "Position")
    B.addToggle(frameCard, "lockFrame", "Lock frame", true)
    local move = UI:CreateButton(frameCard.content, {
        text = "Move / Resize", width = 130, height = 22,
        onClick = function()
            -- Close first: the panel would otherwise sit on top of the HUD the
            -- player is being asked to drag.
            if self.panel and self.panel.Close then self.panel:Close() end
            self.db.lockFrame = false
            self:Refresh()
        end,
    })
    frameCard.flow:Add(move, { fill = true })
    local reset = UI:CreateButton(frameCard.content, {
        text = "Restore HUD defaults", width = 130, height = 22,
        onClick = function()
            UI:Confirm({
                parent = frame,
                title = "Reset Terrain Indicator",
                message = "Restore the HUD position, size, layout and appearance to their defaults?",
                confirm = "Reset", cancel = "Cancel",
                onConfirm = function() self:ResetDisplayDefaults() end,
            })
        end,
    })
    frameCard.flow:Add(reset, { fill = true })
    B.addNote(frameCard, "Ctrl+left-drag moves the HUD while locked. Unlock to scale from the corner. Alt+left-click opens Options.")

    B.finish(340)
end

function addon:BuildDisplayTab(frame)
    local B = self:CreateOptionCardBuilder(frame)

    local icons = B.addCard(1, "Icons")
    B.addToggle(icons, "showIcons", "Show biome icons", true)
    B.addSlider(icons, "iconSize", "Icon size", 12, 28, 18, "px")
    B.addNote(icons, "Uses Blizzard's in-game zone artwork.")

    local labels = B.addCard(1, "Labels")
    B.addToggle(labels, "showText", "Show biome names", true)
    B.addSlider(labels, "textSize", "Text size", 8, 16, 11, "px")
    B.addToggle(labels, "biomeColors", "Biome-colored text", true)

    local arrangement = B.addCard(2, "Arrangement")
    B.addDropdown(arrangement, "layout", "Orientation", {
        { text = "Horizontal — wrap across", value = "Horizontal" },
        { text = "Vertical — one per row", value = "Vertical" },
    })
    B.addDropdown(arrangement, "sortOrder", "Tile order", {
        { text = "Detection order", value = "detection" },
        { text = "Name (A-Z)", value = "name" },
    })
    local scaleSlider = B.addSlider(arrangement, "scale", "Overall scale", 50, 200, 100)
    scaleSlider:HookScript("OnShow", function()
        scaleSlider:SetValue(self.db.scale or 100)
    end)

    local tiles = B.addCard(2, "Tile style")
    B.addToggle(tiles, "showBackground", "Tile background", true)
    B.addToggle(tiles, "showBorders", "Tile borders", true)
    B.addSlider(tiles, "opacity", "Background opacity", 0, 100, 90)
    B.addNote(tiles, "The preview above uses the live biome list and these exact settings. Overall scale is not previewed.")

    B.finish(400)
end

function addon:BuildConditionsTab(frame)
    local B = self:CreateOptionCardBuilder(frame)

    local environment = B.addCard(1, "Environment")
    B.addToggle(environment, "showEnvironment", "Show environment", true)
    B.addToggle(environment, "envNight", "Night", true)
    B.addToggle(environment, "envDay", "Day", true)
    B.addToggle(environment, "envWater", "In or on water", true)
    B.addNote(environment, "Separate from biomes. Forever gear often doubles a bonus at night, during the day, or in water.")

    local about = B.addCard(2, "Conditional bonuses")
    B.addNote(about, "Conditional gear bonuses use the same tags: forest and grassland, marsh and swamp, desert, wasteland, haunted, volcanic, mountainous, snowy, cavern and underground, city, night, day, and water.")
    B.addNote(about, "Biome tiles come from the world map data. Night, day and water come from the environment detection above.")

    B.finish(300)
end

function addon:DiagnosticsText()
    self:EnsureDebugDefaults()
    self:DebugLog("diagnostics", "generated diagnostics report")
    local gathered = self:GatherSignals()
    local list, source = Terrain.Resolve(gathered.signals)
    local version = addonVersion()
    local build = type(GetBuildInfo) == "function" and select(4, GetBuildInfo()) or "unknown"
    return table.concat({
        "Addon: " .. tostring(version),
        "Framework: " .. tostring(_G.RGXFramework and _G.RGXFramework.version or "unknown"),
        "Client build: " .. tostring(build),
        "Zone: " .. tostring(gathered.realZone or gathered.zoneText or "unknown"),
        "Subzone: " .. tostring(gathered.subzone or gathered.minimap or "none"),
        "Instance: " .. tostring(gathered.instanceName or "none") .. " (" .. tostring(gathered.instanceID or "none") .. ")",
        "UI map: " .. tostring(gathered.mapID or "none"),
        "Matched place: " .. tostring(gathered.placeName or "unknown"),
        "Area ID: " .. tostring(gathered.areaID or "none"),
        "Detection source: " .. tostring(source),
        "Biomes: " .. biomeListText(list),
        "Localized area names indexed: " .. tostring(gathered.areaIndexCount or 0),
    }, "\n")
end

function addon:BuildDebugTab(frame)
    self:EnsureDebugDefaults()
    local D = assert(_G.RGXFramework:GetDesign())
    local UI = assert(_G.RGXFramework:GetUI())
    local pr, pg, pb = D:Unpack("primary")
    local br, bg, bb = D:Unpack("background")
    local bxr, bxg, bxb = D:Unpack("border")
    local sr, sg, sb = D:Unpack("subtext")
    local okr, okg, okb = D:Unpack("success")
    local err, eg, eb = D:Unpack("error")

    -- Mirrors BLU's Debug panel: a dark title band with icon, theme-coloured
    -- title, ON/OFF status and master switch, then a two-column checkbox scope
    -- grid with a short description under every modular toggle.
    local content = CreateFrame("Frame", nil, frame)
    content:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -10)
    content:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -10, 10)

    local titleBar = CreateFrame("Frame", nil, content, "BackdropTemplate")
    titleBar:SetPoint("TOPLEFT", 0, 0)
    titleBar:SetPoint("TOPRIGHT", 0, 0)
    titleBar:SetHeight(44)
    titleBar:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1,
    })
    titleBar:SetBackdropColor(br, bg, bb, 0.95)
    titleBar:SetBackdropBorderColor(bxr, bxg, bxb, 1)

    local icon = titleBar:CreateTexture(nil, "ARTWORK")
    icon:SetSize(24, 24)
    icon:SetPoint("LEFT", 10, 0)
    icon:SetTexture(DEBUG_ICON)

    local title = titleBar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("LEFT", icon, "RIGHT", 8, 0)
    title:SetText("Debug Options")
    title:SetTextColor(pr, pg, pb)

    local status = titleBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    status:SetPoint("RIGHT", titleBar, "RIGHT", -60, 0)

    local description = titleBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    description:SetPoint("RIGHT", status, "LEFT", -12, 0)
    description:SetText("Choose diagnostic messages printed to chat")
    description:SetTextColor(sr, sg, sb)

    local switchFrame = CreateFrame("Frame", nil, titleBar)
    switchFrame:SetSize(44, 20)
    switchFrame:SetPoint("RIGHT", -10, 0)
    local switchBg = switchFrame:CreateTexture(nil, "BACKGROUND")
    switchBg:SetAllPoints()
    switchBg:SetTexture("Interface\\Buttons\\WHITE8x8")
    local toggle = CreateFrame("Button", nil, switchFrame)
    toggle:SetSize(18, 18)
    local toggleBg = toggle:CreateTexture(nil, "ARTWORK")
    toggleBg:SetAllPoints()
    toggleBg:SetTexture("Interface\\Buttons\\WHITE8x8")
    toggleBg:SetVertexColor(1, 1, 1, 1)

    local function UpdateMaster()
        local enabled = self.db.debugMode == true
        toggle:ClearAllPoints()
        if enabled then
            toggle:SetPoint("RIGHT", switchFrame, "RIGHT", -1, 0)
            switchBg:SetVertexColor(pr, pg, pb)
            status:SetText("ON")
            status:SetTextColor(okr, okg, okb)
        else
            toggle:SetPoint("LEFT", switchFrame, "LEFT", 1, 0)
            switchBg:SetVertexColor(0.3, 0.3, 0.3, 1)
            status:SetText("OFF")
            status:SetTextColor(err, eg, eb)
        end
    end
    toggle:SetScript("OnClick", function()
        self.db.debugMode = not (self.db.debugMode == true)
        UpdateMaster()
        self:DebugLog("options", "debug mode=" .. tostring(self.db.debugMode == true))
    end)
    UpdateMaster()

    local scopes = CreateFrame("Frame", nil, content, "BackdropTemplate")
    scopes:SetPoint("TOPLEFT", titleBar, "BOTTOMLEFT", 0, -10)
    scopes:SetPoint("TOPRIGHT", titleBar, "BOTTOMRIGHT", 0, -10)
    scopes:SetHeight(224)
    scopes:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1,
    })
    scopes:SetBackdropColor(br, bg, bb, 0.6)
    scopes:SetBackdropBorderColor(bxr, bxg, bxb, 1)

    local scopeHeader = CreateFrame("Frame", nil, scopes, "BackdropTemplate")
    scopeHeader:SetPoint("TOPLEFT", scopes, "TOPLEFT", 10, -8)
    scopeHeader:SetPoint("TOPRIGHT", scopes, "TOPRIGHT", -10, -8)
    scopeHeader:SetHeight(26)
    scopeHeader:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1,
    })
    scopeHeader:SetBackdropColor(0.10, 0.10, 0.13, 0.95)
    scopeHeader:SetBackdropBorderColor(bxr, bxg, bxb, 1)
    local scopeIcon = scopeHeader:CreateTexture(nil, "ARTWORK")
    scopeIcon:SetSize(16, 16)
    scopeIcon:SetPoint("LEFT", 8, 0)
    scopeIcon:SetTexture(DEBUG_ICON)
    local scopeTitle = scopeHeader:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    scopeTitle:SetPoint("LEFT", scopeIcon, "RIGHT", 6, 0)
    scopeTitle:SetText("Debug Scopes")
    scopeTitle:SetTextColor(pr, pg, pb)

    for index, scope in ipairs(Terrain.DEBUG_SCOPES) do
        local column = (index - 1) % 2
        local row = math.floor((index - 1) / 2)
        local x = -238 + column * 250
        local y = -44 - row * 40

        local checkbox = UI:CreateCheckbox(scopes, scope.label)
        checkbox:SetPoint("TOPLEFT", scopes, "TOP", x, y)
        checkbox:SetWidth(226)
        checkbox.checkbox:SetChecked(self.db.debugScopes[scope.key] ~= false)
        checkbox.checkbox:SetScript("OnClick", function(button)
            self.db.debugScopes[scope.key] = button:GetChecked() and true or false
            self:DebugLog("options", "debug scope " .. scope.key .. "=" ..
                tostring(self.db.debugScopes[scope.key]))
        end)

        local scopeDescription = scopes:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        scopeDescription:SetPoint("TOPLEFT", checkbox, "BOTTOMLEFT", 26, -1)
        scopeDescription:SetWidth(200)
        scopeDescription:SetJustifyH("LEFT")
        scopeDescription:SetTextColor(sr, sg, sb)
        scopeDescription:SetText(scope.description)
    end

    frame:SetContentHeight(320)
end

function addon:BuildOptionsPanel()
    local UI = assert(_G.RGXFramework:GetUI())
    self.panel = UI:CreateOptionsPanel({
        addonName = "RGXTerrainTypeDisplay",
        title = DISPLAY_TITLE,
        -- Second-wave addons share the framework RGX mark and the AQoL /
        -- Professions red pair. The lighter half is used for text and controls
        -- so the panel stays readable on the dark surface.
        icon = "Interface\\AddOns\\RGX-Framework\\media\\square.tga",
        subtitle = "Terrain-dependent gear, visible at a glance",
        author = "DonnieDice",
        website = "|cff7289daDiscord:|r |cffffd700discord.gg/N7kdKAHVVF|r",
        width = 840,
        height = 640,
        maxPerRow = 4,
        -- The page is a Settings category, so there is no second floating
        -- window and no addon-drawn close button: Blizzard's Options chrome
        -- owns both, and the panel fills the category canvas.
        openInSettings = true,
        registerInSettings = true,
        onVersionClick = function() self:ShowChangelog() end,
        headerAction = {
            icon = DEBUG_ICON,
            desaturate = false,
            tooltip = "Open debug options",
            onClick = function() self.panel:SelectTab(self._debugTabIndex) end,
        },
        theme = {
            primary = { 0.929, 0.420, 0.522 },
            accent = { 0.545, 0.082, 0.220 },
        },
        bannerHeight = PREVIEW_BANNER_HEIGHT,
        banner = function(frame) self:BuildPreviewSection(frame) end,
        tabs = {
            { text = "General", icon = "Interface\\Icons\\INV_Misc_Gear_08",
              content = function(frame) self:BuildGeneralTab(frame) end },
            { text = "Display", icon = "Interface\\Icons\\INV_Misc_Map_01",
              content = function(frame) self:BuildDisplayTab(frame) end },
            { text = "Conditions", icon = "Interface\\Icons\\Spell_Nature_WispSull", 
              content = function(frame) self:BuildConditionsTab(frame) end },
            { text = "Profiles", icon = "Interface\\Icons\\Ability_Marksmanship",
              content = function(frame)
                  UI:CreateProfilesPanel(frame._rgxCanvas or frame, {
                      db = self.db,
                      title = "Profiles",
                      description = "Create, switch, and manage saved terrain display profiles.",
                      height = 176,
                      presets = DISPLAY_PRESETS,
                      pagedPresets = true,
                      presetsPerPage = 6,
                      onPreset = function(preset) self:ApplyDisplayPreset(preset) end,
                      onChange = function() self:Refresh() end,
                  })
                  frame:SetContentHeight(380)
              end },
        },
    })

    -- Debug is a full page reached from the header bug icon. Its tab button is
    -- hidden so the visible row stays General / Display / Profiles and there is
    -- no second Debug entry.
    local tabArea = self.panel.tabs[1] and self.panel.tabs[1]:GetParent()
    local oneRowHeight = tabArea and tabArea:GetHeight() or 33
    self._debugTabIndex = self.panel:AddTab({
        text = "Debug",
        icon = DEBUG_ICON,
        content = function(frame) self:BuildDebugTab(frame) end,
    })
    self.panel.tabs[self._debugTabIndex]:Hide()
    if tabArea then tabArea:SetHeight(oneRowHeight) end

    if self.panel._versionText and not self.panel.headerActionButton then
        -- Keep the header actions working on Framework versions that predate
        -- the shared header slot.
        local version = self.panel._versionText
        local header = version:GetParent()
        version:ClearAllPoints()
        version:SetPoint("RIGHT", header, "TOPRIGHT", -38, -16)
        local versionButton = CreateFrame("Button", nil, header)
        versionButton:SetAllPoints(version)
        versionButton:SetFrameLevel((header:GetFrameLevel() or 1) + 5)
        versionButton:SetScript("OnClick", function() self:ShowChangelog() end)
        versionButton:SetScript("OnEnter", function(button)
            if type(GameTooltip) ~= "table" then return end
            GameTooltip:SetOwner(button, "ANCHOR_BOTTOM")
            GameTooltip:SetText("Terrain Indicator changelog", 1, 1, 1, 1, true)
            GameTooltip:AddLine("Click to view release notes.", nil, nil, nil, true)
            GameTooltip:Show()
        end)
        versionButton:SetScript("OnLeave", function()
            if type(GameTooltip) == "table" then GameTooltip:Hide() end
        end)
        local debugButton = UI:CreateConfigButton(version, {
            width = 14, height = 14, x = 6, y = 0,
            tooltip = "Open debug options",
            onClick = function()
                self.panel:SelectTab(self._debugTabIndex)
            end,
        })
        debugButton.gear:SetTexture(DEBUG_ICON)
        debugButton.gear:SetTexCoord(0, 1, 0, 1)
    end
    if type(self.panel.SelectTab) == "function" then
        local baseSelectTab = self.panel.SelectTab
        self.panel.SelectTab = function(panel, index)
            baseSelectTab(panel, index)
            self:DebugLog("options", "selected page " .. tostring(index))
        end
    end
    if self.db.OnProfileChanged then
        self.db:OnProfileChanged(function()
            self:DebugLog("profiles", "profile changed; refreshing HUD")
            self:Refresh()
            if self.panel then
                self.panel:InvalidateAllTabs()
                self.panel:Refresh()
            end
        end)
    end
end

--------------------------------------------------------------------------------
-- Slash commands: /ttd
--------------------------------------------------------------------------------

function addon:PrintHelp()
    self:Print("RGX | Terrain Indicator (Forever)")
    self:Print("  /ttd                - open options")
    self:Print("  /ttd debug          - print what the client reports here")
    self:Print("  /ttd set <biomes>   - bind current subzone/wing (map when no subzone)")
    self:Print("  /ttd setzone <biomes> - bind whole current zone")
    self:Print("  /ttd setmap <biomes> - bind exact current UI map/floor")
    self:Print("  /ttd setinstance <biomes> - bind whole current dungeon/raid")
    self:Print("  /ttd clear          - remove the binding here")
    self:Print("  Biomes: forest, marsh, wasteland, desert, snowy, mountain, haunted, underground, volcanic, city")
end

function addon:HandleSlash(msg)
    self:EnsureDebugDefaults()
    self:DebugLog("commands", "/ttd " .. tostring(msg or ""))
    local text = string.lower(string.gsub(tostring(msg or ""), "^%s+", ""))
    text = string.gsub(text, "%s+$", "")

    if text == "" then
        if self.panel and self.panel.Open then
            local ok = pcall(function() self.panel:Open() end)
            if not ok then self:PrintHelp() end
        else
            self:PrintHelp()
        end
        return
    end

    local cmd, rest = string.match(text, "^(%S+)%s*(.-)%s*$")
    cmd = cmd or ""

    if cmd == "help" then
        self:PrintHelp()
        return
    end

    if cmd == "debug" then
        local g = self:GatherSignals()
        local list, source = Terrain.Resolve(g.signals)
        local function show(v) return v ~= nil and tostring(v) or "<none>" end
        self:Print("debug: realZone=" .. show(g.realZone) .. " zone=" .. show(g.zoneText) ..
            " subzone=" .. show(g.subzone) .. " minimap=" .. show(g.minimap))
        self:Print("debug: instance=" .. show(g.instanceName) .. " instanceID=" .. show(g.instanceID) ..
            " type=" .. show(g.instanceType) .. " uiMapID=" .. show(g.mapID))
        local chain = {}
        for _, row in ipairs(g.mapChain or {}) do
            chain[#chain + 1] = show(row.mapID) .. ":" .. show(row.name) .. "(type " .. show(row.mapType) .. ")"
        end
        self:Print("debug: map chain=" .. (#chain > 0 and table.concat(chain, " <- ") or "<none>"))
        self:Print("debug: matched=" .. show(g.placeName) .. " areaID=" .. show(g.areaID) ..
            " source=" .. source .. " biomes=" .. biomeListText(list))
        self:Print("debug: localized area names=" .. tostring(g.areaIndexCount) ..
            " swimming=" .. tostring(g.swimming) .. " flying=" .. tostring(g.flying))
        self._lastReport = g
        self._lastList = list
        self._lastSource = source
        return
    end

    if cmd == "set" or cmd == "setzone" or cmd == "setmap" or cmd == "setinstance" then
        local list, bad = Terrain.ParseBiomeList(rest)
        if #list == 0 then
            self:Print("usage: /ttd " .. cmd .. " <biome>[, <biome>...]" ..
                (bad and (" (unknown word: " .. bad .. ")") or ""))
            return
        end
        local location = currentLocation()
        local key, place, scope
        if cmd == "setmap" then
            if location.mapID then
                key = "map:" .. location.mapID
                place = location.mapName or key
                scope = "UI map/floor"
            end
        elseif cmd == "setinstance" then
            if location.instanceID then
                key = "instance:" .. location.instanceID
                place = location.instanceName or key
                scope = "instance"
            elseif location.instanceName then
                key = location.instanceName
                place = location.instanceName
                scope = "instance name"
            end
        elseif cmd == "setzone" then
            place = location.zone
            key = place
            scope = "zone"
        else
            -- A named wing/subzone is more precise than its map. With no
            -- subzone, bind the exact current map/floor instead of guessing.
            if location.subzone or location.minimap then
                key = location.subzone or location.minimap
                place = key
                scope = "subzone/wing"
            elseif location.mapID then
                key = "map:" .. location.mapID
                place = location.mapName or key
                scope = "UI map/floor"
            else
                key = location.zone
                place = location.zone
                scope = "zone"
            end
        end
        if not key then
            self:Print("no usable location identity reported here yet - try /ttd debug in a moment")
            return
        end
        if type(self._customZones) ~= "table" then self._customZones = {} end
        self._customZones[key] = list
        if type(self.db) == "table" then
            local copy = {}
            for k, v in pairs(self._customZones) do copy[k] = v end
            self.db.customZones = copy
        end
        self:Print("bound " .. biomeListText(list) .. " to " .. tostring(place) .. " (" .. scope .. ")")
        self:Refresh()
        return
    end

    if cmd == "clear" then
        local location = currentLocation()
        local candidates = {}
        if location.subzone or location.minimap then
            local wing = location.subzone or location.minimap
            candidates[#candidates + 1] = wing
            candidates[#candidates + 1] = "sub:" .. tostring(Terrain.NormalizeName(wing))
        end
        if location.mapID then candidates[#candidates + 1] = "map:" .. location.mapID end
        if location.instanceID then candidates[#candidates + 1] = "instance:" .. location.instanceID end
        if location.instanceName then candidates[#candidates + 1] = location.instanceName end
        if location.zone then candidates[#candidates + 1] = location.zone end
        local removed = nil
        if type(self._customZones) == "table" then
            for _, key in ipairs(candidates) do
                if self._customZones[key] then
                    self._customZones[key] = nil
                    removed = key
                    break
                end
            end
        end
        if removed then
            if type(self.db) == "table" then
                local copy = {}
                for k, v in pairs(self._customZones) do copy[k] = v end
                self.db.customZones = copy
            end
            self:Print("removed binding for " .. removed)
            self:Refresh()
        else
            self:Print("no binding for this location")
        end
        return
    end

    self:Print("unknown command '" .. cmd .. "' - /ttd help")
end
