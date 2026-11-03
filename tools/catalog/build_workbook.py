"""Build a genuine, styled .xlsx using only Python's standard library.

Input is exported by export_catalog.gd through the real Godot Resource loader.
No dependencies, network access, Excel installation, or gameplay edits needed.
"""
from __future__ import annotations

import argparse
from collections import Counter, defaultdict
from dataclasses import dataclass
from datetime import datetime, timezone
import json
import io
import math
from pathlib import Path
import re
import tempfile
import xml.etree.ElementTree as ET
from zipfile import ZipFile, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parents[2]
MAIN = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
REL = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
PKG = "http://schemas.openxmlformats.org/package/2006/relationships"
READY = "Реализован"
CONCEPT = "Концепт — не реализован"
STAT_NAMES = {
    "max_hp": "HP", "damage": "Урон", "armor": "Броня",
    "attack_speed_percent": "Скорость атаки, %", "movement_speed_percent": "Скорость движения, %",
    "attack_range": "Дальность атаки, px", "crit_chance": "Шанс крита, %",
    "crit_multiplier": "Множитель крита", "lifesteal": "Вампиризм, %",
    "dodge": "Уклонение, %", "hp_regen": "Восстановление HP/с",
    "cooldown_reduction": "Сокращение КД, %", "damage_taken": "Получаемый урон, %",
    "armor_penetration": "Пробитие брони, %",
}
KIND = {"ACTIVE": "Активная", "PASSIVE": "Пассивная"}
ACTIVATION = {"STANDARD": "Обычная", "REPLACE_BASIC_ATTACK": "Заменяет обычную атаку"}
DELIVERY = {"INSTANT": "Мгновенно", "MELEE_HIT": "Удар в ближнем бою", "PROJECTILE": "Снаряд", "AREA_AROUND_TARGET": "Область вокруг цели"}
TARGETING = {"SELF": "На себя", "CLOSEST_ENEMY": "Ближайший враг", "LOWEST_HP_ALLY": "Самый раненый союзник",
    "RANDOM_VALID_ENEMY": "Случайный враг", "NEAREST_NEGATIVE_STATUS_ALLY": "Ближайший союзник с отрицательным статусом",
    "RANDOM_ENEMY_WITHOUT_STATUS": "Случайный враг без заданного статуса", "LOWEST_CURRENT_HP_ALLY": "Союзник с наименьшим текущим HP",
    "MOST_TARGETED_ALLY": "Союзник, которого атакуют чаще всего", "HIGHEST_DAMAGE_ENEMY": "Враг с наибольшим уроном",
    "HIGHEST_HP_NON_BOSS_ENEMY": "Не-босс с наибольшим HP", "RANDOM_BACK_LINE_ENEMY": "Случайный враг задней линии, иначе любой враг"}


@dataclass
class Formula:
    expression: str
    cached: str | int | float


@dataclass
class Sheet:
    name: str
    headers: list[str]
    rows: list[list]
    widths: list[float]
    freeze: int = 2
    editable_columns: tuple[int, ...] = ()
    hidden_columns: tuple[int, ...] = ()
    validations: tuple[dict, ...] = ()
    conditional_formats: tuple[dict, ...] = ()
    tab_color: str = "334155"
    table_style: str = "TableStyleMedium2"
    zoom: int = 90


def clean(value):
    if value is None:
        return ""
    if isinstance(value, str):
        value = re.sub(r"[\x00-\x08\x0b\x0c\x0e-\x1f]", "", value)
        if len(value) > 32767:
            raise ValueError("An Excel cell would exceed 32767 characters; split its data instead.")
    return value


def join(values):
    return "\n".join(str(v) for v in values if v is not None and str(v))


def flatten(value, prefix=""):
    """Every nested scalar, including effect/status/summon/default parameters."""
    if isinstance(value, dict):
        if "fields" in value or "script" in value:
            for key in ("script", "resource", "id", "name"):
                if value.get(key):
                    yield prefix + ".@" + key, value[key]
            for key, entry in value.get("fields", {}).items():
                if key != "hero_levels":  # Exported as distinct effective levels already.
                    yield from flatten(entry, f"{prefix}.{key}" if prefix else key)
        elif not value:
            yield prefix, "{}"
        else:
            for key, entry in value.items():
                yield from flatten(entry, f"{prefix}.{key}" if prefix else key)
    elif isinstance(value, list):
        if not value:
            yield prefix, "[]"
        for index, entry in enumerate(value):
            yield from flatten(entry, f"{prefix}[{index}]")
    else:
        yield prefix, value


def effect_summary(raw):
    parts = []
    for effect in raw.get("fields", {}).get("effects", []):
        name = Path(effect.get("script", "Effect")).stem
        props = []
        for key, value in effect.get("fields", {}).items():
            if isinstance(value, dict):
                props.append(f"{key} = {value.get('name') or value.get('id') or Path(value.get('script', 'Resource')).stem}")
            elif not isinstance(value, list):
                props.append(f"{key} = {value}")
        parts.append(name + "\n" + "; ".join(props))
    return "\n\n".join(parts)


def stat_text(stats):
    return join(f"+{value:g} {STAT_NAMES.get(key, key)}" for key, value in stats.items())


