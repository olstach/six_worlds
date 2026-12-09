"""What is wrong with an entry's rules text, one line each (validate_data.py
runs this over every entry; tools/test_rules_text.py too).

    draft words every part       nothing comes out as ⟨unworded: ...⟩
    draft tokens resolve         paths, statuses, terms, carried auras
    description tokens resolve   a hand-edit that breaks a token fails
    description not stale        written against data that has since changed
"""
from . import catalog, containers, effects, states, tokens, words


class Checker:
    def __init__(self):
        self.terms = words.glossary()
        self.auras = catalog.entries("aura")
        self.record = states.load_record()
        self.statuses = effects.status_ids()

    def known_statuses(self, eid: str, entry: dict) -> set:
        """Every status id, and this entry's own: a technique's
        (technique:<id>.<key>) and an item's inline one (item:<id>)."""
        own = {"technique:%s.%s" % (eid, k) for k in ((entry.get("technique") or {}).get("statuses") or {})}
        if isinstance(entry.get("status"), dict):
            own.add("item:" + eid)
        return self.statuses | own

    def problems(self, kind: str, eid: str, entry: dict) -> list:
        out = []
        known = self.known_statuses(eid, entry)
        draft = containers.describe(kind, entry, eid)
        if "⟨unworded" in draft:
            out.append("the generator cannot word all of it: " + draft)
        for p in tokens.problems(draft, entry, known, self.terms, self.auras):
            out.append("draft " + p)
        for p in tokens.problems(str(entry.get("description", "")), entry, known, self.terms, self.auras):
            out.append("description " + p)
        if states.state(kind, eid, entry, self.record) == states.STALE:
            out.append("the description is stale: the data changed since it was written "
                       "(tools/rules_text.py --entry %s:%s)" % (kind, eid))
        return out

    def all_problems(self) -> list:
        out = []
        for kind in catalog.KINDS:
            entries = catalog.entries(kind)
            for eid in (self.record.get(kind) or {}):
                if eid not in entries:
                    out.append("descriptions_record.json names %s '%s', which does not exist" % (kind, eid))
            for eid, e in entries.items():
                out += ["%s '%s': %s" % (kind, eid, p) for p in self.problems(kind, eid, e)]
        return out
