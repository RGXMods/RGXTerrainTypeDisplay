-- Offline tests for RGXTerrainTypeDisplay detection logic.
-- Run: lua5.1 tests/detect_test.lua   (from the addon root)
-- Stubs the RGX-Framework entry points, loads the addon file, and exercises
-- the pure Terrain module plus the /ttd set binding path. No game client.

local failures, passes = 0, 0
local function check(name, cond)
    if cond then
        passes = passes + 1
        print("PASS " .. name)
    else
        failures = failures + 1
        print("FAIL " .. name)
    end
end

-- --- Stubs -------------------------------------------------------------------
local capturedOpts = nil
local stubAddon = {
    db = {},
    _prints = {},
}
function stubAddon:Print(msg) self._prints[#self._prints + 1] = tostring(msg) end
function stubAddon:Warn(msg) self:Print(msg) end
function stubAddon:Error(msg) self:Print(msg) end
function stubAddon:RegisterEvent() end

_G.RGXFramework = {
    RequireContract = function() return true end,
}

-- Pass a Framework checkout to exercise the same integration tests with the
-- actual shared resolver. The default run covers the shipped fallback.
local frameworkPath = arg and arg[1]
local sharedWorldMap
local sharedLookupCalls = 0
if frameworkPath then
    sharedWorldMap = {}
    function RGXFramework:GetWorldMap() return sharedWorldMap end
    function RGXFramework:GetModule(name)
        assert(name == "worldmap")
        return sharedWorldMap
    end
    for _, file in ipairs({ "forever-biome-areas.lua", "forever-biomes.lua" }) do
        assert(loadfile(frameworkPath .. "/modules/worldmap/" .. file))("RGX-Framework", RGXFramework)
    end
    local lookup = sharedWorldMap.FindForeverBiomes
    function sharedWorldMap:FindForeverBiomes(...)
        sharedLookupCalls = sharedLookupCalls + 1
        return lookup(self, ...)
    end
end
-- RGXAddon is curried in Lua sugar: RGXAddon "Name" { opts } parses as
-- RGXAddon("Name")({ opts }), so the stub returns a function for strings.
_G.RGXAddon = function(name, opts)
    if type(opts) == "table" then
        capturedOpts = opts
        return stubAddon
    end
    return function(o)
        capturedOpts = o
        return stubAddon
    end
end
UIParent = {}
GetTime = function() return 1000 end
IsSwimming = function() return false end
IsFlying = function() return false end
GetZoneText = function() return "Test Zone" end
GetSubZoneText = function() return "Grassy Subzone" end
-- C_Map intentionally nil: name gathering must survive without it.

local namespace = {}
assert(loadfile("data/areas.lua"))("RGXTerrainTypeDisplay", namespace)
local chunk, err = loadfile("RGXTerrainTypeDisplay.lua")
if not chunk then
    print("FAIL load addon: " .. tostring(err))
    os.exit(1)
end
chunk("RGXTerrainTypeDisplay", namespace)

check("contract opts captured", type(capturedOpts) == "table"
    and capturedOpts.brand == "ED6B85"
    and capturedOpts.title == "RGX | Terrain Indicator")
check("Terrain Indicator defaults lock HUD and enable the suite minimap icon",
    type(capturedOpts.minimap) == "table"
    and type(capturedOpts.minimap.tooltip) == "table"
    and capturedOpts.minimap.tooltip.title == "RGX | Terrain Indicator"
    and type(capturedOpts.minimap.tooltip.lines) == "table"
    and #capturedOpts.minimap.tooltip.lines >= 2
    and capturedOpts.minimap.enabledKey == "minimapIconEnabled"
    and capturedOpts.db.minimapIconEnabled == true
    and capturedOpts.db.lockFrame == true and
    capturedOpts.db.showIcons == true and capturedOpts.db.showText == true and
    capturedOpts.db.layout == "Horizontal" and capturedOpts.db.opacity == 90)
local Terrain = stubAddon.Terrain
check("Terrain module attached", type(Terrain) == "table" and type(Terrain.Resolve) == "function")

-- --- Canonicalisation ---------------------------------------------------------
check("grassland -> forest", Terrain.CanonicalBiome("Grassland") == "forest")
check("ICE -> snowy", Terrain.CanonicalBiome("ICE") == "snowy")
check("sand -> desert", Terrain.CanonicalBiome("sand") == "desert")
check("swamp -> marsh", Terrain.CanonicalBiome("swamp") == "marsh")
check("cavern -> underground", Terrain.CanonicalBiome("cavern") == "underground")
check("city stays city", Terrain.CanonicalBiome("city") == "city")
check("bogus -> nil", Terrain.CanonicalBiome("bogus") == nil)
check("empty -> nil", Terrain.CanonicalBiome("  ") == nil)

local list, bad = Terrain.ParseBiomeList("grassland, ice forest")
check("parse list dedupes + order",
    #list == 2 and list[1] == "forest" and list[2] == "snowy" and bad == nil)
local list2, bad2 = Terrain.ParseBiomeList("forest bogusword")
check("parse reports first bad word", #list2 == 1 and bad2 == "bogusword")

-- --- Keyword classification ---------------------------------------------------
check("Molten Shore -> volcanic", Terrain.ClassifyName("Molten Shore") == "volcanic")
check("Frozen Wastes -> snowy", Terrain.ClassifyName("Frozen Wastes") == "snowy")
check("Haunted Moor -> haunted", Terrain.ClassifyName("Haunted Moor") == "haunted")
check("device does not hit ice", Terrain.ClassifyName("device") == nil)
check("Rice Terraces no false hit", Terrain.ClassifyName("Rice Terraces") == nil)
check("nil name -> nil", Terrain.ClassifyName(nil) == nil)

-- --- Shipped tables -----------------------------------------------------------
local zoneCount = 0
for _ in pairs(Terrain.ZONES) do zoneCount = zoneCount + 1 end
check("zone table populated (>80)", zoneCount > 80)

local dun = Terrain.ZONES["Dun Morogh"]
check("Dun Morogh multi-biome incl snowy",
    dun ~= nil and dun[1] == "forest" and dun[3] == "snowy")
check("Winterspring includes snowy",
    Terrain.ZONES["Winterspring"] ~= nil and Terrain.ZONES["Winterspring"][3] == "snowy")
check("Elwynn Forest is forest",
    Terrain.ZONES["Elwynn Forest"] ~= nil and Terrain.ZONES["Elwynn Forest"][1] == "forest")
check("unknown zone absent", Terrain.ZONES["Nowhere Land"] == nil)

-- --- Resolution priority ------------------------------------------------------
local function eqList(a, ...)
    local args = { ... }
    if #a ~= #args then return false end
    for i = 1, #args do if a[i] ~= args[i] then return false end end
    return true
end

local got, src = Terrain.Resolve({ preview = "snowy", customSubzone = { "forest" }, zone = { "marsh" } })
check("preview beats all", eqList(got, "snowy") and src == "preview")

got, src = Terrain.Resolve({ customSubzone = { "haunted" }, subzone = { "city" }, zone = { "forest" } })
check("custom subzone beats shipped", eqList(got, "haunted") and src == "your /ttd set")

got, src = Terrain.Resolve({ customZone = { "desert" }, zone = { "forest" } })
check("custom zone beats shipped zone", eqList(got, "desert") and src == "your /ttd setzone")

got, src = Terrain.Resolve({ subzone = { "city" }, zone = { "forest" } })
check("subzone beats zone", eqList(got, "city") and src == "subzone")

got = Terrain.Resolve({ zone = { "forest", "mountain" } })
check("zone list passthrough", eqList(got, "forest", "mountain"))

got, src = Terrain.Resolve({ keyword = "volcanic" })
check("keyword fallback", eqList(got, "volcanic") and src == "name guess")

got, src = Terrain.Resolve({})
check("empty -> unknown", #got == 0 and src == "unknown")

got, src = Terrain.Resolve(nil)
check("nil signals -> unknown", #got == 0 and src == "unknown")

-- --- /ttd set binding path ------------------------------------------------------
stubAddon._customZones = {}
stubAddon:HandleSlash("set grassland, haunted")
local bound = stubAddon._customZones["Grassy Subzone"]
check("/ttd set binds subzone with aliases resolved",
    bound ~= nil and eqList(bound, "forest", "haunted"))
check("/ttd set persists copy to db",
    type(stubAddon.db.customZones) == "table" and
    stubAddon.db.customZones["Grassy Subzone"] ~= nil)

local gathered = stubAddon:GatherSignals()
local resolved = Terrain.Resolve(gathered.signals)
check("gathered signals resolve custom binding", eqList(resolved, "forest", "haunted"))
check("gathered names from stubs", gathered.zone == "Test Zone" and gathered.subzone == "Grassy Subzone")
if sharedWorldMap then
    check("runtime uses Framework's biome resolver when available", sharedLookupCalls > 0)
end

stubAddon:HandleSlash("clear")
check("/ttd clear removes binding", stubAddon._customZones["Grassy Subzone"] == nil)

local previousSubzone = GetSubZoneText
GetSubZoneText = function() return "Unmapped Frozen Test Room" end
local unmatched = stubAddon:GatherSignals()
got, src = Terrain.Resolve(unmatched.signals)
check("unmatched runtime location does not infer a biome from its name", #got == 0 and src == "unknown")
GetSubZoneText = previousSubzone

stubAddon._prints = {}
stubAddon:HandleSlash("preview snowy")
check("separate preview command is retired in favor of inline sample",
    #stubAddon._prints > 0 and stubAddon._prints[#stubAddon._prints]:find("unknown command", 1, true) ~= nil)

-- --- Instance aliases and nested map/area resolution ---------------------------
check("name normalisation drops The/punctuation",
    Terrain.NormalizeName("  The Temple of Atal'Hakkar ") == "templeofatalhakkar")
local alias = Terrain.LookupPlace("Sunken Temple")
check("GetInstanceInfo Sunken Temple alias",
    alias ~= nil and eqList(alias, "marsh", "haunted", "city"))
alias = Terrain.LookupPlace("Ahn'Qiraj Temple")
check("Ahn'Qiraj Temple alias", alias ~= nil and eqList(alias, "desert", "city"))

local areaIndex = Terrain.BuildAreaNameIndex(function(areaID)
    if areaID == 1584 then return "Blackrock Depths" end
    if areaID == 25 then return "Blackrock Mountain" end
    return nil
end)
local nested, nestedSource, nestedName = Terrain.FindKnownPlace({
    { kind = "instance", name = "Blackrock Depths" },
    { kind = "map", name = "Blackrock Depths" },
    { kind = "parent map", name = "Blackrock Mountain" },
}, areaIndex)
check("known instance beats parent zone",
    nestedSource == "instance" and nestedName == "Blackrock Depths" and
    eqList(nested, "city", "underground", "volcanic"))

areaIndex = Terrain.BuildAreaNameIndex(function(areaID)
    if areaID == 1584 then return "Tiefen" end
    return nil
end)
local localized = Terrain.LookupPlace("Tiefen", areaIndex)
check("localized area-ID name resolves without English table",
    localized ~= nil and eqList(localized, "underground", "volcanic", "city"))

local resolved, resolveSource = Terrain.Resolve({
    customMap = { "snowy" }, customInstance = { "haunted" }, place = { "city" },
})
check("map binding beats instance and shipped place",
    eqList(resolved, "snowy") and resolveSource == "your /ttd setmap")
resolved, resolveSource = Terrain.Resolve({
    customSubzone = { "forest" }, customMap = { "snowy" }, customInstance = { "haunted" },
})
check("named wing binding beats broader map binding",
    eqList(resolved, "forest") and resolveSource == "your /ttd set")
resolved, resolveSource = Terrain.Resolve({
    customInstance = { "haunted" }, place = { "city" },
})
check("instance binding beats shipped place",
    eqList(resolved, "haunted") and resolveSource == "your /ttd setinstance")

local iconPaths = {}
for biome in pairs(Terrain.BIOMES) do
    iconPaths[Terrain.IconPath(biome)] = true
end
local iconPathCount = 0
for _ in pairs(iconPaths) do iconPathCount = iconPathCount + 1 end
check("all 10 biome icons are distinct", iconPathCount == 10)
check("biome icons use Blizzard's in-game zone artwork",
    Terrain.IconPath("forest") == "Interface\\Icons\\Achievement_Zone_ElwynnForest"
    and Terrain.IconPath("desert") == "Interface\\Icons\\Achievement_Zone_Tanaris_01"
    and Terrain.IconPath("marsh") == "Interface\\Icons\\Achievement_Zone_SwampSorrows_01"
    and Terrain.IconPath("underground") == "Interface\\Icons\\Achievement_Dungeon_BlackrockCaverns")
check("unknown icon has a safe fallback",
    Terrain.IconPath(nil) == "Interface\\Icons\\INV_Misc_QuestionMark")
local toc = assert(io.open("RGXTerrainTypeDisplay.toc", "r"))
local tocVersion = toc:read("*a"):match("## Version: ([%d.]+)")
toc:close()
check("changelog ships notes for the current TOC version",
    tocVersion ~= nil and Terrain.CHANGELOG[1] and Terrain.CHANGELOG[1].version == tocVersion
    and #Terrain.CHANGELOG[1].notes > 0)
check("changelog retains the original release notes", (function()
    for _, entry in ipairs(Terrain.CHANGELOG) do
        if entry.version == "1.0.0" then return #entry.notes > 0 end
    end
    return false
end)())

-- --- Terrain-list order and icon size -----------------------------------------
local ordered = Terrain.OrderBiomes({ "volcanic", "city" }, "detection")
check("detection order keeps the layered terrain sequence",
    ordered[1] == "volcanic" and ordered[2] == "city")
ordered = Terrain.OrderBiomes({ "volcanic", "city" }, "name")
check("name order sorts by the displayed biome label",
    ordered[1] == "city" and ordered[2] == "volcanic")
local sized, _, sizedHeight = Terrain.ComputeLayout({ "forest" }, 400, {
    showIcons = true, showText = true, iconSize = 28,
}, function(label) return #label * 7 end)
check("icon size grows the tile and the HUD height",
    sized[1].height == 36 and sizedHeight == 44)

-- --- Compact tile layouts -------------------------------------------------------
local tiles, _, tileHeight = Terrain.ComputeLayout({ "forest", "wasteland" }, 400, {
    showIcons = true, showText = true, layout = "Horizontal",
}, function(label) return #label * 7 end)
check("horizontal default keeps two buff tiles on one row",
    #tiles == 2 and tiles[1].row == 0 and tiles[2].row == 0 and tileHeight == 34)
tiles = Terrain.ComputeLayout({ "forest", "wasteland", "desert" }, 105, {
    showIcons = true, showText = true, layout = "Horizontal",
}, function(label) return #label * 7 end)
check("horizontal wraps tiles within available width",
    tiles[1].row == 0 and tiles[2].row == 1 and tiles[3].row == 2)
tiles = Terrain.ComputeLayout({ "forest", "wasteland", "desert" }, 400, {
    showIcons = true, showText = true, layout = "Vertical",
}, function(label) return #label * 7 end)
check("vertical uses one tile per row",
    tiles[1].row == 0 and tiles[2].row == 1 and tiles[3].row == 2)
tiles = Terrain.ComputeLayout({ "forest" }, 260, {
    showIcons = true, showText = false,
}, function(label) return #label * 7 end)
check("icons-only tile is compact 26px", tiles[1].width == 26 and tiles[1].showText == false)
tiles = Terrain.ComputeLayout({ "forest" }, 260, {
    showIcons = false, showText = true,
}, function(label) return #label * 7 end)
check("text-only tile retains measured full biome name width",
    tiles[1].width > 26 and tiles[1].showIcons == false)
tiles = Terrain.ComputeLayout({ "forest" }, 260, {
    showIcons = false, showText = false,
})
check("display cannot collapse into an invisible no-icon/no-text tile",
    tiles[1].showIcons == true)
tiles = Terrain.ComputeLayout({}, 260, {})
check("unknown terrain produces zero active tiles", #tiles == 0)

-- --- Window hugs its tiles -----------------------------------------------------
check("fit width hugs a narrow two-tile row",
    Terrain.FitWidth(150, 40) == 150)
check("fit width never drops below the unlock caption floor",
    Terrain.FitWidth(120, 168) == 168)
check("fit width ignores a stale wide canvas",
    Terrain.FitWidth(180, 40) < 260)
check("corner resize scales the whole HUD",
    Terrain.ScaleFromResize(1, 200, 300) == 1.5)
check("corner resize clamps to the supported scale range",
    Terrain.ScaleFromResize(1, 200, 10) == 0.5
    and Terrain.ScaleFromResize(1, 200, 2000) == 2.0)
tiles, requiredWidth = Terrain.ComputeLayout({ "forest", "wasteland" }, 880, {
    showIcons = true, showText = true, layout = "Horizontal",
}, function(label) return #label * 7 end)
check("saved 880px wrap width does not leave an empty strip",
    Terrain.FitWidth(requiredWidth, 40) == requiredWidth and requiredWidth < 880)

-- --- Options preview never invents a live biome ---------------------------------
local preview, previewKind = Terrain.PreviewBiomes({ "wasteland", "desert" })
check("preview shows the detected terrain",
    previewKind == "live" and #preview == 2
    and preview[1] == "wasteland" and preview[2] == "desert")
preview, previewKind = Terrain.PreviewBiomes({})
check("preview labels a sample when nothing is detected",
    previewKind == "sample" and #preview == 2
    and preview[1] == "forest" and preview[2] == "wasteland")
preview, previewKind = Terrain.PreviewBiomes(nil)
check("preview falls back safely without detection data",
    previewKind == "sample" and #preview == 2)

-- --- Full nested runtime collector ---------------------------------------------
GetRealZoneText = function() return "Blackrock Mountain" end
GetZoneText = function() return "Blackrock Mountain" end
GetSubZoneText = function() return "" end
GetMinimapZoneText = function() return "Blackrock Depths" end
IsInInstance = function() return true, "party" end
GetInstanceInfo = function()
    return "Blackrock Depths", "party", 1, "5 Player", 5, 0, false, 230, 5
end
C_Map = {
    GetBestMapForUnit = function() return 1234 end,
    GetMapInfo = function(id)
        if id == 1234 then
            return { mapID = 1234, name = "Blackrock Depths", mapType = 4, parentMapID = 100 }
        elseif id == 100 then
            return { mapID = 100, name = "Blackrock Mountain", mapType = 3, parentMapID = 0 }
        end
        return nil
    end,
    GetAreaInfo = function(id)
        if id == 1584 then return "Blackrock Depths" end
        if id == 25 then return "Blackrock Mountain" end
        return nil
    end,
}
stubAddon._customZones = {}
stubAddon._areaNameIndex = nil
local runtime = stubAddon:GatherSignals()
local runtimeList = Terrain.Resolve(runtime.signals)
check("runtime keeps instanceID and uiMapID distinct",
    runtime.instanceID == 230 and runtime.mapID == 1234)
check("runtime map chain includes dungeon and parent",
    #runtime.mapChain == 2 and runtime.mapChain[2].name == "Blackrock Mountain")
check("runtime nested instance resolves with DB2 volcanic data",
    runtime.placeName == "Blackrock Depths" and
    eqList(runtimeList, "city", "underground", "volcanic"))
GetMinimapZoneText = function() return "Blackrock Mountain" end
local parentNamed = stubAddon:GatherSignals()
local parentNamedList = Terrain.Resolve(parentNamed.signals)
check("minimap repeating parent zone cannot override instance",
    parentNamed.placeName == "Blackrock Depths" and
    eqList(parentNamedList, "city", "underground", "volcanic"))
GetMinimapZoneText = function() return "Blackrock Depths" end

stubAddon:HandleSlash("setmap snowy")
check("/ttd setmap binds exact uiMapID",
    stubAddon._customZones["map:1234"] ~= nil and
    eqList(stubAddon._customZones["map:1234"], "snowy"))
stubAddon:HandleSlash("setinstance haunted")
check("/ttd setinstance binds GetInstanceInfo ID",
    stubAddon._customZones["instance:230"] ~= nil and
    eqList(stubAddon._customZones["instance:230"], "haunted"))

-- --- Default anchor and changing icon widgets ----------------------------------
local function widget()
    local w = { points = {}, scripts = {} }
    setmetatable(w, { __index = function(self, key)
        if key == "_biome" or key == "_source" or key == "_measureText" or key == "_tilePool" then return nil end
        if key == "SetPoint" then
            return function(self, ...)
                self.points[#self.points + 1] = { ... }
            end
        elseif key == "GetPoint" then
            return function(self)
                local p = self.points[#self.points] or {}
                return p[1], p[2], p[3], p[4], p[5]
            end
        elseif key == "CreateFontString" or key == "CreateTexture" then
            return function() return widget() end
        elseif key == "SetScript" then
            return function(self, name, fn) self.scripts[name] = fn end
        elseif key == "SetTexture" then
            return function(self, path) self.texturePath = path end
        elseif key == "Show" then
            return function(self) self._shown = true end
        elseif key == "Hide" then
            return function(self) self._shown = false end
        elseif key == "SetShown" then
            return function(self, shown) self._shown = shown and true or false end
        elseif key == "SetSize" then
            return function(self, w, h) self._sizeW, self._sizeH = w, h end
        elseif key == "SetHeight" then
            return function(self, h) self._sizeH = h end
        elseif key == "SetWidth" then
            return function(self, w) self._sizeW = w end
        elseif key == "GetWidth" then
            return function(self) return self._sizeW end
        elseif key == "GetHeight" then
            return function(self) return self._sizeH end
        elseif key == "GetFrameLevel" then
            return function() return 1 end
        elseif key == "SetScale" then
            return function(self, scale) self._scale = scale end
        elseif key == "GetScale" or key == "GetEffectiveScale" then
            return function(self) return rawget(self, "_scale") or 1 end
        elseif key == "GetLeft" then
            return function() return 400 end
        elseif key == "GetTop" then
            return function() return 720 end
        elseif key == "GetCenter" then
            return function() return 500, 400 end
        end
        return function() end
    end })
    return w
end
CreateFrame = function() return widget() end
stubAddon.db = {}
stubAddon:BuildFrame()
local defaultPoint = stubAddon._frame.points[1]
check("fresh frame defaults to top middle",
    defaultPoint[1] == "TOP" and defaultPoint[2] == UIParent and
    defaultPoint[3] == "TOP" and defaultPoint[4] == 0 and defaultPoint[5] == -24)

stubAddon.db = { framePoint = "CENTER", frameX = 15, frameY = -30 }
stubAddon:BuildFrame()
local savedPoint = stubAddon._frame.points[1]
check("saved frame position beats top-middle default",
    savedPoint[1] == "CENTER" and savedPoint[4] == 15 and savedPoint[5] == -30)
stubAddon:ResetDisplayDefaults()
local resetPoint = stubAddon._frame.points[#stubAddon._frame.points]
check("reset restores the default top-center anchor",
    resetPoint[1] == "TOP" and resetPoint[3] == "TOP" and
    resetPoint[4] == 0 and resetPoint[5] == -24 and stubAddon.db.lockFrame == true)

stubAddon.db = { framePoint = "CENTER", frameX = 15, frameY = -30, scale = 140,
    lockFrame = true, layout = "Vertical", iconSize = 24, showWelcomeMessage = false }
stubAddon:ApplyDisplayPreset({ style = { showText = false } })
check("a display preset replaces the previous style, including false values",
    stubAddon.db.showIcons and stubAddon.db.showText == false
    and stubAddon.db.layout == "Horizontal" and stubAddon.db.iconSize == 18)
check("a display preset preserves position, scale, lock and welcome settings",
    stubAddon.db.framePoint == "CENTER" and stubAddon.db.frameX == 15
    and stubAddon.db.frameY == -30 and stubAddon.db.scale == 140
    and stubAddon.db.lockFrame and stubAddon.db.showWelcomeMessage == false)

stubAddon.db = {}
stubAddon:ApplyDbToFrame()
check("locked HUD hides title and resize handle",
    stubAddon._frame._resizeHandle._shown == false and stubAddon._frame._dragText._shown == false)
stubAddon.db.lockFrame = false
stubAddon:ApplyDbToFrame()
check("unlocked HUD exposes title and resize handle",
    stubAddon._frame._resizeHandle._shown == true and stubAddon._frame._dragText._shown == true)

stubAddon.db = { debugMode = true, debugScopes = { detection = false } }
stubAddon:EnsureDebugDefaults()
local printCount = #stubAddon._prints
stubAddon:DebugLog("detection", "filtered")
check("deselected debug scope stays silent", #stubAddon._prints == printCount)
stubAddon:DebugLog("core", "visible")
check("selected debug scope writes to chat",
    #stubAddon._prints == printCount + 1
    and stubAddon._prints[#stubAddon._prints]:find("visible", 1, true) ~= nil)
stubAddon.db.debugMode = false
stubAddon:DebugLog("core", "muted")
check("master debug switch gates every scope", #stubAddon._prints == printCount + 1)

stubAddon.db = {
    enabled = true, lockFrame = true, showIcons = true, showText = true,
    layout = "Horizontal", scale = 100, opacity = 90,
    biomeColors = true, showBackground = true, showBorders = true,
    frameWidth = 500, frameHeight = 34,
}
stubAddon._customZones = {}
stubAddon._areaNameIndex = nil
stubAddon:BuildFrame()
stubAddon:Refresh()
check("HUD shows three changing biome tiles for nested instance",
    stubAddon._frame._tilePool[1]._biome == "city" and
    stubAddon._frame._tilePool[2]._biome == "underground" and
    stubAddon._frame._tilePool[3]._biome == "volcanic" and
    stubAddon._frame._tilePool[4] == nil)
check("HUD icon textures match resolved biomes",
    stubAddon._frame._tilePool[1]._icon.texturePath == Terrain.IconPath("city") and
    stubAddon._frame._tilePool[2]._icon.texturePath == Terrain.IconPath("underground") and
    stubAddon._frame._tilePool[3]._icon.texturePath == Terrain.IconPath("volcanic"))
stubAddon.db.frameHeight = 240
stubAddon:Refresh()
check("frame height follows content rows, ignoring stale saved height",
    stubAddon._frame._sizeH == 34)
local lockedW, lockedH = stubAddon._frame._sizeW, stubAddon._frame._sizeH
local lockedTileY = stubAddon._frame._tilePool[1].points[#stubAddon._frame._tilePool[1].points][5]
stubAddon.db.lockFrame = false
stubAddon:Refresh()
check("unlocking never moves or resizes the HUD",
    stubAddon._frame._sizeW == lockedW and stubAddon._frame._sizeH == lockedH
    and stubAddon._frame._tilePool[1].points[#stubAddon._frame._tilePool[1].points][5] == lockedTileY)

local hud = stubAddon._frame
local handle = hud._resizeHandle
local cursorX, cursorY = 400 + lockedW, 720 - lockedH
GetCursorPosition = function() return cursorX, cursorY end
IsMouseButtonDown = function() return true end
UIParent = widget()
handle.scripts.OnMouseDown(handle, "LeftButton")
cursorX, cursorY = cursorX + lockedW / 2, cursorY - lockedH / 2
handle.scripts.OnUpdate(handle)
stubAddon:Refresh()
check("corner mouse movement scales the tiles live through a poll refresh",
    hud:GetScale() == 1.5 and hud:GetWidth() == lockedW and hud:GetHeight() == lockedH)
check("corner scale keeps the original screen-space top-left",
    stubAddon.db.framePoint == "TOPLEFT" and
    math.abs(stubAddon.db.frameX * hud:GetEffectiveScale() + 100) < 0.01 and
    stubAddon.db.frameY == 0)
cursorX, cursorY = cursorX - lockedW * 0.75, cursorY + lockedH * 0.75
handle.scripts.OnMouseUp(handle, "LeftButton")
check("release applies the final cursor position and stops drag updates",
    stubAddon.db.scale == 75 and hud:GetScale() == 0.75 and not handle.scripts.OnUpdate)
stubAddon.db.lockFrame = true
stubAddon:Refresh()
handle.scripts.OnMouseDown(handle, "LeftButton")
check("relocking preserves the last scale and disables drag input",
    hud:GetScale() == 0.75 and not handle.scripts.OnUpdate)

local altDown, ctrlDown = false, false
IsAltKeyDown = function() return altDown end
IsControlKeyDown = function() return ctrlDown end
local dragStarts = 0
hud.StartMoving = function() dragStarts = dragStarts + 1 end
local tile = hud._tilePool[1]
tile.scripts.OnDragStart()
check("ordinary drag cannot move a locked HUD", dragStarts == 0)
ctrlDown = true
tile.scripts.OnDragStart()
tile.scripts.OnDragStop()
check("Ctrl-left-drag can move the HUD from a tile while locked", dragStarts == 1)

local handleSlash = stubAddon.HandleSlash
local opened
stubAddon.HandleSlash = function(_, message) opened = message end
altDown = true
tile.scripts.OnClick(tile, "LeftButton")
check("Alt-left-click on a tile uses the normal options entry point", opened == "")
stubAddon.HandleSlash = handleSlash

local sampleBanner = widget()
sampleBanner._sizeW = 360
sampleBanner._sizeH = 100
sampleBanner.preview = widget()
stubAddon._sampleFrame = sampleBanner
stubAddon._sampleCard = nil
stubAddon._sampleFlows = nil
stubAddon:RefreshSample(true)
local sampleWidthFull = sampleBanner.preview._sizeW
check("preview renders the detected Blackrock biomes",
    sampleBanner.preview._sizeH == 64 and sampleBanner._sizeH == 100)
stubAddon.db.showText = false
stubAddon:RefreshSample(true)
check("preview canvas shrinks dynamically for icons-only style",
    sampleBanner.preview._sizeW < sampleWidthFull
    and sampleBanner.preview._sizeH == 34 and sampleBanner._sizeH == 100)
stubAddon.db.showText = true
stubAddon.db.layout = "Vertical"
stubAddon:RefreshSample(true)
check("vertical tiles fit while the banner holds the tabs at the same height",
    sampleBanner._sizeH == 100 and sampleBanner.preview._sizeH == 94
    and math.abs(sampleBanner.preview:GetScale() * 94 - 64) < 0.01)
stubAddon.db.scale = 200
stubAddon:RefreshSample(true)
check("overall HUD scale does not resize the preview",
    sampleBanner._sizeH == 100 and sampleBanner.preview._sizeH == 94
    and sampleBanner.preview._sizeW <= 190)
stubAddon.db.scale = 100
check("preview scale cap keeps tiles inside the banner",
    Terrain.FitPreviewScale(2, 178, 332) < 2
    and Terrain.FitPreviewScale(1, 178, 332) == 1
    and Terrain.FitPreviewScale(2, 100, 332) == 2)

-- --- Environment conditions (night / day / water) ---------------------------
check("condition labels and icons resolve",
    Terrain.BiomeLabel("night") == "Night"
    and Terrain.BiomeLabel("water") == "Water"
    and Terrain.IconPath("water"):find("Ability_Druid_AquaticForm", 1, true) ~= nil)

local conditionList = Terrain.EnvironmentConditions({ night = true, water = true }, {})
check("active conditions keep CONDITIONS order",
    #conditionList == 2 and conditionList[1] == "night" and conditionList[2] == "water")
check("environment master switch hides every condition",
    #Terrain.EnvironmentConditions({ night = true }, { showEnvironment = false }) == 0)
check("a disabled condition is skipped",
    #Terrain.EnvironmentConditions({ night = true }, { envNight = false }) == 0)

local previousCalendar, previousSwimming = C_DateAndTime, IsSwimming
C_DateAndTime = { IsDayTime = function() return true end }
IsSwimming = function() return false end
local detected = Terrain.DetectEnvironment()
check("fallback detection reads day and dry land", detected.day == true and detected.night == nil
    and detected.water == nil)
C_DateAndTime.IsDayTime = function() return false end
IsSwimming = function() return true end
detected = Terrain.DetectEnvironment()
check("fallback detection reads night and water", detected.night == true and detected.day == nil
    and detected.water == true)
C_DateAndTime, IsSwimming = previousCalendar, previousSwimming

local conditionPlacements = Terrain.ComputeLayout({ "forest", "night", "water" }, 320,
    { showIcons = true, showText = true, iconSize = 18, textSize = 11 })
check("condition tiles share the biome tile layout",
    #conditionPlacements == 3 and conditionPlacements[2].biome == "night"
    and conditionPlacements[3].biome == "water")

GetRealZoneText = function() return "Nowhere Land" end
GetZoneText = function() return "Nowhere Land" end
GetSubZoneText = function() return "" end
GetMinimapZoneText = function() return "Nowhere Land" end
IsInInstance = function() return false end
C_Map.GetMapInfo = function(id) return { mapID = id, name = "Nowhere Land", mapType = 3, parentMapID = 0 } end
C_Map.GetAreaInfo = function() return nil end
stubAddon._areaNameIndex = nil
stubAddon:Refresh()
check("unknown terrain hides the HUD instead of reporting a false biome",
    stubAddon._frame._shown == false)

print(string.format("\n%d passed, %d failed", passes, failures))
os.exit(failures > 0 and 1 or 0)
