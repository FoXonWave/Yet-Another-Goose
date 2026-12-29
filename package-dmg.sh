#!/bin/bash
# Build a read-only drag-and-drop disk image without opening or automating Finder.
set -euo pipefail
cd "$(dirname "$0")"
ROOT="$PWD"
APP="${1:-$ROOT/dist/Yet Another Goose.app}"
OUT="${2:-$ROOT/dist/Yet-Another-Goose-v0.17.0-macOS-arm64.dmg}"
VOLUME="Yet Another Goose"
[[ -d "$APP/Contents/MacOS" ]] || { echo "Missing app bundle: $APP" >&2; exit 1; }
APP="$(cd "$(dirname "$APP")" && pwd)/$(basename "$APP")"
mkdir -p "$(dirname "$OUT")"
OUT="$(cd "$(dirname "$OUT")" && pwd)/$(basename "$OUT")"
[[ "$OUT" == *.dmg ]] || { echo "Output must end with .dmg" >&2; exit 1; }
/usr/bin/codesign --verify --deep --strict "$APP"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/yet-another-goose-dmg.XXXXXXXX")"
MOUNT="$WORK/mounted"
RW="$WORK/installer-rw.dmg"
ATTACHED=0
cleanup() {
  if [[ "$ATTACHED" == 1 ]]; then
    /usr/bin/hdiutil detach "$MOUNT" -quiet >/dev/null 2>&1 || /usr/bin/hdiutil detach "$MOUNT" -force -quiet >/dev/null 2>&1 || return
  fi
  /bin/rm -rf "$WORK"
}
trap cleanup EXIT
mkdir -p "$MOUNT" "$WORK/python"
# No global package installs or Finder preferences modified.
if ! python3 -c 'import ds_store, mac_alias' 2>/dev/null; then
  python3 -m pip install --disable-pip-version-check --quiet --target "$WORK/python" ds-store==1.3.1 mac-alias==2.2.3
fi
export PYTHONPATH="$WORK/python${PYTHONPATH:+:$PYTHONPATH}"
# Render a fresh image matching the 720x440 logical Finder window; encode both densities.
swift "$ROOT/DmgBackground.swift" "$WORK/background@2x.png"
/usr/bin/sips -z 440 720 "$WORK/background@2x.png" --out "$WORK/background.png" >/dev/null
/usr/bin/tiffutil -cathidpicheck "$WORK/background.png" "$WORK/background@2x.png" -out "$WORK/background.tiff" >/dev/null
APP_KB="$(du -sk "$APP" | awk '{print $1}')"
SIZE_MB="$((APP_KB / 1024 + 24))"
/usr/bin/hdiutil create -quiet -size "${SIZE_MB}m" -fs HFS+ -volname "$VOLUME" "$RW"
/usr/bin/hdiutil attach "$RW" -mountpoint "$MOUNT" -nobrowse -noautoopen -noverify -quiet
ATTACHED=1
/usr/bin/ditto "$APP" "$MOUNT/Yet Another Goose.app"
/bin/ln -s /Applications "$MOUNT/Applications"
mkdir -p "$MOUNT/.background"
/bin/cp "$WORK/background.tiff" "$MOUNT/.background/installer.tiff"
# On-disk Finder configuration. Alias is made after copying to the mounted image
# so it points to volume-relative HFS+ CNIDs, not an external temporary file.
python3 - "$MOUNT" <<'PY'
import sys
from pathlib import Path
from ds_store import DSStore
from mac_alias import Alias
mount = Path(sys.argv[1]).resolve()
alias = Alias.for_file(str(mount / ".background/installer.tiff"))
window = {
    "ShowStatusBar": False, "WindowBounds": "{{140, 160}, {720, 440}}",
    "ContainerShowSidebar": False, "PreviewPaneVisibility": False,
    "SidebarWidth": 0, "ShowTabView": False, "ShowToolbar": False,
    "ShowPathbar": False, "ShowSidebar": False,
}
icons = {
    "viewOptionsVersion": 1, "backgroundType": 2,
    "backgroundImageAlias": alias.to_bytes(),
    "backgroundColorRed": 1.0, "backgroundColorGreen": 1.0, "backgroundColorBlue": 1.0,
    "gridOffsetX": 0.0, "gridOffsetY": 0.0, "gridSpacing": 100.0,
    "arrangeBy": "none", "showIconPreview": False, "showItemInfo": False,
    "labelOnBottom": True, "textSize": 13.0, "iconSize": 128.0,
    "scrollPositionX": 0.0, "scrollPositionY": 0.0,
}
with DSStore.open(str(mount / ".DS_Store"), "w+") as d:
    d["."]["vSrn"] = ("long", 1)
    d["."]["bwsp"] = window
    d["."]["icvp"] = icons
    d["."]["icvl"] = ("type", "icnv")
    d["Yet Another Goose.app"]["Iloc"] = (192, 229)
    d["Applications"]["Iloc"] = (528, 229)
# Verify the metadata before making the image read-only.
with DSStore.open(str(mount / ".DS_Store"), "r") as d:
    assert d["."]["icvp"]["backgroundType"] == 2
    target = Alias.from_bytes(d["."]["icvp"]["backgroundImageAlias"]).target
    assert target.posix_path == "/.background/installer.tiff", target.posix_path
    assert d["."]["bwsp"]["WindowBounds"] == "{{140, 160}, {720, 440}}"
    assert d["Yet Another Goose.app"]["Iloc"] == (192, 229)
    assert d["Applications"]["Iloc"] == (528, 229)
assert (mount / "Applications").is_symlink()
print("Finder layout: 720×440, 128pt icons, image background (1x+2x), Applications symlink")
PY
sync
/usr/bin/hdiutil detach "$MOUNT" -quiet
ATTACHED=0
# Convert to plain read-only, zlib-compressed UDIF format.
# Build to a temporary path first so an existing artifact is preserved on error.
/usr/bin/hdiutil convert "$RW" -format UDZO -imagekey zlib-level=9 -o "$WORK/final.dmg" -quiet
/usr/bin/hdiutil verify "$WORK/final.dmg" -quiet
/bin/mv -f "$WORK/final.dmg" "$OUT"
echo "Created and verified: $OUT"