def normalized_stats(item):
    result = {}
    for modifier in item["modifiers"]:
        key = modifier["stat"]
        if modifier["operation"] == 2 and key in ("attack_speed", "movement_speed"):
            key += "_percent"
        # Flat/multiplicative unusual operations remain exact in the parameter sheet.
        if modifier["operation"] in (0, 2):
            result[key] = result.get(key, 0) + modifier["value"]
    return result


def type_label(value):
    if value is None:
        return "null"
    if isinstance(value, bool):
        return "bool"
    if isinstance(value, (int, float)):
        return "number"
    return "text"


def build_sheets(data, concepts):
    actors = {a["id"]: a for a in data["actors"]}
    abilities = {a["id"]: a for a in data["abilities"]}
    items = {i["id"]: i for i in data["items"]}
    owners = defaultdict(list)
    for actor in data["actors"]:
        for ability_id in actor["ability_ids"]:
            role = "Врождённая" if ability_id in actor["innate_ids"] else "Market" if ability_id in actor["market_ids"] else "Встроенная"
            owners[ability_id].append((actor["kind"], actor["id"], actor["name"], role))
    for item in data["items"]:
        for ability_id in item["ability_ids"]:
            owners[ability_id].append(("Item", item["id"], item["name"], "Способность предмета"))
    for ability in data["abilities"]:
        if ability["available_to_heroes"]:
            permitted = ability["allowed_hero_ids"] or [a["id"] for a in data["actors"] if a["kind"] == "Hero" and a["available"]]
            for hero_id in permitted:
                owners[ability["id"]].append(("Hero", hero_id, actors.get(hero_id, {}).get("name", hero_id), "Награда / улучшение"))
    missing = sorted({id for id in owners if id not in abilities})
    if missing:
        raise ValueError("Referenced ability definitions missing: " + ", ".join(missing))

    all_items = []
    hero_items = []
    concepts_rows = []
    params_items = []
    stats_columns = list(STAT_NAMES)
    for item in data["items"]:
        restriction = join(actors.get(id, {}).get("name", id) for id in item["allowed_hero_ids"]) or item["eligibility"]
        names = join(abilities[id]["name"] for id in item["ability_ids"])
        stats = join(m["text"] for m in item["modifiers"])
        descriptions = join(abilities[id]["name"] + ": " + abilities[id]["description"] for id in item["ability_ids"])
        cooldowns = join(f"{abilities[id]['name']}: {abilities[id]['levels'][0]['cooldown']:g} с" for id in item["ability_ids"] if abilities[id]["kind"] == "ACTIVE")
        all_items.append([READY, "Герои", item["id"], item["name"], restriction, item["price"], item["sell_price"], stats,
            names, descriptions, cooldowns, "Индивидуальный у носителя", item["description"], item["source"]])
        numeric = normalized_stats(item)
        hero_items.append([item["id"], item["name"], READY, item["category"], item["price"], item["sell_price"], restriction,
            stats, names, join(item["ability_ids"]), descriptions, cooldowns, item["description"], join(item["tags"]), item["icon"], item["source"]]
            + [numeric.get(stat) for stat in stats_columns])
        for path, value in flatten(item["raw"]):
            params_items.append([READY, item["id"], item["name"], path, value, type_label(value), item["source"]])
    for item in concepts["items"]:
        job = actors[item["job"]]["name"]
        description = item["description"]
        stats = stat_text(item["stats"])
        ability_id = item["id"] + ".ability"
        note = item.get("notes", "")
        all_items.append([CONCEPT, "Job", item["id"], item["name"], job, item["price"], None, stats,
            item["ability"], description, item["cooldown"], "Индивидуальный у каждого солдата", "Одна покупка для всей Job; два общих Item Slot.", "Концепт из переписки"])
        concepts_rows.append([job, item["name"], CONCEPT, item["price"], stats, item["ability"], item["type"], item["cooldown"],
            "У каждого солдата свой; общего КД нет", description, note, item["id"], ability_id]
            + [item["stats"].get(stat) for stat in stats_columns])
        raw = {"price": item["price"], "job_id": item["job"], "stats": item["stats"], "ability": item["ability"],
            "cooldown_seconds": item["cooldown"], "parameters": item["parameters"], "description": description}
        for path, value in flatten(raw):
            params_items.append([CONCEPT, item["id"], item["name"], path, value, type_label(value), "tools/catalog/job_item_concepts.json"])

    ability_headers = ["ID способности", "Название", "Статус", "Категории носителей", "Носители", "ID носителей", "Источник получения",
        "Тип", "Активация", "Уровень", "Уровней", "КД, с", "Начальный КД, с", "Радиус области, px", "Поиск цели, px", "Дальность применения, px",
        "Недавний урон, с", "Выбор цели", "Доставка", "Цена способности, G", "Уровень Job", "Предыдущий уровень (ID)", "Описание с числами",
        "Эффекты и основные параметры", "Шаблон описания", "Доступна героям", "Разрешённые герои (ID)", "Приоритет AI", "Теги", "Иконка", "Ресурс"]
    ability_widths = [42, 31, 24, 23, 43, 48, 26, 17, 27, 12, 12, 15, 18, 19, 18, 23, 20, 35, 25, 21, 16, 45, 85, 80, 85, 18, 48, 15, 36, 58, 72]
    ability_groups = {key: [] for key in ("all", "Hero", "Job", "Enemy", "Summon", "Item", "Unassigned")}
    params_abilities = []

    def job_level(ability):
        level, seen = 1, set()
        while ability["prerequisite"] and ability["id"] not in seen:
            seen.add(ability["id"])
            ability = abilities[ability["prerequisite"]]
            level += 1
        return level

    def ability_row(ability, level, relevant_owners, overview=False):
        return [ability["id"], ability["name"], READY,
            join(sorted({o[0] for o in relevant_owners})), join(dict.fromkeys(o[2] for o in relevant_owners)),
            join(dict.fromkeys(o[1] for o in relevant_owners)), join(sorted({o[3] for o in relevant_owners})),
            KIND.get(ability["kind"], ability["kind"]), ACTIVATION.get(ability["activation"], ability["activation"]),
            "Все" if overview else level["level"], len(ability["levels"]),
            join(f"L{l['level']}: {l['cooldown']:g}" for l in ability["levels"]) if overview and len(ability["levels"]) > 1 else level["cooldown"],
            level["initial_cooldown"], level["area"], level["search"], level["cast"], level["recent"],
            TARGETING.get(ability["targeting"], ability["targeting"]), DELIVERY.get(ability["delivery"], ability["delivery"]),
            ability["price"], job_level(ability) if any(o[0] == "Job" for o in relevant_owners) else None,
            ability["prerequisite"], ability["description"] if overview else level["description"], effect_summary(level["raw"]),
            ability["template"], ability["available_to_heroes"], join(ability["allowed_hero_ids"]), ability["priority"],
            join(ability["tags"]), ability["icon"], ability["source"]]

    for ability in data["abilities"]:
        assigned = owners[ability["id"]]
        ability_groups["all"].append(ability_row(ability, ability["levels"][0], assigned, True))
        categories = {o[0] for o in assigned} or {"Unassigned"}
        for level in ability["levels"]:
            for group in categories:
                relevant = [o for o in assigned if o[0] == group]
                ability_groups[group].append(ability_row(ability, level, relevant))
            for path, value in flatten(level["raw"]):
                params_abilities.append([READY, ability["id"], ability["name"], level["level"], path, value, type_label(value), ability["source"]])
    for item in concepts["items"]:
        row = [item["id"] + ".ability", item["ability"], CONCEPT, "Item / Job", item["name"] + " / " + actors[item["job"]]["name"],
            item["id"] + "\n" + item["job"], "Концепт предмета Job", item["type"], "Автоматически по условию", 1, 1,
            item["cooldown"], None, None, None, None, None, "См. описание", "См. описание", None, None, "", item["description"],
            json.dumps(item["parameters"], ensure_ascii=False, indent=2), "", False, "Только солдаты указанной Job", None,
            "Концепт; индивидуальный КД", "", "tools/catalog/job_item_concepts.json"]
        assert len(row) == len(ability_headers)
        ability_groups["all"].append(row)
        ability_groups["Item"].append(row)
        for path, value in flatten({"type": item["type"], "cooldown_seconds": item["cooldown"], **item["parameters"]}):
            params_abilities.append([CONCEPT, row[0], row[1], 1, path, value, type_label(value), row[-1]])

    status_rows = []
    for status in sorted(data["statuses"], key=lambda s: (s["id"], s["source"], s["duration"])):
        fields = status["raw"].get("fields", {})
        status_rows.append([status["id"], status["name"], status["description"], status["duration"], status["max_stacks"],
            status["stack_policy"], status["polarity"], status["periodic_interval"], fields.get("prevents_actions"), fields.get("prevents_movement"),
            fields.get("breaks_on_hp_damage"), fields.get("grants_negative_status_immunity"), fields.get("causes_fear"), fields.get("grants_invulnerability"),
            fields.get("presentation_style"), join(f"{path} = {value}" for path, value in flatten(status["raw"])), status["source"]])
    actor_rows = []
    for actor in data["actors"]:
        fields = actor["raw"].get("fields", {})
        stats = fields.get("base_stats", fields.get("stat_modifiers", {})).get("fields", {})
        hero_abilities = [a["id"] for a in data["abilities"] if any(o[1] == actor["id"] for o in owners[a["id"]])]
        actor_rows.append([actor["kind"], actor["id"], actor["name"], actor["description"], actor["available"],
            join(actor["ability_ids"] or hero_abilities), join(actor["innate_ids"]), join(actor["market_ids"]),
            "Модификаторы профессии, не финальные статы солдата" if actor["kind"] == "Job" else "Базовые характеристики",
            join(f"{key} = {value}" for key, value in stats.items()), fields.get("unlock_price"), fields.get("capacity_price"),
            fields.get("attack_type"), fields.get("targeting_mode", fields.get("ai_behavior")),
            join(f"{path} = {value}" for path, value in flatten(actor["raw"])), actor["source"]])

    sheets = [
        Sheet("Все предметы", ["Статус", "Экипировка", "ID", "Название", "Кому доступен", "Цена покупки, G", "Цена продажи, G", "Характеристики носителя", "Способности", "Описание способностей", "КД", "Область КД", "Описание / модель владения", "Источник"], all_items, [25, 14, 48, 37, 28, 18, 18, 40, 40, 100, 30, 36, 70, 78], 4),
        Sheet("Предметы героев", ["ID", "Название", "Статус", "Категория", "Цена покупки, G", "Цена продажи, G", "Ограничения", "Все прямые бонусы", "Способности", "ID способностей", "Описание способностей", "Активные КД", "Описание предмета", "Теги", "Иконка", "Ресурс"] + [STAT_NAMES[s] for s in stats_columns], hero_items, [43, 34, 23, 17, 18, 18, 28, 42, 38, 46, 95, 32, 68, 33, 65, 74] + [20] * len(stats_columns)),
        Sheet("Предметы Job (концепты)", ["Job", "Название", "Статус", "Цена за всю Job, G", "Бонусы каждому солдату", "Способность", "Тип", "Личный КД, с", "Область КД", "Полное описание", "Неуточнённые параметры / примечания", "ID концепта", "ID способности-концепта"] + [STAT_NAMES[s] for s in stats_columns], concepts_rows, [19, 38, 25, 23, 42, 33, 17, 18, 43, 110, 70, 52, 58] + [20] * len(stats_columns)),
    ]
    for key, title in [("all", "Все способности"), ("Hero", "Способности героев"), ("Job", "Способности Job"), ("Enemy", "Способности врагов"), ("Summon", "Способности призывов"), ("Item", "Способности предметов"), ("Unassigned", "Прочие способности")]:
        sheets.append(Sheet(title, ability_headers, ability_groups[key], ability_widths))
    sheets += [
        Sheet("Параметры способностей", ["Статус", "ID способности", "Название", "Уровень", "Полный путь параметра", "Значение", "Тип значения", "Источник"], params_abilities, [25, 48, 35, 12, 100, 85, 17, 80], 4),
        Sheet("Параметры предметов", ["Статус", "ID предмета", "Название", "Полный путь параметра", "Значение", "Тип значения", "Источник"], params_items, [25, 48, 37, 100, 85, 17, 80], 3),
        Sheet("Статусы", ["ID", "Название", "Описание", "Длительность, с", "Макс. стаки", "Правило стаков", "Полярность", "Период, с", "Запрет действий", "Запрет движения", "Снимается уроном HP", "Иммунитет к дебаффам", "Страх", "Неуязвимость", "Визуальный стиль", "Все параметры", "Ресурс"], status_rows, [43, 30, 70, 19, 17, 26, 20, 16, 20, 20, 23, 25, 13, 20, 24, 110, 80]),
        Sheet("Носители", ["Тип", "ID", "Название", "Описание", "Доступен в новой игре / контенте", "Все способности (ID)", "Врождённые (ID)", "Навыки Market (ID)", "Как читать характеристики", "Характеристики", "Открытие Job, G", "Вместимость Job, G", "Тип атаки", "AI / выбор цели", "Все экспортируемые поля", "Ресурс"], actor_rows, [15, 45, 30, 85, 31, 65, 55, 65, 52, 55, 22, 24, 19, 28, 110, 75], 3),
    ]
    overview_rows = [
        ["Каталог игры", "Can Be Only One Hero", "Снимок текущего контента и последних согласованных концептов Job-предметов."],
        ["Дата выгрузки", data["generated_at"], f"Версия игры {data['game_version']}; Godot {data['engine']}"],
        ["Реализованные предметы", len(data["items"]), "Загружены напрямую из content/demo через Godot; это текущие цены и числа."],
        ["Предметы Job — концепты", len(concepts["items"]), "Не реализованы. Последняя версия: усиленные характеристики, цена за Job, КД у каждого солдата свой."],
        ["Предметов всего", len(all_items), "Реализованные предметы + концепты; фильтр «Статус» различает их."],
        ["Реализованные способности", len(data["abilities"]), "Включены все зарегистрированные AbilityDefinition, в том числе предметы и не назначенные носителям."],
        ["Уровни способностей", sum(len(a["levels"]) for a in data["abilities"]), "На специализированных листах каждый уровень Hero ability представлен отдельной строкой."],
        ["Способности-концепты", len(concepts["items"]), "Включены в «Все способности» и «Способности предметов», отмечены как концепты."],
        ["Носители", len(data["actors"]), "Герои, профессии, враги и призванные существа; конкретные носители перечислены у каждой способности."],
        ["Статусы, включая вложенные", len(data["statuses"]), "Включены варианты статусов из эффектов разных уровней, а не только отдельные .tres."],
        ["Единицы", "Время — секунды; расстояние — px; стоимость — Gold", "Проценты указаны числами 8, 15, 30 (не долями Excel 0.08). КД базовые, до сокращения КД."],
        ["Смысл нулевого КД", "Нет заданного таймера", "У пассивок могут быть отдельные интервалы/счётчики в эффектах. Все такие поля есть на листе параметров."],
        ["Пустые значения концептов", "Не определено", "Цена продажи, визуальные ресурсы и технические поля концептов не придуманы сверх обсуждения."],
        ["Язык", "Названия/описания текущего контента сохранены из игры", "Заголовки книги и концепты — по-русски. Шаблоны описаний сохранены рядом с текстом, в котором подставлены числа."],
        ["Параметры без потерь", "Отдельные фильтруемые листы", "Включены значения по умолчанию, внутренние КД, статусы, снаряды, призывы, операции модификаторов и пути скриптов."],
        ["Gameplay-данные", "Только чтение", "Создание каталога не меняет ресурсы, баланс, сохранения или статистику игрока."],
    ]
    for rule in concepts["rules"]:
        overview_rows.append(["Правило концептов Job", rule, "Относится только к новым предметам Job."])
    for sheet in sheets:
        target = sheet.name.replace("'", "''")
        overview_rows.append(["Открыть лист", Formula(f'HYPERLINK("#\'{target}\'!A1","{sheet.name}")', sheet.name), f"Строк данных: {len(sheet.rows)}"])
    overview_rows.append(["Ошибки ContentRegistry при выгрузке", len(data["validation_errors"]), join(data["validation_errors"]) or "Нет"])
    sheets.insert(0, Sheet("Обзор", ["Раздел", "Значение / переход", "Примечание"], overview_rows, [42, 95, 115], 1))
    assert len(all_items) == len(data["items"]) + 24
    assert len(concepts["items"]) == 24 and all(c == 4 for c in Counter(i["job"] for i in concepts["items"]).values())
    assert len({r[0] for r in ability_groups["all"]}) == len(data["abilities"]) + 24
    return sheets


