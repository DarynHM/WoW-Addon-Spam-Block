-- Which addon is behind a chat line or a window. Pure Lua: string work only, no WoW API, so tests/run.lua can load
-- it outside the game.
--
-- A call stack (debugstack()) has one line per function, and a function from an addon names its file:
--   [string "@Interface/AddOns/RoadToSixty/Core.lua"]:147: in function 'Print'
--   Interface\AddOns\RoadToSixty\Core.lua:147: in function <...>
-- The first line from an addon that is not this one, not Blizzard's, not a library and not a chat addon passing the
-- line on is the caller. Chat addons such as Prat-3.0 wrap the chat frame's AddMessage, so they sit between every
-- printer and the chat frame: they are known by name (CHAT_ADDONS), and any addon line running a function called
-- AddMessage is taken for such a wrapper too.

local _, ns = ...
ns = ns or {}

local A = {}
ns.Attribution = A

A.SELF = "!AddonSpamBlock"

-- Lines from a library's file. AceConsole, LibStub and friends are shared: the copy that runs can be in any addon's
-- folder, so its folder says nothing about who is printing.
local LIBRARY_LINE = {
    "[/\\][Ll]ibs?[/\\]",
    "[/\\][Ll]ibraries[/\\]",
    "[/\\]LibStub",
    "[/\\]Ace%w*%-3%.0",
    "[/\\]CallbackHandler",
    "[/\\]ForeverCore",
}

-- Chat addons that pass on every chat line: never taken for the addon that printed it.
A.CHAT_ADDONS = {
    ["Prat-3.0"] = true, Chatter = true, Glass = true, Chattynator = true, BasicChatMods = true, ChatMod = true,
}

-- Blizzard functions that run a line the player typed: a slash command's reply is the player's own doing.
local USER_INPUT = { "ChatEdit_", "ParseText", "SendText", "SlashCmd", "ExecuteChatLine", "ChatFrameEditBox" }

-- Secret values: Forever has them, as retail does. Chat text from events and even debugstack() can be a secret
-- string, and comparing one or calling a string method on it is an error while this addon's code runs. issecretvalue
-- says which values are secret; where it is missing, a guarded comparison tells.
local function CompareEmpty(v) return v == "" end
function A.IsSecret(v)
    local check = _G.issecretvalue
    if check then return check(v) and true or false end
    return not pcall(CompareEmpty, v)
end

-- The addon folder a stack line (or a source location such as "Interface/AddOns/Foo/Foo.lua:12") names, or nil.
function A.Folder(line)
    return line and line:match("AddOns[/\\]([^/\\]+)[/\\]")
end

function A.IsLibraryLine(line)
    for _, pattern in ipairs(LIBRARY_LINE) do
        if line:find(pattern) then return true end
    end
    return false
end

-- A folder that is a standalone library: LibStub, LibDBIcon-1.0, Ace3.
function A.IsLibraryFolder(folder)
    return folder:find("^Lib") ~= nil or folder == "Ace3"
end

function A.IsBlizzard(folder)
    return folder:find("^Blizzard_") ~= nil
end

-- Whether a stack line runs a function called AddMessage: a chat frame wrapper, passing the line on.
function A.IsWrapperLine(line)
    local where = line:match(":%d+: in (.*)$")
    return where ~= nil and where:find("AddMessage", 1, true) ~= nil
end

-- Whether a line from folder says nothing about the caller. skip: optional extra set of folder names to pass over.
function A.Skipped(folder, line, skip)
    return folder == A.SELF or A.IsBlizzard(folder) or A.CHAT_ADDONS[folder] or (skip and skip[folder])
        or A.IsLibraryLine(line) or A.IsLibraryFolder(folder) or A.IsWrapperLine(line) or false
end

-- The addon behind stack, or nil when there is none (Blizzard's own chat, a server message).
--   skip:  set of folder names to pass over
--   canon: optional function(folder) -> the installed folder's exact name, for paths in another case
function A.CallerAddon(stack, skip, canon)
    if type(stack) ~= "string" or A.IsSecret(stack) then return nil end
    for line in stack:gmatch("[^\n]+") do
        local folder = A.Folder(line)
        if folder then
            folder = canon and canon(folder) or folder
            if not A.Skipped(folder, line, skip) then return folder end
        end
    end
    return nil
end

-- Whether stack runs through Blizzard's handling of a typed chat line or slash command.
function A.UserInitiated(stack)
    if type(stack) ~= "string" or A.IsSecret(stack) then return false end
    for line in stack:gmatch("[^\n]+") do
        local folder = A.Folder(line)
        if not folder or A.IsBlizzard(folder) then
            for _, marker in ipairs(USER_INPUT) do
                if line:find(marker, 1, true) then return true end
            end
        end
    end
    return false
end

--------------------------------------------------------------------------------
-- Windows
--------------------------------------------------------------------------------

local DIALOG_STRATA = { DIALOG = true, FULLSCREEN = true, FULLSCREEN_DIALOG = true }
local NAME_HINTS = { "whatsnew", "whats_new", "news", "changelog", "welcome", "intro", "splash" }

-- Whether a window looks like a popup rather than a tracker or bar:
--   info.strata  frame strata
--   info.special listed in UISpecialFrames (closes with Escape)
--   info.name    global name or nil
function A.LooksLikePopup(info)
    if DIALOG_STRATA[info.strata] or info.special then return true end
    local name = info.name and info.name:lower()
    if name then
        for _, hint in ipairs(NAME_HINTS) do
            if name:find(hint, 1, true) then return true end
        end
    end
    return false
end

local function Squash(s)
    return (s:lower():gsub("[^%w]", ""))
end

-- The addon whose folder name starts a frame's name (RoadToSixtyWhatsNew -> RoadToSixty), longest match first, or
-- nil. Folders shorter than 4 letters never match.
function A.OwnerByName(name, folders)
    if not name then return nil end
    local squashed = Squash(name)
    local best, bestLen
    for _, folder in ipairs(folders) do
        local key = Squash(folder)
        if #key >= 4 and squashed:sub(1, #key) == key and (not bestLen or #key > bestLen) then
            best, bestLen = folder, #key
        end
    end
    return best
end

return A
