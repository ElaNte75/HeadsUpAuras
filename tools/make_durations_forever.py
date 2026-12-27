"""
Builds HeadsUpAuras/KnownDurationsForever.lua: the same as KnownDurations.lua (see make_durations.py), but from the
data of WoW Forever, where most abilities last a different time than in retail and every rank is a spell of its own.

Only abilities a player can learn are used (SkillLineAbility, one class each), so spells of monsters with the
same name do not mix in. When the ranks of an ability last different times, each rank keeps its own.

Run it again after each Forever patch, with the build that is live (see https://wago.tools/builds):
    python tools/make_durations_forever.py 1.60.1.71619
"""
import csv
import datetime
import os
import sys
import urllib.request

from make_durations import CLASS, ENEMY, SKIP

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "HeadsUpAuras", "KnownDurationsForever.lua")
CLASS_BIT = {1: "WARRIOR", 2: "PALADIN", 4: "HUNTER", 8: "ROGUE", 16: "PRIEST", 64: "SHAMAN", 128: "MAGE",
             256: "WARLOCK", 1024: "DRUID"}
FRIEND = {1, 20, 21, 30, 31, 35, 45, 56, 57, 61}   # the caster, a friend, the party / raid: a buff you can have on you
APPLY_AURA, GROUND_AREAS, TRIGGER, PARTY_AURA = "6", ("27", "179"), "64", "35"
TAUNT = 11
CLASS_SKILLS = "7"                        # the skill lines that belong to a class (not weapons, professions...)
PERIODIC_TRIGGER = 23                     # a channel that fires another spell every second (Arcane Missiles)
MIN_SECONDS, MAX_SECONDS = 2, 3 * 3600    # (the longest time the settings accept is 3 hours)


def table(build, name):
    folder = os.path.join(HERE, "cache", "forever", build)
    os.makedirs(folder, exist_ok=True)
    path = os.path.join(folder, name + ".csv")
    if not os.path.exists(path):
        print("downloading", name, "...")
        url = "https://wago.tools/db2/%s/csv?build=%s" % (name, build)
        request = urllib.request.Request(url, headers={"User-Agent": "HeadsUp-tools"})
        with urllib.request.urlopen(request, timeout=300) as response:
            data = response.read()
        with open(path, "wb") as f:
            f.write(data)
    with open(path, encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f))


def number(value):
    return ("%d" % value) if value == int(value) else ("%.1f" % value)


def main(build):
    names = {int(r["ID"]): r["Name_lang"] for r in table(build, "SpellName")}
    seconds_of = {int(r["ID"]): int(r["Duration"]) for r in table(build, "SpellDuration")}
    index = {int(r["SpellID"]): int(r["DurationIndex"]) for r in table(build, "SpellMisc") if r["DifficultyID"] == "0"}
    effects = {}
    for r in table(build, "SpellEffect"):
        if r["DifficultyID"] in ("0", ""):
            effects.setdefault(int(r["SpellID"]), []).append(r)

    def side_of(spell):
        """Where the aura of the spell sits: "enemy", "self", or None when it leaves nothing to follow."""
        friend = False
        for r in effects.get(spell, []):
            aura = int(r["EffectAura"] or 0)
            targets = {int(r["ImplicitTarget_0"]), int(r["ImplicitTarget_1"])}
            if r["Effect"] == APPLY_AURA and aura != TAUNT and targets & ENEMY:
                return "enemy"
            if r["Effect"] in GROUND_AREAS and targets & ENEMY:   # (Blizzard, Consecration...)
                return "enemy"
            if r["Effect"] == APPLY_AURA and aura == PERIODIC_TRIGGER:
                fired = effects.get(int(r["EffectTriggerSpell"] or 0), [])
                if any({int(f["ImplicitTarget_0"]), int(f["ImplicitTarget_1"])} & ENEMY for f in fired):
                    return "enemy"
            if (r["Effect"] == APPLY_AURA and targets & FRIEND) or r["Effect"] == PARTY_AURA:
                friend = True
        return "self" if friend else None

    def own(spell):
        ms = seconds_of.get(index.get(spell, 0), 0)
        side = side_of(spell)
        if side and MIN_SECONDS * 1000 <= ms <= MAX_SECONDS * 1000:
            return ms / 1000.0, side
        return None

    class_lines = {r["ID"] for r in table(build, "SkillLine") if r["CategoryID"] == CLASS_SKILLS}
    class_set = {int(r["SpellID"]): int(r["SpellClassSet"]) for r in table(build, "SpellClassOptions")}
    learnable = {}
    for r in table(build, "SkillLineAbility"):
        token, spell = CLASS_BIT.get(int(r["ClassMask"])), int(r["Spell"])
        if not token and r["ClassMask"] == "0" and r["SkillLine"] in class_lines:
            token = CLASS.get(class_set.get(spell))      # (a talent: the class is written on the spell itself)
        name = names.get(spell, "")
        if token and name and not SKIP.search(name):
            learnable.setdefault(token, {}).setdefault(name, set()).add(spell)

    result = {}
    for token, by_name in learnable.items():
        for name, spells in by_name.items():
            found = {}
            for spell in spells:
                value = own(spell)
                for r in effects.get(spell, []):    # (without an effect of its own: the one of a spell it triggers)
                    if not value and r["Effect"] == TRIGGER:
                        value = own(int(r["EffectTriggerSpell"] or 0))
                if value:
                    found[spell] = value
            if not found:
                continue
            sides = [s for _, s in found.values()]
            side = "enemy" if "enemy" in sides else "self"
            ranks = {i: v for i, (v, s) in found.items() if s == side}
            values = list(ranks.values())
            common = max(set(values), key=lambda v: (values.count(v), v))
            result.setdefault(token, {})[name] = (common, side, {i: v for i, v in ranks.items() if v != common})

    lines = [
        "-- HeadsUp Auras: how long the effect of an ability lasts in WoW FOREVER, per class, in seconds.",
        "-- MADE BY tools/make_durations_forever.py FROM THE GAME'S OWN DATA (build %s): do not edit by hand." % build,
        "-- Made on %s. It takes the place of the retail list (KnownDurations.lua); on retail this file does nothing."
        % datetime.date.today(),
        "-- Format: [\"Ability name\"] = { seconds, \"enemy\" or \"self\", { [spell id of a rank] = its own seconds } }",
        "",
        "local build = select(4, GetBuildInfo())",
        "local isForever = (WOW_PROJECT_CAMELOT and WOW_PROJECT_ID == WOW_PROJECT_CAMELOT)",
        "    or (build and build >= 16000 and build < 20000)",
        "if not isForever then return end",
        "",
        "HeadsUpAurasDurations = {",
    ]
    total = 0
    for token in sorted(result):
        lines.append("    %s = {" % token)
        for name in sorted(result[token]):
            value, side, ranks = result[token][name]
            extra = ""
            if ranks:
                extra = ", { %s }" % ", ".join("[%d] = %s" % (i, number(ranks[i])) for i in sorted(ranks))
            safe = name.replace("\\", "\\\\").replace("\"", "\\\"")
            lines.append("        [\"%s\"] = { %s, \"%s\"%s }," % (safe, number(value), side, extra))
            total += 1
        lines.append("    },")
    lines.append("}")
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    print("wrote", total, "abilities in", len(result), "classes ->", os.path.normpath(OUT))


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("give the live Forever build, e.g. python tools/make_durations_forever.py 1.60.1.71619")
    sys.exit(main(sys.argv[1]))
