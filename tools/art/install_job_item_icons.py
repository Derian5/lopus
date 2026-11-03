"""Download already-paid Runware results; never makes inference requests."""
import hashlib
import json
from pathlib import Path
import shutil
import struct
import urllib.request

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "graphics/generated/runware/source/job_items"


def main():
    results = json.loads((SOURCE / "results.json").read_text(encoding="utf-8"))
    requests = json.loads((ROOT / "tools/art/job_item_icon_requests.json").read_text(encoding="utf-8"))
    items = {i["slug"]: i for i in json.loads((ROOT / "tools/items/job_items.json").read_text(encoding="utf-8"))["items"]}
    manifest_path = SOURCE / "manifest.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    manifest.pop("model", None)
    manifest.pop("model_name", None)
    manifest.pop("planned_seeds", None)
    manifest.update(status="download_pending_review", models=results["models_approved"],
                    total_cost=results["selected_output_cost"],
                    cost_note="Sum of selected image response costs, not a verified account-wide invoice. Account lookup returned serverError at final reconciliation; failed attempts have unknown cost.",
                    generation_attempts=results["generation_attempts"], images=[])
    for result in results["chosen_images"]:
        item = items[result["slug"]]
        job = item["job_id"].split(".")[1]
        manifest["images"].append(dict(result, job=job, item_id=item["id"],
            icon_path=item["icon"], source_path=f"graphics/generated/runware/source/job_items/{job}_{item['slug']}.png",
            positivePrompt=requests["positivePrompts"][item["slug"]]))
    # Secure every URL and request before any network operation.
    manifest_path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    hashes = set()
    for image in manifest["images"]:
        source = ROOT / image["source_path"]
        if not source.exists():
            with urllib.request.urlopen(image["url"], timeout=60) as response:
                data = response.read()
            assert data[:8] == b"\x89PNG\r\n\x1a\n", image["slug"]
            source.write_bytes(data)
        data = source.read_bytes()
        assert data[:8] == b"\x89PNG\r\n\x1a\n", image["slug"]
        assert struct.unpack(">II", data[16:24]) == (128, 128), image["slug"]
        digest = hashlib.sha256(data).hexdigest()
        assert digest not in hashes, f"Duplicate image: {image['slug']}"
        hashes.add(digest)
        final = ROOT / image["icon_path"].removeprefix("res://")
        final.parent.mkdir(parents=True, exist_ok=True)
        if final.exists() and final.read_bytes() != data:
            raise RuntimeError(f"Refusing to overwrite different art: {final}")
        shutil.copyfile(source, final)
        image.update(sha256=digest, bytes=len(data))
        print(f"Installed {image['job']}/{image['slug']} ({len(data)} bytes)")
    manifest["status"] = "complete" if manifest.get("visual_review") else "installed_pending_visual_review"
    manifest_path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"Verified {len(hashes)} unique 128x128 PNGs; selected image cost ${manifest['total_cost']:.5f}.")


if __name__ == "__main__":
    main()