def column_name(index):
    result = ""
    while index:
        index, rem = divmod(index - 1, 26)
        result = chr(65 + rem) + result
    return result


MC = "http://schemas.openxmlformats.org/markup-compatibility/2006"
EXCEL_COMPAT_NAMESPACES = {
    "x14ac": "http://schemas.microsoft.com/office/spreadsheetml/2009/9/ac",
    "xr": "http://schemas.microsoft.com/office/spreadsheetml/2014/revision",
    "xr2": "http://schemas.microsoft.com/office/spreadsheetml/2015/revision2",
    "xr3": "http://schemas.microsoft.com/office/spreadsheetml/2016/revision3",
}


def compatibility_prefixes(node):
    """Prefixes in MC attribute values are invisible to ElementTree's writer."""
    prefixes = set()
    for key, value in node.attrib.items():
        if key.startswith("{" + MC + "}") or (node.tag == "{" + MC + "}Choice" and key == "Requires"):
            for token in value.split():
                prefixes.add(token.split(":", 1)[0])
    return prefixes


def validate_compatibility_namespaces(data):
    scopes = [{}]
    pending = {}
    for event, value in ET.iterparse(io.BytesIO(data), events=("start-ns", "start", "end")):
        if event == "start-ns":
            prefix, uri = value
            pending[prefix] = uri
        elif event == "start":
            scope = {**scopes[-1], **pending}
            pending.clear()
            scopes.append(scope)
            missing = compatibility_prefixes(value) - scope.keys()
            if missing:
                raise ValueError("Undeclared Excel compatibility prefixes: " + ", ".join(sorted(missing)))
        else:
            scopes.pop()


