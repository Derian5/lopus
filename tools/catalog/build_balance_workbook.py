"""Compact balance-editing workbook, with live Power Budget formulas.

No third-party packages. Existing catalog edits are carried forward where possible.
No workbook edit is applied to gameplay resources.
"""
from __future__ import annotations

import argparse
from collections import defaultdict
import json
import math
from pathlib import Path
import re
import tempfile
import xml.etree.ElementTree as ET
from zipfile import ZipFile

from build_workbook import (ROOT, MAIN, REL, Formula, Sheet, column_name, flatten,
                            KIND, write_workbook, STAT_NAMES)
from formula_check import Calculator

WEIGHTS = [
    # key, short heading, displayed unit, quantity, Power, baseline, explanation
    ("damage", "АТК", "+1 урона", 1, 1, 0, "Линейная прибавка к урону атаки."),
    ("armor", "Броня", "+1 брони", 1, 1.3, 0, "Условная стоимость; фактическая защита зависит от исходной брони."),
    ("max_hp", "HP", "+10 HP", 10, 1, 0, "Например: +80 HP = 8 Power."),
    ("attack_speed_percent", "СА %", "+1% скорости атаки", 1, 0.8, 0, "Процент вводится числом 12, не долей 0.12."),
    ("crit_chance", "Крит %", "+1% шанса крита", 1, 1.5, 0, "Без оценки синергии с множителем крита."),
    ("attack_range", "Дальн.", "+10 px дальности", 10, 0.5, 0, "Рабочее предположение; на разных ролях ценность различается."),
    ("movement_speed_percent", "СП %", "+1% скорости движения", 1, 0.4, 0, "Линейная оценка мобильности."),
    ("lifesteal", "Вамп. %", "+1% вампиризма", 1, 1.2, 0, "Не учитывает конкретный DPS носителя."),
    ("dodge", "Уклон. %", "+1% уклонения", 1, 1.8, 0, "Оценка одного предмета; diminishing returns сборки не моделируются."),
    ("hp_regen", "HP/с", "+1 HP/с", 1, 5, 0, "Зависит от длительности боя; коэффициент редактируется."),
    ("cooldown_reduction", "СКД %", "+1% сокращения КД", 1, 1.4, 0, "Не моделирует diminishing returns и конкретные способности."),
    ("crit_multiplier", "Крит ×", "+0.1 к множителю крита", 0.1, 2, 2, "В игре это итоговый множитель, не +x. Значение <=1 использует базовый x2. Считается разница относительно базы F."),
    ("damage_taken", "Вход. %", "+1% получаемого урона", 1, -1.5, 0, "Знак намеренный: -10% получаемого урона дают +15 Power."),
    ("armor_penetration", "Проб. %", "+1% пробития брони", 1, 0.8, 0, "Средняя условная стоимость, а не модель брони цели."),
]
META_FIELDS = {"kind", "activation_mode", "targeting_policy", "delivery_method", "operation", "polarity", "stack_policy", "priority"}
LABELS = {
    "amount": "Величина", "damage": "Урон", "radius": "Радиус", "duration": "Длительность",
    "default_duration": "Длительность статуса", "cooldown_seconds": "Внутренний КД", "interval": "Интервал",
    "periodic_interval": "Период тика", "damage_multiplier": "Множитель урона", "multiplier": "Множитель",
    "health_threshold": "Порог HP", "health_threshold_percent": "Порог HP", "reflect_percent": "Возврат урона",
    "max_stacks": "Максимум стаков", "stacks_required": "Требуется стаков", "hits_required": "Требуется ударов",
    "max_active_summons": "Лимит призывов", "lifetime": "Время жизни", "value": "Величина модификатора",
    "max_hp_percent": "Доля максимального HP", "heal_percent": "Лечение", "shield_amount": "Величина щита",
    "stun_duration": "Оглушение", "knockback_distance": "Отбрасывание", "impact_radius": "Радиус удара",
    "max_hp": "Максимальное HP", "armor": "Броня", "attack_speed": "Скорость атаки", "movement_speed": "Скорость движения",
    "attack_range": "Дальность атаки", "chance_percent": "Шанс", "per_target_cooldown": "КД на цель",
    "damage_per_second": "Урон в секунду", "healing_per_second": "Лечение в секунду", "gold": "Gold",
    "duration_s": "Длительность", "radius_px": "Радиус", "bleed_damage_per_second": "Кровотечение в секунду",
    "attack_speed_bonus_percent": "Бонус скорости атаки", "secondary_attack_damage_percent": "Вторичные цели: урон атаки",
    "primary_attack_damage_percent": "Основная цель: урон атаки", "max_targets": "Максимум целей",
}


