# Excel content catalog

## Excel file integrity

Workbook updates preserve the namespace aliases referenced by Excel's
`mc:Ignorable` attributes. Moving/replacing formula cells also invalidates the
optional `calcChain.xml` cache and its package references, so Excel rebuilds its
calculation order instead of rejecting stale cell addresses. Formulas and cached
cell values are retained.

`python tools/catalog/repair_workbook.py Game_Balance_Designer.xlsx` repairs these
packaging issues without rolling back worksheet data and retains the original as
`Game_Balance_Designer_damaged_<timestamp>.xlsx`.
Regression checks: `python tools/catalog/test_workbook_integrity.py`.

## Implemented Job gear: authoritative designer workbook

The latest 24 shared Job items are no longer brainstorm concepts. Their actual
source is the edited Russian prose and stat text in `Game_Balance_Designer.xlsx`,
reviewed into `tools/items/job_items.json`. Generate gameplay content with
`tools/items/gen_job_items.py` and reconcile existing workbook values with
`tools/items/sync_job_items_workbook.py`. See `tools/items/JOB_ITEMS.md`.

The old `job_item_concepts.json`, `Game_Content_Catalog.xlsx` and all
`Game_Balance_Designer_before_*.xlsx` files are historical snapshots. Do not use
them to overwrite the new designer-authored values. These include deliberately
different mechanics (unlimited bleed/shields, periodic retaliation, etc.).

### Updated workbook

- All 24 Job rows are marked **В игре** and use their persistent `item.job_*`
  definition IDs rather than `concept.*` documentation keys.
- The plain **Все статы** text is the author's stat specification; the numeric
  matrix is reconciled to it. The `+20% HP` item has its own **HP %** column rather
  than being converted to flat HP. An editable provisional Power coefficient is
  included for that new stat.
- The full Russian mechanic is rendered from actual effect parameters, with
  confirmed cooldowns and missing durations resolved. Superseded old parameter
  rows are replaced, and the new status definitions are appended.
- Other skill/unit balance values, manual ability-Power assessments and the
  merged non-item ability layout survive synchronization. Excel shared formulas
  are expanded before translating moved columns and recalculating caches.
- All 24 Job items have individual 128x128 Warcraft III-style icons in
  `graphics/ui/item_icons/job_items/`. Generation provenance and response costs
  are recorded in `graphics/generated/runware/source/job_items/manifest.json`.

## Designer balance workbook

`Game_Balance_Designer.xlsx` is the compact, editable version: eight sheets
instead of the technical catalog. It contains 66 items, every ability level,
numeric gameplay parameters, statuses and unit stats. Resource paths, scripts,
raw templates and internal flags are absent from working tables; only stable
lookup keys remain hidden so sorting does not mix up item budgets.

```powershell
python tools/catalog/build_balance_workbook.py "$env:LOCALAPPDATA\Temp\opencode\content_catalog.json" --previous Game_Content_Catalog.xlsx --out Game_Balance_Designer_v2.xlsx
python tools/catalog/simplify_items_workbook.py Game_Balance_Designer_v2.xlsx --catalog "$env:LOCALAPPDATA\Temp\opencode\content_catalog.json"
python tools/catalog/refine_balance_workbook.py Game_Balance_Designer_v2.xlsx --catalog "$env:LOCALAPPDATA\Temp\opencode\content_catalog.json"
```

Run the Godot export command below first if current resource values are needed.
Existing outputs are protected by default; `--replace` explicitly permits
replacement. Use a new output name to retain your editing session. The builder
carries numeric item edits from the old catalog's detailed sheets, and prices
from its summary, when present. Conflicting summary/detail prices are reported.

- Blue cells are inputs. Mint cells are formulas. Filters, frozen names,
  narrow columns, tab colours and Power data bars support comparison.
- **Power Budget** has editable units and costs. Defaults match the design:
  +1 damage = 1 P, +1 armor = 1.3 P, +10 HP = 1 P, +1% attack speed = 0.8 P,
  +1% crit = 1.5 P. Other weights are explicitly provisional estimates.
- **Статы предметов** is the sole editable item-stat matrix. The item overview
  looks up its calculated Power by stable key.
- **Предметы → Навык P** is the direct editable ability-Power assessment for
  the item. Existing per-ability assessments are carried over when consolidating
  the workbook. Empty means not assessed; explicit zero is a deliberate free
  ability. Editing this input recalculates the total item Power.
