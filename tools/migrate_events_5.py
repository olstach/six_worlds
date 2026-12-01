#!/usr/bin/env python3
"""Stage 5 Task 6: event and quest outcomes are effects
(docs/superpowers/plans/2026-11-30-effect-normalization-stage5.md).

An outcome's `rewards`, `karma`, `set_flags`, `shop_modifier` and
`register_quest` become one `effects` list, resolved off the battlefield by
EffectResolver.resolve_world (the op `grant` for what is not a number on a
sheet; damage, modify, status for what is). A quest's `reward` becomes its
`effects`. Kept on the outcome: type, text, enemy_group, difficulty, shop_id,
companion_id, companion_pool, free, follow_up_event, on_victory (converted
too), defeat_boss, roll_result, enabled_by. A choice's `cost` stays on the
choice (the price the UI checks before it is taken; paid by Grants).

Refuses to write if any reward key is unmapped. Re-runnable (a converted
outcome has no `rewards`). Dry run by default; --write applies.
"""
import glob
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
EVENT_FILES = sorted(glob.glob(str(ROOT / "resources/data/events/*.json")))
QUESTS = ROOT / "resources/data/quests.json"

HP_LOSS = {"tiny": 5, "light": 10, "small": 10, "moderate": 25, "medium": 25, "heavy": 40, "large": 40}
GOLD_COST = {"small": 10, "small_moderate": 20, "moderate": 35, "large": 60, "some": 15}
TARGET = {"all": "party", "random": "random_member", "player": "leader", "passing_char": "chooser"}
# The boon statuses (CharacterSystem.BOON_STATUS).
BOON = {"strength": "Strength", "constitution": "Constitution", "finesse": "Finesse", "focus": "Focus",
        "awareness": "Awareness", "charm": "Charm", "luck": "Luck", "spellpower": "Spellpower",
        "initiative": "Initiative", "armor": "Armor", "dodge": "Dodge", "accuracy": "Accuracy",
        "damage": "Damage", "fire_resistance": "Fire_Resistance", "xp_gain_pct": "Xp_Gain",
        "loot_chance_pct": "Loot_Chance", "spellpower_fire": "Fire_Spellpower"}

unmapped = []


def grant(what, **kw):
    return dict({"op": "grant", "what": what}, **kw)


def rewards_to_effects(r, choice_cost, where):
    fx = []
    for key, v in r.items():
        if key == "xp":
            if int(v) > 0:
                fx.append(grant("xp", amount=int(v)))
        elif key == "gold":
            fx.append(grant("gold", amount=v))
        elif key == "items":
            for iid in v:
                fx.append(grant("item", id=iid))
        elif key == "hp_loss":
            pct = HP_LOSS.get(str(v.get("amount", "moderate")), 20)
            fx.append({"op": "damage", "amount": {"pct_of": "target.max_hp", "value": pct}, "type": "true",
                       "plain": True, "to": TARGET.get(str(v.get("target", "all")), "party")})
        elif key == "attribute_loss":
            fx.append(grant("attribute", id=str(v.get("which", "random")), amount=-int(v.get("amount", 1)),
                            to="leader"))
        elif key == "skill_up":
            fx.append(grant("skill", id=v["skill"], amount=int(v.get("amount", 1)), cap=int(v.get("cap", 10)),
                            to="leader"))
        elif key == "buffs":
            for b in v:
                fx.append({"op": "status", "action": "apply", "status": "Map_Boon_" + BOON[b["stat"]],
                           "duration": 999 if int(b.get("combats_remaining", 1)) < 0 else int(b.get("combats_remaining", 1)),
                           "value": int(b.get("amount", 0)), "to": "party"})
        elif key == "restore":
            for pool in ("hp", "mana", "stamina"):
                if pool + "_percent" in v:
                    fx.append({"op": "modify", "value": "resource." + pool, "mode": "restore",
                               "amount": {"pct_of": "target.max_" + pool, "value": v[pool + "_percent"]},
                               "to": "party"})
        elif key == "learn_spell":
            fx.append(grant("spell", school=str(v.get("school", ""))))
        elif key == "gamble":
            # Built (the old handler only printed): a win pays the stake back
            # x win_multiplier, at win_chance.
            stake = choice_cost.get("gold", 0) if choice_cost else 0
            stake = GOLD_COST.get(stake, stake) if isinstance(stake, str) else int(stake)
            fx.append(grant("gold", amount=int(stake * float(v.get("win_multiplier", 2))),
                            chance=round(float(v.get("win_chance", 0.5)) * 100)))
        elif key == "pressure":
            for p in (v if isinstance(v, list) else [v]):
                amt = float(p.get("amount", 0))
                if amt:
                    fx.append({"op": "modify", "value": "pressure." + p["element"],
                               "mode": "fortify" if amt > 0 else "drain", "amount": abs(amt), "to": "party"})
        elif key == "wound":
            w = grant("wound", id=v["id"], to=TARGET.get(str(v.get("target", "random")), "random_member"))
            if v.get("body_location"):
                w["body_location"] = v["body_location"]
            fx.append(w)
        elif key == "sever_part":
            s = grant("sever", to=TARGET.get(str(v.get("target", "random")), "random_member"))
            if v.get("part"):
                s["part"] = v["part"]
            fx.append(s)
        elif key == "resurrect":
            fx.append(grant("resurrect", hp_pct=int(v.get("hp_pct", 100))))
        elif key == "supplies":
            for kind, n in v.items():
                if int(n) > 0:
                    fx.append(grant("supply", kind=kind, amount=int(n)))
        elif key == "flags":
            for name, val in v.items():
                fx.append(grant("flag", name=name, value=val))
        elif key == "gold_returned":
            # The price of the choice comes back (nothing, when it had none).
            if v and choice_cost and "gold" in choice_cost:
                g = choice_cost["gold"]
                fx.append(grant("gold", amount=GOLD_COST.get(g, 0) if isinstance(g, str) else int(g)))
        elif key in ("add_trait", "remove_trait", "add_traits", "remove_traits"):
            for e in (v if isinstance(v, list) else [v]):
                tid = e if isinstance(e, str) else e.get("id", "")
                tgt = "player" if isinstance(e, str) else e.get("target", "player")
                t = grant("trait", id=tid, to=TARGET.get(tgt, "leader"))
                if key.startswith("remove"):
                    t["remove"] = True
                fx.append(t)
        else:
            unmapped.append(f"{where}: reward '{key}'")
    return fx


