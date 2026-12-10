-- Settings, the login window, the log and slash commands.
--
-- The login window runs from this addon's load (it loads first: the leading "!" in its folder name) until
-- AddonSpamBlockDB.window seconds after the first PLAYER_ENTERING_WORLD. Chat set to "login" and every popup rule
-- apply only inside it; chat set to "always" applies all session.
--
-- AddonSpamBlockDB (per account):
--   addons[folder] = { chat = "off"|"login"|"always", popups = bool }   only addons with a rule
--   window         = seconds after entering the world
--   onReload       = whether a /reload opens the window too
--   summary        = whether to print what was hidden when the window closes
--   pipeline       = set of folders passed over when finding who printed (chat addons that wrap every line)
--   frames[name]   = "hide" (always hide at login) or "allow" (never hide)
--   log            = the last LOG_MAX hidden lines and windows, newest last: { t, addon, kind, text }

local ADDON, ns = ...
local A = ns.Attribution
A.SELF = ADDON

local LOG_MAX = 100
local GRACE = 2.5 -- seconds that a click or typed command keeps blocking off
local PREFIX = "|cff66bbffAddon Spam Block|r: "

ns.DEFAULTS = {
    window = 60,
    onReload = true,
    summary = false,
}

ns.loginOpen = true
ns.session = { seen = {}, hidLines = 0, hidWindows = 0 }

-- text without colour codes, textures and link markup, for showing a hidden line as plain words.
function ns.Plain(text)
    text = tostring(text or "")
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|H.-|h(.-)|h", "%1")
    return text
end

-- Runs fn(...) with blocking off (our own lines, lines shown again from the log). An error is reported, never left
-- with blocking switched off.
function ns.Bypassed(fn, ...)
    ns.bypass = true
    local ok, err = pcall(fn, ...)
    ns.bypass = false
    if not ok then geterrorhandler()(err) end
end

function ns.Print(msg)
    ns.Bypassed(DEFAULT_CHAT_FRAME.AddMessage, DEFAULT_CHAT_FRAME, PREFIX .. msg)
end

--------------------------------------------------------------------------------
-- Installed addons
--------------------------------------------------------------------------------

local GetNum = (C_AddOns and C_AddOns.GetNumAddOns) or rawget(_G, "GetNumAddOns")
local GetInfo = (C_AddOns and C_AddOns.GetAddOnInfo) or rawget(_G, "GetAddOnInfo")
local IsLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or rawget(_G, "IsAddOnLoaded")

local addonList, canonMap

