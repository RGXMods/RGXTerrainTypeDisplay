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
-- every shipped Forever biome addon takes the same route: where you are
-- (GetZoneText / GetSubZoneText / C_Map names) matched against a curated
-- zone -> biome(s) table, subzone winning over zone. This addon does that,
-- plus a user override layer (/ttd set) for anywhere the shipped table is
-- wrong or missing, and a debounced IsSwimming overlay (the one live
-- terrain-state signal the client does expose).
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

local RGX = _G.RGXFramework
if type(RGX) ~= "table" or type(RGX.RequireContract) ~= "function" then
    error("RGXTerrainTypeDisplay requires RGX-Framework 2.17.7 or newer with the RGX contract compatibility handshake. Update RGX-Framework.", 0)
end
RGX:RequireContract("RGXTerrainTypeDisplay", 1, "2.17.7")

--------------------------------------------------------------------------------
-- Terrain data + pure resolution logic (no WoW calls in here: testable offline)
--------------------------------------------------------------------------------

local Terrain = {}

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
-- signals: { preview=key, customSubzone=list, customZone=list,
--            subzone=list, zone=list, keyword=key }
-- Priority: preview > custom subzone > custom zone > shipped subzone >
-- shipped zone > keyword guess. Returns (list, sourceString).
function Terrain.Resolve(signals)
    if type(signals) ~= "table" then return {}, "unknown" end
    if signals.preview and Terrain.BIOMES[signals.preview] then
        return { signals.preview }, "preview"
    end
    if type(signals.customSubzone) == "table" and #signals.customSubzone > 0 then
        return signals.customSubzone, "your /ttd set"
    end
    if type(signals.customZone) == "table" and #signals.customZone > 0 then
        return signals.customZone, "your /ttd setzone"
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
    title   = "RGX | Terrain Type Display",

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
            { section = "Display" },
            { toggle = "enabled",     label = "Enable Addon" },
            { toggle = "showSubzone", label = "Show Zone / Subzone Line" },
            { toggle = "lockFrame",   label = "Lock Frame (no dragging)" },
            { slider = "scale",   label = "Scale",   min = 50,  max = 200, suffix = "%" },
            { slider = "opacity", label = "Opacity", min = 20,  max = 100, suffix = "%" },
            { section = "Bindings" },
            "label '/ttd set biome binds the current subzone. /ttd setzone biome binds the whole zone. Bindings override the shipped table.'",
            "label '/ttd debug prints exactly what the client reports where you stand.'",
        },
    },

    welcome = "loaded - /ttd for options, /ttd set <biome> to bind this spot",

    onInit = function(self)
        self.Terrain = Terrain
        self._customZones = {}
        self._customSaved = nil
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

local function currentNames()
    local zone, mapID = nil, nil
    if type(C_Map) == "table" then
        mapID = safeCall(C_Map.GetBestMapForUnit, "player")
        if mapID and type(C_Map.GetMapInfo) == "function" then
            local info = safeCall(C_Map.GetMapInfo, mapID)
            if type(info) == "table" and type(info.name) == "string" and info.name ~= "" then
                zone = info.name
            end
        end
    end
    if not zone then zone = safeCall(_G.GetZoneText) end
    if type(zone) ~= "string" or zone == "" then zone = nil end

    local subzone = safeCall(_G.GetSubZoneText)
    if type(subzone) ~= "string" or subzone == "" then subzone = nil end
    if subzone == zone then subzone = nil end
    return zone, subzone, mapID
end

local function currentStates()
    local swimming = safeCall(_G.IsSwimming)
    local flying = safeCall(_G.IsFlying)
    return swimming == true, flying == true
end

function addon:GatherSignals()
    local zone, subzone, mapID = currentNames()
    local custom = self._customZones or {}

    local signals = {
        customSubzone = subzone and custom[subzone] or nil,
        customZone    = zone and custom[zone] or nil,
        subzone       = subzone and Terrain.SUBZONES[subzone] or nil,
        zone          = zone and Terrain.ZONES[zone] or nil,
        keyword       = Terrain.ClassifyName(subzone) or Terrain.ClassifyName(zone),
        preview       = self._previewKey,
    }

    local swimming, flying = currentStates()
    -- Debounce the live states: two consecutive identical readings (1s at the
    -- 0.5s poll) before the overlay flips, so wading at a shoreline does not
    -- flicker the display. Competitor Forever addons poll the same way.
    if swimming == self._lastSwimRaw then
        self._stableSwim = swimming
    end
    self._lastSwimRaw = swimming
    if flying == self._lastFlyRaw then
        self._stableFly = flying
    end
    self._lastFlyRaw = flying

    return {
        zone = zone, subzone = subzone, mapID = mapID,
        signals = signals,
        swimming = self._stableSwim == true,
        flying = self._stableFly == true,
    }
end

--------------------------------------------------------------------------------
-- Display frame
--------------------------------------------------------------------------------

