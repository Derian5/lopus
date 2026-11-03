"""Normalize the 24 designer-authored Job items from the edited workbook.

Russian prose and the plain stat text are authoritative, not stale parameter rows.
The mechanics below record the user's explicit clarifications from this session.
"""
from pathlib import Path
import argparse
import json
import re
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/"tools"/"catalog"))
from build_balance_workbook import read_previous

# mechanic, kind, cooldown, parameters, authoritative Russian description template
SPECS = {
"harvest_hook_spear": ("nth_hit_stun","passive",0,{"hits":4,"stun":1},"Каждая {e0.parameters.hits}-я обычная атака [cc]оглушает на {e0.parameters.stun}s[/cc]. Счётчик индивидуальный."),
"field_kettle": ("last_rush","active",22,{"threshold":0.35,"base_percent":12,"per_death_percent":7},"Ниже {e0.parameters.threshold:pct}% HP получает [buff]+{e0.parameters.base_percent}% урона и ещё +{e0.parameters.per_death_percent}% за каждого погибшего союзного героя или солдата[/buff] до конца боя. Повторное применение обновляет величину, не складывая усиление. Призывы не учитываются."),
"village_elders_horn": ("ally_shield","active",12,{"radius":150,"per_ally_percent":10},"Получает [shield]щит {e0.parameters.per_ally_percent}% своего максимального HP за каждого другого союзного ополченца[/shield]. Щит действует до поглощения; повторное применение не складывает одноимённые щиты."),
"village_watch_gambeson": ("nearby_basic_reduction","passive",0,{"radius":140,"per_ally_percent":8},"Получает [shield]на {e0.parameters.per_ally_percent}% меньше урона обычных атак за каждого другого союзного ополченца рядом[/shield]. Урон способностей не уменьшается."),
"iron_oath_gospel": ("heal_echo","passive",0,{"radius":160,"percent":50},"Каждое эффективное лечение дополнительно [heal]исцеляет другого раненого союзника на {e0.parameters.percent}% восстановленного HP[/heal]. Дополнительное исцеление не запускает новую цепочку."),
"quiet_prayer_censer": ("overheal_shield","passive",0,{"percent":100},"[shield]{e0.parameters.percent}% избыточного лечения превращается в щит[/shield]. Щит без ограничения величины, складывается от разных жрецов и действует до поглощения."),
"last_confession_seal": ("deferred_death","active",24,{"radius":280,"threshold":0.25,"duration":10},"Союзник ниже {e0.parameters.threshold:pct}% HP получает [buff]бессмертие на {e0.parameters.duration}s[/buff]. Достигнув 0 HP, продолжает сражаться, но по окончании эффекта погибает, даже если был вылечен. Если 0 HP не достигал — выживает."),
"consecrated_oil_flask": ("healing_damage","passive",0,{"percent":50},"[dmg]{e0.parameters.percent}% эффективного лечения наносится уроном ближайшему к исцелённому союзнику врагу[/dmg]. Этот урон не запускает вампиризм."),
"rooted_greaves": ("knockback_resistance","passive",0,{"percent":80},"[buff]Отбрасывание владельца уменьшается на {e0.parameters.percent}%[/buff]."),
"funeral_watch_lantern": ("armor_blessing","active",5,{"armor":10,"duration":15},"Увеличивает [buff]броню союзного щитоносца на {e0.parameters.armor} на {e0.parameters.duration}s[/buff]. Число стаков не ограничено; каждый стак имеет собственную длительность."),
"last_redoubt_chain": ("taunt_armor","active",18,{"radius":130,"duration":3,"armor":50},"[cc]Провоцирует одного врага, атакующего другого союзника, на {e0.parameters.duration}s[/cc] и получает [buff]+{e0.parameters.armor} брони на это время[/buff]. Уже начатые удары врага не перенаправляются."),
"city_gate_shield": ("recent_damage_burst","passive",8,{"radius":160,"window":8,"percent":30},"Раз в {cd}s наносит окружающим врагам [dmg]{e0.parameters.percent}% фактически потерянного HP за последние {e0.parameters.window}s[/dmg]. Поглощённый щитами урон не учитывается."),
"closed_circle_chalk": ("summon_vitality","passive",0,{"percent":20},"Собственные призывы получают [buff]+{e0.parameters.percent}% максимального HP[/buff]. При слиянии бонус сохраняется один раз, а не применяется заново к уже усиленной сумме."),
"hungry_pact_ring": ("summon_death_heal","passive",3,{"percent":16},"Гибель собственного призванного существа [heal]восстанавливает {e0.parameters.percent}% максимального HP владельца[/heal]. Слияние, разделение и окончание срока призыва не запускают лечение."),
"marrow_whistle": ("double_summon","active",16,{"count":2,"power_percent":130},"Следующий призыв создаёт [summon]{e0.parameters.count} существ, каждое со {e0.parameters.power_percent}% обычного HP и урона[/summon]. Требуются два свободных места. Слияние использует фактические усиленные характеристики."),
"otherworldly_beast_bridle": ("summon_siphon","passive",0,{"percent":15},"Получает [buff]{e0.parameters.percent}% максимального HP и урона каждого собственного живого призыва[/buff]. Временно поглощённые слиянием существа отдельно не учитываются."),
"executioners_serrated_cleaver": ("bleed_on_hit","passive",0,{"damage":4,"duration":4},"Каждая обычная атака накладывает [dmg]кровотечение: {e0.parameters.damage} урона/с на {e0.parameters.duration}s[/dmg]. Число стаков не ограничено; каждый стак истекает отдельно."),
"judicial_duel_gauntlet": ("first_target_strike","passive",0,{"percent":250},"Первая успешная обычная атака по каждому новому противнику наносит [dmg]{e0.parameters.percent}% обычного урона[/dmg]. Критический множитель применяется поверх этого усиления."),
"penitents_harness": ("low_hp_fury","active",24,{"threshold":0.4,"speed_percent":25,"crit_percent":25,"duration":5},"Ниже {e0.parameters.threshold:pct}% HP получает [buff]+{e0.parameters.speed_percent}% скорости атаки и +{e0.parameters.crit_percent}% шанса крита на {e0.parameters.duration}s[/buff]."),
"grave_regiment_axe": ("damage_to_armor","passive",0,{"percent":50},"Получает [buff]броню в размере {e0.parameters.percent}% своего текущего урона атаки[/buff]."),
"clay_tipped_quiver": ("basic_splash","passive",0,{"radius":60,"percent":35},"Стрелы наносят основной цели обычный урон, а остальным врагам вокруг неё — [dmg]{e0.parameters.percent}% урона атаки[/dmg]. Осколки не запускают эффекты обычных атак."),
"grave_watchers_lens": ("basic_penetration","passive",0,{"percent":50},"Обычные атаки [dmg]игнорируют {e0.parameters.percent}% брони цели[/dmg]."),
"marsh_tracker_bandolier": ("root_retreat","active",18,{"radius":90,"root_duration":0.6,"retreat_distance":50},"Когда враг подходит близко, [cc]обездвиживает его на {e0.parameters.root_duration}s[/cc] и [buff]отступает на {e0.parameters.retreat_distance} px[/buff] в безопасном направлении."),
"raven_bone_arrows": ("execute_bonus","passive",0,{"threshold":0.3,"percent":30},"Обычные атаки наносят [dmg]на {e0.parameters.percent}% больше урона[/dmg] противникам ниже {e0.parameters.threshold:pct}% HP."),
}


