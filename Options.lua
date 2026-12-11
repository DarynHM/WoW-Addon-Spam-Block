-- The settings panel (Esc > Options > AddOns > Addon Spam Block, or /asb): three pages.
--   Addons   every installed addon, with a "Block chat lines" button (Not blocked / Block at login / Block always),
--            a "Block popups" box and what it printed or showed this session (hover a row for its last lines)
--   Log      what was hidden, newest first, with Show (print the line or open the window again) and Allow
--   Options  the login window's length, /reload, the summary line, and windows picked one by one (the picker:
--            hover a window to highlight it, click to hide it at every login)

local ADDON, ns = ...

local PANEL_NAME = "Addon Spam Block"
local ROW_H = 24
local GOLD = { 1, 0.82, 0 }
local GREY = { 0.55, 0.55, 0.55 }

local CHAT_MODES = { "off", "login", "always" }
local CHAT_LABEL = { off = "Not blocked", login = "Block at login", always = "Block always" }
local CHAT_HELP = {
    off = "Its chat lines are always shown.",
    login = "Its chat lines are hidden while you log in, then shown as normal.",
    always = "Its chat lines are hidden all session (replies to commands you type still show).",
}
local CHAT_COLOR = { off = GREY, login = GOLD, always = { 1, 0.35, 0.3 } }

local panel, category
local pages, tabs = {}, {}
local refreshers = {}
local current = "addons"

local function Refresh()
    if not panel or not ns.db then return end
    for _, fn in pairs(refreshers) do fn() end
end

-- The panel has no parent until the Settings window first shows it, and a parentless frame counts as visible.
local function PanelShown()
    return panel ~= nil and panel:GetParent() ~= nil and panel:IsVisible()
end

local pending = false
ns.OnChange = function()
    if pending or not PanelShown() then return end
    pending = true
    C_Timer.After(0.3, function()
        pending = false
        if PanelShown() then Refresh() end
    end)
end

--------------------------------------------------------------------------------
-- Widgets
--------------------------------------------------------------------------------

local function Text(parent, font, text)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
    fs:SetJustifyH("LEFT")
    if text then fs:SetText(text) end
    return fs
end

local function OneLine(fs, width)
    fs:SetWidth(width)
    fs:SetWordWrap(false)
    if fs.SetMaxLines then fs:SetMaxLines(1) end
    return fs
end

