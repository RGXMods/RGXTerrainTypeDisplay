--=====================================================================================
-- RGX | Terrain Type Display (WoW Forever only, Interface 16001)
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

local RGX = _G.RGXFramework
if type(RGX) ~= "table" or type(RGX.RequireContract) ~= "function" then
    error("RGXTerrainTypeDisplay requires RGX-Framework 2.17.7 or newer with the RGX contract compatibility handshake. Update RGX-Framework.", 0)
end
RGX:RequireContract("RGXTerrainTypeDisplay", 1, "2.17.7")

--------------------------------------------------------------------------------
-- Terrain data + pure resolution logic (no WoW calls in here: testable offline)
--------------------------------------------------------------------------------

local Terrain = addonNS.Terrain or {}
addonNS.Terrain = Terrain

-- key -> { label, color (rrggbb hex, no '#') }
Terrain.BIOMES = {
    forest      = { label = "Forest",      color = "58be81" },
    marsh       = { label = "Marsh",       color = "6b8e4e" },
    wasteland   = { label = "Wasteland",   color = "c2a15a" },
    desert      = { label = "Desert",      color = "e8c15a" },
    snowy       = { label = "Snowy",       color = "9be8ff" },
    mountain    = { label = "Mountain",    color = "a98a7a" },
    haunted     = { label = "Haunted",     color = "9d6bc8" },
    underground = { label = "Underground", color = "8a8a8a" },
    volcanic    = { label = "Volcanic",    color = "ff6b35" },
    city        = { label = "City",        color = "ffd700" },
}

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
    local info = Terrain.BIOMES[key]
    if not info then return 0.5, 0.5, 0.5 end
    local hex = info.color
    return tonumber(string.sub(hex, 1, 2), 16) / 255,
           tonumber(string.sub(hex, 3, 4), 16) / 255,
           tonumber(string.sub(hex, 5, 6), 16) / 255
end

function Terrain.BiomeLabel(key)
    local info = Terrain.BIOMES[key]
    return info and info.label or "Unknown"
end

function Terrain.IconPath(key)
    if not Terrain.BIOMES[key] then
        return "Interface\\Icons\\INV_Misc_QuestionMark"
    end
    return "Interface\\AddOns\\RGXTerrainTypeDisplay\\media\\icons\\" .. key .. ".tga"
end

--------------------------------------------------------------------------------
-- Addon declaration (RGX-Framework declarative contract)
--------------------------------------------------------------------------------

local function addonHandleSlash(self, msg)
    self:HandleSlash(msg)
end