def repair_compatibility_namespaces(data):
    """Restore Excel's known aliases without rewriting cells or formulas."""
    tree = ET.fromstring(data)
    required = set().union(*(compatibility_prefixes(node) for node in tree.iter()))
    declared = {}
    for event, value in ET.iterparse(io.BytesIO(data), events=("start-ns", "start")):
        if event == "start": break
        declared[value[0]] = value[1]
    missing = required - declared.keys()
    if missing:
        unknown = missing - EXCEL_COMPAT_NAMESPACES.keys()
        if unknown:
            raise ValueError("Unknown Excel compatibility prefixes: " + ", ".join(sorted(unknown)))
        start = re.search(rb"<(?![?!])", data).start()
        end = data.index(b">", start)
        if data[end - 1:end] == b"/": end -= 1
        declarations = "".join(f' xmlns:{prefix}="{EXCEL_COMPAT_NAMESPACES[prefix]}"' for prefix in sorted(missing))
        data = data[:end] + declarations.encode("utf-8") + data[end:]
    validate_compatibility_namespaces(data)
    return data


def xml_bytes(root):
    return repair_compatibility_namespaces(ET.tostring(root, encoding="utf-8", xml_declaration=True))


def invalidate_calculation_chain(parts):
    """Excel must rebuild its formula-order cache after cells move or change."""
    rel_path = "xl/_rels/workbook.xml.rels"
    relationships = ET.fromstring(parts[rel_path])
    removed = False
    for node in list(relationships):
        if node.get("Type", "").endswith("/calcChain"):
            target = node.get("Target", "calcChain.xml")
            from posixpath import normpath
            parts.pop(normpath("xl/" + target) if not target.startswith("/") else target.lstrip("/"), None)
            relationships.remove(node)
            removed = True
    if not removed: return False
    parts[rel_path] = xml_bytes(relationships)
    types = ET.fromstring(parts["[Content_Types].xml"])
    for node in list(types):
        if node.get("ContentType", "").endswith(".calcChain+xml"):
            types.remove(node)
    parts["[Content_Types].xml"] = xml_bytes(types)
    return True


