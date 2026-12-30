-- BuffWatch.lua — WoW Forever and retail (since 10/11; it was Forever only before).
-- Only Tracker auras use it (an Ability aura with "hide after a cast" keeps its plain timer).
--
-- A tracker of an ability that puts a BUFF ON YOU (Lightning Shield, Mark of the Wild, Arcane Intellect,
-- any class) follows the real buff instead of a fixed "hide for N seconds" timer.
--
-- What the game allows in Forever (tested with ForeverProbe):
--   * out of combat every buff can be read: is it there, how long is left, how many stacks;
--   * IN combat nothing about buffs can be read (not even which one changed).
-- So:
--   * at a cast the timer runs for the real length of the buff (learned from the buff itself, or from the
--     description of the ability: "Lasts 10 min"), in combat too;
--   * out of combat (and the moment a fight ends, at login, at /reload) the tracker is corrected from the
--     real buff: gone -> the icon shows; time left -> the timer follows it; stacks -> see below.
--   * "Show the icon": when it is gone, or N seconds/minutes before it ends (same choice as weapon imbues).
--   * "Also show at N stacks or fewer" (buffs with stacks/charges): checked out of combat only.
--
-- Which abilities are buffs on you is learned by itself: when the buff of the same name is seen on you
-- (HeadsUpAurasDB.buffs[name] = { dur = seconds, stk = most stacks seen }). No spell is listed by hand.


local function Secret(v)
    return issecretvalue and issecretvalue(v) or false
end

local function NameOf(spellID)
    if not spellID or not C_Spell or not C_Spell.GetSpellInfo then return nil end
    local ok, info = pcall(C_Spell.GetSpellInfo, spellID)
    local n = ok and type(info) == "table" and info.name
    if type(n) ~= "string" or Secret(n) then return nil end
    return n
end

local function Learned(name)
    local db = HeadsUpAurasDB and HeadsUpAurasDB.buffs
    return name and db and db[name] or nil
end

-- Tracking abilities (Find Herbs, Find Minerals, Find Fish, Track Beasts...): they are not a buff with a
-- time, they are "on" or "off" (the minimap shows what they find). Dying turns them off.
-- The state is read from the minimap's tracking list; on a client without it, from the tracking icon.

