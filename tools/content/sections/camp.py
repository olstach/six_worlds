"""Camp activities (resources/data/camp_activities.json), grouped by their
category. The name, the menu's description and effect line, and the message
the camp log shows are writing; what the activity does is its effect list,
shown as one context line (who can do it, what it costs)."""
from ..model import Entry, Field, Group

TITLE = "Camp"
FILE = "resources/data/camp_activities.json"


def _context(a: dict) -> str:
    """One terse line: the skills it asks, its costs, stub."""
    parts = []
    req = a.get("skill_req") or {}
    if req:
        parts.append(" + ".join(f"{k} {v}" for k, v in req.items()))
    for alt in a.get("skill_req_any") or []:
        parts.append("or " + " + ".join(f"{k} {v}" for k, v in alt.items()))
    if a.get("skill_req_any_weapon"):
        parts.append(f"any weapon {a['skill_req_any_weapon']}")
    if a.get("unlock_req"):
        parts.append(f"needs {a['unlock_req']}")
    costs = a.get("costs") or {}
    if costs:
        parts.append("costs " + ", ".join(f"{v} {k}" for k, v in costs.items()))
    if a.get("stub"):
        parts.append("stub")
    return " · ".join(parts).replace("\n", " ").replace("`", "'")


def build(ds) -> Group:
    rows = ds.get(FILE).get("activities", [])
    by_cat: dict = {}
    for i, a in enumerate(rows):
        if isinstance(a, dict):
            by_cat.setdefault(a.get("category", "other"), []).append((i, a))
    top = Group(TITLE, 1)
    for cat, items in by_cat.items():
        g = Group(str(cat).replace("_", " ").capitalize(), 2, str(cat))
        for i, a in items:
            aid = str(a.get("id", i))
            g.entries.append(Entry(
                key=f"camp:{aid}", title=a.get("name", aid), ident=aid,
                title_path=(FILE, "activities", i, "name"), context=_context(a),
                fields=[Field("desc", a.get("description", ""), "text",
                              (FILE, "activities", i, "description")),
                        Field("effect", a.get("effect_desc", ""), "text",
                              (FILE, "activities", i, "effect_desc")),
                        Field("message", a.get("message", ""), "text",
                              (FILE, "activities", i, "message"))]))
        top.groups.append(g)
    return top
