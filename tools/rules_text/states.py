"""Description states (spec 5.2): is an entry's `description` what its data
says?

    generated     the description is the generator's draft, word for word
    hand-written  someone wrote it, against the data as it is now
    stale         someone wrote it, and the data has changed since
    untriaged     it differs from the draft and nobody has said it is right

Olaf's ruling: a stale description fails verification, or the
discrepancies pile up. Untriaged is today's backlog (every description
written before the generator) and does not fail; phase 4's review queue
works through it, keeping, replacing or moving each one to flavor.

The record of hand-written descriptions is tools/descriptions_record.json:

    {"perk": {"parry": "<fingerprint of the data it was written against>"}}

A fingerprint is a hash of the entry without its writing fields, so a change
to a number, an effect or a condition makes the description stale, and a
change to the flavor or a note does not. The record is kept apart from
tools/content_base.json, which content_sync rewrites as a whole.
"""
import hashlib
import json
import os

from . import containers, tokens

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
RECORD = os.path.join(ROOT, "tools", "descriptions_record.json")

# Fields that are writing, not rules: a change to them leaves a description
# true. Keys starting with "_" are comments.
WRITING = {"name", "description", "flavor", "notes", "icon", "todo", "theme"}

GENERATED, HAND, STALE, UNTRIAGED, NONE = "generated", "hand-written", "stale", "untriaged", "none"


def fingerprint(entry: dict) -> str:
    rules = {k: v for k, v in entry.items() if k not in WRITING and not k.startswith("_")}
    text = json.dumps(rules, sort_keys=True, ensure_ascii=False, separators=(",", ":"))
    return hashlib.sha1(text.encode("utf-8")).hexdigest()[:16]


def load_record(path: str = RECORD) -> dict:
    if not os.path.isfile(path):
        return {}
    with open(path, encoding="utf-8") as fh:
        return json.load(fh)


def save_record(record: dict, path: str = RECORD) -> None:
    with open(path, "w", encoding="utf-8") as fh:
        json.dump(record, fh, indent="\t", ensure_ascii=False, sort_keys=True)
        fh.write("\n")


def state(kind: str, eid: str, entry: dict, record: dict) -> str:
    desc = entry.get("description")
    if not desc:
        return NONE
    draft = containers.describe(kind, entry, eid)
    if desc == draft or desc == tokens.plain(draft):
        return GENERATED
    written = (record.get(kind) or {}).get(eid)
    if written is None:
        return UNTRIAGED
    return HAND if written == fingerprint(entry) else STALE


def mark_written(record: dict, kind: str, eid: str, entry: dict) -> None:
    """Record that the description of kind:eid is right for the data as it is."""
    record.setdefault(kind, {})[eid] = fingerprint(entry)