local function Button(parent, text, width, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

local checkCount = 0
local function Check(parent, text, onClick)
    checkCount = checkCount + 1
    local name = "AddonSpamBlockCheck" .. checkCount
    local cb = CreateFrame("CheckButton", name, parent, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    local fs = cb.Text or cb.text or _G[name .. "Text"]
    if fs then
        fs:SetFontObject("GameFontHighlight")
        fs:SetText(text or "")
        if text then cb:SetHitRectInsets(0, -fs:GetStringWidth() - 4, 0, 0) end
    end
    cb:SetScript("OnClick", function(self) onClick(self:GetChecked() and true or false) end)
    return cb
end

local function Input(parent, width)
    local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    box:SetSize(width, 20)
    box:SetAutoFocus(false)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    return box
end

-- A scroll frame filling parent below top; returns the scroll child, whose width follows the frame.
local scrollCount = 0
local function Scroll(parent, top)
    scrollCount = scrollCount + 1
    local scroll = CreateFrame("ScrollFrame", "AddonSpamBlockScroll" .. scrollCount, parent,
        "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 8, top)
    scroll:SetPoint("BOTTOMRIGHT", -30, 8)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(560, 1)
    scroll:SetScrollChild(child)
    scroll:SetScript("OnSizeChanged", function(_, w) if w and w > 0 then child:SetWidth(w) end end)
    return child, scroll
end

local function RowBackground(row, index)
    if not row.bg then
        row.bg = row:CreateTexture(nil, "BACKGROUND")
        row.bg:SetAllPoints()
    end
    row.bg:SetColorTexture(1, 1, 1, index % 2 == 0 and 0.04 or 0)
end

--------------------------------------------------------------------------------
-- Addons page
--------------------------------------------------------------------------------

local function Stats(s)
    if not s then return "" end
    local parts = {}
    if s.lines > 0 then
        parts[#parts + 1] = ("%d line%s%s"):format(s.lines, s.lines == 1 and "" or "s",
            s.hidLines > 0 and (" (%d hidden)"):format(s.hidLines) or "")
    end
    if s.windows > 0 then
        parts[#parts + 1] = ("%d window%s%s"):format(s.windows, s.windows == 1 and "" or "s",
            s.hidWindows > 0 and (" (%d hidden)"):format(s.hidWindows) or "")
    end
    return table.concat(parts, ", ")
end

local function BuildAddonsPage(page)
    local search = Input(page, 180)
    search:SetPoint("TOPLEFT", 22, -4)
    local hint = Text(search, "GameFontDisable", "Search")
    hint:SetPoint("LEFT", 2, 0)
    search:SetScript("OnTextChanged", function(self)
        hint:SetShown(self:GetText() == "")
        if refreshers.addons then refreshers.addons() end
    end)

    local activeOnly = false
    local active = Check(page, "Only addons that printed or showed a window this session", function(on)
        activeOnly = on
        refreshers.addons()
    end)
    active:SetPoint("LEFT", search, "RIGHT", 16, 0)

    local about = Text(page, "GameFontHighlightSmall",
        "Pick what to block for each addon. An addon set to \"Not blocked\" with its box unticked is never touched.")
    about:SetPoint("TOPLEFT", 16, -32)
    about:SetPoint("RIGHT", -20, 0)

    local x = { title = 10, chat = 236, popups = 384, stats = 436 }
    local headers = { { "Addon", x.title }, { "Block chat lines", x.chat + 14 }, { "Block popups", x.popups - 20 },
        { "This session", x.stats } }
    for _, h in ipairs(headers) do
        local fs = Text(page, "GameFontNormalSmall", h[1])
        fs:SetPoint("TOPLEFT", 8 + h[2], -54)
    end

    local list = Scroll(page, -70)
    local rows = {}

    local function ChatClick(self, mouse)
        local mode = (ns.Rule(self.folder) or {}).chat or "off"
        local i = 1
        for n, m in ipairs(CHAT_MODES) do if m == mode then i = n end end
        i = mouse == "RightButton" and (i - 2) % #CHAT_MODES + 1 or i % #CHAT_MODES + 1
        ns.SetRule(self.folder, "chat", CHAT_MODES[i])
        Refresh()
        if GameTooltip:IsOwned(self) and self:GetScript("OnEnter") then self:GetScript("OnEnter")(self) end
    end

    local function ChatEnter(self)
        local mode = (ns.Rule(self.folder) or {}).chat or "off"
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Block chat lines: " .. CHAT_LABEL[mode])
        GameTooltip:AddLine(CHAT_HELP[mode], 1, 1, 1, true)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Click: Not blocked > Block at login > Block always. Right-click goes back.", 0.8, 0.8,
            0.8, true)
        GameTooltip:Show()
    end

    local function PopupsEnter(self)
        local on = self:GetChecked()
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Block popups: " .. (on and "on" or "off"))
        GameTooltip:AddLine(on and "Its popup windows (What's New, welcome, news) are hidden while you log in."
            or "Its windows are never hidden.", 1, 1, 1, true)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Tick to hide them, untick to let them show.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end

    local function RowEnter(row)
        GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
        GameTooltip:AddLine(row.title)
        GameTooltip:AddLine(row.folder, 0.6, 0.6, 0.6)
        local s = ns.session.seen[row.folder]
        if s and #s.recent > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Last lines this session:", GOLD[1], GOLD[2], GOLD[3])
            for _, line in ipairs(s.recent) do GameTooltip:AddLine(ns.Plain(line), 1, 1, 1, true) end
        end
        local rule = ns.Rule(row.folder)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Chat lines: " .. CHAT_LABEL[rule and rule.chat or "off"], 0.8, 0.8, 0.8)
        GameTooltip:AddLine("Popups: " .. ((rule and rule.popups) and "blocked at login" or "not blocked"), 0.8, 0.8,
            0.8)
        GameTooltip:Show()
    end

    local function Row(i)
        if rows[i] then return rows[i] end
        local row = CreateFrame("Frame", nil, list)
        row:SetHeight(ROW_H)
        row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
        row:SetPoint("RIGHT")
        row:EnableMouse(true)
        row:SetScript("OnEnter", RowEnter)
        row:SetScript("OnLeave", GameTooltip_Hide)
        row.name = OneLine(Text(row), x.chat - x.title - 8)
        row.name:SetPoint("LEFT", x.title, 0)
        row.chat = Button(row, CHAT_LABEL.off, 140, ChatClick)
        row.chat:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row.chat:SetScript("OnEnter", ChatEnter)
        row.chat:SetScript("OnLeave", GameTooltip_Hide)
        row.chat:SetPoint("LEFT", x.chat, 0)
        row.popups = Check(row, nil, function(on)
            ns.SetRule(row.folder, "popups", on)
            Refresh()
            if GameTooltip:IsOwned(row.popups) then PopupsEnter(row.popups) end
        end)
        row.popups:SetScript("OnEnter", PopupsEnter)
        row.popups:SetScript("OnLeave", GameTooltip_Hide)
        row.popups:SetPoint("LEFT", x.popups, 0)
        row.stats = OneLine(Text(row, "GameFontHighlightSmall"), 200)
        row.stats:SetPoint("LEFT", x.stats, 0)
        row.stats:SetPoint("RIGHT", -4, 0)
        rows[i] = row
        return row
    end

    refreshers.addons = function()
        local query = search:GetText():lower()
        local n = 0
        for _, a in ipairs(ns.Addons()) do
            local s = ns.session.seen[a.name]
            local rule = ns.Rule(a.name)
            local plainTitle = ns.Plain(a.title)
            local match = query == "" or a.name:lower():find(query, 1, true)
                or plainTitle:lower():find(query, 1, true)
            if match and (not activeOnly or s or rule) then
                n = n + 1
                local row = Row(n)
                row.folder, row.title = a.name, a.title
                row.chat.folder = a.name
                RowBackground(row, n)
                row.name:SetText(plainTitle)
                local c = (s and (s.lines > 0 or s.windows > 0)) and GOLD or (a.loaded and { 1, 1, 1 } or GREY)
                row.name:SetTextColor(c[1], c[2], c[3])
                local mode = rule and rule.chat or "off"
                row.chat:SetText(CHAT_LABEL[mode])
                local fs = row.chat:GetFontString()
                if fs then fs:SetTextColor(CHAT_COLOR[mode][1], CHAT_COLOR[mode][2], CHAT_COLOR[mode][3]) end
                row.popups:SetChecked(rule and rule.popups or false)
                row.stats:SetText(Stats(s))
                row:Show()
            end
        end
        for i = n + 1, #rows do rows[i]:Hide() end
        list:SetHeight(math.max(1, n * ROW_H))
    end
end

--------------------------------------------------------------------------------
-- Log page
--------------------------------------------------------------------------------

local KIND_LABEL = { chat = "chat", window = "window", popup = "popup" }

local function BuildLogPage(page)
    local about = Text(page, "GameFontHighlightSmall",
        "What the rules hid, newest first. Show prints the line or opens the window again.")
    about:SetPoint("TOPLEFT", 16, -8)
    local clear = Button(page, "Clear log", 90, function()
        wipe(ns.db.log)
        Refresh()
    end)
    clear:SetPoint("TOPRIGHT", -30, -2)

    local list = Scroll(page, -32)
    local rows = {}
    local empty = Text(page, "GameFontDisable", "Nothing hidden yet.")
    empty:SetPoint("TOPLEFT", 20, -40)

    local function WindowFor(entry)
        local frame = ns.session.frames and ns.session.frames[entry]
        if not frame and entry.kind == "window" and entry.text then frame = _G[entry.text] end
        if type(frame) == "table" and frame.Show then return frame end
    end

    local function ShowClick(self)
        local e = self:GetParent().entry
        if e.kind == "chat" then
            ns.Reprint(e.text)
        else
            local frame = WindowFor(e)
            if frame then
                ns.ShowWindow(frame)
            else
                ns.Print("that window can't be opened from here (it was hidden before a /reload, or it is a "
                    .. "Blizzard popup).")
            end
        end
    end

    local function AllowClick(self)
        local e = self:GetParent().entry
        local frame = WindowFor(e)
        local name = frame and frame:GetName() or (e.kind == "window" and _G[e.text] and e.text)
        if name then
            ns.db.frames[name] = "allow"
            ns.Print(("%s will not be hidden again."):format(name:gsub("|", "||")))
        elseif frame then
            ns.ShowWindow(frame)
            ns.Print("that window has no name, so it is allowed for this session only. Untick the addon's Popups "
                .. "box to allow it for good.")
        end
        Refresh()
    end

    local function Row(i)
        if rows[i] then return rows[i] end
        local row = CreateFrame("Frame", nil, list)
        row:SetHeight(ROW_H)
        row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
        row:SetPoint("RIGHT")
        row:EnableMouse(true)
        row.time = Text(row, "GameFontHighlightSmall")
        row.time:SetPoint("LEFT", 6, 0)
        row.addon = OneLine(Text(row, "GameFontNormalSmall"), 120)
        row.addon:SetPoint("LEFT", 66, 0)
        row.allow = Button(row, "Allow", 60, AllowClick)
        row.allow:SetPoint("RIGHT", -4, 0)
        row.show = Button(row, "Show", 60, ShowClick)
        row.show:SetPoint("RIGHT", row.allow, "LEFT", -4, 0)
        row.text = OneLine(Text(row, "GameFontHighlightSmall"), 200)
        row.text:SetPoint("LEFT", 190, 0)
        row.text:SetPoint("RIGHT", row.show, "LEFT", -6, 0)
        row:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(self.entry.addon)
            GameTooltip:AddLine(ns.Plain(self.entry.text), 1, 1, 1, true)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", GameTooltip_Hide)
        rows[i] = row
        return row
    end

    refreshers.log = function()
        local log = ns.db.log
        local n = 0
        for i = #log, 1, -1 do
            local e = log[i]
            n = n + 1
            local row = Row(n)
            row.entry = e
            RowBackground(row, n)
            row.time:SetText(date("%H:%M:%S", e.t))
            row.addon:SetText(e.addon)
            row.text:SetText(("|cff999999%s|r  %s"):format(KIND_LABEL[e.kind] or e.kind,
                (ns.Plain(e.text):gsub("|", "||"))))
            local isWindow = e.kind == "window"
            local frame = isWindow and WindowFor(e)
            row.show:SetEnabled(e.kind == "chat" or frame ~= nil)
            row.allow:SetShown(isWindow)
            local name = frame and frame:GetName()
            local allowed = name and ns.db.frames[name] == "allow"
            row.allow:SetText(allowed and "Allowed" or "Allow")
            row.allow:SetEnabled(isWindow and frame ~= nil and not allowed)
            row:Show()
        end
        for i = n + 1, #rows do rows[i]:Hide() end
        list:SetHeight(math.max(1, n * ROW_H))
        empty:SetShown(n == 0)
    end
end

--------------------------------------------------------------------------------
-- Options page
--------------------------------------------------------------------------------

local function BuildOptionsPage(page)
    local y = -12

    local slider = CreateFrame("Slider", "AddonSpamBlockWindowSlider", page, "OptionsSliderTemplate")
    slider:SetPoint("TOPLEFT", 24, y - 14)
    slider:SetWidth(240)
    slider:SetMinMaxValues(10, 180)
    slider:SetValueStep(5)
    if slider.SetObeyStepOnDrag then slider:SetObeyStepOnDrag(true) end
    local low = slider.Low or _G["AddonSpamBlockWindowSliderLow"]
    local high = slider.High or _G["AddonSpamBlockWindowSliderHigh"]
    local title = slider.Text or _G["AddonSpamBlockWindowSliderText"]
    if low then low:SetText("10 s") end
    if high then high:SetText("180 s") end
    local function Title(v)
        if title then title:SetText(("Login window: %d seconds after entering the world"):format(v)) end
    end
    slider:SetScript("OnValueChanged", function(self, v)
        v = math.floor(v / 5 + 0.5) * 5
        Title(v)
        if not self.syncing then ns.db.window = v end
    end)
    y = y - 56

    local reload = Check(page, "Also after a /reload", function(on) ns.db.onReload = on end)
    reload:SetPoint("TOPLEFT", 20, y)
    y = y - 28
    local summary = Check(page, "Print a one-line summary when the login window closes",
        function(on) ns.db.summary = on end)
    summary:SetPoint("TOPLEFT", 20, y)
    y = y - 40

    local framesLabel = Text(page, "GameFontNormal", "Hide one particular window")
    framesLabel:SetPoint("TOPLEFT", 20, y)
    local framesHelp = Text(page, "GameFontHighlightSmall",
        "Click Pick a window, point at the window so it lights up, then click it. It will be hidden every time you "
        .. "log in. Useful when a window shows up while this page is closed: open it again with /asb pick.")
    framesHelp:SetPoint("TOPLEFT", 20, y - 18)
    framesHelp:SetPoint("RIGHT", -20, 0)
    framesHelp:SetWordWrap(true)
    local pick = Button(page, "Pick a window...", 150, function() ns.StartPicker() end)
    pick:SetPoint("TOPLEFT", framesHelp, "BOTTOMLEFT", 0, -8)

    local none = Text(page, "GameFontDisableSmall", "No windows picked yet.")
    none:SetPoint("TOPLEFT", pick, "BOTTOMLEFT", 4, -10)
    local frameRows = {}

    local function RemoveClick(self)
        local name = self:GetParent().frameName
        ns.db.frames[name] = nil
        local frame = ns.pickedNow and ns.pickedNow[name]
        if frame then
            ns.pickedNow[name] = nil
            frame:Show()
        end
        Refresh()
    end

    local function FrameRow(i)
        if frameRows[i] then return frameRows[i] end
        local row = CreateFrame("Frame", nil, page)
        row:SetSize(520, 22)
        row:SetPoint("TOPLEFT", pick, "BOTTOMLEFT", 0, -6 - (i - 1) * 22)
        row.name = OneLine(Text(row), 260)
        row.name:SetPoint("LEFT", 4, 0)
        row.state = Text(row, "GameFontHighlightSmall")
        row.state:SetPoint("LEFT", 272, 0)
        row.remove = Button(row, "Remove", 80, RemoveClick)
        row.remove:SetPoint("LEFT", 400, 0)
        frameRows[i] = row
        return row
    end

    local help = Text(page, "GameFontDisableSmall", "Chat commands: /asb (this page), /asb pick, /asb log, /asb test.")
    help:SetPoint("BOTTOMLEFT", 20, 14)

    refreshers.options = function()
        local db = ns.db
        slider.syncing = true
        slider:SetValue(db.window)
        Title(db.window)
        slider.syncing = false
        reload:SetChecked(db.onReload)
        summary:SetChecked(db.summary)
        local names = {}
        for name in pairs(db.frames) do names[#names + 1] = name end
        table.sort(names)
        for i, name in ipairs(names) do
            local row = FrameRow(i)
            row.frameName = name
            row.name:SetText(name:gsub("|", "||"))
            if db.frames[name] == "hide" then
                row.state:SetText("Hidden at every login")
                row.state:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
            else
                row.state:SetText("Never hidden")
                row.state:SetTextColor(0.45, 0.85, 0.6)
            end
            row:Show()
        end
        for i = #names + 1, #frameRows do frameRows[i]:Hide() end
        none:SetShown(#names == 0)
    end
end

--------------------------------------------------------------------------------
-- Panel
--------------------------------------------------------------------------------

local function Select(key)
    current = key
    for k, page in pairs(pages) do page:SetShown(k == key) end
    for k, tab in pairs(tabs) do tab:SetEnabled(k ~= key) end
    Refresh()
end

local function Build()
    if panel then return end
    local standalone = not (Settings and Settings.RegisterCanvasLayoutCategory) and not InterfaceOptions_AddCategory
    panel = CreateFrame("Frame", "AddonSpamBlockPanel", standalone and UIParent or nil,
        standalone and "BackdropTemplate" or nil)
    panel.name = PANEL_NAME
    if standalone then
        panel:SetSize(660, 540)
        panel:SetPoint("CENTER")
        panel:SetFrameStrata("HIGH")
        panel:EnableMouse(true)
        panel:SetMovable(true)
        panel:RegisterForDrag("LeftButton")
        panel:SetScript("OnDragStart", panel.StartMoving)
        panel:SetScript("OnDragStop", panel.StopMovingOrSizing)
        if panel.SetBackdrop then
            panel:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
                edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", tile = true, tileSize = 32, edgeSize = 32,
                insets = { left = 11, right = 12, top = 12, bottom = 11 } })
        end
        local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -4, -4)
        tinsert(UISpecialFrames, "AddonSpamBlockPanel")
        panel:Hide()
    end

    local title = Text(panel, "GameFontNormalLarge", PANEL_NAME)
    title:SetPoint("TOPLEFT", 16, -16)
    local sub = Text(panel, "GameFontHighlightSmall",
        "Hides login chat lines and popup windows from the addons you pick. Everything else is left alone.")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
    local status = Text(panel, "GameFontDisableSmall")
    status:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -4)

    local tabDefs = { { "addons", "Addons" }, { "log", "Log" }, { "options", "Options" } }
    local prev
    for _, def in ipairs(tabDefs) do
        local key = def[1]
        local tab = Button(panel, def[2], 90, function() Select(key) end)
        if prev then tab:SetPoint("LEFT", prev, "RIGHT", 4, 0) else tab:SetPoint("TOPLEFT", 16, -72) end
        tabs[key] = tab
        prev = tab

        local page = CreateFrame("Frame", nil, panel)
        page:SetPoint("TOPLEFT", 0, -100)
        page:SetPoint("BOTTOMRIGHT", 0, 0)
        page:Hide()
        pages[key] = page
    end
    BuildAddonsPage(pages.addons)
    BuildLogPage(pages.log)
    BuildOptionsPage(pages.options)

    local tick = 0
    panel:SetScript("OnUpdate", function(_, dt)
        tick = tick + dt
        if tick < 1 then return end
        tick = 0
        local s = ns.session
        status:SetText(("Login window %s. Hidden this session: %d line%s, %d window%s."):format(
            ns.loginOpen and "open" or "closed", s.hidLines, s.hidLines == 1 and "" or "s", s.hidWindows,
            s.hidWindows == 1 and "" or "s"))
    end)
    panel:SetScript("OnShow", function() tick = 1 Select(current) end)

    if Settings and Settings.RegisterCanvasLayoutCategory then
        category = Settings.RegisterCanvasLayoutCategory(panel, PANEL_NAME)
        Settings.RegisterAddOnCategory(category)
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
    end