def styles_xml():
    root = ET.Element("styleSheet", xmlns=MAIN)
    fmt = ET.SubElement(root, "numFmts", count="2")
    ET.SubElement(fmt, "numFmt", numFmtId="164", formatCode="#,##0.##")
    ET.SubElement(fmt, "numFmt", numFmtId="165", formatCode='#,##0.##;-#,##0.##;"—"')
    fonts = ET.SubElement(root, "fonts", count="3")
    for name, size, color, bold in [("Calibri", 11, "FF1F2937", False), ("Calibri", 11, "FFFFFFFF", True), ("Consolas", 10, "FF334155", False)]:
        font = ET.SubElement(fonts, "font")
        ET.SubElement(font, "sz", val=str(size))
        ET.SubElement(font, "color", rgb=color)
        ET.SubElement(font, "name", val=name)
        if bold:
            ET.SubElement(font, "b")
    fills = ET.SubElement(root, "fills", count="7")
    for pattern, color in [("none", None), ("gray125", None), ("solid", "FF1E293B"), ("solid", "FFFEF3C7"), ("solid", "FFDCFCE7"), ("solid", "FFEFF6FF"), ("solid", "FFECFDF5")]:
        fill = ET.SubElement(fills, "fill")
        p = ET.SubElement(fill, "patternFill", patternType=pattern)
        if color:
            ET.SubElement(p, "fgColor", rgb=color)
            ET.SubElement(p, "bgColor", indexed="64")
    borders = ET.SubElement(root, "borders", count="2")
    for visible in [False, True]:
        border = ET.SubElement(borders, "border")
        for side in ["left", "right", "top", "bottom", "diagonal"]:
            edge = ET.SubElement(border, side, **({"style": "thin"} if visible and side != "diagonal" else {}))
            if visible and side != "diagonal":
                ET.SubElement(edge, "color", rgb="FFE2E8F0")
    style_xfs = ET.SubElement(root, "cellStyleXfs", count="1")
    ET.SubElement(style_xfs, "xf", numFmtId="0", fontId="0", fillId="0", borderId="0")
    xfs = ET.SubElement(root, "cellXfs", count="9")
    for font, fill, border, fmt in [(0,0,0,0), (1,2,1,0), (0,0,1,0), (0,0,1,164), (0,3,1,0), (0,4,1,0), (2,0,1,0), (0,5,1,165), (0,6,1,164)]:
        xf = ET.SubElement(xfs, "xf", numFmtId=str(fmt), fontId=str(font), fillId=str(fill), borderId=str(border), xfId="0", applyAlignment="1")
        if fmt:
            xf.set("applyNumberFormat", "1")
        ET.SubElement(xf, "alignment", vertical="top", wrapText="1")
    cell_styles = ET.SubElement(root, "cellStyles", count="1")
    ET.SubElement(cell_styles, "cellStyle", name="Normal", xfId="0", builtinId="0")
    ET.SubElement(root, "dxfs", count="0")
    ET.SubElement(root, "tableStyles", count="0", defaultTableStyle="TableStyleMedium2", defaultPivotStyle="PivotStyleLight16")
    return xml_bytes(root)


