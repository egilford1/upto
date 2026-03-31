#!/usr/bin/env bash
# Restores missing SPM binary .zip files next to their .xcframework folders (Firebase, gRPC, GoogleMeasurement, etc.).
# Xcode sometimes errors with "file not found ... Something.zip" even when the xcframework exists.
# Run after: File → Packages → Reset Package Caches, or when you see a missing .zip under SourcePackages/artifacts.
set -euo pipefail
shopt -s nullglob

DD_ROOT="${HOME}/Library/Developer/Xcode/DerivedData"
found=0
for ws in "${DD_ROOT}"/Upto-*/SourcePackages/workspace-state.json; do
  [[ -f "$ws" ]] || continue
  found=1
  python3 - "$ws" <<'PY'
import json, subprocess, sys
from pathlib import Path

ws_path = Path(sys.argv[1])
data = json.loads(ws_path.read_text())
for a in data.get("object", {}).get("artifacts", []):
    if (a.get("kind") or "") != "xcframework":
        continue
    src = a.get("source") or {}
    if (src.get("type") or "") != "remote":
        continue
    url = (src.get("url") or "").strip()
    xf_path = (a.get("path") or "").strip()
    if not url.endswith(".zip") or not xf_path.endswith(".xcframework"):
        continue
    p = Path(xf_path)
    zip_path = p.parent / (p.stem + ".zip")
    if zip_path.is_file() and zip_path.stat().st_size > 1000:
        continue
    zip_path.parent.mkdir(parents=True, exist_ok=True)
    print(f"Downloading\n  {url}\n  -> {zip_path}", flush=True)
    subprocess.run(
        ["curl", "-fsSL", "-o", str(zip_path), url],
        check=True,
    )
PY
done

if [[ "$found" -eq 0 ]]; then
  echo "No ${DD_ROOT}/Upto-*/SourcePackages/workspace-state.json found. Open the project in Xcode once to create DerivedData, then run again."
  exit 1
fi
echo "Done."