- **Power / 1** is stat Power plus ability Power. The revised item overview has
  nine visible columns: name, owner, status, price, all stats, stat Power,
  ability Power, total Power and the full ability description. Bearer counts, group Power,
  price/Power, target, delta and completeness columns have been removed.
- **Способность** contains the complete mechanics, type, individual cooldown,
  range/radius and numeric effect characteristics in one cell. Its text is built
  from the current workbook's ability/parameter values, retaining designer edits.
- **Все статы** is ordinary editable tooltip-style text, one bonus per line
  (e.g. +80 HP, +5 armor). It contains no formulas and does not aggregate the
  bonuses into a total. Numerical Power inputs remain in the item-stat matrix.
- **Способности** has one row per non-item ability, with Hero levels and Job
  upgrade tiers consolidated. Different level values are separated by `/` in
  ascending order. Item abilities are described in the item sheet instead.
- The crit multiplier follows the game's x2 fallback for values <=1; damage
  reduction uses a signed coefficient. Build-wide diminishing returns and
  synergies are not simulated.
- Cooldown/parameter edits do not automatically rewrite description prose or
  estimate ability Power. There is no automatic import into gameplay resources.

Validation evaluates every Excel formula with an independent local evaluator,
checks cached results and exercises coefficient, price, target and ability-Power
changes. It also validates the XLSX package, hidden lookups and item counts.

`simplify_items_workbook.py` can also revise an existing balance workbook
directly. It preserves other worksheets and existing inputs byte-for-byte where
possible, updates the moved lookup key, filters and validation ranges, and checks
all remaining formulas. In-place edits create a backup first. The editing guide
is updated along with the item table. Use `--out another.xlsx` for a separate copy.

`refine_balance_workbook.py` adds the plain stat text column and merges ability
levels, excluding item abilities from the main skill table. It preserves prices,
stat inputs, descriptions, level-specific values and existing manual Power
assessments. It checks the remaining Power formulas and makes an additional
backup before an in-place update. `--plain-stats` updates an already consolidated
workbook to plain tooltip text without requiring another resource export.

## Detailed reference catalog

`Game_Content_Catalog.xlsx` in the project root is a read-only snapshot of the
current content plus the 24 proposed Job items. Editing the workbook does not
change the game. Proposed items are documentation only and are not registered
by ContentRegistry.

## Regenerate

From the repository root (the temporary parent directory must already exist):

```powershell
& "C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe" --headless --path . --script res://tools/catalog/export_catalog.gd -- --out "$env:LOCALAPPDATA\Temp\opencode\content_catalog.json"
python tools/catalog/build_workbook.py "$env:LOCALAPPDATA\Temp\opencode\content_catalog.json" --out Game_Content_Catalog_v2.xlsx
```

The Python writer uses only the standard library. Existing workbooks are never
overwritten. The workbook is first generated in a temporary directory and
published only after ZIP/XML, sheet, row, table and content-count validation.

## Sources and coverage

- `export_catalog.gd` loads the real registered Resources. It renders ability
  descriptions with `AbilityText.plain`, including a separate effective record
  for every Hero ability level. It captures exported defaults and nested
  effects, statuses, modifiers and summon definitions without loading image
  pixels or embedding artwork in Excel.
- `job_item_concepts.json` records the latest proposed prices, increased stats,
  individual Soldier cooldowns, conditions and restrictions for the 24 Job items.
  These have `concept.*` documentation keys, not shipped content IDs.
- Every registered AbilityDefinition is included in the master sheet. Owner
  sheets distinguish Heroes, Jobs, enemies, summons and item abilities. Abilities
  without an assigned owner are retained in a separate sheet.
- Hero ability level and purchased Job tier are separate columns. The latter
  follows `upgrades_ability_id`, rather than guessing from display names.
- Parameter sheets contain one scalar per row so no nested effect data needs
  to be truncated to Excel's cell text limit. Raw `hero_levels` are not repeated
  inside each level: all effective levels are already exported individually.
- The unit catalog distinguishes base Hero/enemy stats from Job modifiers;
  modifiers are not presented as final Soldier stats.
- Summons with only system basic attacks have no separate AbilityDefinition;
  their definitions and stats still appear in the unit catalog. An empty summon
  ability sheet means there are no assigned special abilities, not missing data.

All tables have filters, frozen headers/identity columns and wrapped text.
Implemented content and unimplemented concepts have different status colours.
The overview links to all sheets and explains units and concept rules.