def convert_outcome(o, choice_cost, where):
    if not isinstance(o, dict):
        return
    if isinstance(o.get("on_victory"), dict):
        convert_outcome(o["on_victory"], None, where + "/on_victory")
    if not any(k in o for k in ("rewards", "karma", "set_flags", "shop_modifier", "register_quest")):
        return
    fx = list(o.get("effects", []))
    fx += rewards_to_effects(o.pop("rewards", {}) or {}, choice_cost, where)
    for realm, amount in (o.pop("karma", {}) or {}).items():
        fx.append(grant("karma", realm=realm, amount=amount))
    for name, val in (o.pop("set_flags", {}) or {}).items():
        fx.append(grant("flag", name=name, value=val))
    sm = o.pop("shop_modifier", None)
    if sm and "price_multiplier" in sm:
        fx.append(grant("flag", name="event_shop_price_multiplier", value=sm["price_multiplier"]))
    rq = o.pop("register_quest", None)
    if isinstance(rq, dict):
        convert_quest(rq)
        fx.append(grant("quest", quest=rq))
    o["effects"] = fx


def convert_quest(q):
    r = q.pop("reward", None)
    if r is None:
        return
    fx = list(q.get("effects", []))
    if int(r.get("xp", 0)) > 0:
        fx.append(grant("xp", amount=int(r["xp"])))
    if r.get("gold"):
        fx.append(grant("gold", amount=r["gold"]))
    for realm, amount in (r.get("karma", {}) or {}).items():
        fx.append(grant("karma", realm=realm, amount=amount))
    for k in r:
        if k not in ("xp", "gold", "karma"):
            unmapped.append(f"quest {q.get('id')}: reward '{k}'")
    q["effects"] = fx


def walk(node, where):
    if isinstance(node, dict):
        if "choices" in node and isinstance(node["choices"], list):
            for i, ch in enumerate(node["choices"]):
                if not isinstance(ch, dict):
                    continue
                for ok in ("outcome", "outcome_success", "outcome_failure"):
                    convert_outcome(ch.get(ok), ch.get("cost"), f"{where}/choices[{i}]/{ok}")
        for k, v in node.items():
            if k != "choices":
                walk(v, f"{where}/{k}")
    elif isinstance(node, list):
        for i, v in enumerate(node):
            walk(v, f"{where}[{i}]")


def _indent(path):
    for line in Path(path).read_text(encoding="utf-8").splitlines()[1:]:
        lead = line[:len(line) - len(line.lstrip())]
        if lead:
            return "\t" if lead.startswith("\t") else len(lead)
    return 2


def main(write):
    data = {}
    for f in EVENT_FILES:
        d = json.loads(Path(f).read_text(encoding="utf-8"))
        walk(d, Path(f).name)
        data[f] = d
    q = json.loads(QUESTS.read_text(encoding="utf-8"))
    for quest in (q["quests"].values() if isinstance(q["quests"], dict) else q["quests"]):
        convert_quest(quest)
    data[str(QUESTS)] = q
    if unmapped:
        print("UNMAPPED (nothing written):")
        for u in unmapped:
            print("  " + u)
        sys.exit(1)
    if not write:
        print("(dry run; --write applies)")
        return
    for f, d in data.items():
        Path(f).write_text(json.dumps(d, indent=_indent(f), ensure_ascii=False) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main("--write" in sys.argv)
