# Designer-authored shared Job gear

The 24 implemented Job items are defined by `job_items.json`, normalized from the
edited Russian prose and stat descriptions in `Game_Balance_Designer.xlsx`.
The original prose is retained in `designer_prose`; `description_template` and
`parameters` encode the reviewed mechanics and the user's clarifications.

```powershell
python tools/items/gen_job_items.py
```

This only writes the three Job-item content directories, not Hero item content.
The four status templates are generated alongside the abilities. All per-unit
state lives in `combat/job_item_runtime.gd`; JobBuildState holds only two equipped
definition IDs. There are no shared combat cooldowns.

To reconcile the workbook after implementation:

```powershell
& "C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe" --headless --path . --script res://tools/catalog/export_catalog.gd -- --out "$env:LOCALAPPDATA\Temp\opencode\job_items_catalog.json"
python tools/items/sync_job_items_workbook.py Game_Balance_Designer.xlsx --catalog "$env:LOCALAPPDATA\Temp\opencode\job_items_catalog.json"
```

The synchronization preserves unrelated designer inputs, makes a backup, updates
only these 24 items and their parameters, and recalculates Power formulas.
Excel shared-formula anchors are expanded before translation. `HP %` has a
separate provisional coefficient rather than being mistaken for flat HP.

`import_job_item_designs.py` reads prices and stat prose, but its mechanic table
is deliberately reviewed code: it is not an unrestricted Russian-language parser.
Future ability-text changes need a corresponding specification review.

Player-facing English item names, ability names/descriptions and status labels
are maintained in `job_item_text_en.json`. The generator uses this text while
retaining Russian designer names/templates/prose in `job_items.json` and the
workbook. It checks that translations preserve every numeric token and semantic
color tag. Update both templates when mechanics change, then regenerate.

## Artwork

All 24 items use individual, visually reviewed 128x128 PNGs under
`graphics/ui/item_icons/job_items/<job>/`. The user-approved batch used six
FLUX.2 [klein] 9B (`runware:400@2`) outputs and eighteen explicitly approved
9B KV (`runware:400@6`) outputs after standard-model load failures.
Selected image response costs total **$0.03133** against the **$0.10** budget.
Final account reconciliation returned `serverError`; costs of failed requests
remain unknown, so this sum is not an account-wide billing total.

Original PNGs, full prompts, seeds, task/image UUIDs, models, response costs,
SHA-256 hashes and failed-attempt notes are retained in
`graphics/generated/runware/source/job_items/manifest.json` and `results.json`.
Exact request prompts/settings: `tools/art/job_item_icon_requests.json`.
Restore already-paid images with `python tools/art/install_job_item_icons.py`
(downloads only; no inference), then rerun the content generator and refresh the
Godot importer. Existing differing final art is protected against overwriting.
`job_item_contact_sheet.ps1 -OutputPath <temporary.png>` makes a small visual index.

## Checks

`tests/test_job_items.gd` uses synthetic hits, heals, casts and summons; no run
simulation is needed. It exercises all mechanics, shared transaction/save rules,
legacy-save defaults, permanent delayed deaths, real Management slots, and the
bot's Job-gear eligibility. Related checks: Market, Job-skill UI and Veterancy.
