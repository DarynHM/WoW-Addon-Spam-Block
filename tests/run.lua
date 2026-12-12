-- Offline tests for the pure logic in Attribution.lua. Run from the repo root: luajit tests/run.lua
local ns = {}
local chunk = assert(loadfile("Attribution.lua"))
chunk("!AddonSpamBlock", ns)
local A = ns.Attribution

local passed, failed = 0, 0
local function eq(name, got, want)
    if got == want then
        passed = passed + 1
    else
        failed = failed + 1
        print(("FAIL %s: got %s, want %s"):format(name, tostring(got), tostring(want)))
    end
end

local function stack(...)
    return table.concat({ ... }, "\n")
end

local SELF = '[string "@Interface/AddOns/!AddonSpamBlock/Chat.lua"]:60: in function \'AddMessage\''
local PRINT_HANDLER = '[string "@Interface/AddOns/Blizzard_SharedXMLBase/Mainline/Dump.lua"]:12: in function <...>'
local C_PRINT = "[C]: in function 'print'"

-- print() from an addon, through Blizzard's print handler
eq("print", A.CallerAddon(stack(SELF, PRINT_HANDLER, C_PRINT,
    '[string "@Interface/AddOns/RoadToSixty/Core.lua"]:147: in function \'Print\'',
    '[string "@Interface/AddOns/RoadToSixty/Core.lua"]:482: in function <...>')), "RoadToSixty")

-- AceConsole running from another addon's Libs folder: the caller below it counts
eq("aceconsole", A.CallerAddon(stack(SELF,
    '[string "@Interface/AddOns/Attune/Libs/AceConsole-3.0/AceConsole-3.0.lua"]:58: in function \'Print\'',
    '[string "@Interface/AddOns/Questie/Modules/QuestieInit.lua"]:10: in function <...>')), "Questie")

-- standalone library folder
eq("lib folder", A.CallerAddon(stack(SELF,
    '[string "@Interface/AddOns/LibDBIcon-1.0/LibDBIcon-1.0.lua"]:5: in function <...>',
    '[string "@Interface/AddOns/NodeSight/NodeSight.lua"]:5: in function <...>')), "NodeSight")

-- embedded ForeverCore library
eq("forevercore", A.CallerAddon(stack(SELF,
    '[string "@Interface/AddOns/SkillUpForever/Libs/ForeverCore/Core.lua"]:5: in function <...>',
    '[string "@Interface/AddOns/SkillUpForever/Core/Core.lua"]:440: in function <...>')), "SkillUpForever")

-- Prat in between: a known chat addon, always skipped
eq("prat event", A.CallerAddon(stack(SELF,
    '[string "@Interface/AddOns/Prat-3.0/addon/addon.lua"]:754: in function <...>',
    '[string "@Interface/AddOns/Blizzard_ChatFrameBase/Mainline/ChatFrame.lua"]:9: in function <...>')), nil)
eq("prat print", A.CallerAddon(stack(SELF,
    '[string "@Interface/AddOns/Prat-3.0/addon/addon.lua"]:754: in function <...>',
    "Interface/AddOns/TomTom/core/core.lua:60: in function 'Print'")), "TomTom")
eq("extra skip set", A.CallerAddon(stack(SELF,
    '[string "@Interface/AddOns/SomeChat/core.lua"]:1: in function <...>',
    '[string "@Interface/AddOns/OpenMap/Core.lua"]:30: in function <...>'), { SomeChat = true }), "OpenMap")

-- an unknown chat addon wrapping AddMessage is passed over by its function name
eq("unknown wrapper", A.CallerAddon(stack(SELF,
    '[string "@Interface/AddOns/FancyChat/Hooks.lua"]:20: in function \'AddMessage\'',
    '[string "@Interface/AddOns/OpenMap/Core.lua"]:30: in function \'Print\'')), "OpenMap")
eq("wrapper backtick form", A.CallerAddon(stack(SELF,
    "Interface/AddOns/FancyChat/Hooks.lua:20: in function `FancyChat_AddMessage'",
    "Interface/AddOns/TomTom/core/core.lua:60: in function <...>")), "TomTom")
eq("wrapper only", A.CallerAddon(stack(SELF,
    '[string "@Interface/AddOns/FancyChat/Hooks.lua"]:20: in function \'AddMessage\'')), nil)

-- Blizzard only, and nothing at all
eq("blizzard", A.CallerAddon(stack(SELF, PRINT_HANDLER, "[C]: ?")), nil)
eq("empty", A.CallerAddon(""), nil)
eq("nil", A.CallerAddon(nil), nil)