end

-- page: optional "addons", "log" or "options" to open on.
function ns.OpenOptions(page)
    Build()
    if page then current = page end
    if category and Settings and Settings.OpenToCategory then
        Settings.OpenToCategory(category:GetID())
    elseif InterfaceOptionsFrame_OpenToCategory then
        InterfaceOptionsFrame_OpenToCategory(panel)
        InterfaceOptionsFrame_OpenToCategory(panel)
    else
        panel:Show()
    end
    if page and PanelShown() then Select(page) end
end

-- Registered at login, so the page is in the AddOns list before /asb is ever typed.
local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function() Build() end)

--------------------------------------------------------------------------------
-- Window picker: hover a window to highlight it, click it to hide it at every login
--------------------------------------------------------------------------------

local STRATA_ORDER = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6,
    FULLSCREEN_DIALOG = 7 }
local BLUE = { 0.3, 0.7, 1 }

local catcher, highlight, label, labelBg
local target, reopen, elapsed = nil, false, 0
ns.pickedNow = {} -- frame name -> frame the picker hid this session (shown again by Remove)

-- The topmost window (a child of UIParent) under the mouse, or nil. Screen-sized holder frames don't count.
local function WindowUnderMouse()
    local best, bestStrata, bestLevel
    local sw, sh = UIParent:GetSize()
    local kids = { UIParent:GetChildren() }
    for i = 1, #kids do
        local f = kids[i]
        if f ~= catcher and f ~= panel and not (f.IsForbidden and f:IsForbidden()) and f:IsVisible()
            and f:IsMouseOver() and (not f.GetEffectiveAlpha or f:GetEffectiveAlpha() > 0.05) then
            local strata = STRATA_ORDER[f:GetFrameStrata()]
            local w, h = f:GetSize()
            if strata and w > 0 and h > 0 and not (w >= sw * 0.9 and h >= sh * 0.9) then
                local level = f:GetFrameLevel()
                if not best or strata > bestStrata or (strata == bestStrata and level > bestLevel) then
                    best, bestStrata, bestLevel = f, strata, level
                end
            end
        end
    end
    return best