local addon = RGXAddon "RGXTerrainTypeDisplay" {
    brand   = "58be81",
    slash   = { "ttd", "rgxttd", handler = addonHandleSlash },
    minimap = true,
    title   = "|cff58be81RGX|r |cffffffffTerrain Type Display|r",

    db = {
        enabled     = true,
        showSubzone = true,
        lockFrame   = false,
        scale       = 100,
        opacity     = 100,
    },

    every = {
        poll = { 0.5, function(self) self:Refresh() end },
    },

    options = {
        General = {
            { section = "Terrain display" },
            { toggle = "enabled",     label = "Show terrain icons" },
            { toggle = "showSubzone", label = "Show current location" },
            { toggle = "lockFrame",   label = "Lock icons in place" },
            { slider = "scale",   label = "Scale",   min = 50,  max = 200, suffix = "%" },
            { slider = "opacity", label = "Opacity", min = 20,  max = 100, suffix = "%" },
        },
    },

    welcome = "loaded - /ttd for options, /ttd set <biome> to bind this spot",

    onInit = function(self)
        self.Terrain = Terrain
        self._customZones = {}
        if type(self.db) == "table" then
            -- Restored user bindings (SavedVariables table, set in HandleSlash).
            local saved = self.db.customZones
            if type(saved) == "table" then self._customZones = saved end
        end

        self:BuildFrame()

        self:RegisterEvent("ZONE_CHANGED",             function() self:Refresh() end, "ttd_zone")
        self:RegisterEvent("ZONE_CHANGED_NEW_AREA",    function() self:Refresh() end, "ttd_newarea")
        self:RegisterEvent("ZONE_CHANGED_INDOORS",     function() self:Refresh() end, "ttd_indoors")
        self:RegisterEvent("PLAYER_ENTERING_WORLD",    function() self:Refresh() end, "ttd_world")

        self:Refresh()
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
    self._areaNameIndex = Terrain.BuildAreaNameIndex(function(areaID)
        if type(C_Map) ~= "table" then return nil end
        return callText(C_Map.GetAreaInfo, areaID)
    end)
    return self._areaNameIndex
end

function addon:GatherSignals()
    local location = currentLocation()
    local custom = self._customZones or {}
    local namedWing = location.subzone or location.minimap
    local subzoneKey = Terrain.NormalizeName(namedWing)
    local zoneKey = Terrain.NormalizeName(location.zone)
    local areaIndex = self:BuildAreaIndex()
    local place, placeSource, placeName, areaID = Terrain.FindKnownPlace(location.candidates, areaIndex)

    local signals = {
        customMap = location.mapID and custom["map:" .. location.mapID] or nil,
        customSubzone = (namedWing and (custom[namedWing] or (subzoneKey and custom["sub:" .. subzoneKey]))) or nil,
        customInstance = (location.instanceID and custom["instance:" .. location.instanceID])
            or (location.instanceName and custom[location.instanceName]) or nil,
        customZone = location.zone and (custom[location.zone] or (zoneKey and custom["zone:" .. zoneKey])) or nil,
        place = place,
        placeSource = placeSource,
        subzone = location.subzone and Terrain.SUBZONES[location.subzone] or nil,
        zone = location.zone and Terrain.ZONES[location.zone] or nil,
        keyword = Terrain.ClassifyName(location.subzone)
            or Terrain.ClassifyName(location.minimap)
            or Terrain.ClassifyName(location.instanceName)
            or Terrain.ClassifyName(location.mapName)
            or Terrain.ClassifyName(location.zone),
        preview = self._previewKey,
    }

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

local ICON_SIZE = 34
local ICON_GAP = 6
local MAX_ICONS = 5

function addon:SaveFramePosition()
    local frame = self._frame
    if not frame or type(self.db) ~= "table" then return end
    frame:StopMovingOrSizing()
    local point, _, _, x, y = frame:GetPoint()
    if type(x) == "number" and type(y) == "number" then
        self.db.frameX = x
        self.db.frameY = y
        self.db.framePoint = point
    end
end

function addon:BuildFrame()
    local frame = CreateFrame("Frame", "RGXTerrainTypeDisplayFrame", UIParent, "BackdropTemplate")
    frame:SetSize(330, 94)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetClampedToScreen(true)
    frame:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = 1,
    })
    frame:SetBackdropColor(0.05, 0.05, 0.07, 0.85)

    local biomeText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    biomeText:SetPoint("TOP", frame, "TOP", 0, -52)
    biomeText:SetText("Unknown terrain")

    local placeText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    placeText:SetPoint("BOTTOM", frame, "BOTTOM", 0, 7)
    placeText:SetText("")
    placeText:SetTextColor(0.75, 0.75, 0.75)

    local function startDrag()
        if self.db and self.db.lockFrame then return end
        frame:StartMoving()
    end
    frame:SetScript("OnDragStart", startDrag)
    frame:SetScript("OnDragStop", function() self:SaveFramePosition() end)

    self._icons = {}
    for index = 1, MAX_ICONS do
        local button = CreateFrame("Button", nil, frame)
        button:SetSize(ICON_SIZE, ICON_SIZE)
        button:RegisterForDrag("LeftButton")
        local texture = button:CreateTexture(nil, "ARTWORK")
        texture:SetAllPoints()
        button._texture = texture
        button:SetScript("OnDragStart", startDrag)
        button:SetScript("OnDragStop", function() self:SaveFramePosition() end)
        button:SetScript("OnEnter", function(widget)
            if not widget._biome or type(GameTooltip) ~= "table" then return end
            GameTooltip:SetOwner(widget, "ANCHOR_BOTTOM")
            GameTooltip:AddLine(Terrain.BiomeLabel(widget._biome))
            if widget._source then GameTooltip:AddLine(widget._source, 0.65, 0.65, 0.65) end
            GameTooltip:Show()
        end)
        button:SetScript("OnLeave", function()
            if type(GameTooltip) == "table" then GameTooltip:Hide() end
        end)
        button:Hide()
        self._icons[index] = button
    end

    self._frame = frame
    self._biomeText = biomeText
    self._placeText = placeText

    local fx, fy, fp = nil, nil, nil
    if type(self.db) == "table" then
        fx, fy, fp = self.db.frameX, self.db.frameY, self.db.framePoint
    end
    if type(fx) == "number" and type(fy) == "number" then
        frame:SetPoint(fp or "TOP", UIParent, "TOP", fx, fy)
    else
        -- Fresh-install default: top middle. An existing saved position wins.
        frame:SetPoint("TOP", UIParent, "TOP", 0, -24)
    end
end

function addon:ApplyDbToFrame()
    local frame = self._frame
    if not frame or type(self.db) ~= "table" then return end
    local scale = tonumber(self.db.scale) or 100
    frame:SetScale(scale / 100)
    local opacity = tonumber(self.db.opacity) or 100
    frame:SetAlpha(opacity / 100)