-- Every installed addon but Blizzard's and this one: { name, title, loaded }, sorted by name.
function ns.Addons()
    if addonList then
        for _, a in ipairs(addonList) do a.loaded = IsLoaded and IsLoaded(a.name) and true or false end
        return addonList
    end
    addonList, canonMap = {}, {}
    for i = 1, (GetNum and GetNum() or 0) do
        local name, title = GetInfo(i)
        if name then
            canonMap[name:lower()] = name
            if name ~= ADDON and not A.IsBlizzard(name) then
                addonList[#addonList + 1] = { name = name, title = title or name }
            end
        end
    end
    table.sort(addonList, function(a, b) return a.name:lower() < b.name:lower() end)
    return ns.Addons()
end

local folderNames
function ns.AddonNames()
    if not folderNames then
        folderNames = {}
        for _, a in ipairs(ns.Addons()) do folderNames[#folderNames + 1] = a.name end
    end
    return folderNames
end

-- The installed folder's exact name for a path's folder, which may be in another case.
function ns.Canon(folder)
    if not canonMap then ns.Addons() end
    return canonMap[folder:lower()] or folder
end

-- The addon behind a stack, and whether the player typed the command that led to it.
function ns.Caller(stack)
    local skip = ns.db and ns.db.pipeline
    return A.CallerAddon(stack, skip, ns.Canon), A.UserInitiated(stack)
end

--------------------------------------------------------------------------------
-- Rules
--------------------------------------------------------------------------------

function ns.Rule(folder)
    return ns.db and folder and ns.db.addons[folder]
end

-- Sets one field of an addon's rule; drops the rule when nothing is blocked any more.
function ns.SetRule(folder, field, value)
    local addons = ns.db.addons
    local rule = addons[folder] or { chat = "off", popups = false }
    rule[field] = value
    if rule.chat == "off" and not rule.popups then
        addons[folder] = nil
    else
        addons[folder] = rule
    end
end

function ns.Grace()
    ns.graceUntil = GetTime() + GRACE
end

function ns.InGrace()
    return ns.graceUntil ~= nil and GetTime() < ns.graceUntil
end

function ns.ShouldBlockChat(folder)
    local rule = ns.Rule(folder)
    if not rule or rule.chat == "off" or ns.InGrace() then return false end
    return rule.chat == "always" or ns.loginOpen
end

function ns.ShouldBlockPopups(folder)
    local rule = ns.Rule(folder)
    return (rule and rule.popups and ns.loginOpen and not ns.InGrace()) and true or false
end

-- Whether any rule needs chat lines looked at right now (outside the login window only "always" rules do).
function ns.ChatWatched()
    if ns.loginOpen or not ns.db then return true end
    for _, rule in pairs(ns.db.addons) do
        if rule.chat == "always" then return true end
    end
    return false
end

--------------------------------------------------------------------------------
-- Session counts and the log
--------------------------------------------------------------------------------

local RECENT = 3 -- lines kept per addon for the list's tooltip

local function Seen(folder)
    local s = ns.session.seen[folder]
    if not s then
        s = { lines = 0, windows = 0, hidLines = 0, hidWindows = 0, recent = {} }
        ns.session.seen[folder] = s
    end
    return s
end

-- Counts a chat line (kind "chat") or a window (kind "window") from folder.
function ns.Note(folder, kind, text)
    local s = Seen(folder)
    if kind == "chat" then
        s.lines = s.lines + 1
        if text then
            table.insert(s.recent, 1, text)
            s.recent[RECENT + 1] = nil
        end
    else
        s.windows = s.windows + 1
    end
    if ns.OnChange then ns.OnChange() end
end

-- Logs something hidden. kind: "chat", "window" or "popup" (a StaticPopup). frame: the window, kept for this
-- session so the log can show it again.
function ns.Hid(folder, kind, text, frame)
    local s = Seen(folder)
    if kind == "chat" then
        s.hidLines = s.hidLines + 1
        ns.session.hidLines = ns.session.hidLines + 1
    else
        s.hidWindows = s.hidWindows + 1
        ns.session.hidWindows = ns.session.hidWindows + 1
    end
    local entry = { t = time(), addon = folder, kind = kind, text = text }
    local log = ns.db and ns.db.log
    if log then
        log[#log + 1] = entry
        while #log > LOG_MAX do table.remove(log, 1) end
    end
    if frame then
        ns.session.frames = ns.session.frames or setmetatable({}, { __mode = "v" })
        ns.session.frames[entry] = frame
    end
    if ns.OnChange then ns.OnChange() end
end

--------------------------------------------------------------------------------
-- Login window
--------------------------------------------------------------------------------

local closedCallbacks = {}
function ns.OnWindowClosed(fn)
    closedCallbacks[#closedCallbacks + 1] = fn
end

local function CloseWindow()
    if not ns.loginOpen then return end
    ns.loginOpen = false
    for _, fn in ipairs(closedCallbacks) do fn() end
    local s = ns.session
    if ns.db and ns.db.summary and (s.hidLines > 0 or s.hidWindows > 0) then
        ns.Print(("hid %d chat line%s and %d window%s at login (/asb)."):format(s.hidLines,
            s.hidLines == 1 and "" or "s", s.hidWindows, s.hidWindows == 1 and "" or "s"))
    end
    if ns.OnChange then ns.OnChange() end
end

--------------------------------------------------------------------------------
-- Mouse focus (for clicks and /asb hide)
--------------------------------------------------------------------------------

function ns.MouseFocus()
    if GetMouseFoci then
        local foci = GetMouseFoci()
        return foci and foci[1]
    elseif GetMouseFocus then
        return GetMouseFocus()
    end
end

-- The frame's ancestor whose parent is UIParent (the window it belongs to), or the frame itself.
function ns.TopFrame(frame)
    local f = frame
    while f and f.GetParent do
        local parent = f:GetParent()
        if not parent or parent == UIParent then return f end
        f = parent
    end
    return frame
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------

local function InitDB()
    local db = AddonSpamBlockDB or {}
    AddonSpamBlockDB = db
    for k, v in pairs(ns.DEFAULTS) do
        if db[k] == nil then db[k] = v end
    end
    db.addons = db.addons or {}
    db.frames = db.frames or {}
    db.log = db.log or {}
    db.pipeline = db.pipeline or { ["Prat-3.0"] = true }
    ns.db = db
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
pcall(events.RegisterEvent, events, "GLOBAL_MOUSE_DOWN")

local entered = false
events:SetScript("OnEvent", function(_, event, ...)
    if event == "ADDON_LOADED" then
        if ... == ADDON then
            InitDB()
            if ns.FlushChatQueue then ns.FlushChatQueue() end
        end
    elseif event == "PLAYER_LOGIN" then
        if not ns.db then InitDB() end
        if ns.FlushChatQueue then ns.FlushChatQueue() end
        if ns.WrapChatFrames then ns.WrapChatFrames() end
        if ns.StartScanner then ns.StartScanner() end
    elseif event == "PLAYER_ENTERING_WORLD" then
        if entered then return end
        entered = true
        local _, isReload = ...
        -- Wrap again on the next frame: chat addons that hook at PLAYER_ENTERING_WORLD sit under us then.
        C_Timer.After(0, function() if ns.WrapChatFrames then ns.WrapChatFrames() end end)
        if isReload and not ns.db.onReload then
            CloseWindow()
        else
            C_Timer.After(ns.db.window, CloseWindow)
        end
    elseif event == "GLOBAL_MOUSE_DOWN" then
        -- A click on a button or window (not the 3D world) may open a window on purpose.
        if ns.loginOpen then
            local focus = ns.MouseFocus()
            if focus and focus ~= WorldFrame then ns.Grace() end
        end
    end
end)

--------------------------------------------------------------------------------
-- Slash commands
--------------------------------------------------------------------------------

local function HideUnderMouse()
    local focus = ns.MouseFocus()
    if not focus or focus == WorldFrame then
        ns.Print("point at a window, then type /asb hide (bind it to a macro to do that easily).")
        return
    end
    local top = ns.TopFrame(focus)
    local name = top.GetName and top:GetName()
    if not name then
        ns.Print("that window has no name, so it can't be remembered. Tick its addon's Popups box instead.")
        return
    end
    ns.db.frames[name] = "hide"
    ns.Print(("%s will be hidden at login."):format(name:gsub("|", "||")))
    if ns.OnChange then ns.OnChange() end
end

local function ShowLog(count)
    local log = ns.db.log
    if #log == 0 then
        ns.Print("nothing hidden yet.")
        return
    end
    for i = math.max(1, #log - count + 1), #log do
        local e = log[i]
        ns.Print(("%s %s %s: %s"):format(date("%H:%M:%S", e.t), e.addon, e.kind,
            (ns.Plain(e.text):sub(1, 120):gsub("|", "||"))))
    end
end

local function Diagnose()
    ns.Print(("GetSourceLocation: %s"):format(UIParent.GetSourceLocation and "yes" or "no"))
    ns.Print(("GetMouseFoci: %s, GLOBAL_MOUSE_DOWN: %s"):format(GetMouseFoci and "yes" or "no",
        events:IsEventRegistered("GLOBAL_MOUSE_DOWN") and "yes" or "no"))
    ns.Print(("StaticPopup_Show: %s, ChatEdit_SendText: %s"):format(StaticPopup_Show and "yes" or "no",
        ChatEdit_SendText and "yes" or "no"))
    local line = (debugstack(1, 1, 0) or ""):gsub("\n", ""):gsub("|", "||")
    ns.Print("stack line: " .. line)
    ns.Print(("login window %s, chat frames wrapped: %d"):format(ns.loginOpen and "open" or "closed",
        ns.WrappedCount and ns.WrappedCount() or 0))
end

SLASH_ADDONSPAMBLOCK1 = "/asb"
SLASH_ADDONSPAMBLOCK2 = "/spamblock"
SlashCmdList.ADDONSPAMBLOCK = function(msg)
    local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = cmd:lower()
    if cmd == "" or cmd == "options" or cmd == "config" then
        if ns.OpenOptions then ns.OpenOptions() end
    elseif cmd == "hide" then
        HideUnderMouse()
    elseif cmd == "log" then
        ShowLog(tonumber(rest) or 10)
    elseif cmd == "test" or cmd == "debug" then
        Diagnose()
    else
        ns.Print("/asb: open the list. /asb hide: always hide the window under the mouse at login. "
            .. "/asb log [n]: the last hidden lines and windows. /asb test: check this client's support.")
    end
end