-- the tracking list of the minimap: { { name, spellID, active } ... } (empty if the game has none)
local function TrackingList()
    local out = {}
    local M = C_Minimap
    -- (C_Minimap on newer clients, the old global functions on others)
    local numF = (M and M.GetNumTrackingTypes) or GetNumTrackingTypes
    local infoF = (M and M.GetTrackingInfo) or GetTrackingInfo
    if not (numF and infoF) then return out end
    local okN, num = pcall(numF)
    if not okN or type(num) ~= "number" or Secret(num) then return out end
    for i = 1, num do
        local ok, a, b, c, d, e, f = pcall(infoF, i)
        if ok then
            local name, active, spellID
            if type(a) == "table" then   -- (newer clients: one table)
                name, active, spellID = a.name, a.active, a.spellID
            else                         -- (older: name, texture, active, category, nested, spellID)
                name, active, spellID = a, c, f
            end
            if not (Secret(name) or Secret(active) or Secret(spellID)) then
                out[#out + 1] = { name = name, active = active and true or false, spellID = spellID }
            end
        end
    end
    return out
end

-- does the game's description say it shows things on the minimap? ("Shows the location of all nearby herbs on the minimap")
local function SaysMinimap(spellID)
    if not (spellID and C_Spell and C_Spell.GetSpellDescription) then return false end
    local ok, text = pcall(C_Spell.GetSpellDescription, spellID)
    if ok and (text == nil or text == "") and C_Spell.RequestLoadSpellData then pcall(C_Spell.RequestLoadSpellData, spellID) end
    return ok and type(text) == "string" and not Secret(text) and text:lower():find("minimap") ~= nil
end

-- the name of a tracking ability: "Find Herbs", "Find Minerals", "Find Fish", "Find Treasure", "Track Beasts", "Sense Undead"...
local function TrackingName(name)
    return type(name) == "string" and (name:find("^Find ") or name:find("^Track ") or name:find("^Sense ")) ~= nil
end

-- a tracking ability (Find Herbs...)? and is it on? -> true / false, or nil when it is not a tracking ability
local function TrackingState(spellID, name)
    for _, t in ipairs(TrackingList()) do
        if (spellID and t.spellID == spellID) or (name and t.name == name) then return t.active end
    end
    -- (a client without the list: the one active tracking shows its icon on the minimap)
    if (SaysMinimap(spellID) or TrackingName(name or NameOf(spellID))) and GetTrackingTexture then
        local okT, tex = pcall(GetTrackingTexture)
        local info = C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(spellID)
        local icon = type(info) == "table" and info.iconID
        if okT and not Secret(tex) and icon then return tex == icon end
    end
    return nil
end

-- is this ability a tracking ability (Find Herbs...)? Also used by the wizard to list them for a Tracker.
function HeadsUpAuras_IsTrackingSpell(spellID, name)
    name = name or NameOf(spellID)
    for _, t in ipairs(TrackingList()) do
        if (spellID and t.spellID == spellID) or (name and t.name == name) then return true end
    end
    return SaysMinimap(spellID) or TrackingName(name)
end

-- Abilities that stay on until you change them (Forever: paladin auras, aspects, stances, forms; ForeverRanks.lua).
-- nil for any other ability, and always on retail.
local function NoEnd(spellID, name)
    return HeadsUpAuras_NoEndGroup and HeadsUpAuras_NoEndGroup(spellID, name) or nil
end

-- The stance bar (stances, forms, Shadowform...) tells which one is on, in combat too: { [name] = true / false }
local lastForms, seenOn = {}, {}   -- the bar as it was read last; the names seen "on" (so their "off" can be trusted)
local function ReadForms()
    local out = {}
    if not (GetNumShapeshiftForms and GetShapeshiftFormInfo) then return out end
    local okN, num = pcall(GetNumShapeshiftForms)
    if not okN or type(num) ~= "number" or Secret(num) then return out end
    for i = 1, num do
        local ok, _, active, _, id = pcall(GetShapeshiftFormInfo, i)
        if ok and not Secret(active) and not Secret(id) then
            local name = NameOf(id)
            if name then
                out[name] = active and true or false
                if active then seenOn[name] = true end
            end
        end
    end
    return out
end

-- was the aura put on you by you (or your pet)?
local function FromMe(a)
    local src, mine = a.sourceUnit, a.isFromPlayerOrPlayerPet
    if Secret(src) or Secret(mine) then return nil end
    if mine ~= nil then return mine and true or false end
    return src == "player" or src == "pet" or src == "vehicle"
end

-- the buff of that name on you, read safely: { left = seconds or nil (no end), stk = number, dur = number }
-- false = not on you; nil = cannot be read now (combat)
-- The buff is found by its NAME, so any rank counts (Mark of the Wild rank 3 of another druid = yours of rank 2).
-- onlyMine: only a buff you put on yourself counts (cfg.buffFrom == "mine"); else anyone's counts.
local function ReadBuff(spellID, name, onlyMine)
    if InCombatLockdown() or not C_UnitAuras then return nil end
    local a
    if C_UnitAuras.GetAuraDataBySpellName and name then
        -- ("|PLAYER" = only the ones you cast)
        local ok, r = pcall(C_UnitAuras.GetAuraDataBySpellName, "player", name, onlyMine and "HELPFUL|PLAYER" or "HELPFUL")
        if not ok then return nil end
        a = r
    end
    if not a and spellID and C_UnitAuras.GetPlayerAuraBySpellID then
        local ok, r = pcall(C_UnitAuras.GetPlayerAuraBySpellID, spellID)
        if not ok then return nil end
        a = r
        if onlyMine and type(a) == "table" and not Secret(a) and FromMe(a) == false then a = nil end
    end
    if a == nil then
        -- a tracking ability (Find Herbs...): on = like a buff without an end, off = gone
        local t = TrackingState(spellID, name)
        if t then return { left = nil, dur = 0, stk = 0 } end
        -- a stance / form that is on but is not among the buffs
        if NoEnd(spellID, name) and ReadForms()[name or NameOf(spellID)] then return { left = nil, dur = 0, stk = 0 } end
        return false
    end
    if Secret(a) or type(a) ~= "table" then return nil end
    local exp, dur, stk = a.expirationTime, a.duration, a.applications
    if Secret(exp) or Secret(dur) or Secret(stk) then return nil end
    local left = (type(exp) == "number" and exp > 0) and (exp - GetTime()) or nil
    return { left = left, dur = type(dur) == "number" and dur or 0, stk = type(stk) == "number" and stk or 0 }
end

-- "Lasts 10 min." / "for 30 sec" -> seconds (nil if the description has no time)
local function DescDuration(spellID)
    if not C_Spell or not C_Spell.GetSpellDescription then return nil end
    local ok, text = pcall(C_Spell.GetSpellDescription, spellID)
    if not ok or type(text) ~= "string" or Secret(text) then return nil end
    local t = text:gsub("|4([^:;]*):[^;]*;", "%1"):lower()   -- ("1 |4hour:hrs;" -> "1 hour")
    local part = t:match("lasts%s+(.*)") or t
    local n, unit = part:match("(%d+%.?%d*)%s*(%a+)")
    n = tonumber(n)
    if not n or not unit then return nil end
    if unit:find("^hour") then return n * 3600 end
    if unit:find("^min") then return n * 60 end
    if unit:find("^sec") then return n end
    return nil
end

-- a tracker of a buff on you? (not a weapon imbue: ImbueWatch.lua has those)
function HeadsUpAuras_BuffOwns(cfg)
    if not (cfg and cfg.spellID and cfg.suppressEnabled and cfg.kind == "tracker") then return false end
    if cfg.castGroup then return false end   -- (any bandage / any potion: a plain timer, HeadsUpAuras.lua)
    if HeadsUpAuras_ImbueOwns and HeadsUpAuras_ImbueOwns(cfg) then return false end
    local name = NameOf(cfg.spellID)
    if Learned(name) or NoEnd(cfg.spellID, name) then return true end
    -- (Forever: a buff on you with stacks, from the game's own data; KnownBuffsForever.lua)
    if name and HeadsUpAurasKnownBuffs and HeadsUpAurasKnownBuffs.stacks[name] then return true end
    if HeadsUpAuras_IsTrackingSpell(cfg.spellID, name) then return true end   -- (Find Herbs...: on or off)
    local b = ReadBuff(cfg.spellID, name)
    return b and true or false
end

-- the most stacks the buff was seen with (for the stacks option of the wizard); 0 if unknown
function HeadsUpAuras_BuffStacks(cfg)
    local name = cfg and NameOf(cfg.spellID)
    local l = Learned(name)
    local known = name and HeadsUpAurasKnownBuffs and HeadsUpAurasKnownBuffs.stacks[name] or 0
    local heard = cfg and HeadsUpAuras_HeardBuff and HeadsUpAuras_HeardBuff(cfg.spellID) or 0   -- (other players, Forever)
    return math.max(l and l.stk or 0, known, heard)
end

-- how long the buff lasts, in seconds, as it was seen on you (for the "Warn me" choices of the wizard); nil if unknown
function HeadsUpAuras_BuffLength(cfg)
    local l = cfg and Learned(NameOf(cfg.spellID))
    if l and l.dur then return l.dur end
    return cfg and HeadsUpAuras_HeardBuff and select(2, HeadsUpAuras_HeardBuff(cfg.spellID)) or nil   -- (other players, Forever)
end

local function Remember(name, b)
    if not (HeadsUpAurasDB and name and b) then return end
    HeadsUpAurasDB.buffs = HeadsUpAurasDB.buffs or {}
    local l = HeadsUpAurasDB.buffs[name] or {}
    if b.dur and b.dur > 0 then l.dur = b.dur end
    if b.stk and b.stk > (l.stk or 0) then l.stk = b.stk end
    HeadsUpAurasDB.buffs[name] = l
end

-- how long to hide from now, for a buff with "left" seconds (nil left = no end: hide for a long time)
local function HideFor(c, left)
    local warn = (c.trackShow ~= "while") and (c.imbueWarn or 0) or 0
    if left == nil then return 24 * 3600 end
    return left - warn
end

local function SetUntil(ind, new)
    local now = GetTime()
    local old = ind.suppressUntil
    local running = old and old > now
    if new then
        if running and old - now > 20 * 3600 and new - now > 20 * 3600 then return false end   -- (no end: already hidden)
        if not running or math.abs(old - new) > 1.5 then ind.suppressUntil = new; return true end
    elseif running then
        ind.suppressUntil = nil; return true
    end
    return false
end

-- out of combat: make every buff tracker follow the real buff
local function Sync()
    if InCombatLockdown() then return end
    local changed = false
    local now = GetTime()
    if HeadsUpAuras_NoEndGroup then lastForms = ReadForms() end
    HeadsUpAuras_EachIndicator(function(ind)
        local c = ind.cfg
        if not (c and c.suppressEnabled and c.spellID and c.kind == "tracker") or c.castGroup then return end
        if HeadsUpAuras_ImbueOwns and HeadsUpAuras_ImbueOwns(c) then return end
        local name = NameOf(c.spellID)
        local mine = (c.buffFrom == "mine")
        local b = ReadBuff(c.spellID, name, mine)
        if b == nil then return end
        if b then Remember(name, b)
        elseif not Learned(name) and not NoEnd(c.spellID, name)
            and not (name and HeadsUpAurasKnownBuffs and HeadsUpAurasKnownBuffs.stacks[name]) and not HeadsUpAuras_IsTrackingSpell(c.spellID, name) then return end   -- not a buff we know
        -- "Also counts" (cfg.alsoCounts = { [ability name] = true }): any of those buffs is fine too;
        -- the one that lasts longest is followed
        if type(c.alsoCounts) == "table" then
            for alt in pairs(c.alsoCounts) do
                local ab = ReadBuff(nil, alt, mine)
                if ab == nil then return end
                if ab then
                    Remember(alt, ab)
                    if not b or (b.left and (ab.left == nil or ab.left > b.left)) then b = ab end
                end
            end
        end
        local new
        if b then
            local hide = HideFor(c, b.left)
            -- "also show at N stacks or fewer" (only when the buff has stacks)
            local few = c.buffStacks or 0
            if few > 0 and c.trackShow ~= "while" and b.stk > 0 and b.stk <= few then hide = 0 end
            if hide > 0 then new = now + hide end
        end
        if SetUntil(ind, new) then changed = true end
    end)
    if changed then HeadsUpAuras_RefreshAll() end
end

-- in combat: the stance bar changed. A tracked stance / form that is on hides the icon; one that was just left shows it.
local function FormSync()
    if not HeadsUpAuras_NoEndGroup then return end
    if not InCombatLockdown() then Sync() return end
    local before, forms = lastForms, ReadForms()
    lastForms = forms
    local changed = false
    local now = GetTime()
    HeadsUpAuras_EachIndicator(function(ind)
        local c = ind.cfg
        if not (c and c.suppressEnabled and c.spellID and c.kind == "tracker") or c.castGroup then return end
        local name = NameOf(c.spellID)
        if not name or not NoEnd(c.spellID, name) then return end
        local on, left = forms[name], before[name] and forms[name] == false
        if type(c.alsoCounts) == "table" then
            for alt in pairs(c.alsoCounts) do
                on = on or forms[alt]
                left = left or (before[alt] and forms[alt] == false)
            end
        end
        if on then
            if SetUntil(ind, now + HideFor(c, nil)) then changed = true end
        elseif left then
            if SetUntil(ind, nil) then changed = true end
        end
    end)
    if changed then HeadsUpAuras_RefreshAll() end
end

-- after a cast of a buff ability (in combat too): the timer runs for the real length of the buff
local function AfterCast(spellID)
    local castName = NameOf(spellID)
    if not castName then return end
    local group = NoEnd(spellID, castName)
    -- (casting a form that is on turns it off)
    local turnedOff = group and seenOn[castName] and ReadForms()[castName] == false
    local changed = false
    local now = GetTime()
    HeadsUpAuras_EachIndicator(function(ind)
        local c = ind.cfg
        if not (c and c.suppressEnabled and c.spellID and c.kind == "tracker") or c.castGroup then return end
        local alt = type(c.alsoCounts) == "table" and c.alsoCounts[castName]
        if NameOf(c.spellID) ~= castName and not alt then
            -- another one of the same group (one aspect takes the place of the other): the tracked one is gone
            if group and InCombatLockdown() and NoEnd(c.spellID) == group and SetUntil(ind, nil) then changed = true end
            return
        end
        if HeadsUpAuras_ImbueOwns and HeadsUpAuras_ImbueOwns(c) then return end
        local l = Learned(castName)
        if turnedOff then
            if SetUntil(ind, nil) then changed = true end
            return
        end
        local dur = l and l.dur
        if not dur and not group then   -- (a time in the text of an aspect is not its length)
            dur = HeadsUpAuras_HeardBuff and select(2, HeadsUpAuras_HeardBuff(spellID)) or DescDuration(spellID)
        end
        -- a tracking ability (Find Herbs...) has no end: hidden until it is turned off (death...)
        local tracking = not dur and HeadsUpAuras_IsTrackingSpell(spellID, castName)
        if not dur and not tracking and not group then return end
        if not l and not InCombatLockdown() then return end   -- out of combat Sync reads the real buff
        local hide = HideFor(c, dur)   -- (dur nil = no end)
        if SetUntil(ind, hide > 0 and (now + hide) or nil) then changed = true end
    end)
    if changed then HeadsUpAuras_RefreshAll() end
end

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, ...)
    local ok, err = pcall(function(...)
        if event == "UNIT_SPELLCAST_SUCCEEDED" then
            local _, _, spellID = ...
            if type(spellID) == "number" and not Secret(spellID) then
                -- a moment later: after the core started its own timer, and the buff is on
                C_Timer.After(0.3, function()
                    pcall(AfterCast, spellID)
                    pcall(Sync)
                end)
            end
        elseif event == "PLAYER_ENTERING_WORLD" then
            C_Timer.After(1.5, function() pcall(Sync) pcall(FormSync) end)   -- after the auras are built
        elseif event == "UPDATE_SHAPESHIFT_FORM" then
            C_Timer.After(0.2, function() pcall(FormSync) end)   -- a stance / form was taken or left
        elseif event == "MINIMAP_UPDATE_TRACKING" then
            C_Timer.After(0.2, function() pcall(Sync) end)   -- a tracking (Find Herbs...) was turned on or off
        elseif event == "PLAYER_REGEN_ENABLED" then
            C_Timer.After(0.2, function() pcall(Sync) end)   -- the fight is over: the buffs can be read again
        else
            Sync()
        end
    end, ...)
    if not ok and HeadsUpAuras_Log then HeadsUpAuras_Log("buff-error", tostring(err)) end
end)

pcall(frame.RegisterEvent, frame, "PLAYER_ENTERING_WORLD")
pcall(frame.RegisterEvent, frame, "PLAYER_REGEN_ENABLED")
pcall(frame.RegisterEvent, frame, "MINIMAP_UPDATE_TRACKING")
if HeadsUpAuras_NoEndGroup then pcall(frame.RegisterEvent, frame, "UPDATE_SHAPESHIFT_FORM") end   -- (Forever only)
pcall(frame.RegisterUnitEvent, frame, "UNIT_AURA", "player")
pcall(frame.RegisterUnitEvent, frame, "UNIT_SPELLCAST_SUCCEEDED", "player")

-- the countdown has no event: look every 3 seconds out of combat (changes nothing unless it differs)
C_Timer.NewTicker(3, function() pcall(Sync) end)
