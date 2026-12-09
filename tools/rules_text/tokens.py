"""Tokens: the moving parts of a description (spec 5.4).

    {twice your spellpower|effects.0.amount}   words, and a path into the entry
    {Burning|status:Burning}                   a keyword: a status by its id
    {stacks|term:stacks}                       a glossary term

The editor and CONTENT.md show the words; the game shows the words, the
number the path resolves to, and a hover. A path is dot-separated keys into
the entry's own data, a number indexing a list.
"""
import re

# One token: braces, words (no brace or bar inside), a bar, a reference.
TOKEN = re.compile(r"\{([^{}|]+)\|([^{}|]+)\}")
# A reference "kind:name"; anything else is a path into the entry itself.
#   status:<id>             a status (keyword)
#   term:<name>             a glossary term
#   aura:<id>.<path>        a number in another entry: an aura a status or perk carries
KINDS = ("status", "term", "aura")


class Token:
    def __init__(self, words: str, ref: str, start: int, end: int):
        self.words = words
        self.ref = ref
        self.start = start
        self.end = end

    @property
    def kind(self) -> str:
        """'status', 'term' or 'path'."""
        head, sep, _rest = self.ref.partition(":")
        return head if sep and head in KINDS else "path"

    @property
    def name(self) -> str:
        """The status id, the term, or the path itself."""
        return self.ref.partition(":")[2] if self.kind != "path" else self.ref

    def __repr__(self) -> str:
        return "Token(%r, %r)" % (self.words, self.ref)


def parse(text: str) -> list:
    """Every token in `text`, in order."""
    return [Token(m.group(1), m.group(2), m.start(), m.end()) for m in TOKEN.finditer(text or "")]


def plain(text: str) -> str:
    """The text as the editor reads it: each token becomes its words."""
    return TOKEN.sub(lambda m: m.group(1), text or "")


def token(words: str, ref: str) -> str:
    """Write one token."""
    return "{%s|%s}" % (words, ref)


def resolve(entry, path: str):
    """The value at `path` in `entry`, or raise KeyError."""
    node = entry
    for part in path.split("."):
        if isinstance(node, list):
            if not part.isdigit() or int(part) >= len(node):
                raise KeyError(path)
            node = node[int(part)]
        elif isinstance(node, dict):
            if part not in node:
                raise KeyError(path)
            node = node[part]
        else:
            raise KeyError(path)
    return node


def problems(text: str, entry, statuses=(), terms=(), auras=None) -> list:
    """What is wrong with the tokens of `text`, one line each: a path that
    does not resolve in `entry`, a status or term that does not exist, a
    brace left unclosed."""
    out = []
    for t in parse(text):
        if t.kind == "path":
            try:
                resolve(entry, t.name)
            except KeyError:
                out.append("{%s|%s}: no %s in the entry" % (t.words, t.ref, t.name))
        elif t.kind == "status" and t.name not in statuses:
            out.append("{%s|%s}: no status %s" % (t.words, t.ref, t.name))
        elif t.kind == "term" and t.name not in terms:
            out.append("{%s|%s}: no glossary term %s" % (t.words, t.ref, t.name))
        elif t.kind == "aura":
            aid, _, path = t.name.partition(".")
            try:
                resolve((auras or {})[aid], path)
            except KeyError:
                out.append("{%s|%s}: no %s in aura %s" % (t.words, t.ref, path, aid))
    rest = TOKEN.sub("", text or "")
    if "{" in rest or "}" in rest:
        out.append("a brace that is not part of a token: %r" % rest)
    return out
