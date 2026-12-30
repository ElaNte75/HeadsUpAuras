"""
Builds HeadsUpAuras/KnownBuffsForever.lua from the data of WoW Forever, so the add-on does not have to learn them first:
  * stacks: the buffs an ability puts on its caster that have stacks or charges (Lightning Shield 3, Inner Fire 20...);
  * imbues: which enchant every rank of a weapon imbue puts on the weapon (Rockbiter Weapon rank 1 = 29...).

Run it again after each Forever patch, with the build that is live:
    python tools/make_buffs_forever.py 1.60.1.71619
"""
import datetime
import os
import sys

from make_durations_forever import APPLY_AURA, CLASS_BIT, CLASS_SKILLS, HERE, table
from make_durations import CLASS, SKIP

OUT = os.path.join(HERE, "..", "HeadsUpAuras", "KnownBuffsForever.lua")
IMBUE = "360"      # the effect "enchant the weapon you hold" (its value is the enchant)
CASTER = {0, 1}    # the caster only: a buff that can go on a friend (Earth Shield) is not one to follow on you


def main(build):
    names = {int(r["ID"]): r["Name_lang"] for r in table(build, "SpellName")}
    effects = {}
    for r in table(build, "SpellEffect"):
        effects.setdefault(int(r["SpellID"]), []).append(r)
    class_lines = {r["ID"] for r in table(build, "SkillLine") if r["CategoryID"] == CLASS_SKILLS}
    class_set = {int(r["SpellID"]): int(r["SpellClassSet"]) for r in table(build, "SpellClassOptions")}
    learnable = set()
    for r in table(build, "SkillLineAbility"):
        spell = int(r["Spell"])
        token = CLASS_BIT.get(int(r["ClassMask"]))
        if not token and r["ClassMask"] == "0" and r["SkillLine"] in class_lines:
            token = CLASS.get(class_set.get(spell))
        if token and names.get(spell) and not SKIP.search(names[spell]):
            learnable.add(spell)

    stacks, imbues = {}, {}
    for r in table(build, "SpellAuraOptions"):
        spell = int(r["SpellID"])
        most = max(int(r["CumulativeAura"]), int(r["ProcCharges"]))
        parts = effects.get(spell, [])
        # (an ability that also hits an enemy is left out: what stacks may be on the enemy)
        if spell in learnable and most > 1 and any(e["Effect"] == APPLY_AURA for e in parts) and all(
                {int(e["ImplicitTarget_0"]), int(e["ImplicitTarget_1"])} <= CASTER for e in parts):
            stacks[names[spell]] = max(most, stacks.get(names[spell], 0))
    for spell in learnable:
        for e in effects.get(spell, []):
            if e["Effect"] == IMBUE:
                imbues[spell] = int(e["EffectMiscValue_0"])

    lines = [
        "-- HeadsUp Auras: stacks of buffs and enchants of weapon imbues in WoW FOREVER.",
        "-- MADE BY tools/make_buffs_forever.py FROM THE GAME'S OWN DATA (build %s): do not edit by hand." % build,
        "-- Made on %s. On retail this file does nothing." % datetime.date.today(),
        "",
        "local build = select(4, GetBuildInfo())",
        "local isForever = (WOW_PROJECT_CAMELOT and WOW_PROJECT_ID == WOW_PROJECT_CAMELOT)",
        "    or (build and build >= 16000 and build < 20000)",
        "if not isForever then return end",
        "",
        "HeadsUpAurasKnownBuffs = {",
        "    stacks = {   -- [ability name] = most stacks / charges of the buff it puts on you",
    ]
    lines += ["        [\"%s\"] = %d," % (n, stacks[n]) for n in sorted(stacks)]
    lines += ["    },", "    imbues = {   -- [spell id of a rank] = enchant id on the weapon"]
    lines += ["        [%d] = %d,   -- %s" % (s, imbues[s], names[s]) for s in sorted(imbues, key=lambda s: (names[s], s))]
    lines += ["    },", "}"]
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    print("wrote", len(stacks), "stacks,", len(imbues), "imbues ->", os.path.normpath(OUT))


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("give the live Forever build, e.g. python tools/make_buffs_forever.py 1.60.1.71619")
    sys.exit(main(sys.argv[1]))
