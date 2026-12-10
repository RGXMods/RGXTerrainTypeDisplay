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

local chunk, err = loadfile("RGXTerrainTypeDisplay.lua")
if not chunk then
    print("FAIL load addon: " .. tostring(err))
    os.exit(1)
end
chunk()

check("contract opts captured", type(capturedOpts) == "table" and capturedOpts.brand == "58be81")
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

stubAddon:HandleSlash("clear")
check("/ttd clear removes binding", stubAddon._customZones["Grassy Subzone"] == nil)

stubAddon:HandleSlash("preview snowy")
check("/ttd preview sets preview key", stubAddon._previewKey == "snowy")

print(string.format("\n%d passed, %d failed", passes, failures))
os.exit(failures > 0 and 1 or 0)