-- backslash paths and the bare file format
eq("backslash", A.CallerAddon("Interface\\AddOns\\OpenMap\\Core.lua:30: in function <...>"), "OpenMap")
eq("bracket format", A.CallerAddon("[@Interface/AddOns/Musician/core/Musician.lua]:136: in function 'OnEnable'"),
    "Musician")

-- folder case fixed by canon
local installed = { roadtosixty = "RoadToSixty" }
eq("canon", A.CallerAddon("Interface/AddOns/roadtosixty/Core.lua:1:", nil, function(f)
    return installed[f:lower()] or f
end), "RoadToSixty")

-- typed chat lines and slash commands
eq("user slash", A.UserInitiated(stack(SELF,
    '[string "@Interface/AddOns/RoadToSixty/Core.lua"]:200: in function \'?\'',
    '[string "@Interface/AddOns/Blizzard_ChatFrameBase/Mainline/ChatFrame.lua"]:5000: in function \'ChatEdit_ParseText\'',
    '[string "@Interface/AddOns/Blizzard_ChatFrameBase/Mainline/ChatFrame.lua"]:4800: in function \'ChatEdit_SendText\'')),
    true)
eq("user framexml", A.UserInitiated("Interface/FrameXML/ChatFrame.lua:1: in function 'ChatEdit_SendText'"), true)
eq("timer not user", A.UserInitiated(stack(SELF,
    '[string "@Interface/AddOns/RoadToSixty/Core.lua"]:482: in function <...>', "[C]: ?")), false)
eq("addon function named SendText", A.UserInitiated(
    '[string "@Interface/AddOns/Foo/Foo.lua"]:1: in function \'SendText\''), false)

-- popup look
eq("dialog", A.LooksLikePopup({ strata = "DIALOG" }), true)
eq("fullscreen dialog", A.LooksLikePopup({ strata = "FULLSCREEN_DIALOG" }), true)
eq("special", A.LooksLikePopup({ strata = "MEDIUM", special = true }), true)
eq("news name", A.LooksLikePopup({ strata = "MEDIUM", name = "KeepOrTossNews" }), true)
eq("tracker", A.LooksLikePopup({ strata = "MEDIUM", name = "Questie_BaseFrame" }), false)
eq("anonymous low", A.LooksLikePopup({ strata = "LOW" }), false)

-- owner by name
local folders = { "RoadToSixty", "Road", "KeepOrToss", "SmoothExperienceBar", "Prat-3.0", "OpenMap" }
eq("name rts", A.OwnerByName("RoadToSixtyWhatsNew", folders), "RoadToSixty")
eq("name kot", A.OwnerByName("KeepOrTossNews", folders), "KeepOrToss")
eq("name seb", A.OwnerByName("SmoothExperienceBarWhatsNew", folders), "SmoothExperienceBar")
eq("name dashes", A.OwnerByName("Prat30Frame", folders), "Prat-3.0")
eq("name none", A.OwnerByName("ChatFrame1", folders), nil)
eq("name nil", A.OwnerByName(nil, folders), nil)

-- source locations
eq("source", A.Folder("Interface/AddOns/SmoothExperienceBar/WhatsNew.lua:88"), "SmoothExperienceBar")
eq("source @", A.Folder("@Interface\\AddOns\\NodeSight\\WhatsNew.lua:212"), "NodeSight")

-- secret values: never read
_G.issecretvalue = function(v) return v == "<secret>" end
eq("secret flagged", A.IsSecret("<secret>"), true)
eq("plain not secret", A.IsSecret("hello"), false)
eq("secret stack has no caller", A.CallerAddon("<secret>"), nil)
eq("secret stack not user", A.UserInitiated("<secret>"), false)
_G.issecretvalue = nil
-- without issecretvalue, a plain string still reads as not secret
eq("fallback plain", A.IsSecret("hello"), false)

-- Release packaging: !AddonSpamBlock.toc (fallback) and !AddonSpamBlock_Forever.toc (WowUp Hub's Forever flavour)
-- must stay identical, every listed file must exist, and the version is the packager's token.
do
    local function read(path)
        local f = io.open(path, "rb")
        if not f then return nil end
        local s = f:read("*a"):gsub("\r", "")
        f:close()
        return s
    end
    local base, forever = read("!AddonSpamBlock.toc"), read("!AddonSpamBlock_Forever.toc")
    eq("toc exists", base ~= nil, true)
    eq("forever toc exists", forever ~= nil, true)
    eq("tocs identical", base == forever, true)
    for line in (base or ""):gmatch("[^\n]+") do
        if not line:match("^#") and line:match("%S") then
            local file = line:match("^%s*(.-)%s*$")
            eq("toc file exists: " .. file, read(file) ~= nil, true)
        end
    end
    eq("toc version token", (base or ""):match("\n## Version: @project%-version@\n") ~= nil, true)
end

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
