#!/usr/bin/env python3
"""Tidy tabs into groups (Settings › Tabs), in a hidden probe: Tidy Tabs
sorts the loose tabs into named groups in one step for ⌘Z, and a group just
made is offered a name.

Build first (`./build.sh`), then `python3 Tests/tidy_tabs.py`. It uses the
split suite's harness: started hidden, no window made or shown, everything
removed afterwards. The Mac's own model is never asked: the bench's
`smallmodel` stands in for it, so the answers are the same on every Mac.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("tidy-tabs")
t = sv.T()


def model(**f): return sv.cmd({"do": "smallmodel", **f})
def state(): return sv.cmd({"do": "picked", "action": "state"})
def groups(): return {g["name"]: g["tabs"] for g in sv.cmd({"do": "group"})["groups"]}
def pages(*names): return [sv.page(n) for n in names]


def wait(done, within=5):
    until = time.time() + within
    while time.time() < until:
        a = model()
        if done(a): return a
        time.sleep(0.05)
    return model()


def tidy(**f):
    model(tidy=True, **f)
    return wait(lambda a: not a["working"])


def start(on=True):
    sv.setup(sidebar=True, **{"tabs.undoReopens": True, "tabs.tidyGroups": on}); sv.launch()


def case_switch():
    """nothing of it until the switch is on"""
    start(on=False)
    ids = pages("cooking-soup", "cooking-bread", "travel-rome")
    a = model(names=["Cooking"], tidy=True)
    t.ok("off: not in the menu", a["menu"] == [], a["menu"])
    t.ok("off: chosen anyway, nothing happens", not a["working"] and groups() == {}, groups())
    sv.cmd({"do": "group", "id": ids[0], "new": True})
    t.ok("off: the model was never asked", model()["asked"] == [], model()["asked"])
    a = model(on=True)
    t.ok("on: in the menu", a["menu"] == [True], a["menu"])


def case_tidy():
    """loose tabs into groups, and everything else left alone"""
    start()
    pin, old, soup, rome, bread, news, paris = pages(
        "cooking-pin", "cooking-old", "cooking-soup", "travel-rome", "cooking-bread", "news", "travel-paris")
    sv.cmd({"do": "pin", "id": pin})
    sv.cmd({"do": "group", "id": old, "new": True, "name": "Mine"})
    before = state()
    a = tidy(names=["Cooking", "Travel", "Music"], invents=True)
    g = groups()
    t.ok("two groups, in the row's order", g.get("Cooking") == [soup, bread] and g.get("Travel") == [rome, paris], g)
    t.ok("no group for nothing, or for a name made up", set(g) == {"Mine", "Cooking", "Travel"}, g)
    t.ok("a tab grouped before stays in its group", g.get("Mine") == [old], g)
    st = state()
    t.ok("none closed, none twice", sorted(st["row"]) == sorted(before["row"]), st["row"])
    t.ok("the pin and the odd one out stay out", not st["groupOf"].get(pin) and not st["groupOf"].get(news), st["groupOf"])
    t.ok("no name field opens", not a["naming"], a)
    asked = "\n".join(a["asked"])
    t.ok("only loose tabs were asked about", "cooking-soup" in asked and "cooking-pin" not in asked and "cooking-old" not in asked, asked)
    t.ok("one step to undo", st["canUndo"], st)
    st = sv.cmd({"do": "picked", "action": "undo"})
    t.ok("undone whole", (st["row"], st["groupOf"], st["groups"]) == (before["row"], before["groupOf"], before["groups"]), st)

    tidy(names=["Cooking"])
    more = pages("cooking-rice", "cooking-stew")
    tidy(names=["cooking"])
    g = groups()
    t.ok("tidied again: the group of that name takes them", set(more) <= set(g.get("Cooking", [])) and "cooking" not in g, g)


def case_meanwhile():
    """the row changed while the model was thinking"""
    start()
    soup, bread, rice, rome, paris = pages("cooking-soup", "cooking-bread", "cooking-rice", "travel-rome", "travel-paris")
    a = model(names=["Cooking", "Travel"], wait=2.5, tidy=True)
    t.ok("thinking: not to be chosen twice", a["working"] and a["menu"] == [False], a)
    sv.sp("close", id=bread)
    sv.cmd({"do": "group", "id": rome, "new": True, "name": "Mine"})
    a = wait(lambda a: not a["working"]); g = groups()
    t.ok("the closed tab is dropped, the rest grouped", g.get("Cooking") == [soup, rice], g)
    t.ok("one left of a group makes none", "Travel" not in g and g.get("Mine") == [rome], g)
    sv.page("news"); before = groups()
    a = tidy(none=True)
    t.ok("no answer: nothing moves, and it says so", groups() == before and "couldn" in a["said"], a["said"])


def case_name():
    """a new group's name"""
    start()
    soup, bread, rome, paris, news = pages("cooking-soup", "cooking-bread", "travel-rome", "travel-paris", "news")

    def new(*ids):
        sv.sp("pick", ids=list(ids))
        sv.cmd({"do": "picked", "action": "group", "new": True, "naming": True})

    model(names=["Baking"], wait=1.5)
    new(soup, bread)
    a = model()
    t.ok("opens as before, its name to be typed", a["naming"] and "Group 1" in groups(), groups())
    a = wait(lambda a: a["offer"]); time.sleep(0.4); a = model()
    t.ok("the name is offered", a["offer"] == "Baking", a)
    t.ok("asked about both tabs", "cooking-soup" in a["asked"][-1] and "cooking-bread" in a["asked"][-1], a["asked"])
    t.ok("only offered: the group isn't renamed by itself", "Group 1" in groups(), groups())
    print("   field:", repr(a["field"]), "selected:", a["selected"])
    t.ok("in the field, selected", a["field"] == "Baking" and a["selected"] == 6, a)

    model(names=["Trips"], wait=1.5)
    new(rome, paris); time.sleep(1.0)
    model(type="My")
    time.sleep(1.5); a = model()
    print("   field:", repr(a["field"]))
    t.ok("typed meanwhile: what was typed stays", a["field"] == "My", a)

    model(names=["Late"], wait=1.5)
    sv.cmd({"do": "group", "id": news, "new": True})
    time.sleep(2.2); a = model()
    t.ok("the field left: no offer comes after", a["offer"] == "" and not a["naming"], a)


only = sys.argv[1:]
try:
    for case in (case_switch, case_tidy, case_meanwhile, case_name):
        if only and case.__name__[5:] not in only: continue
        print(f"\n{case.__name__[5:]}: {case.__doc__}")
        case()
finally:
    sv.finish()
t.done()
sys.exit(1 if t.failed else 0)
