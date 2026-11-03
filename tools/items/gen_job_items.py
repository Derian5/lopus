"""Generate shared Job items from the normalized designer-authored specification.

Only writes content/demo/job_items, abilities/job_items and statuses/job_items.
Hero item content and its existing generator are independent.
"""
from pathlib import Path
import json
import re

ROOT = Path(__file__).resolve().parents[2]
DATA = Path(__file__).with_name("job_items.json")
TEXT = json.loads(Path(__file__).with_name("job_item_text_en.json").read_text(encoding="utf-8"))


class Ref(str): pass


def value(v):
    if isinstance(v,Ref): return str(v)
    if isinstance(v,bool): return str(v).lower()
    if isinstance(v,str): return json.dumps(v,ensure_ascii=False)
    if isinstance(v,dict): return "{\n"+",\n".join(value(str(k))+": "+value(n) for k,n in v.items())+"\n}"
    return str(v)


def write(path,class_name,ext,subs,fields):
    target = ROOT/path
    target.parent.mkdir(parents=True,exist_ok=True)
    uid = ""
    if target.exists():
        import re
        match = re.search(r'^\[gd_resource[^\]]* uid="([^"]+)"',target.read_text(encoding="utf-8"))
        if match: uid = ' uid="'+match.group(1)+'"'
    lines = [f'[gd_resource type="Resource" script_class="{class_name}" load_steps={len(ext)+len(subs)+1} format=3{uid}]',""]
    for i,(type_,resource) in enumerate(ext,1): lines.append(f'[ext_resource type="{type_}" path="{resource}" id="{i}"]')
    for id_,props in subs:
        lines += ["",f'[sub_resource type="Resource" id="{id_}"]']
        lines += [key+" = "+value(v) for key,v in props.items()]
    lines += ["","[resource]"]+[key+" = "+value(v) for key,v in fields.items()]
    target.write_text("\n".join(lines)+"\n",encoding="utf-8")


def names(values): return Ref('Array[StringName](['+", ".join('&"'+v+'"' for v in values)+'])')


def make_status(slug,params,kind):
    path = f"content/demo/statuses/job_items/{slug}.tres"
    fields = {"script":Ref('ExtResource("1")'),"id":Ref('&"status.job_item_'+slug+'"'),"display_name":TEXT["status_names"][kind],"description":TEXT["status_description"],
        "default_duration":params.get("duration",params.get("stun",params.get("root_duration",0))),"polarity":1 if kind=="armor" else 2}
    ext = [("Script","res://content/definitions/status_definition.gd")]
    subs = []
    if kind in ("stun","root"):
        fields["prevents_actions" if kind=="stun" else "prevents_movement"] = True
        fields["presentation_style"] = Ref('&"stun"' if kind=="stun" else '&"root"')
    else:
        fields.update(max_stacks=0,stack_policy=1,independent_stack_durations=True)
        if kind=="bleed":
            ext.append(("Script","res://content/definitions/effects/damage_effect.gd"))
            subs.append(("Tick",{"script":Ref('ExtResource("2")'),"effect_id":Ref('&"effect.job_item_bleed_tick"'),"amount":params["damage"]}))
            fields.update(periodic_interval=1.0,periodic_effects=Ref('Array[AbilityEffect]([SubResource("Tick")])'),presentation_style=Ref('&"bleed"'))
        else:
            ext.append(("Script","res://content/definitions/effects/stat_modifier.gd"))
            subs.append(("Armor",{"script":Ref('ExtResource("2")'),"stat":"armor","operation":0,"value":params["armor"]}))
            fields["stat_modifiers"] = Ref('Array[ExtResource("2")]([SubResource("Armor")])')
            fields["presentation_style"] = Ref('&"ward"')
    write(path,"StatusDefinition",ext,subs,fields)
    return "res://"+path