def cell(parent, reference, value, style=2):
    value = clean(value)
    if value is None or value == "":
        if style == 7:
            ET.SubElement(parent, "c", r=reference, s="7")
        return
    attrs = {"r": reference, "s": str(style)}
    if isinstance(value, Formula):
        numeric = isinstance(value.cached, (int, float))
        attrs["s"] = "8"
        node = ET.SubElement(parent, "c", **attrs, **({} if numeric else {"t": "str"}))
        ET.SubElement(node, "f").text = value.expression
        ET.SubElement(node, "v").text = format(value.cached, ".15g") if numeric else value.cached
    elif isinstance(value, bool):
        ET.SubElement(ET.SubElement(parent, "c", **attrs, t="b"), "v").text = "1" if value else "0"
    elif isinstance(value, (int, float)):
        if not math.isfinite(value):
            raise ValueError(f"Nonfinite number at {reference}")
        attrs["s"] = "7" if style == 7 else "3"
        ET.SubElement(ET.SubElement(parent, "c", **attrs), "v").text = format(value, ".15g")
    else:
        node = ET.SubElement(parent, "c", **attrs, t="inlineStr")
        text = ET.SubElement(ET.SubElement(node, "is"), "t", {"{http://www.w3.org/XML/1998/namespace}space": "preserve"})
        text.text = str(value)


