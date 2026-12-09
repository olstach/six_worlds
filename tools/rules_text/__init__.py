"""The rules-text generator (content editor phase 2, spec 5.2-5.6).

An entry's `description` is its mechanics in plain words, by
docs/rules-text-style.md. This package writes it from the entry's data:

    words.py       the wording and the glossary, read from vocab.json
    tokens.py      the {words|path} syntax: parse, check, render as words
    effects.py     one effect -> one sentence
    containers.py  a status, spell, perk, item ... -> its description
    states.py      generated / hand-written / stale / untriaged

The generator invents no rule. Every sentence comes from the data or from a
rule named in vocab.json; a default the code applies is stated, not hidden.
"""