def main():
    data = json.loads(DATA.read_text(encoding="utf-8"))
    assert set(TEXT["items"]) == {item["slug"] for item in data["items"]}, "English text must cover every Job item"
    for item in data["items"]:
        text = TEXT["items"][item["slug"]]
        for pattern in (r"\{[^}]+\}", r"\[/?[a-z]+\]"):
            assert sorted(re.findall(pattern,text["description_template"])) == sorted(re.findall(pattern,item["description_template"])), item["slug"]
        job = item["job_id"].split(".")[1]
        params = dict(item["parameters"])
        ext = [("Script","res://content/definitions/ability_definition.gd"),("Script","res://content/definitions/effects/job_item_effect.gd")]
        status_kind = {"nth_hit_stun":"stun","root_retreat":"root","bleed_on_hit":"bleed","armor_blessing":"armor"}.get(item["mechanic"])
        if status_kind:
            status = make_status(item["mechanic"],params,status_kind)
            ext.append(("Resource",status))
            params["status"] = Ref('ExtResource("3")')
        ability_path = f"content/demo/abilities/job_items/{job}/{item['slug']}.tres"
        priority = 220 if item["mechanic"]=="double_summon" else 180
        fields = {"script":Ref('ExtResource("1")'),"id":Ref('&"'+item["ability_id"]+'"'),"display_name":text["ability_name"],
            "description":text["description_template"],"kind":1 if item["kind"]=="passive" else 0,"cooldown_seconds":float(item["cooldown"]),
            "targeting_policy":0,"delivery_method":0,"priority":priority,"area_radius":float(params.get("radius",0)),
            "available_to_heroes":False,"effects":Ref('Array[AbilityEffect]([SubResource("Effect")])'),
            "tags":names(["ability","item","job_item",item["kind"]]),"presentation_style":Ref('&"ward"')}
        subs = [("Effect",{"script":Ref('ExtResource("2")'),"effect_id":Ref('&"effect.'+item["ability_id"].split(".",1)[1]+'"'),"mechanic":Ref('&"'+item["mechanic"]+'"'),"parameters":params})]
        write(ability_path,"AbilityDefinition",ext,subs,fields)
        final_icon = item["icon"]
        icon = final_icon if (ROOT/final_icon.removeprefix("res://")).exists() else f"res://graphics/ui/jobs/{job}.png"
        ext = [("Script","res://content/definitions/item_definition.gd"),("Script","res://content/definitions/effects/stat_modifier.gd"),("Texture2D",icon)]
        subs = []
        for index,(stat,amount) in enumerate(item["stats"].items()):
            operation = 2 if stat.endswith("_percent") else 0
            stat = stat.removesuffix("_percent")
            subs.append((f"Stat{index}",{"script":Ref('ExtResource("2")'),"stat":stat,"operation":operation,"value":float(amount)}))
        fields = {"script":Ref('ExtResource("1")'),"id":Ref('&"'+item["id"]+'"'),"display_name":text["name"],
            "description":TEXT["item_description"],
            "category":{"archer":0,"warrior":0,"militia":3,"summoner":3,"shieldbearer":1,"priest":2}[job],
            "price":item["price"],"sell_price":item["price"]//2,"allowed_job_ids":names([item["job_id"]]),"ability_ids":names([item["ability_id"]]),
            "icon":Ref('ExtResource("3")'),"passive_effects":Ref('Array[ExtResource("2")](['+", ".join('SubResource("'+id_+'")' for id_,_ in subs)+'])'),
            "tags":names(["item","job_item",job])}
        write(f"content/demo/job_items/{job}/{item['slug']}.tres","ItemDefinition",ext,subs,fields)
    print(f"Generated {len(data['items'])} shared Job items and abilities from designer specification. Missing final art uses Job-icon placeholders.")


def apply_flavor():
    """Item/ability display names and flavour come from tools/items/flavor_text.json."""
    import os, runpy
    runpy.run_path(os.path.join(os.path.dirname(os.path.abspath(__file__)), "apply_flavor.py"), run_name="__main__")


if __name__=="__main__":
    main()
    apply_flavor()