def write_workbook(path, sheets):
    if path.exists():
        raise FileExistsError(f"Refusing to overwrite an existing workbook: {path}")
    types = ET.Element("Types", xmlns="http://schemas.openxmlformats.org/package/2006/content-types")
    ET.SubElement(types, "Default", Extension="rels", ContentType="application/vnd.openxmlformats-package.relationships+xml")
    ET.SubElement(types, "Default", Extension="xml", ContentType="application/xml")
    overrides = {"/xl/workbook.xml": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml",
        "/xl/styles.xml": "application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml",
        "/docProps/core.xml": "application/vnd.openxmlformats-package.core-properties+xml",
        "/docProps/app.xml": "application/vnd.openxmlformats-officedocument.extended-properties+xml"}
    workbook = ET.Element("workbook", {"xmlns": MAIN, "xmlns:r": REL})
    book_views = ET.SubElement(workbook, "bookViews")
    ET.SubElement(book_views, "workbookView", activeTab="0")
    ws = ET.SubElement(workbook, "sheets")
    rels = ET.Element("Relationships", xmlns=PKG)
    with ZipFile(path, "w", compression=ZIP_DEFLATED, compresslevel=7) as archive:
        for index, sheet in enumerate(sheets, 1):
            if len(sheet.name) > 31 or len(set(sheet.headers)) != len(sheet.headers):
                raise ValueError(f"Invalid sheet/header names: {sheet.name}")
            for row in sheet.rows:
                assert len(row) == len(sheet.headers), (sheet.name, len(row), len(sheet.headers))
            ET.SubElement(ws, "sheet", name=sheet.name, sheetId=str(index), **{"r:id": f"rId{index}"})
            ET.SubElement(rels, "Relationship", Id=f"rId{index}", Type=REL + "/worksheet", Target=f"worksheets/sheet{index}.xml")
            rows = sheet.rows or [["Нет назначенных записей"] + [None] * (len(sheet.headers) - 1)]
            reference = f"A1:{column_name(len(sheet.headers))}{len(rows) + 1}"
            root = ET.Element("worksheet", {"xmlns": MAIN, "xmlns:r": REL})
            properties = ET.SubElement(root, "sheetPr")
            ET.SubElement(properties, "tabColor", rgb="FF" + sheet.tab_color)
            ET.SubElement(root, "dimension", ref=reference)
            views = ET.SubElement(root, "sheetViews")
            view = ET.SubElement(views, "sheetView", workbookViewId="0", showGridLines="0", zoomScale=str(sheet.zoom))
            ET.SubElement(view, "pane", xSplit=str(sheet.freeze), ySplit="1", topLeftCell=f"{column_name(sheet.freeze + 1)}2", activePane="bottomRight", state="frozen")
            ET.SubElement(view, "selection", pane="bottomRight", activeCell=f"{column_name(sheet.freeze + 1)}2", sqref=f"{column_name(sheet.freeze + 1)}2")
            ET.SubElement(root, "sheetFormatPr", defaultRowHeight="28")
            cols = ET.SubElement(root, "cols")
            for col, width in enumerate(sheet.widths, 1):
                ET.SubElement(cols, "col", min=str(col), max=str(col), width=str(width), customWidth="1", **({"hidden": "1"} if col - 1 in sheet.hidden_columns else {}))
            body = ET.SubElement(root, "sheetData")
            header = ET.SubElement(body, "row", r="1", ht="42", customHeight="1")
            for col, text in enumerate(sheet.headers, 1):
                cell(header, f"{column_name(col)}1", text, 1)
            for row_index, row in enumerate(rows, 2):
                lines = 1
                for value, width in zip(row, sheet.widths):
                    text = str(value.cached) if isinstance(value, Formula) else str(value or "")
                    lines = max(lines, sum(max(1, math.ceil(len(part) / max(8, width - 3))) for part in text.split("\n")))
                node = ET.SubElement(body, "row", r=str(row_index), ht=str(min(360, max(28, lines * 14 + 8))), customHeight="1")
                for col, value in enumerate(row, 1):
                    header_name = sheet.headers[col - 1]
                    style = 4 if value in (CONCEPT, "Концепт") else 5 if value in (READY, "В игре") else 6 if header_name.startswith("ID") or header_name in ["Ресурс", "Источник", "Полный путь параметра"] else 2
                    if col - 1 in sheet.editable_columns and not isinstance(value, Formula):
                        style = 7
                    cell(node, f"{column_name(col)}{row_index}", value, style)
            for priority, config in enumerate(sheet.conditional_formats, 1):
                formatting = ET.SubElement(root, "conditionalFormatting", sqref=config["range"])
                rule = ET.SubElement(formatting, "cfRule", type=config["type"], priority=str(priority))
                if config["type"] == "dataBar":
                    bar = ET.SubElement(rule, "dataBar", showValue="1")
                    ET.SubElement(bar, "cfvo", type="min")
                    ET.SubElement(bar, "cfvo", type="max")
                    ET.SubElement(bar, "color", rgb=config.get("color", "FF60A5FA"))
                elif config["type"] == "colorScale":
                    scale = ET.SubElement(rule, "colorScale")
                    ET.SubElement(scale, "cfvo", type="min")
                    ET.SubElement(scale, "cfvo", type="num", val="0")
                    ET.SubElement(scale, "cfvo", type="max")
                    for color in ["FFBFDBFE", "FFF0FDF4", "FFFECACA"]:
                        ET.SubElement(scale, "color", rgb=color)
            if sheet.validations:
                validations = ET.SubElement(root, "dataValidations", count=str(len(sheet.validations)))
                for config in sheet.validations:
                    attributes = {"type": config["type"], "sqref": config["range"], "allowBlank": "1", "showErrorMessage": "1", "errorStyle": "stop", "errorTitle": "Проверьте значение", "error": config.get("message", "Введите допустимое число.")}
                    if config.get("operator"):
                        attributes["operator"] = config["operator"]
                    validation = ET.SubElement(validations, "dataValidation", **attributes)
                    ET.SubElement(validation, "formula1").text = str(config["min"])
                    if "max" in config:
                        ET.SubElement(validation, "formula2").text = str(config["max"])
            ET.SubElement(root, "pageMargins", left="0.3", right="0.3", top="0.5", bottom="0.5", header="0.2", footer="0.2")
            ET.SubElement(root, "pageSetup", orientation="landscape", paperSize="9", fitToWidth="1", fitToHeight="0")
            parts = ET.SubElement(root, "tableParts", count="1")
            ET.SubElement(parts, "tablePart", **{"r:id": "rId1"})
            table = ET.Element("table", xmlns=MAIN, id=str(index), name=f"Catalog_{index}", displayName=f"Catalog_{index}", ref=reference, totalsRowShown="0")
            ET.SubElement(table, "autoFilter", ref=reference)
            columns = ET.SubElement(table, "tableColumns", count=str(len(sheet.headers)))
            for col, text in enumerate(sheet.headers, 1):
                ET.SubElement(columns, "tableColumn", id=str(col), name=text)
            ET.SubElement(table, "tableStyleInfo", name=sheet.table_style, showFirstColumn="0", showLastColumn="0", showRowStripes="1", showColumnStripes="0")
            sheet_rels = ET.Element("Relationships", xmlns=PKG)
            ET.SubElement(sheet_rels, "Relationship", Id="rId1", Type=REL + "/table", Target=f"../tables/table{index}.xml")
            archive.writestr(f"xl/worksheets/sheet{index}.xml", xml_bytes(root))
            archive.writestr(f"xl/worksheets/_rels/sheet{index}.xml.rels", xml_bytes(sheet_rels))
            archive.writestr(f"xl/tables/table{index}.xml", xml_bytes(table))
            overrides[f"/xl/worksheets/sheet{index}.xml"] = "application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"
            overrides[f"/xl/tables/table{index}.xml"] = "application/vnd.openxmlformats-officedocument.spreadsheetml.table+xml"
        ET.SubElement(rels, "Relationship", Id=f"rId{len(sheets)+1}", Type=REL + "/styles", Target="styles.xml")
        ET.SubElement(workbook, "calcPr", calcId="191029", calcMode="auto", fullCalcOnLoad="1")
        top = ET.Element("Relationships", xmlns=PKG)
        for id_, kind, target in [("rId1", REL + "/officeDocument", "xl/workbook.xml"), ("rId2", "http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties", "docProps/core.xml"), ("rId3", REL + "/extended-properties", "docProps/app.xml")]:
            ET.SubElement(top, "Relationship", Id=id_, Type=kind, Target=target)
        for part, content_type in overrides.items():
            ET.SubElement(types, "Override", PartName=part, ContentType=content_type)
        core = ET.Element("cp:coreProperties", {"xmlns:cp": "http://schemas.openxmlformats.org/package/2006/metadata/core-properties", "xmlns:dc": "http://purl.org/dc/elements/1.1/", "xmlns:dcterms": "http://purl.org/dc/terms/", "xmlns:xsi": "http://www.w3.org/2001/XMLSchema-instance"})
        ET.SubElement(core, "dc:title").text = "Can Be Only One Hero — каталог предметов и способностей"
        ET.SubElement(core, "dc:creator").text = "Can Be Only One Hero"
        ET.SubElement(core, "dcterms:created", {"xsi:type": "dcterms:W3CDTF"}).text = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
        app = ET.Element("Properties", xmlns="http://schemas.openxmlformats.org/officeDocument/2006/extended-properties")
        ET.SubElement(app, "Application").text = "Can Be Only One Hero Catalog Export"
        archive.writestr("[Content_Types].xml", xml_bytes(types))
        archive.writestr("_rels/.rels", xml_bytes(top))
        archive.writestr("xl/workbook.xml", xml_bytes(workbook))
        archive.writestr("xl/_rels/workbook.xml.rels", xml_bytes(rels))
        archive.writestr("xl/styles.xml", styles_xml())
        archive.writestr("docProps/core.xml", xml_bytes(core))
        archive.writestr("docProps/app.xml", xml_bytes(app))