def read_previous(path):
    """Read either inline strings or Excel's shared-string representation."""
    if not path or not path.exists():
        return {}
    ns = {"s": MAIN, "r": REL}
    result = {}
    with ZipFile(path) as archive:
        strings = []
        if "xl/sharedStrings.xml" in archive.namelist():
            strings = ["".join(n.itertext()) for n in ET.fromstring(archive.read("xl/sharedStrings.xml")).findall("s:si", ns)]
        rels = {n.attrib["Id"]: n.attrib["Target"] for n in ET.fromstring(archive.read("xl/_rels/workbook.xml.rels"))}
        for sheet in ET.fromstring(archive.read("xl/workbook.xml")).findall("s:sheets/s:sheet", ns):
            target = rels[sheet.attrib[f"{{{REL}}}id"]]
            part = target.lstrip("/") if target.startswith("/") else "xl/" + target
            rows = []
            for row in ET.fromstring(archive.read(part)).findall("s:sheetData/s:row", ns):
                cells = {}
                for cell in row.findall("s:c", ns):
                    letters = re.match(r"[A-Z]+", cell.attrib["r"]).group()
                    index = 0
                    for char in letters:
                        index = index * 26 + ord(char) - 64
                    kind = cell.attrib.get("t", "n")
                    value = cell.find("s:v", ns)
                    if kind == "inlineStr":
                        parsed = "".join(cell.find("s:is", ns).itertext())
                    elif kind == "s":
                        parsed = strings[int(value.text)]
                    elif value is None or value.text is None:
                        parsed = None
                    elif kind in ("str", "e"):
                        parsed = value.text
                    elif kind == "b":
                        parsed = value.text == "1"
                    else:
                        parsed = float(value.text)
                    cells[index - 1] = parsed
                rows.append(cells)
            if rows:
                headers = rows[0]
                result[sheet.attrib["name"]] = [{headers[k]: row.get(k) for k in headers} for row in rows[1:]]
    return result


def carry_catalog_edits(data, concepts, previous):
    """Preserve designer edits in the earlier detailed item sheets."""
    edits = 0
    hero_rows = {r["ID"]: r for r in previous.get("Предметы героев", [])}
    concept_rows = {r["ID концепта"]: r for r in previous.get("Предметы Job (концепты)", [])}
    summary_rows = {r["ID"]: r for r in previous.get("Все предметы", [])}

    def price_value(baseline, detail, summary):
        changed = {value for value in (detail, summary) if isinstance(value, (int,float)) and value != baseline}
        if len(changed) > 1:
            raise ValueError("Conflicting price edits in the previous summary/detail sheets; resolve them before exporting.")
        return changed.pop() if changed else baseline

    for item in data["items"]:
        row = hero_rows.get(item["id"], {})
        for field, heading in [("price", "Цена покупки, G"), ("sell_price", "Цена продажи, G")]:
            value = price_value(item[field], row.get(heading), summary_rows.get(item["id"], {}).get(heading))
            if value != item[field]:
                item[field] = value
                edits += 1
        for modifier in item["modifiers"]:
            key = modifier["stat"] + ("_percent" if modifier["operation"] == 2 and modifier["stat"] in ("attack_speed", "movement_speed") else "")
            heading = STAT_NAMES.get(key)
            if heading and isinstance(row.get(heading), (int, float)) and row[heading] != modifier["value"]:
                modifier["value"] = row[heading]
                edits += 1
    for item in concepts["items"]:
        row = concept_rows.get(item["id"], {})
        price = price_value(item["price"], row.get("Цена за всю Job, G"), summary_rows.get(item["id"], {}).get("Цена покупки, G"))
        if price != item["price"]:
            item["price"] = price
            edits += 1
        for field, heading in [("cooldown", "Личный КД, с"), ("description", "Полное описание")]:
            if row.get(heading) is not None and row[heading] != item[field]:
                item[field] = row[heading]
                edits += 1
        for key, heading in STAT_NAMES.items():
            if isinstance(row.get(heading), (int, float)) and row[heading] != item["stats"].get(key, 0):
                item["stats"][key] = row[heading]
                edits += 1
    return edits