end

function addon:Refresh()
    -- Expire a /ttd preview after its window passes.
    if self._previewKey and self._previewExpires then
        local now = safeNumber(safeCall(_G.GetTime))
        if type(now) == "number" and now > self._previewExpires then
            self._previewKey = nil
            self._previewExpires = nil
        end
    end

    local frame = self._frame
    if not frame then return end

    local enabled = not (type(self.db) == "table" and self.db.enabled == false)
    if not enabled then
        frame:Hide()
        return
    end
    frame:Show()
    self:ApplyDbToFrame()

    local gathered = self:GatherSignals()
    local list, source = Terrain.Resolve(gathered.signals)

    -- Main label: every active biome, primary first.
    local label
    if #list == 0 then
        label = "Unknown terrain"
    else
        local parts = {}
        for i = 1, math.min(#list, 3) do parts[#parts + 1] = Terrain.BiomeLabel(list[i]) end
        label = table.concat(parts, " + ")
        if #list > 3 then label = label .. " +" .. (#list - 3) end
    end

    local r, g, b = Terrain.BiomeColor(list[1])
    if self._biomeText then
        self._biomeText:SetText(label)
        self._biomeText:SetTextColor(r, g, b)
    end

    -- Show one texture per active biome. Unknown gets one question-mark icon;
    -- known multi-biome places keep their full ordered set.
    local iconCount = math.max(1, math.min(#list, MAX_ICONS))
    local rowWidth = iconCount * ICON_SIZE + (iconCount - 1) * ICON_GAP
    for index = 1, MAX_ICONS do
        local button = self._icons and self._icons[index]
        if button then
            if index <= iconCount then
                local biome = list[index]
                button._biome = biome
                button._source = source
                button._texture:SetTexture(Terrain.IconPath(biome))
                button:ClearAllPoints()
                button:SetPoint("LEFT", frame, "TOPLEFT",
                    (330 - rowWidth) / 2 + (index - 1) * (ICON_SIZE + ICON_GAP), -10)
                button:Show()
            else
                button._biome = nil
                button:Hide()
            end
        end
    end

    if self._placeText then
        local place = gathered.placeName or gathered.subzone or gathered.instanceName or gathered.zone or ""
        local state = ""
        if gathered.swimming then state = "Swimming" end
        if gathered.flying and state == "" then state = "Flying" end
        if gathered.flying and state ~= "" then state = state .. " + Flying" end
        local line = place
        if type(self.db) == "table" and self.db.showSubzone == false then line = "" end
        if line ~= "" and state ~= "" then line = line .. "  |  " .. state
        elseif line == "" then line = state end
        if line == "" and source ~= "unknown" then line = source end
        self._placeText:SetText(line)
    end

    self._lastReport = gathered
    self._lastList = list
    self._lastSource = source
end

--------------------------------------------------------------------------------
-- Slash commands: /ttd
--------------------------------------------------------------------------------

local function biomeListText(list)
    local parts = {}
    for i, key in ipairs(list or {}) do parts[i] = Terrain.BiomeLabel(key) end
    return table.concat(parts, ", ")
end

function addon:PrintHelp()
    self:Print("RGX | Terrain Type Display (Forever)")
    self:Print("  /ttd                - open options")
    self:Print("  /ttd debug          - print what the client reports here")
    self:Print("  /ttd set <biomes>   - bind current subzone/wing (map when no subzone)")
    self:Print("  /ttd setzone <biomes> - bind whole current zone")
    self:Print("  /ttd setmap <biomes> - bind exact current UI map/floor")
    self:Print("  /ttd setinstance <biomes> - bind whole current dungeon/raid")
    self:Print("  /ttd clear          - remove the binding here")
    self:Print("  /ttd preview <biome> - show a biome for 10 seconds (e.g. /ttd preview snowy)")
    self:Print("  Biomes: forest, marsh, wasteland, desert, snowy, mountain, haunted, underground, volcanic, city")
end

function addon:HandleSlash(msg)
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

    if cmd == "preview" then
        local list, bad = Terrain.ParseBiomeList(rest)
        if #list == 0 then
            self:Print("preview needs a biome, e.g. /ttd preview snowy" ..
                (bad and (" (unknown word: " .. bad .. ")") or ""))
            return
        end
        self._previewKey = list[1]
        local now = safeNumber(safeCall(_G.GetTime))
        self._previewExpires = (type(now) == "number" and now or 0) + 10
        self:Refresh()
        self:Print("previewing " .. Terrain.BiomeLabel(list[1]) .. " for 10 seconds")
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
