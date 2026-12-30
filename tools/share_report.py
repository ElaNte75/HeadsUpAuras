"""
What the players of WoW Forever reported (HeadsUpAuras/ForeverShare.lua), next to what the add-on already knows.
RUN IT BEFORE EVERY UPDATE of the add-on:

    python tools/share_report.py "D:/.../World of Warcraft/_forever_" 1.60.1.71619

It reads HeadsUpAurasShareDB from the SavedVariables of every account there (log out or /reload first: the game writes the
file only then) and prints, for each class, what is NEW or DIFFERENT, and by how many players it was reported.
Nothing is changed: what is right goes into the data files by hand or through the make_*_forever.py tools.
"""
import glob
import os
import re
import sys

from make_durations_forever import HERE, table

NOTE = re.compile(r'\["([BIGD];[A-Z]+;[\d;]+;[a-z]{8})"\]')


def known():
    """The lists of the add-on for Forever, read by running their Lua files."""
    from lupa.lua51 import LuaRuntime
    lua = LuaRuntime()
    lua.execute("function GetBuildInfo() return '', '', '', 16001 end")
    for name in ("KnownDurationsForever.lua", "KnownBuffsForever.lua"):
        with open(os.path.join(HERE, "..", "HeadsUpAuras", name), encoding="utf-8") as f:
            lua.execute(f.read())
    g = lua.globals()
    lengths = {}
    for token, spells in g.HeadsUpAurasDurations.items():
        for name, v in spells.items():
            lengths[(token, name)] = (v[1], dict(v[3].items()) if v[3] else {})
    return lengths, dict(g.HeadsUpAurasKnownBuffs.stacks.items()), dict(g.HeadsUpAurasKnownBuffs.imbues.items())


def main(folder, build):
    files = glob.glob(os.path.join(folder, "WTF", "Account", "*", "SavedVariables", "HeadsUpAuras.lua"))
    notes, own = set(), set()
    for path in files:
        with open(path, encoding="utf-8", errors="replace") as f:
            text = f.read()
        part = text.find("HeadsUpAurasShareDB")
        if part >= 0:
            notes |= set(NOTE.findall(text[part:]))
            own |= set(re.findall(r'\["me"\] = "([a-z]{8})"', text[part:]))
    players = {n.rsplit(";", 1)[1] for n in notes}
    print("%d notes from %d players (%d of them you)" % (len(notes), len(players), len(players & own)))
    if not notes:
        return
    names = {int(r["ID"]): r["Name_lang"] for r in table(build, "SpellName")}
    lengths, stacks, imbues = known()
    said = {}
    for n in notes:
        fact, token = n.rsplit(";", 1)
        said.setdefault(fact, set()).add(token)

    lines, same = [], 0
    for fact, tokens in said.items():
        f = fact.split(";")
        kind, token, spell = f[0], f[1], int(f[2])
        name = names.get(spell, "?")
        what = None
        if kind == "G":
            what = "LIGHTS UP"
        elif kind == "I":
            if imbues.get(spell) != int(f[3]):
                what = "imbue: enchant %s (we have %s)" % (f[3], imbues.get(spell))
        elif kind == "D":
            what = "after death: " + ("kept" if f[3] == "1" else "lost")
        else:
            buff, dur, stk = int(f[3]), int(f[4]), int(f[5])
            if names.get(buff) != name:
                what = "puts on you %s (%d), %d s, %d stacks" % (names.get(buff, "?"), buff, dur, stk)
            else:
                base, ranks = lengths.get((token, name), (None, {}))
                have = ranks.get(spell, base)
                new = []
                if dur and (have is None or abs(have - dur) > 1):
                    new.append("lasts %d s (we have %s)" % (dur, have))
                if stk > max(stacks.get(name, 0), 1):
                    new.append("%d stacks (we have %s)" % (stk, stacks.get(name)))
                what = ", ".join(new)
        if what:
            lines.append((token, name, spell, kind, what, len(tokens), bool(tokens & own)))
        else:
            same += 1
    print("%d facts agree with what we have; %d are new or different:" % (same, len(lines)))
    last = None
    for token, name, spell, kind, what, count, mine in sorted(lines):
        if token != last:
            print("\n" + token)
            last = token
        print("  %-28s %-8d %s  [%d player%s%s]" % (name, spell, what, count, "" if count == 1 else "s", ", you too" if mine else ""))


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    sys.exit(main(sys.argv[1], sys.argv[2]))