def parse_stats(text):
    result = {}
    for line in (text or "").splitlines():
        match = re.search(r"([+-]?\d+(?:[.,]\d+)?)",line)
        if not match: raise ValueError("Unrecognized stat: "+line)
        value = float(match.group(1).replace(",","."))
        lower = line.lower()
        if "шанс" in lower and "крит" in lower: key = "crit_chance"
        elif "скорост" in lower and "атак" in lower: key = "attack_speed_percent"
        elif "скорост" in lower: key = "movement_speed_percent"
        elif "вампир" in lower: key = "lifesteal"
        elif "сокращ" in lower or "кд" in lower: key = "cooldown_reduction"
        elif "реген" in lower or "hp/" in lower: key = "hp_regen"
        elif "hp" in lower or "хп" in lower: key = "max_hp_percent" if "%" in lower else "max_hp"
        elif "брон" in lower: key = "armor"
        elif "дальност" in lower: key = "attack_range"
        elif "урон" in lower: key = "damage"
        else: raise ValueError("Unrecognized stat: "+line)
        result[key] = value
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("workbook",type=Path)
    parser.add_argument("--out",type=Path,default=ROOT/"tools/items/job_items.json")
    args = parser.parse_args()
    rows = read_previous(args.workbook)["Предметы"]
    designs = []
    for row in rows:
        key = str(row["Ключ"])
        if key.startswith("concept."):
            _,job,slug = key.split(".",2)
        elif key.startswith("item.job_"):
            job,slug = key.removeprefix("item.job_").split("_",1)
        else:
            continue
        mechanic,kind,cd,params,template = SPECS[slug]
        prose = row["Способность"]
        ability_name = prose.splitlines()[0].split("—",1)[0].strip()
        designs.append({"concept_id":f"concept.{job}.{slug}","id":f"item.job_{job}_{slug}","ability_id":f"ability.item_job_{job}_{slug}",
            "job_id":"job."+job,"slug":slug,"name":row["Предмет"],"price":int(row["Цена G"]),
            "stats":parse_stats(row["Все статы"]),"ability_name":ability_name,"kind":kind,"cooldown":cd,
            "mechanic":mechanic,"parameters":params,"description_template":template,"designer_prose":prose,
            "icon":f"res://graphics/ui/item_icons/job_items/{job}/{slug}.png"})
    assert len(designs)==24
    payload = {"version":1,"source":args.workbook.name,"clarifications":[
        "Русский основной текст важнее оставшейся строки Параметры.",
        "Последний рывок: до конца боя, без призывов, не складывается сам с собой.",
        "Бессмертие: достигавший 0 HP погибает в конце эффекта, даже после лечения.",
        "Рог: КД 12 с; щиты Рога и Кадила до поглощения; броня Цепи 3 с; взрыв Щита — 160 px.",
        "Стоимость продажи новых Job-предметов следует существующему правилу 50% цены покупки."
    ],"items":designs}
    args.out.write_text(json.dumps(payload,ensure_ascii=False,indent=2)+"\n",encoding="utf-8")
    print(f"Normalized {len(designs)} designer-authored Job items: {args.out}")


if __name__=="__main__": main()