def formula(expression, value):
    return Formula(expression, round(value, 8) if isinstance(value, (int, float)) else value)


def validation(range_, minimum=0, maximum=100000, whole=False):
    return {"range": range_, "type": "whole" if whole else "decimal", "operator": "between", "min": minimum, "max": maximum}


def stat_power(stats, weights=None):
    weights = weights or {w[0]: (w[3], w[4], w[5]) for w in WEIGHTS}
    total = 0
    for key, value in stats.items():
        if not value:
            continue
        quantity, points, baseline = weights[key]
        if key == "crit_multiplier":
            value = 0 if value <= 1 else value - baseline
        total += value / quantity * points
    return total


def parameters(raw, context=(), prefix=""):
    """Numeric gameplay tuning only: no paths, IDs, scripts, colours or flags."""
    if isinstance(raw, dict) and "fields" in raw:
        fields = raw["fields"]
        if raw.get("name"):
            context += (raw["name"],)
        if fields.get("stat"):
            context += (STAT_NAMES.get(fields["stat"], fields["stat"]),)
        for name, value in fields.items():
            if name in META_FIELDS or name == "hero_levels" or name.startswith("presentation"):
                continue
            yield from parameters(value, context, f"{prefix}.{name}" if prefix else name)
    elif isinstance(raw, list):
        for index, value in enumerate(raw):
            yield from parameters(value, context, f"{prefix}[{index}]")
    elif isinstance(raw, dict) and "script" not in raw:
        for key, value in raw.items():
            yield from parameters(value, context, f"{prefix}.{key}" if prefix else key)
    elif isinstance(raw, (int, float)) and not isinstance(raw, bool):
        name = prefix.rsplit(".", 1)[-1]
        if "percent" in name or name in ("crit_chance", "lifesteal", "dodge", "cooldown_reduction", "damage_taken", "armor_penetration"):
            unit = "%"
        elif "chance" in name or re.search(r"(^|_)ratio($|_)",name) or "fraction" in name or ("health" in name and "threshold" in name) or (name=="threshold" and ".parameters." in prefix):
            unit = "доля"
        elif name=="window" or name.endswith("_s") or any(s in name for s in ("duration", "interval", "cooldown", "lifetime", "seconds")):
            unit = "с"
        elif any(s in name for s in ("radius", "range", "distance", "_px")):
            unit = "px"
        else:
            unit = "×" if "multiplier" in name else ""
        label = LABELS.get(name, name.replace("_", " "))
        yield label, raw, unit, " › ".join(dict.fromkeys(context)), prefix


