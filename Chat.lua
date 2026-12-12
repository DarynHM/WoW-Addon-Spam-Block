-- Chat blocking: every chat frame's AddMessage is wrapped, and a line from a blocked addon is dropped.
--
-- print(), DEFAULT_CHAT_FRAME:AddMessage, ChatFrame1:AddMessage and AceConsole's :Print all end in a chat frame's
-- AddMessage, with the printing addon's code further down the call stack. Blizzard's own chat (whispers, loot,
-- system messages) has no addon there and always passes.
--
-- The wrapper must be the outermost one: Prat-3.0 secure-hooks AddMessage, and its post-hook would re-stamp the
-- previous line if a line were dropped beneath it. So the frames are wrapped at load (to catch lines printed while
-- addons load) and again at PLAYER_LOGIN and just after PLAYER_ENTERING_WORLD whenever another addon has wrapped
-- since. An inner copy of the wrapper passes a line straight through once an outer copy has checked it.

local _, ns = ...

local ours = setmetatable({}, { __mode = "k" }) -- our wrapper functions
local wrappedFrames = setmetatable({}, { __mode = "k" })
local queue = {} -- lines from before the settings loaded: { frame, folder, n, args }

-- The line an outer copy of the wrapper has checked and is passing on. Never a secret value.
local passFrame, passText

local IsSecret = ns.Attribution.IsSecret

local function MakeWrapper(prev)
    local function wrapper(self, text, ...)
        -- A secret line (other players' chat, on some clients) can't even be compared: it passes untouched. Addons'
        -- own lines are never secret.
        if ns.bypass or type(text) ~= "string" or IsSecret(text) or not ns.ChatWatched() then
            return prev(self, text, ...)
        end
        if passFrame == self and passText == text then
            return prev(self, text, ...)
        end
        local folder, user = ns.Caller(debugstack(2, 30, 10))
        if user then
            ns.Grace()
        elseif folder then
            if not ns.db then
                queue[#queue + 1] = { frame = self, folder = folder, n = select("#", ...) + 1, args = { text, ... } }
                return
            end
            ns.Note(folder, "chat", text)
            if ns.ShouldBlockChat(folder) then
                ns.Hid(folder, "chat", text)
                return
            end
        end
        passFrame, passText = self, text
        prev(self, text, ...)
        passFrame, passText = nil, nil
    end
    ours[wrapper] = true
    return wrapper
end

local function Wrap(frame)
    if not frame or type(frame.AddMessage) ~= "function" or ours[frame.AddMessage] then return end
    frame.AddMessage = MakeWrapper(frame.AddMessage)
    wrappedFrames[frame] = true
end

-- Wraps every chat frame that is not already wrapped by us on the outside.
function ns.WrapChatFrames()
    for i = 1, (NUM_CHAT_WINDOWS or 10) do
        Wrap(_G["ChatFrame" .. i])
    end
    if type(CHAT_FRAMES) == "table" then
        for _, name in ipairs(CHAT_FRAMES) do Wrap(_G[name]) end
    end
    Wrap(DEFAULT_CHAT_FRAME)
end

function ns.WrappedCount()
    local n = 0
    for _ in pairs(wrappedFrames) do n = n + 1 end
    return n
end

-- Lines printed before the settings loaded: kept or dropped now that the rules are known.
function ns.FlushChatQueue()
    if not ns.db or #queue == 0 then return end
    local lines = queue
    queue = {}
    for _, q in ipairs(lines) do
        local text = q.args[1]
        ns.Note(q.folder, "chat", text)
        if ns.ShouldBlockChat(q.folder) then
            ns.Hid(q.folder, "chat", text)
        else
            ns.Bypassed(q.frame.AddMessage, q.frame, unpack(q.args, 1, q.n))
        end
    end
end

-- Shows a hidden line again (from the log).
function ns.Reprint(text)
    ns.Bypassed(DEFAULT_CHAT_FRAME.AddMessage, DEFAULT_CHAT_FRAME, text)
end

ns.WrapChatFrames()

-- Whisper windows and other temporary chat frames.
if FCF_OpenTemporaryWindow then
    hooksecurefunc("FCF_OpenTemporaryWindow", function() ns.WrapChatFrames() end)
end
