# UI previews

## Persistent Statistics sample data

Run from the repository root:

```powershell
& "C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe" --headless --path . --script res://tools/ui_preview/seed_statistics.gd
```

This writes 60 finished attempts and one ongoing run to
`user://save/statistics_preview/`, using the real career-record format. It creates
synthetic battle results directly; it does not run combat or Balance Lab.

The records use current content IDs, compatible Hero equipment, eligible
encounters, the current route lengths, ability prerequisites and level caps.
Gold is budgeted across equipment, Job unlocks/capacity/skills, XP rewards,
rerolls, resurrection and events. Defeated attempts end at their first loss.
Each write is read back and its totals checked. The script also opens both
Statistics scopes and all eight sections headlessly, without screenshots.

When these files exist, editor launches of Statistics automatically enable
**PREVIEW DATA** and select **ALL RUNS**. **THIS RUN** shows the generated ongoing
attempt. Turn off **PREVIEW DATA** to return to the actual player history.
The preview directory is separate from real saves and career records; exports
do not load it. Preview data is not bundled in the project.

Optional environment variables:

- `SEED`: integer random seed (default `20261026`).
- `OUT`: another preview directory. To display it, Statistics must use a sibling
  `statistics` directory as its normal history path.

Stable fixture identities replace the same 61 records on reruns. To remove the
preview, delete only `user://save/statistics_preview/`. Each record is marked
`synthetic = true` and `fixture = "editor-statistics-preview"`.
