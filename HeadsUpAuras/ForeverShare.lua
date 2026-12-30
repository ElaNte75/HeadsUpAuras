-- ForeverShare.lua — WoW Forever ONLY (on retail it stops at once and defines nothing).
--
-- Nobody can play every class, so the players' games help each other learn how the abilities of Forever work.
-- In the background, and shown nowhere, this file
--   1. notes what your abilities really do: the buff they put on you (length, stacks), the enchant of a weapon
--      imbue, whether they light up, whether the buff survives death;
--   2. passes these notes on to other players of the add-on (a chat channel nobody sees, and the guild), and hears theirs;
--   3. lets the add-on use what at least two OTHER players reported, where you have not seen it yourself.
-- The notes are also read from the saved file (tools/share_report.py), to put what is right in the next version.
--
-- No name of a character, realm or guild is sent or kept: only a random token for each installation, so that the same
-- report is not counted twice. Never sent in combat. Option: "Help improve the add-on" (Options window), on by default.
--
-- A note is a short text, "<kind>;<class>;<spell id>;...;<token>":
--   B;class;spell;buff;seconds (0 = no end);stacks    the buff the ability puts on you
--   I;class;spell;enchant                             the enchant it puts on the weapon
--   G;class;spell                                     it lights up
--   D;class;buff;1 or 0                               the buff was still there after you died (1), or lost (0)

local build = select(4, GetBuildInfo())
local isForever = (WOW_PROJECT_CAMELOT and WOW_PROJECT_ID == WOW_PROJECT_CAMELOT)
    or (build and build >= 16000 and build < 20000)
if not isForever then return end

local PREFIX, CHANNEL, VERSION = "HeadsUpAu", "HeadsUpAurasData", "1"
local MAX_RECORDS = 6000      -- all the notes kept
local MAX_FROM_ONE = 600      -- notes of one other player
local SEND_EVERY = 2.5        -- seconds between two messages (the game limits them)
local RELAY_EVERY = 20        -- seconds between two notes passed on again (longer when many players talk)
local MAX_PER_MINUTE = 60     -- messages of one sender in a minute; the rest are ignored
local ENOUGH = 2              -- so many other players must agree before the add-on uses a note
local CLASSES = { WARRIOR = true, PALADIN = true, HUNTER = true, ROGUE = true, PRIEST = true, SHAMAN = true,
    MAGE = true, WARLOCK = true, DRUID = true }

local db                      -- HeadsUpAurasShareDB = { me = token, recs = { [note] = time } }
local order, perToken = {}, {}
local queue = {}
local heard = {}              -- what the others say: heard[kind .. spell][value] = { [token] = true }
local agreed, agreedAt, stale = nil, 0, true   -- the facts enough of them agree on (made when asked for, at most once a minute)

local function Secret(v) return issecretvalue and issecretvalue(v) or false end
local function Log(text) if HeadsUpAuras_Log then HeadsUpAuras_Log("share", text) end end

local function Enabled()
    local o = HeadsUpAurasDB and HeadsUpAurasDB.options
    return db ~= nil and not (o and o.shareData == false)
end

------------------------------------------------------------
-- the notes
------------------------------------------------------------
local function Whole(text, low, high)
    local n = type(text) == "string" and text:find("^%d+$") and tonumber(text)
    return n and n >= low and n <= high and n or nil
end