def make_sheets(data, concepts, preserved):
    actors = {a["id"]: a for a in data["actors"]}
    abilities = {a["id"]: a for a in data["abilities"]}
    owners = defaultdict(list)
    for actor in data["actors"]:
        for id_ in actor["ability_ids"]:
            owners[id_].append(actor["name"])
    for item in data["items"]:
        for id_ in item["ability_ids"]:
            owners[id_].append("Предмет: " + item["name"])
    for ability in data["abilities"]:
        if ability["available_to_heroes"]:
            ids = ability["allowed_hero_ids"] or [id_ for id_, actor in actors.items() if actor["kind"] == "Hero" and actor["available"]]
            owners[ability["id"]] += [actors[id_]["name"] for id_ in ids]
    item_models = []
    for item in data["items"]:
        stats = {}
        for modifier in item["modifiers"]:
            key = modifier["stat"]
            if modifier["operation"] == 2 and key in ("attack_speed", "movement_speed"):
                key += "_percent"
            if key not in {w[0] for w in WEIGHTS} or modifier["operation"] not in (0, 2):
                raise ValueError(f"Needs an explicit Power rule: {item['name']}: {modifier}")
            stats[key] = stats.get(key, 0) + modifier["value"]
        owner = ", ".join(actors[id_]["name"] for id_ in item["allowed_hero_ids"]) or "Все герои"
        item_models.append({"key": item["id"], "name": item["name"], "owner": owner, "status": "В игре", "price": item["price"], "stats": stats,
            "abilities": [id_ + "@1" for id_ in item["ability_ids"]], "mechanic": ", ".join(abilities[id_]["name"] for id_ in item["ability_ids"]) or "Только характеристики", "units": 1})
    for item in concepts["items"]:
        item_models.append({"key": item["id"], "name": item["name"], "owner": actors[item["job"]]["name"], "status": "Концепт", "price": item["price"], "stats": item["stats"],
            "abilities": [item["id"] + ".ability@1"], "mechanic": item["ability"], "units": 9 if item["job"] == "job.militia" else 3})
    item_models.sort(key=lambda i: (i["status"] != "В игре", i["owner"], i["name"]))

    skill_rows, parameter_rows = [], []
    for ability in data["abilities"]:
        owner = ", ".join(dict.fromkeys(owners[ability["id"]])) or "Не назначена"
        for level in ability["levels"]:
            key = ability["id"] + "@" + str(level["level"])
            rownum = len(skill_rows) + 2
            skill_rows.append([owner, ability["name"], level["level"], KIND[ability["kind"]], level["cooldown"], level["area"], level["search"] or level["cast"],
                ability["price"], None, level["description"], formula(f'IF(ISNUMBER(I{rownum}),"Оценено","Не оценено")', "Не оценено"), "В игре", key])
            for label, value, unit, context, path in parameters(level["raw"].get("fields", {}).get("effects", [])):
                parameter_rows.append([owner, ability["name"], level["level"], label, value, unit, context, "", key + ":" + path])
    for item in concepts["items"]:
        rownum = len(skill_rows) + 2
        key = item["id"] + ".ability@1"
        owner = actors[item["job"]]["name"] + ": " + item["name"]
        skill_rows.append([owner, item["ability"], 1, item["type"], item["cooldown"], item["parameters"].get("radius_px", 0), item["parameters"].get("trigger_distance_px", 0),
            None, None, item["description"], formula(f'IF(ISNUMBER(I{rownum}),"Оценено","Не оценено")', "Не оценено"), "Концепт", key])
        for label, value, unit, context, path in parameters(item["parameters"]):
            parameter_rows.append([owner, item["ability"], 1, label, value, unit, "Концепт", item.get("notes", ""), key + ":" + path])
    last_skill = len(skill_rows) + 1
    keys = f"'Способности'!$M$2:$M${last_skill}"
    points = f"'Способности'!$I$2:$I${last_skill}"
    assessed = f"'Способности'!$K$2:$K${last_skill}"
    weight_end = len(WEIGHTS) + 1
    weight_keys = f"'Power Budget'!$H$2:$H${weight_end}"
    coefficients = f"'Power Budget'!$E$2:$E${weight_end}"
    baselines = f"'Power Budget'!$F$2:$F${weight_end}"
    stat_rows, main_rows = [], []
    # A/B = identity, C..P = 14 stats, Q = Power, R = hidden stable key.
    for model in item_models:
        row = len(stat_rows) + 2
        terms = []
        for index, weight in enumerate(WEIGHTS, 3):
            key = weight[0]
            ref = f"{column_name(index)}{row}"
            contribution = f'IF({ref}<=1,0,{ref}-SUMIF({weight_keys},"{key}",{baselines}))' if key == "crit_multiplier" else ref
            terms.append(f'{contribution}*SUMIF({weight_keys},"{key}",{coefficients})')
        power = stat_power(model["stats"])
        stat_rows.append([model["name"], model["owner"]] + [model["stats"].get(w[0], 0) for w in WEIGHTS] + [formula("ROUND(" + "+".join(terms) + ",2)", round(power, 2)), model["key"]])
    stat_end = len(stat_rows) + 1
    for index, model in enumerate(item_models, 2):
        initial = round(stat_power(model["stats"]), 2)
        ability_terms = [f'SUMIF({keys},"{key}",{points})' for key in model["abilities"]]
        completed = [f'COUNTIFS({keys},"{key}",{assessed},"Оценено")' for key in model["abilities"]]
        expected = len(model["abilities"])
        completeness = f'IF({"+".join(completed)}={expected},"Полная","Нужна оценка")' if expected else '"Полная"'
        main_rows.append([model["name"], model["owner"], model["status"], model["price"],
            formula(f'SUMIF(\'Статы предметов\'!$R$2:$R${stat_end},$O{index},\'Статы предметов\'!$Q$2:$Q${stat_end})', initial),
            formula("+".join(ability_terms) or "0", 0), formula(f"ROUND(E{index}+F{index},2)", initial), model["units"],
            formula(f"ROUND(G{index}*H{index},2)", initial * model["units"]),
            formula(f'IF(I{index}>0,ROUND(D{index}/I{index},2),"")', round(model["price"] / (initial * model["units"]), 2) if initial else ""),
            None, formula(f'IF(ISNUMBER(K{index}),ROUND(G{index}-K{index},2),"")', ""),
            formula(completeness, "Нужна оценка" if expected else "Полная"), model["mechanic"], model["key"]])
    weight_rows = []
    for index, weight in enumerate(WEIGHTS, 2):
        key, name, unit, quantity, point_cost, baseline, note = weight
        weight_rows.append([name, unit, quantity, point_cost, formula(f"IFERROR(D{index}/C{index},0)", point_cost / quantity), baseline, note, key])

    status_rows = []
    for status in data["statuses"]:
        flags = status["raw"].get("fields", {})
        properties = [label for name, label in [("prevents_actions", "Запрет действий"), ("prevents_movement", "Обездвиживание"), ("causes_fear", "Страх"), ("grants_invulnerability", "Неуязвимость"), ("breaks_on_hp_damage", "Снимается уроном HP")] if flags.get(name)]
        status_rows.append([status["name"], status["duration"], status["max_stacks"], status["periodic_interval"], status["polarity"], status["description"], ", ".join(properties), status["id"] + "|" + status["source"]])
    unit_rows = []
    for actor in data["actors"]:
        fields = actor["raw"].get("fields", {})
        stats = fields.get("base_stats", fields.get("stat_modifiers", {})).get("fields", {})
        kind = {"Hero": "Герой", "Job": "Job", "Enemy": "Враг", "Summon": "Призыв"}[actor["kind"]]
        names = [abilities[id_]["name"] for id_ in actor["ability_ids"]]
        unit_rows.append([actor["name"], kind, "Прибавки Job" if actor["kind"] == "Job" else "База",
            stats.get("max_hp", 0), stats.get("damage", 0), stats.get("armor", 0), stats.get("attack_speed", 0), stats.get("movement_speed", 0), stats.get("attack_range", 0),
            fields.get("unlock_price"), fields.get("capacity_price"), ", ".join(names), "Job: прибавки к базовому солдату, не итоговые статы." if actor["kind"] == "Job" else "", actor["id"]])

    last_item = len(main_rows) + 1
    sheets = [
        Sheet("Предметы", ["Предмет", "Кому", "Статус", "Цена G", "Статы P", "Навык P", "Power / 1", "Бойцов N", "Power × N", "G / P×N", "Цель P / 1", "Δ Power", "Полнота", "Способность", "Ключ"], main_rows,
            [27, 15, 11, 9, 10, 10, 11, 9, 12, 10, 12, 10, 15, 29, 25], 2, editable_columns=(3,7,10), hidden_columns=(14,),
            validations=(validation(f"D2:D{last_item}"), validation(f"H2:H{last_item}", 1, 10, True), validation(f"K2:K{last_item}", -10000, 10000)),
            conditional_formats=({"type":"dataBar", "range":f"G2:G{last_item}"}, {"type":"colorScale", "range":f"L2:L{last_item}"}), tab_color="0F766E", table_style="TableStyleLight9", zoom=85),
        Sheet("Статы предметов", ["Предмет", "Кому"] + [w[1] for w in WEIGHTS] + ["Статы P", "Ключ"], stat_rows,
            [27,15] + [9]*len(WEIGHTS) + [11,25], 2, editable_columns=tuple(range(2,16)), hidden_columns=(17,), validations=(validation(f"C2:P{last_item}", -100000, 100000),), tab_color="2563EB", table_style="TableStyleLight9", zoom=85),
        Sheet("Способности", ["Владелец", "Способность", "Ур.", "Тип", "КД с", "Радиус", "Дальность", "Цена G", "Power вручную", "Текст / механика", "Оценка Power", "Статус", "Ключ"], skill_rows,
            [24,27,6,12,9,10,11,9,14,52,15,11,25], 2, editable_columns=(4,5,6,7,8,9), hidden_columns=(12,), validations=(validation(f"E2:H{last_skill}"), validation(f"I2:I{last_skill}", -10000, 10000)), tab_color="7C3AED", table_style="TableStyleLight9", zoom=85),
        Sheet("Параметры навыков", ["Владелец", "Способность", "Ур.", "Параметр", "Значение", "Ед.", "Контекст", "Комментарий", "Ключ"], parameter_rows,
            [23,26,6,29,11,8,33,35,25], 2, editable_columns=(4,7), hidden_columns=(8,), validations=(validation(f"E2:E{len(parameter_rows)+1}", -1000000, 1000000),), tab_color="A78BFA", table_style="TableStyleLight9", zoom=90),
        Sheet("Статусы", ["Статус", "Время с", "Стаки", "Тик с", "Тип", "Описание", "Свойства", "Ключ"], status_rows,
            [25,10,8,10,13,50,34,25], 1, editable_columns=(1,2,3,5), hidden_columns=(7,), validations=(validation(f"B2:D{len(status_rows)+1}"),), tab_color="D97706", table_style="TableStyleLight9"),
        Sheet("Юниты", ["Юнит / Job", "Тип", "Числа", "HP", "АТК", "Броня", "Атак/с", "СП px/с", "Дальн.", "Открыть G", "Место G", "Способности", "Комментарий", "Ключ"], unit_rows,
            [24,12,14,10,9,9,10,11,10,12,12,42,33,25], 2, editable_columns=tuple(range(3,11))+(12,), hidden_columns=(13,), tab_color="475569", table_style="TableStyleLight9", zoom=85),
        Sheet("Power Budget", ["Характеристика", "Единица оценки", "Кол-во", "Power", "P за +1", "База", "Пояснение", "Ключ"], weight_rows,
            [20,29,10,10,12,9,62,25], 1, editable_columns=(2,3,5), hidden_columns=(7,), validations=(validation(f"C2:C{weight_end}", 0.0001, 100000), validation(f"D2:D{weight_end}", -10000, 10000), validation(f"F2:F{weight_end}", -10000, 10000)), tab_color="059669", table_style="TableStyleLight9", zoom=95),
    ]
    guide = [
        ["РАБОЧАЯ КНИГА БАЛАНСА", "Предметы, способности и Power Budget", "Редактируйте голубые ячейки. Мятные — расчёты Excel; остальные — справочная информация."],
        ["Начать", Formula('HYPERLINK("#\'Предметы\'!A1","Предметы → цены и сила")', "Предметы → цены и сила"), "66 предметов: 42 в игре и 24 концепта. Каждый предмет — одна строка."],
        ["Характеристики", Formula('HYPERLINK("#\'Статы предметов\'!A1","Статы предметов → числа")', "Статы предметов → числа"), "Измените HP, АТК, броню и другие бонусы. Power пересчитается на основном листе."],
        ["Стоимость характеристик", Formula('HYPERLINK("#\'Power Budget\'!A1","Power Budget → коэффициенты")', "Power Budget → коэффициенты"), "АТК: 1 P за +1; броня: 1.3 P за +1; HP: 1 P за +10; СА: 0.8 P за +1%; крит: 1.5 P за +1%. Дополнительные коэффициенты — рабочие предположения."],
        ["Power характеристики", "Значение / Кол-во × Power", "Все вклады суммируются. Пример: +10 АТК, +10 брони, +100 HP = 10 + 13 + 10 = 33 Power."],
        ["Пример предмета Job", "Копьё: 4 АТК + 12% СА = 13.6 P", "Если вручную оценить его способность в 6 P, итог станет 19.6 P на солдата, а для девяти ополченцев — 176.4 P. Это пример ввода оценки, не утверждённая стоимость способности."],
        ["Power способности", "Экспертная оценка на листе «Способности»", "Пустая оценка НЕ означает нулевую силу. Такие предметы отмечены «Нужна оценка»; Power / 1 пока является частичным бюджетом. Введите 0 только если сознательно считаете способность бесплатной."],
        ["Полный Power", "Статы P + Навык P", "Power способности — сумма ручных оценок её навыков. Сложные механики, условия, призывы, АоЕ, контроль и синергии автоматически не оцениваются."],
        ["Цена и эффективность", "G / P×N = цена / (Power одного × N)", "N — выбранное число носителей: 1 для предметов героя, стартово 9 для Militia и 3 для специалистов. Для личного предмета героя сохраняйте N=1."],
        ["Масштабирование Job", "Одна покупка, бонусы всем солдатам Job", "Power × N — линейный ориентир. Он не моделирует перекрытия щитов, ограничения стаков и diminishing returns. КД предмета у каждого солдата свой."],
        ["Целевой бюджет", "Заполните «Цель P / 1» по желанию", "Δ Power = фактический бюджет одного носителя − целевой. Пока цель пустая, отклонение не выводится. Цена сама по себе не задаёт целевой Power."],
        ["Единицы", "Проценты вводятся 12, не 0.12", "СА / СП в статах предметов — проценты. Дальность — px. HP/с — регенерация. В параметрах навыков «доля» означает 0.25 = 25%; не путайте с единицей «%»."],
        ["Крит ×", "Итоговый множитель, не прибавка", "По правилам игры значение <=1 использует базовый x2. В бюджете считается разница относительно базы на листе коэффициентов; x1 не даёт положительного Power."],
        ["Сокращение КД и уклонение", "Линейная оценка одного предмета", "Diminishing returns готового билда не моделируются. Коэффициенты можно менять под вашу оценку важности этих характеристик."],
        ["Способности", "Каждый уровень — отдельная строка", "Меняйте КД, радиус, цену навыка и ручной Power. Вложенные числовые эффекты — на листе «Параметры навыков». Служебные поля и пути ресурсов убраны из рабочих таблиц."],
        ["Тексты", "Справочные описания не переписываются формулами", "После изменения чисел проверьте и поправьте формулировку на листе «Способности». Числа в соседних ячейках не подставляются в текст автоматически."],
        ["Статусы и вложенные эффекты", "Разные контексты / уровни могут иметь отдельные копии", "Редактирование общего справочника статусов не меняет автоматически числовые копии в эффектах. Для конкретной способности используйте её параметры и уровень."],
        ["Юниты", "Базовые статы и модификаторы Job", "Статы Job — прибавки к базе солдата. Это не итоговые параметры конкретного ветерана в бою."],
        ["Что означает результат", "Условные очки для сравнений", "Power Budget — редактируемая дизайнерская модель, не симуляция DPS, не вероятность победы и не доказательство сбалансированности."],
        ["Применение к игре", "Рабочая Excel-книга", "Изменения остаются в книге. Автоматического импорта в игровые ресурсы нет. Концепты не реализованы."],
        ["Сортировка", "Фильтры и закреплённые названия", "Связи используют скрытые стабильные ключи. Можно сортировать предметы, характеристики, навыки и коэффициенты без подмены чужого бюджета."],
        ["Данные", data["generated_at"], f"{len(item_models)} предметов; {len(skill_rows)} строк навыков с уровнями; {len(parameter_rows)} числовых параметров; перенесено правок из предыдущего каталога: {preserved}."],
    ]
    for sheet in sheets:
        guide.append(["Открыть лист", Formula(f'HYPERLINK("#\'{sheet.name}\'!A1","{sheet.name}")', sheet.name), f"Строк: {len(sheet.rows)}"])
    sheets.insert(0, Sheet("Как работать", ["Раздел", "Значение / переход", "Пояснение"], guide, [28,38,75], 1, tab_color="0F172A", table_style="TableStyleLight9", zoom=100))
    return sheets, item_models