function addon:BuildFrame()
    local frame = CreateFrame("Frame", "RGXTerrainTypeDisplayFrame", UIParent)
    frame:SetSize(230, 58)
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

    local bar = frame:CreateTexture(nil, "OVERLAY")
    bar:SetSize(6, 58)
    bar:SetPoint("LEFT", frame, "LEFT", 0, 0)
    bar:SetColorTexture(0.5, 0.5, 0.5)

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    title:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -6)
    title:SetText("RGX | TERRAIN")

    local biomeText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    biomeText:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -2)
    biomeText:SetText("Unknown")

    local placeText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    placeText:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 12, 5)
    placeText:SetText("")
    placeText:SetTextColor(0.75, 0.75, 0.75)

    frame:SetScript("OnDragStart", function(f)
        if self.db and self.db.lockFrame then return end
        f:StartMoving()
    end)
    frame:SetScript("OnDragStop", function(f)
        f:StopMovingOrSizing()
        local point, _, _, x, y = f:GetPoint()
        if type(x) == "number" and type(y) == "number" then
            self.db.frameX = x
            self.db.frameY = y
            self.db.framePoint = point
        end
    end)

    self._frame = frame
    self._bar = bar
    self._biomeText = biomeText
    self._placeText = placeText

    local fx, fy, fp = nil, nil, nil
    if type(self.db) == "table" then
        fx, fy, fp = self.db.frameX, self.db.frameY, self.db.framePoint
    end
    if type(fx) == "number" and type(fy) == "number" then
        frame:SetPoint(fp or "CENTER", UIParent, "CENTER", fx, fy)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, -120)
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
        local now = safeCall(_G.GetTime)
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
    if self._bar and self._bar.SetColorTexture then
        self._bar:SetColorTexture(r, g, b)
    end
    if self._biomeText then
        self._biomeText:SetText(label)
        self._biomeText:SetTextColor(r, g, b)
    end

    if self._placeText then
        local place = gathered.subzone or gathered.zone or ""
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
    self:Print("  /ttd set <biomes>   - bind current subzone (e.g. /ttd set forest, haunted)")
    self:Print("  /ttd setzone <biomes> - bind whole current zone")
    self:Print("  /ttd clear          - remove the subzone binding here")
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
        local g = self._lastReport or self:GatherSignals()
        local function show(v) return v ~= nil and tostring(v) or "<none>" end
        self:Print("debug: zone=" .. show(g.zone) .. " subzone=" .. show(g.subzone) ..
            " mapID=" .. show(g.mapID))
        self:Print("debug: swimming=" .. tostring(g.swimming) .. " flying=" .. tostring(g.flying) ..
            " source=" .. tostring(self._lastSource))
        self:Print("debug: biomes=" .. biomeListText(self._lastList or {}))
        local shipped = (g.subzone and Terrain.SUBZONES[g.subzone]) or (g.zone and Terrain.ZONES[g.zone])
        self:Print("debug: shipped table=" .. biomeListText(shipped))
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
        local now = safeCall(_G.GetTime)
        self._previewExpires = (type(now) == "number" and now or 0) + 10
        self:Refresh()
        self:Print("previewing " .. Terrain.BiomeLabel(list[1]) .. " for 10 seconds")
        return
    end

    if cmd == "set" or cmd == "setzone" then
        local list, bad = Terrain.ParseBiomeList(rest)
        if #list == 0 then
            self:Print("usage: /ttd " .. cmd .. " <biome>[, <biome>...]" ..
                (bad and (" (unknown word: " .. bad .. ")") or ""))
            return
        end
        local zone, subzone = currentNames()
        local place = (cmd == "set") and subzone or zone
        if cmd == "set" and not place then place = zone end
        if not place then
            self:Print("no zone/subzone reported by the client here yet - try again in a moment")
            return
        end
        if type(self._customZones) ~= "table" then self._customZones = {} end
        self._customZones[place] = list
        if type(self.db) == "table" then
            -- Reassign a copy so the db proxy persists the whole table.
            local copy = {}
            for k, v in pairs(self._customZones) do copy[k] = v end
            self.db.customZones = copy
        end
        self:Print("bound " .. biomeListText(list) .. " to " .. place ..
            (cmd == "set" and " (subzone)" or " (zone)"))
        self:Refresh()
        return
    end

    if cmd == "clear" then
        local zone, subzone = currentNames()
        local place = subzone or zone
        if place and type(self._customZones) == "table" and self._customZones[place] then
            self._customZones[place] = nil
            if type(self.db) == "table" then
                local copy = {}
                for k, v in pairs(self._customZones) do copy[k] = v end
                self.db.customZones = copy
            end
            self:Print("removed binding for " .. place)
            self:Refresh()
        else
            self:Print("no binding for " .. tostring(place))
        end
        return
    end

    self:Print("unknown command '" .. cmd .. "' - /ttd help")
end
