-- HeadsUp Auras: stacks of buffs and enchants of weapon imbues in WoW FOREVER.
-- MADE BY tools/make_buffs_forever.py FROM THE GAME'S OWN DATA (build 1.60.1.71619): do not edit by hand.
-- Made on 2026-12-30. On retail this file does nothing.

local build = select(4, GetBuildInfo())
local isForever = (WOW_PROJECT_CAMELOT and WOW_PROJECT_ID == WOW_PROJECT_CAMELOT)
    or (build and build >= 16000 and build < 20000)
if not isForever then return end

HeadsUpAurasKnownBuffs = {
    stacks = {   -- [ability name] = most stacks / charges of the buff it puts on you
        ["Combustion"] = 3,
        ["Elune's Grace"] = 3,
        ["Holy Shield"] = 4,
        ["Inner Fire"] = 20,
        ["Lightning Shield"] = 3,
        ["Reckless Swings"] = 4,
        ["Retaliation"] = 30,
        ["Shadowguard"] = 3,
        ["Shield Block"] = 2,
        ["Sweeping Strikes"] = 5,
        ["Water Shield"] = 3,
    },
    imbues = {   -- [spell id of a rank] = enchant id on the weapon
        [8024] = 5,   -- Flametongue Weapon
        [8027] = 4,   -- Flametongue Weapon
        [8030] = 3,   -- Flametongue Weapon
        [16339] = 523,   -- Flametongue Weapon
        [16341] = 1665,   -- Flametongue Weapon
        [16342] = 1666,   -- Flametongue Weapon
        [8033] = 2,   -- Frostbrand Weapon
        [8038] = 12,   -- Frostbrand Weapon
        [10456] = 524,   -- Frostbrand Weapon
        [16355] = 1667,   -- Frostbrand Weapon
        [16356] = 1668,   -- Frostbrand Weapon
        [8017] = 29,   -- Rockbiter Weapon
        [8018] = 6,   -- Rockbiter Weapon
        [8019] = 1,   -- Rockbiter Weapon
        [10399] = 503,   -- Rockbiter Weapon
        [16314] = 1663,   -- Rockbiter Weapon
        [16315] = 683,   -- Rockbiter Weapon
        [16316] = 1664,   -- Rockbiter Weapon
        [8232] = 283,   -- Windfury Weapon
        [8235] = 284,   -- Windfury Weapon
        [10486] = 525,   -- Windfury Weapon
        [16362] = 1669,   -- Windfury Weapon
    },
}