def verify_workbook(path, sheets):
    with ZipFile(path) as archive:
        assert archive.testzip() is None, "ZIP CRC failure"
        for name in archive.namelist():
            if name.endswith((".xml", ".rels")):
                ET.fromstring(archive.read(name))
        book = ET.fromstring(archive.read("xl/workbook.xml"))
        actual_names = [n.attrib["name"] for n in book.findall(f"{{{MAIN}}}sheets/{{{MAIN}}}sheet")]
        assert actual_names == [s.name for s in sheets]
        for index, sheet in enumerate(sheets, 1):
            root = ET.fromstring(archive.read(f"xl/worksheets/sheet{index}.xml"))
            rows = root.findall(f"{{{MAIN}}}sheetData/{{{MAIN}}}row")
            assert len(rows) == max(1, len(sheet.rows)) + 1, sheet.name
            table = ET.fromstring(archive.read(f"xl/tables/table{index}.xml"))
            assert len(table.findall(f"{{{MAIN}}}tableColumns/{{{MAIN}}}tableColumn")) == len(sheet.headers)
        xml = archive.read("xl/worksheets/sheet4.xml").decode("utf-8")
        assert xml.count(CONCEPT) == 24, "Missing Job item concepts"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("catalog", type=Path, help="JSON exported by export_catalog.gd")
    parser.add_argument("--out", type=Path, default=ROOT / "Game_Content_Catalog.xlsx")
    args = parser.parse_args()
    data = json.loads(args.catalog.read_text(encoding="utf-8"))
    concepts = json.loads((Path(__file__).with_name("job_item_concepts.json")).read_text(encoding="utf-8"))
    sheets = build_sheets(data, concepts)
    if args.out.exists():
        raise FileExistsError(f"Refusing to overwrite an existing workbook: {args.out}")
    with tempfile.TemporaryDirectory(prefix=".catalog-build-", dir=args.out.parent) as directory:
        temporary = Path(directory) / args.out.name
        write_workbook(temporary, sheets)
        verify_workbook(temporary, sheets)
        temporary.replace(args.out)
    print(f"Workbook created and verified: {args.out}")
    print(f"{len(data['items'])} implemented items + {len(concepts['items'])} Job concepts; {len(data['abilities'])} implemented abilities; {len(sheets)} sheets; {args.out.stat().st_size:,} bytes.")
    for sheet in sheets:
        print(f"  {sheet.name}: {len(sheet.rows)} rows")


if __name__ == "__main__":
    main()