-- the note as a table, or nil when anything in it is not as it should be (it may come from anyone)
local function Parse(rec)
    if type(rec) ~= "string" or #rec > 90 or not rec:find("^[%w;]+$") then return nil end
    local f = {}
    for part in (rec .. ";"):gmatch("([^;]*);") do f[#f + 1] = part end
    local kind, class, spell, token = f[1], f[2], Whole(f[3], 1, 9999999), f[#f]
    if not (CLASSES[class] and spell and token:find("^%l+$") and #token == 8) then return nil end
    local r = { kind = kind, class = class, spell = spell, token = token }
    if kind == "B" and #f == 7 then
        r.buff, r.dur, r.stk = Whole(f[4], 1, 9999999), Whole(f[5], 0, 86400), Whole(f[6], 0, 100)
        return r.buff and r.dur and r.stk and r or nil
    elseif kind == "I" and #f == 5 then
        r.enchant = Whole(f[4], 1, 99999)
        return r.enchant and r or nil
    elseif kind == "G" and #f == 4 then
        return r
    elseif kind == "D" and #f == 5 then
        r.kept = Whole(f[4], 0, 1)
        return r.kept and r or nil
    end
    return nil
end

local function Hear(r)
    local value = (r.kind == "B" and (r.buff .. ";" .. r.dur .. ";" .. r.stk)) or r.enchant or r.kept or 1
    local key = r.kind .. r.spell
    heard[key] = heard[key] or {}
    heard[key][value] = heard[key][value] or { rec = r, tokens = {} }
    heard[key][value].tokens[r.token] = true
    stale = true
end

local function Add(rec, own)
    local r = Parse(rec)
    if not r or db.recs[rec] then return false end
    if own ~= (r.token == db.me) then return false end      -- (our own notes come back to us; nobody else writes them)
    if not own and (#order >= MAX_RECORDS or (perToken[r.token] or 0) >= MAX_FROM_ONE) then return false end
    db.recs[rec] = time()
    order[#order + 1] = rec
    perToken[r.token] = (perToken[r.token] or 0) + 1
    if own then queue[#queue + 1] = rec else Hear(r) end
    return true
end

-- something this game saw: kept, and sent when it is new
local function Note(kind, ...)
    if not Enabled() then return end
    local class = select(2, UnitClass("player"))
    if Secret(class) or not CLASSES[class] then return end
    if Add(table.concat({ kind, class, ... }, ";") .. ";" .. db.me, true) then Log("new: " .. kind .. " " .. table.concat({ ... }, " ")) end
end

------------------------------------------------------------
-- what the others agree on (used only where this game has not seen it itself)
------------------------------------------------------------
local function Count(set) local n = 0 for _ in pairs(set) do n = n + 1 end return n end

local function Agreed()
    if agreed and not (stale and GetTime() - agreedAt >= 60) then return agreed end
    local out = { imbues = {}, glows = {}, stacks = {}, lengths = {} }
    for _, values in pairs(heard) do
        local bestN, kind, spell = 0, nil, nil
        local stackTokens = {}
        local lengthTokens = {}
        for _, v in pairs(values) do
            local r = v.rec
            kind, spell = r.kind, r.spell
            if kind == "I" or kind == "G" then
                local n = Count(v.tokens)
                if n >= ENOUGH and n > bestN then
                    bestN = n
                    if kind == "I" then out.imbues[spell] = r.enchant else out.glows[spell] = r.class end
                end
            elseif kind == "B" and HeadsUpAuras_SameAbility(r.buff, spell) then   -- (the buff of the ability itself)
                for t in pairs(v.tokens) do
                    stackTokens[t] = math.max(stackTokens[t] or 0, r.stk)
                    lengthTokens[r.dur] = lengthTokens[r.dur] or {}
                    lengthTokens[r.dur][t] = true
                end
            end
        end
        if kind == "B" then
            -- the stacks that enough of them reached; the length most of them saw
            local reached = {}
            for _, n in pairs(stackTokens) do reached[#reached + 1] = n end
            table.sort(reached, function(a, b) return a > b end)
            if reached[ENOUGH] and reached[ENOUGH] > 1 then out.stacks[spell] = reached[ENOUGH] end
            for dur, tokens in pairs(lengthTokens) do
                local n = Count(tokens)
                if dur > 0 and n >= ENOUGH and n > bestN then bestN, out.lengths[spell] = n, dur end
            end
        end
    end
    agreed, agreedAt, stale = out, GetTime(), false
    return out
end

local EMPTY = {}
-- weapon imbues: { [spell id] = enchant id }
function HeadsUpAuras_HeardImbues() return Enabled() and Agreed().imbues or EMPTY end
-- does the ability light up, as others saw it (any rank)?
function HeadsUpAuras_HeardGlow(spellID)
    if not (spellID and Enabled()) then return false end
    for id in pairs(Agreed().glows) do
        if HeadsUpAuras_SameAbility(id, spellID) then return true end
    end
    return false
end
-- the most stacks of the buff (any rank), and its length in seconds (this rank): nil when unknown
function HeadsUpAuras_HeardBuff(spellID)
    if not (spellID and Enabled()) then return nil, nil end
    local most
    for id, n in pairs(Agreed().stacks) do
        if HeadsUpAuras_SameAbility(id, spellID) then most = math.max(most or 0, n) end
    end
    return most, Agreed().lengths[spellID]
end

------------------------------------------------------------
-- looking at what your abilities do (buffs can be read out of combat only)
------------------------------------------------------------
local madeBy = {}             -- [buff id] = the ability of yours that puts it on you (this session)
local best = {}               -- [ability;buff;seconds] = most stacks noted
local snapshot = {}           -- your buffs as they were last read: [buff id] = when it ends (0 = no end)

-- your own buffs now: { { id, dur, exp, stk }, ... }, or nil when they cannot be read
local function MyBuffs()
    if InCombatLockdown() or not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return nil end
    local out = {}
    for i = 1, 60 do
        local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL|PLAYER")
        if not ok or Secret(a) then return nil end
        if type(a) ~= "table" then break end
        local id, dur, exp, stk = a.spellId, a.duration, a.expirationTime, a.applications
        if Secret(id) or Secret(dur) or Secret(exp) or Secret(stk) then return nil end
        if type(id) == "number" then
            out[#out + 1] = { id = id, dur = tonumber(dur) or 0, exp = tonumber(exp) or 0, stk = tonumber(stk) or 0 }
        end
    end
    return out
end

local function NoteBuff(spellID, b)
    local dur = math.floor(b.dur + 0.5)
    local key = spellID .. ";" .. b.id .. ";" .. dur
    if best[key] and best[key] >= b.stk then return end
    best[key] = b.stk
    Note("B", spellID, b.id, dur, b.stk)
end

local function IsMine(spellID)   -- an ability of yours (not a potion, not an item)
    if C_SpellBook and C_SpellBook.IsSpellKnown then
        local ok, known = pcall(C_SpellBook.IsSpellKnown, spellID)
        if ok and not Secret(known) then return known and true or false end
    end
    return IsPlayerSpell ~= nil and IsPlayerSpell(spellID) == true
end

local function AfterCast(spellID, castTime)
    if not IsMine(spellID) then return end
    for _, b in ipairs(MyBuffs() or EMPTY) do
        local same = HeadsUpAuras_SameAbility(b.id, spellID)
        -- a buff with another name counts when it started with this cast (a proc could too: the report shows who agrees)
        local started = b.dur > 0 and b.exp > 0 and math.abs((b.exp - b.dur) - castTime) < 0.3
        if same or started then
            if same then madeBy[b.id] = spellID end
            NoteBuff(spellID, b)
        end
    end
end

local function Look()
    if not Enabled() then return end
    if UnitIsDeadOrGhost("player") then return end
    local buffs = MyBuffs()
    if not buffs then return end
    wipe(snapshot)
    for _, b in ipairs(buffs) do
        snapshot[b.id] = b.exp
        if madeBy[b.id] and b.stk > 1 then NoteBuff(madeBy[b.id], b) end   -- (stacks that came later)
    end
    -- what the other parts of the add-on learned
    for spell, enchant in pairs(HeadsUpAurasDB.imbues or EMPTY) do
        if IsMine(spell) then Note("I", spell, enchant) end
    end
    local class = select(2, UnitClass("player"))
    for _, forSpec in pairs(HeadsUpAurasDB.learned and HeadsUpAurasDB.learned[class] or EMPTY) do
        for spell in pairs(type(forSpec) == "table" and forSpec or EMPTY) do
            if IsMine(spell) then Note("G", spell) end
        end
    end
end

-- you died: which of the buffs you had are still there? (read a moment later, when the fight is over for you)
local function AfterDeath()
    if not UnitIsDeadOrGhost("player") or (UnitIsFeignDeath and UnitIsFeignDeath("player")) then return end
    local buffs = MyBuffs()
    if not buffs then return end
    local on = {}
    for _, b in ipairs(buffs) do on[b.id] = true end
    for id, ends in pairs(snapshot) do
        if madeBy[id] and (ends == 0 or ends > GetTime() + 2) then Note("D", id, on[id] and 1 or 0) end
    end
    wipe(snapshot)
end

------------------------------------------------------------
-- sending and hearing
------------------------------------------------------------
local function JoinChannel()
    if not Enabled() or not (JoinTemporaryChannel and GetChannelName) then return end
    if GetChannelName(CHANNEL) == 0 then pcall(JoinTemporaryChannel, CHANNEL) end
    for i = 1, (NUM_CHAT_WINDOWS or 10) do   -- in no chat window: nobody sees it
        local f = _G["ChatFrame" .. i]
        if f and ChatFrame_RemoveChannel then pcall(ChatFrame_RemoveChannel, f, CHANNEL)
        elseif f and f.RemoveChannel then pcall(f.RemoveChannel, f, CHANNEL) end
    end
end

-- the option in the Options window
function HeadsUpAuras_ShareEnabled() return Enabled() end
function HeadsUpAuras_SetShare(on)
    if not HeadsUpAurasDB then return end
    HeadsUpAurasDB.options = HeadsUpAurasDB.options or {}
    HeadsUpAurasDB.options.shareData = on and true or false
    if on then JoinChannel() elseif LeaveChannelByName then pcall(LeaveChannelByName, CHANNEL) end
end

local function Send(rec)
    local msg = VERSION .. "|" .. rec
    local id = GetChannelName and GetChannelName(CHANNEL)
    if id and id ~= 0 then pcall(C_ChatInfo.SendAddonMessage, PREFIX, msg, "CHANNEL", id) end
    if IsInGuild and IsInGuild() then pcall(C_ChatInfo.SendAddonMessage, PREFIX, msg, "GUILD") end
end

local lastRelay, lastMinute, minute, fromSender = 0, 0, 0, {}
local function Tick()
    if not Enabled() then return end
    local now = GetTime()
    if now - minute >= 60 then
        local n = 0
        for _, c in pairs(fromSender) do n = n + c end
        lastMinute, minute = n, now
        wipe(fromSender)
    end
    if InCombatLockdown() then return end
    local rec = table.remove(queue, 1)
    -- nothing new: pass on one of the notes we hold, of anyone (the more players talk, the less often each one does)
    if not rec and #order > 0 and now - lastRelay >= RELAY_EVERY + lastMinute then
        lastRelay = now
        rec = order[math.random(#order)]
    end
    if rec then Send(rec) end
end

local function OnMessage(prefix, msg, sender)
    if Secret(prefix) or prefix ~= PREFIX or not Enabled() or Secret(msg) or type(msg) ~= "string" then return end
    local who = (not Secret(sender) and type(sender) == "string") and sender or "?"   -- (only to count; not kept)
    fromSender[who] = (fromSender[who] or 0) + 1
    if fromSender[who] > MAX_PER_MINUTE then return end
    local v, rec = msg:match("^(%d+)|(.+)$")
    if v == VERSION then Add(rec, false) end
end

local function Load()
    HeadsUpAurasShareDB = type(HeadsUpAurasShareDB) == "table" and HeadsUpAurasShareDB or {}
    db = HeadsUpAurasShareDB
    if type(db.me) ~= "string" or not db.me:find("^%l%l%l%l%l%l%l%l$") then   -- a random token, nothing about the player
        local t = {}
        for i = 1, 8 do t[i] = string.char(math.random(97, 122)) end
        db.me = table.concat(t)
    end
    db.recs = type(db.recs) == "table" and db.recs or {}
    for rec in pairs(db.recs) do
        local r = Parse(rec)
        if not r then
            db.recs[rec] = nil
        else
            order[#order + 1] = rec
            perToken[r.token] = (perToken[r.token] or 0) + 1
            if r.token ~= db.me then
                Hear(r)
            elseif r.kind == "B" then
                local key = r.spell .. ";" .. r.buff .. ";" .. r.dur
                best[key] = math.max(best[key] or 0, r.stk)
            end
        end
    end
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX) end
    C_Timer.After(15, function() pcall(JoinChannel) end)   -- after the game's own channels, so their numbers do not change
    C_Timer.NewTicker(SEND_EVERY, function() pcall(Tick) end)
    C_Timer.NewTicker(5, function() pcall(Look) end)
end

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, ...)
    local ok, err = pcall(function(a1, a2, a3, a4)
        if event == "ADDON_LOADED" then
            if a1 == "HeadsUpAuras" then Load() end
        elseif event == "CHAT_MSG_ADDON" then
            OnMessage(a1, a2, a4)
        elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
            if Enabled() and type(a3) == "number" and not Secret(a3) and not InCombatLockdown() then
                local at = GetTime()
                C_Timer.After(0.5, function() pcall(AfterCast, a3, at) end)
            end
        elseif event == "PLAYER_DEAD" then
            if Enabled() then C_Timer.After(1, function() pcall(AfterDeath) end) end
        end
    end, ...)
    if not ok then Log("error " .. tostring(err)) end
end)
for _, event in ipairs({ "ADDON_LOADED", "CHAT_MSG_ADDON", "PLAYER_DEAD" }) do pcall(frame.RegisterEvent, frame, event) end
pcall(frame.RegisterUnitEvent, frame, "UNIT_SPELLCAST_SUCCEEDED", "player")
