-- Loads the whole addon against stubbed WoW globals and runs the chat and popup paths once.
-- Run from the repo root: luajit tests/smoke.lua
local passed, failed = 0, 0
local function eq(name, got, want)
    if got == want then
        passed = passed + 1
    else
        failed = failed + 1
        print(("FAIL %s: got %s, want %s"):format(name, tostring(got), tostring(want)))
    end
end

-- A frame stub: every unknown method is a no-op, with scripts, events, shown state and children kept.
local frames = {}
local function NewFrame(kind, name, parent)
    local f = { _scripts = {}, _events = {}, _shown = true, _children = {}, _name = name, _parent = parent,
        _strata = "MEDIUM" }
    local fields = { Text = true, text = true, Low = true, High = true, GetSourceLocation = true }
    setmetatable(f, { __index = function(_, k)
        if fields[k] or not k:find("^%u") then return nil end
        return function() end
    end })
    function f:SetScript(s, fn) self._scripts[s] = fn end
    function f:GetScript(s) return self._scripts[s] end
    function f:HookScript(s, fn)
        local old = self._scripts[s]
        self._scripts[s] = function(...) if old then old(...) end fn(...) end
    end
    function f:RegisterEvent(e) self._events[e] = true end
    function f:IsEventRegistered(e) return self._events[e] or false end
    function f:Show() self._shown = true local s = self._scripts.OnShow if s then s(self) end end
    function f:Hide() self._shown = false end
    function f:IsShown() return self._shown end
    function f:SetShown(v) if v then self:Show() else self:Hide() end end
    function f:GetName() return self._name end
    function f:GetParent() return self._parent end
    function f:SetParent(p) self._parent = p end
    function f:GetChildren() return unpack(self._children) end
    function f:GetFrameStrata() return self._strata end
    function f:SetFrameStrata(s) self._strata = s end
    function f:IsProtected() return false end
    function f:IsForbidden() return false end
    function f:GetText() return self._text or "" end
    function f:SetText(t) self._text = t end
    function f:GetChecked() return self._checked end
    function f:SetChecked(v) self._checked = v end
    function f:CreateFontString() return NewFrame("FontString") end
    function f:CreateTexture() return NewFrame("Texture") end
    function f:GetFontString() return NewFrame("FontString") end
    function f:GetStringWidth() return 50 end
    function f:GetStringHeight() return 12 end
    function f:IsVisible() return self._shown end
    function f:IsMouseOver() return self._mouse or false end
    function f:GetSize() if self == UIParent then return 1920, 1080 end return 400, 300 end
    function f:GetFrameLevel() return self._level or 1 end
    function f:GetEffectiveAlpha() return 1 end
    if parent and parent._children then table.insert(parent._children, f) end
    if name then _G[name] = f end
    frames[#frames + 1] = f
    return f
end

local now = 100
local timers = {}
local currentStack = ""
local printed = {}

UIParent = NewFrame("Frame", "UIParent")
WorldFrame = NewFrame("Frame", "WorldFrame")
_G.CreateFrame = function(kind, name, parent) return NewFrame(kind, name, parent) end
hooksecurefunc = function(a, b, c)
    local t, name, fn = _G, a, b
    if type(a) == "table" then t, name, fn = a, b, c end
    local orig = t[name]
    t[name] = function(...)
        local r = { orig(...) }
        fn(...)
        return unpack(r)
    end
end
debugstack = function() return currentStack end
GetTime = function() return now end
time = os.time
date = os.date
C_Timer = { After = function(d, fn) timers[#timers + 1] = { at = now + d, fn = fn } end }
geterrorhandler = function() return function(e) error(e) end end
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
tinsert = table.insert
SlashCmdList = {}
NUM_CHAT_WINDOWS = 2
UISpecialFrames = {}
local installed = { "!AddonSpamBlock", "RoadToSixty", "SmoothExperienceBar", "Prat-3.0", "Blizzard_ChatFrame" }
C_AddOns = {
    GetNumAddOns = function() return #installed end,
    GetAddOnInfo = function(i) return installed[i], installed[i] end,
    IsAddOnLoaded = function() return true end,
}
for i = 1, NUM_CHAT_WINDOWS do
    local cf = NewFrame("ScrollingMessageFrame", "ChatFrame" .. i, UIParent)
    cf.AddMessage = function(self, text) printed[#printed + 1] = text end
end
DEFAULT_CHAT_FRAME = ChatFrame1
StaticPopup_Show = function() end
StaticPopup_Hide = function(which) _G.hiddenPopup = which end
StaticPopup_FindVisible = function() return true end

local function RunTimers()
    local due = timers
    timers = {}
    for _, t in ipairs(due) do
        if t.at <= now then t.fn() else timers[#timers + 1] = t end
    end
end

local function Fire(event, ...)
    for _, f in ipairs(frames) do
        if f._events[event] and f._scripts.OnEvent then f._scripts.OnEvent(f, event, ...) end
    end
end

local function Tick()
    for _, f in ipairs(frames) do
        if f._shown and f._scripts.OnUpdate then f._scripts.OnUpdate(f, 1) end
    end
end

local ns = {}
for _, file in ipairs({ "Attribution.lua", "Core.lua", "Chat.lua", "Popups.lua", "Options.lua" }) do
    assert(loadfile(file))("!AddonSpamBlock", ns)
end

local function From(folder)
    return ('[string "@Interface/AddOns/!AddonSpamBlock/Chat.lua"]:1: in function <x>\n'
        .. '[string "@Interface/AddOns/%s/Core.lua"]:147: in function <y>'):format(folder)
end

-- Printed while addons load, before the settings exist: queued, then kept (no rule yet).
currentStack = From("RoadToSixty")
ChatFrame1:AddMessage("early line")
eq("queued", #printed, 0)
AddonSpamBlockDB = { addons = { RoadToSixty = { chat = "login", popups = true } } }
Fire("ADDON_LOADED", "!AddonSpamBlock")
eq("early line blocked after load", #printed, 0)
eq("logged", #ns.db.log, 1)

Fire("PLAYER_LOGIN")
Fire("PLAYER_ENTERING_WORLD", true, false)
RunTimers()

currentStack = From("RoadToSixty")
ChatFrame1:AddMessage("Recording your journey")
eq("blocked in window", #printed, 0)

currentStack = From("SmoothExperienceBar")
ChatFrame1:AddMessage("other addon")
eq("other addon passes", printed[#printed], "other addon")

currentStack = '[string "@Interface/AddOns/Blizzard_ChatFrame/ChatFrame.lua"]:1: in function <z>'
ChatFrame1:AddMessage("whisper")
eq("blizzard passes", printed[#printed], "whisper")

currentStack = From("RoadToSixty") ..
    '\n[string "@Interface/AddOns/Blizzard_ChatFrame/ChatFrame.lua"]:1: in function \'ChatEdit_ParseText\''
ChatFrame1:AddMessage("/rts reply")
eq("typed command passes", printed[#printed], "/rts reply")
eq("grace set", ns.InGrace(), true)
now = now + 5

-- Prat wrapping after us: re-wrap puts us outside, and a line is checked once.
local inner = ChatFrame1.AddMessage
local pratCalls = 0
ChatFrame1.AddMessage = function(self, ...) pratCalls = pratCalls + 1 return inner(self, ...) end
ns.WrapChatFrames()
currentStack = From("RoadToSixty")
ChatFrame1:AddMessage("after prat")
eq("blocked outside prat", pratCalls, 0)
currentStack = From("SmoothExperienceBar")
local seen = ns.session.seen.SmoothExperienceBar.lines
ChatFrame1:AddMessage("through prat")
eq("passes through prat", pratCalls, 1)
eq("counted once", ns.session.seen.SmoothExperienceBar.lines, seen + 1)

-- Popups: a DIALOG window from RoadToSixty is hidden, one from SmoothExperienceBar is not.
local rts = NewFrame("Frame", "RoadToSixtyWhatsNew", UIParent)
rts._strata = "DIALOG"
local seb = NewFrame("Frame", "SmoothExperienceBarWhatsNew", UIParent)
seb._strata = "DIALOG"
Tick()
eq("rts window hidden", rts:IsShown(), false)
eq("seb window kept", seb:IsShown(), true)
rts:Show()
eq("hidden again on show", rts:IsShown(), false)

-- A tracker-like window of a blocked addon stays.
local tracker = NewFrame("Frame", "RoadToSixtyTracker", UIParent)
tracker._strata = "LOW"
Tick()
eq("tracker kept", tracker:IsShown(), true)

-- StaticPopup from a blocked addon
currentStack = From("RoadToSixty")
StaticPopup_Show("RTS_THING")
eq("static popup hidden", _G.hiddenPopup, "RTS_THING")

-- Window closes: login-only chat passes again; shown windows stay.
now = now + 120
RunTimers()
eq("window closed", ns.loginOpen, false)
currentStack = From("RoadToSixty")
ChatFrame1:AddMessage("later line")
eq("passes after window", printed[#printed], "later line")
rts:Show()
eq("window opens after login", rts:IsShown(), true)

-- Always mode
ns.SetRule("RoadToSixty", "chat", "always")
local count = #printed
ChatFrame1:AddMessage("always line")
eq("always blocks", #printed, count)

-- The window picker: hover the topmost window, click to hide it at every login, Remove undoes it.
InCombatLockdown = function() return false end
local news = NewFrame("Frame", "SomeAddonNews", UIParent)
news._strata, news._mouse = "DIALOG", true
local under = NewFrame("Frame", "SomeAddonMain", UIParent)
under._strata, under._mouse = "MEDIUM", true
ns.StartPicker()
local catcher = AddonSpamBlockPicker
eq("picker shown", catcher:IsShown(), true)
catcher._scripts.OnUpdate(catcher, 1)
catcher._scripts.OnMouseDown(catcher, "LeftButton")
eq("picked topmost", ns.db.frames.SomeAddonNews, "hide")
eq("not the one below", ns.db.frames.SomeAddonMain, nil)
eq("picked window hidden", news:IsShown(), false)
eq("picker closed", catcher:IsShown(), false)
ns.StartPicker()
catcher._scripts.OnMouseDown(catcher, "RightButton")
eq("right-click cancels", catcher:IsShown(), false)

-- Secret values: a secret line passes untouched even from a blocked addon (it can't be inspected), and a secret
-- call stack names no addon.
issecretvalue = function(v) return v == "<secret>" end
ns.SetRule("RoadToSixty", "chat", "always")
currentStack = From("RoadToSixty")
ChatFrame1:AddMessage("<secret>")
eq("secret line passes", printed[#printed], "<secret>")
currentStack = "<secret>"
ChatFrame1:AddMessage("plain line, secret stack")
eq("secret stack passes", printed[#printed], "plain line, secret stack")
issecretvalue = nil

-- Options panel builds and refreshes
ns.OpenOptions()
SlashCmdList.ADDONSPAMBLOCK("test")
SlashCmdList.ADDONSPAMBLOCK("log 3")

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
