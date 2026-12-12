-- Popup blocking during the login window.
--
-- None of the installed addons use Blizzard's StaticPopup for their What's New window: each builds its own frame on
-- UIParent and shows it a few seconds after login. So while the login window is open, a scanner looks at UIParent's
-- children every SCAN_EVERY seconds, and a window that has just appeared is hidden when:
--   * it is listed as "hide" in AddonSpamBlockDB.frames (picked with the window picker), or
--   * it looks like a popup (DIALOG or FULLSCREEN strata, closes with Escape, or a name such as ...WhatsNew) and the
--     addon that made it has its Popups box ticked.
-- A window listed as "allow" is never hidden. A hidden window gets an OnShow hook, so showing it again inside the
-- login window hides it again at once.
--
-- Which addon made a window: frame:GetSourceLocation() where the client has it (it names the file that created
-- the frame); otherwise the addon that called CreateFrame with that name (recorded by a hook); otherwise the addon
-- whose folder name starts the frame's name.
--
-- StaticPopups are caught too, by the caller of StaticPopup_Show.

local ADDON, ns = ...
local A = ns.Attribution

local SCAN_EVERY = 0.05

local HAS_SOURCE = UIParent.GetSourceLocation ~= nil
local creators = {} -- frame name -> addon that called CreateFrame with it (when GetSourceLocation is missing)
local wasShown = setmetatable({}, { __mode = "k" })
local hooked = setmetatable({}, { __mode = "k" })
local allowOnce = setmetatable({}, { __mode = "k" }) -- shown again from the log: left alone this session

if not HAS_SOURCE then
    hooksecurefunc("CreateFrame", function(_, name)
        if type(name) ~= "string" or name:find("$", 1, true) then return end
        local folder = ns.Caller(debugstack(2, 12, 0))
        if folder then creators[name] = folder end
    end)
end

-- The addon that made frame, or nil.
local function Owner(frame)
    if HAS_SOURCE then
        local ok, location = pcall(frame.GetSourceLocation, frame)
        if ok and type(location) == "string" and not A.IsSecret(location) then
            local folder = A.Folder(location)
            if folder then
                folder = ns.Canon(folder)
                if folder == ADDON then return ADDON end
                if not A.IsBlizzard(folder) and not A.IsLibraryLine(location) and not A.IsLibraryFolder(folder) then
                    return folder
                end
                if A.IsBlizzard(folder) then return nil end
            end
        end
    end
    local name = frame:GetName()
    if not name then return nil end
    return creators[name] or A.OwnerByName(name, ns.AddonNames())
end
ns.FrameOwner = Owner

local special, specialCount = {}, -1
local function IsSpecial(name)
    if not name or type(UISpecialFrames) ~= "table" then return false end
    if #UISpecialFrames ~= specialCount then
        special, specialCount = {}, #UISpecialFrames
        for _, n in ipairs(UISpecialFrames) do special[n] = true end
    end
    return special[name] == true
end

local function FrameRule(frame)
    local name = frame:GetName()
    return name and ns.db.frames[name]
end

-- Whether frame, just shown, is to be hidden; and the addon it belongs to.
local function ShouldHide(frame)
    if not ns.db or not ns.loginOpen or ns.InGrace() or allowOnce[frame] then return false end
    if frame.IsForbidden and frame:IsForbidden() then return false end
    if frame:IsProtected() and InCombatLockdown() then return false end
    local rule = FrameRule(frame)
    if rule == "allow" then return false end
    local owner = Owner(frame)
    if owner == ADDON then return false end
    if rule == "hide" then return true, owner or "?" end
    if not owner then return false end
    local name = frame:GetName()
    if not A.LooksLikePopup({ strata = frame:GetFrameStrata(), special = IsSpecial(name), name = name }) then
        return false
    end
    ns.Note(owner, "window")
    if not ns.ShouldBlockPopups(owner) then return false end
    return true, owner
end

local function HideAgainOnShow(frame)
    if ShouldHide(frame) then frame:Hide() end
end

local function HideWindow(frame, owner)
    frame:Hide()
    wasShown[frame] = false
    ns.Hid(owner, "window", frame:GetName() or "(unnamed window)", frame)
    if not hooked[frame] then
        hooked[frame] = true
        frame:HookScript("OnShow", HideAgainOnShow)
    end
end

local function Scan()
    local children = { UIParent:GetChildren() }
    for i = 1, #children do
        local frame = children[i]
        local shown = not (frame.IsForbidden and frame:IsForbidden()) and frame:IsShown()
        if shown and not wasShown[frame] then
            local hide, owner = ShouldHide(frame)
            if hide then
                HideWindow(frame, owner)
                shown = false
            end
        end
        wasShown[frame] = shown
    end
end

local scanner = CreateFrame("Frame")
local elapsed = 0
scanner:Hide()
scanner:SetScript("OnUpdate", function(self, dt)
    elapsed = elapsed + dt
    if elapsed < SCAN_EVERY then return end
    elapsed = 0
    if not ns.loginOpen then
        self:Hide()
        return
    end
    Scan()
end)

function ns.StartScanner()
    if ns.loginOpen then scanner:Show() end
end

ns.OnWindowClosed(function() scanner:Hide() end)

-- Shows a window hidden earlier (from the log) and leaves it alone for the rest of the session.
function ns.ShowWindow(frame)
    allowOnce[frame] = true
    frame:Show()
end

--------------------------------------------------------------------------------
-- StaticPopups
--------------------------------------------------------------------------------

if StaticPopup_Show then
    hooksecurefunc("StaticPopup_Show", function(which)
        if not ns.loginOpen or not ns.db then return end
        local folder, user = ns.Caller(debugstack(2, 30, 10))
        if user then
            ns.Grace()
            return
        end
        if not folder then return end
        ns.Note(folder, "window")
        if not ns.ShouldBlockPopups(folder) then return end
        local visible = not StaticPopup_FindVisible or StaticPopup_FindVisible(which)
        if visible and StaticPopup_Hide then
            StaticPopup_Hide(which)
            ns.Hid(folder, "popup", which)
        end
    end)
end