end

local function Describe(frame)
    local name = frame:GetName()
    local owner = ns.FrameOwner and ns.FrameOwner(frame)
    local from = owner and owner ~= ADDON and (" |cffaaaaaafrom %s|r"):format(owner) or ""
    if name then return ("|cffffd100%s|r%s"):format(name:gsub("|", "||"), from) end
    return ("|cffffd100Unnamed window|r%s"):format(from)
end

local function SetTarget(frame)
    if frame == target then return end
    target = frame
    if not frame then
        highlight:Hide()
        return
    end
    highlight:ClearAllPoints()
    highlight:SetPoint("TOPLEFT", frame, "TOPLEFT")
    highlight:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT")
    label:SetText(Describe(frame))
    labelBg:SetSize(label:GetStringWidth() + 12, label:GetStringHeight() + 8)
    highlight:Show()
end

local function Stop()
    if catcher and catcher:IsShown() then catcher:Hide() end
end

local function Pick(frame)
    local name = frame:GetName()
    local owner = ns.FrameOwner and ns.FrameOwner(frame)
    if name then
        ns.db.frames[name] = "hide"
        ns.pickedNow[name] = frame
        frame:Hide()
        ns.Print(("%s will be hidden every time you log in. Undo it under Options in /asb."):format(
            name:gsub("|", "||")))
    elseif owner and owner ~= ADDON then
        ns.SetRule(owner, "popups", true)
        frame:Hide()
        ns.Print(("that window has no name, so it can't be remembered on its own. Block popups is now on for %s "
            .. "instead."):format(owner))
    else
        ns.Print("that window has no name and its addon is unknown, so it can't be hidden. Try ticking Block "
            .. "popups for the addon it came from.")
    end
    Stop()
