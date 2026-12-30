#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
APP="$PWD/dist/Yet Another Goose.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
cp Resources/honk.wav Resources/quack.wav Resources/honk-low.wav Resources/honk-high.wav Resources/SOUND_CREDITS.md Resources/Plumage-*.png Resources/BodyStyle-*.png Resources/RubberColor-*.png Resources/RubberPattern-*.png Resources/Hat-*.png Resources/GachaMachine.png Resources/GachaHat-*.png Resources/QuackCoin.png "$APP/Contents/Resources/"
mkdir -p "$APP/Contents/Resources/Hats3D"
cp Resources/Hats3D/*.hat "$APP/Contents/Resources/Hats3D/"
xcrun swiftc -O -swift-version 5 -target arm64-apple-macos26.0 -module-cache-path /tmp/context-goose-module-cache GooseAIBackend.swift ExternalProviders.swift ChatGPTProvider.swift ContextProviders.swift Brain.swift ScreenObserver.swift Art.swift GooseHats.swift GooseWallet.swift GooseStatistics.swift GooseGacha.swift GooseGacha3D.swift Goose3D.swift Antics.swift PublicTrending.swift GooseBehaviour.swift MovementGeometry.swift GooseFeatures.swift GooseOnboarding.swift ExtraAntics.swift ActionQueue.swift Settings.swift Updater.swift RichChatText.swift ChatDialog.swift InteractionMenu.swift Main.swift -o /tmp/context-goose-release
GOOSE_HAT_ASSET_DIR="$PWD/Resources/Hats3D" /tmp/context-goose-release --render-preview
GOOSE_HAT_ASSET_DIR="$PWD/Resources/Hats3D" /tmp/context-goose-release --self-test
cp /tmp/context-goose-release "$APP/Contents/MacOS/ContextGoose"
mkdir -p /tmp/ContextGoose.iconset
cp Resources/GooseIcon.png /tmp/context-goose-square.png
for n in 16 32 128 256 512; do
 sips -z "$n" "$n" /tmp/context-goose-square.png --out "/tmp/ContextGoose.iconset/icon_${n}x${n}.png" >/dev/null
 m=$((n*2))
 sips -z "$m" "$m" /tmp/context-goose-square.png --out "/tmp/ContextGoose.iconset/icon_${n}x${n}@2x.png" >/dev/null
done
python3 - "$APP/Contents/Resources/Goose.icns" <<'PYICON'
from pathlib import Path
import struct,sys
base=Path('/tmp/ContextGoose.iconset')
chunks=[]
for tag,name in [('icp4','icon_16x16.png'),('icp5','icon_32x32.png'),('icp6','icon_32x32@2x.png'),('ic07','icon_128x128.png'),('ic08','icon_256x256.png'),('ic09','icon_512x512.png'),('ic10','icon_512x512@2x.png')]:
    png=(base/name).read_bytes()
    chunks.append(tag.encode()+struct.pack('>I',len(png)+8)+png)
payload=b''.join(chunks)
Path(sys.argv[1]).write_bytes(b'icns'+struct.pack('>I',len(payload)+8)+payload)
PYICON
# Apple Developer ID provides a stable designated requirement across releases.
# Never auto-select a signing identity, especially a work/development identity.
if [[ -n "${GOOSE_SIGN_IDENTITY:-}" ]]; then
  if ! security find-identity -v -p codesigning | grep -F ""$GOOSE_SIGN_IDENTITY"" | grep -q 'Developer ID Application:'; then
    echo "GOOSE_SIGN_IDENTITY must name an installed, valid Developer ID Application certificate." >&2
    exit 1
  fi
  codesign --force --sign "$GOOSE_SIGN_IDENTITY" --options runtime --timestamp "$APP"
else
  codesign --force --sign - --timestamp=none "$APP"
fi
codesign --verify --deep --strict "$APP"