def verify(path, sheets, models):
    ns = {"s": MAIN}
    with ZipFile(path) as archive:
        assert archive.testzip() is None
        for name in archive.namelist():
            if name.endswith((".xml", ".rels")):
                ET.fromstring(archive.read(name))
        assert len(models) == 66 and len({i["key"] for i in models}) == 66
        assert math.isclose(stat_power({"damage":1,"armor":1,"max_hp":10,"attack_speed_percent":1,"crit_chance":1}), 5.6)
        assert math.isclose(stat_power({"damage":4,"attack_speed_percent":12}), 13.6)
        changed = {w[0]:(w[3],w[4],w[5]) for w in WEIGHTS}
        changed["damage"] = (1, 2, 0)
        assert math.isclose(stat_power({"damage":4,"attack_speed_percent":12}, changed), 17.6)
        assert stat_power({"crit_multiplier":1}) == 0
        assert math.isclose(stat_power({"damage_taken":-10}), 15)
        formulas = 0
        for index, sheet in enumerate(sheets, 1):
            root = ET.fromstring(archive.read(f"xl/worksheets/sheet{index}.xml"))
            rows = root.findall("s:sheetData/s:row", ns)
            assert len(rows) == len(sheet.rows) + 1, sheet.name
            for row in rows:
                for cell in row.findall("s:c", ns):
                    f = cell.find("s:f", ns)
                    if f is not None:
                        formulas += 1
                        assert "#REF!" not in f.text
            if sheet.name == "Предметы":
                for row, model in zip(rows[1:], models):
                    cells = {c.attrib["r"]:c for c in row.findall("s:c", ns)}
                    num = row.attrib["r"]
                    budget = cells["G"+num]
                    assert budget.attrib.get("t", "n") != "str", "Numeric Power formula stored as text"
                    assert math.isclose(float(budget.find("s:v", ns).text), round(stat_power(model["stats"]),2), abs_tol=1e-6)
                    if model["abilities"]:
                        assert "Нужна оценка" in ET.tostring(cells["M"+num],encoding="unicode")
        assert formulas > 500
        assert [s.name for s in sheets] == ["Как работать","Предметы","Статы предметов","Способности","Параметры навыков","Статусы","Юниты","Power Budget"]
    cells = {(sheet.name, f"{column_name(column)}{row}"): value
             for sheet in sheets for row, values in enumerate(sheet.rows,2)
             for column, value in enumerate(values,1)}
    calculator = Calculator(cells)
    for (sheet, address), value in cells.items():
        if not isinstance(value, Formula):
            continue
        actual = calculator.get(sheet,address)
        if isinstance(value.cached,(int,float)):
            assert math.isclose(actual,value.cached,abs_tol=1e-6), (sheet,address,actual,value.cached)
        else:
            assert actual == value.cached, (sheet,address,actual,value.cached)
    # Exercise real formula dependencies, rather than checking cached numbers only.
    row = next(index for index,model in enumerate(models,2) if model["key"] == "concept.militia.harvest_hook_spear")
    original_weight = cells[("Power Budget","D2")]
    cells[("Power Budget","D2")] = 2
    calculator.clear()
    assert math.isclose(calculator.get("Предметы",f"G{row}"),17.6)
    cells[("Power Budget","D2")] = original_weight
    cells[("Предметы",f"D{row}")] = 600
    cells[("Предметы",f"K{row}")] = 20
    calculator.clear()
    assert math.isclose(calculator.get("Предметы",f"J{row}"),4.9)
    assert math.isclose(calculator.get("Предметы",f"L{row}"),-6.4)
    ability_row = next(index for index,values in enumerate(sheets[3].rows,2) if values[-1] == "concept.militia.harvest_hook_spear.ability@1")
    cells[("Способности",f"I{ability_row}")] = 6
    calculator.clear()
    assert math.isclose(calculator.get("Предметы",f"F{row}"),6)
    assert math.isclose(calculator.get("Предметы",f"G{row}"),19.6)
    assert math.isclose(calculator.get("Предметы",f"I{row}"),176.4)
    assert calculator.get("Предметы",f"M{row}") == "Полная"
    return formulas


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("catalog", type=Path)
    parser.add_argument("--previous", type=Path, default=ROOT/"Game_Content_Catalog.xlsx")
    parser.add_argument("--out", type=Path, default=ROOT/"Game_Balance_Designer.xlsx")
    parser.add_argument("--replace", action="store_true", help="Explicitly replace the output workbook; defaults to preserving it")
    args = parser.parse_args()
    data = json.loads(args.catalog.read_text(encoding="utf-8"))
    concepts = json.loads(Path(__file__).with_name("job_item_concepts.json").read_text(encoding="utf-8"))
    preserved = carry_catalog_edits(data, concepts, read_previous(args.previous))
    sheets, models = make_sheets(data, concepts, preserved)
    if args.out.exists() and not args.replace:
        raise FileExistsError(f"Refusing to overwrite designer work: {args.out}")
    with tempfile.TemporaryDirectory(prefix=".balance-build-", dir=args.out.parent) as directory:
        temporary = Path(directory)/args.out.name
        write_workbook(temporary, sheets)
        formulas = verify(temporary, sheets, models)
        temporary.replace(args.out)
    print(f"Balance workbook created: {args.out}")
    print(f"{len(sheets)} sheets; {len(models)} items; {formulas} formulas; {len(sheets[3].rows)} ability-level rows; {args.out.stat().st_size:,} bytes. Previous catalog edits preserved: {preserved}.")
    print("Verified: Power examples, coefficient sensitivity, critical multiplier fallback, signed damage reduction, numeric formula caches, completeness flags, ZIP/XML/tables and hidden stable-key lookups.")


if __name__ == "__main__":
    main()