end

local function BuildPicker()
    catcher = CreateFrame("Frame", "AddonSpamBlockPicker", UIParent)
    catcher:SetAllPoints(UIParent)
    catcher:SetFrameStrata("TOOLTIP")
    catcher:EnableMouse(true)
    catcher:Hide()
    tinsert(UISpecialFrames, "AddonSpamBlockPicker") -- Escape cancels

    local shade = catcher:CreateTexture(nil, "BACKGROUND")
    shade:SetAllPoints()
    shade:SetColorTexture(0, 0, 0, 0.2)

    local bannerBg = catcher:CreateTexture(nil, "BORDER")
    bannerBg:SetColorTexture(0, 0, 0, 0.75)
    local banner = catcher:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    banner:SetPoint("TOP", 0, -100)
    banner:SetText("Point at a window and click it to hide it every time you log in.")
    local sub = catcher:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    sub:SetPoint("TOP", banner, "BOTTOM", 0, -6)
    sub:SetText("Right-click or press Escape to cancel.")
    bannerBg:SetPoint("TOP", banner, "TOP", 0, 10)
    bannerBg:SetSize(math.max(banner:GetStringWidth(), sub:GetStringWidth()) + 32,
        banner:GetStringHeight() + sub:GetStringHeight() + 26)

    highlight = CreateFrame("Frame", nil, catcher)
    highlight:SetFrameLevel(catcher:GetFrameLevel() + 10)
    highlight:Hide()
    local fill = highlight:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    fill:SetColorTexture(BLUE[1], BLUE[2], BLUE[3], 0.25)
    local function Edge(p1, p2, w, h)
        local t = highlight:CreateTexture(nil, "BORDER")
        t:SetColorTexture(BLUE[1], BLUE[2], BLUE[3], 1)
        t:SetPoint(p1)
        t:SetPoint(p2)
        if w then t:SetWidth(w) else t:SetHeight(h) end
    end
    Edge("TOPLEFT", "TOPRIGHT", nil, 2)
    Edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 2)
    Edge("TOPLEFT", "BOTTOMLEFT", 2, nil)
    Edge("TOPRIGHT", "BOTTOMRIGHT", 2, nil)
    labelBg = highlight:CreateTexture(nil, "ARTWORK")
    labelBg:SetColorTexture(0, 0, 0, 0.85)
    labelBg:SetPoint("BOTTOMLEFT", highlight, "TOPLEFT", 0, 2)
    label = highlight:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("BOTTOMLEFT", labelBg, "BOTTOMLEFT", 6, 4)

    catcher:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < 0.03 then return end
        elapsed = 0
        SetTarget(WindowUnderMouse())
    end)
    catcher:SetScript("OnMouseDown", function(_, button)
        if button == "RightButton" then
            Stop()
        elseif target then
            Pick(target)
        end
    end)
    catcher:SetScript("OnHide", function()
        SetTarget(nil)
        if reopen then
            reopen = false
            C_Timer.After(0, function() ns.OpenOptions("options") end)
        end
    end)
end

-- Starts the picker; the settings window steps aside while it runs and comes back after.
function ns.StartPicker()
    if InCombatLockdown() then
        ns.Print("windows can't be picked in combat.")
        return
    end
    if not catcher then BuildPicker() end
    reopen = PanelShown()
    if SettingsPanel and SettingsPanel:IsShown() then
        if HideUIPanel then HideUIPanel(SettingsPanel) else SettingsPanel:Hide() end
    end
    if panel and panel:GetParent() == UIParent then panel:Hide() end
    target = nil
    catcher:Show()
end
