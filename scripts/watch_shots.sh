#!/usr/bin/env bash
# Apple Watch 商店截图：46mm（416×496），中英文各两张，数据是 DEBUG 才有的示例
set -euo pipefail
OUT="$1"; BUNDLE=com.kaigreen.xtraining.watchkitapp
sudo xcode-select -s "$(ls -d /Applications/Xcode*.app | sort -V | tail -1)"
xcodebuild -version
brew install xcodegen >/dev/null
xcodegen generate

xcrun simctl list devices available -j > /tmp/devs.json
xcrun simctl list runtimes available | grep -i watch || true
UDID=$(python3 - <<'PY'
import json
d = json.load(open("/tmp/devs.json"))["devices"]
hit = [x["udid"] for rt in sorted(d, reverse=True) if "watchOS" in rt for x in d[rt]
       if "46mm" in x["name"] and ("Series 1" in x["name"])]
print(hit[0] if hit else "")
PY
)
if [ -z "$UDID" ]; then
  TYPE=$(xcrun simctl list devicetypes | grep -E 'Apple Watch Series 1[0-9] \(46mm\)' | tail -1 | sed -E 's/.*\((com\.apple[^)]*)\).*/\1/')
  RT=$(xcrun simctl list runtimes available | grep watchOS | tail -1 | sed -E 's/.* - (com\.apple[^ ]*).*/\1/')
  [ -n "$TYPE" ] && [ -n "$RT" ] || { echo "::error::这台机器没有 46mm 手表模拟器"; exit 1; }
  UDID=$(xcrun simctl create xt-watch "$TYPE" "$RT")
fi
xcrun simctl boot "$UDID" &

xcodebuild -project XTraining.xcodeproj -target XTrainingWatch -sdk watchsimulator -configuration Debug \
  ARCHS=arm64 CODE_SIGNING_ALLOWED=NO SYMROOT=/tmp/watchbuild build | tail -5
wait || true
xcrun simctl bootstatus "$UDID" -b
xcrun simctl install "$UDID" /tmp/watchbuild/Debug-watchsimulator/XTrainingWatch.app

for L in en zh-Hans; do
  case $L in en) LOC=en_US ;; *) LOC=zh_CN ;; esac
  mkdir -p "$OUT/$L/watch-46"
  for S in live sports; do
    SIMCTL_CHILD_XT_WATCH_SHOT=$S xcrun simctl launch --terminate-running-process "$UDID" $BUNDLE \
      -AppleLanguages "($L)" -AppleLocale $LOC
    sleep 12
    case $S in live) N=01-live ;; *) N=02-sports ;; esac
    xcrun simctl io "$UDID" screenshot --mask=ignored "$OUT/$L/watch-46/$N.png"
  done
done

# 商店不收带透明通道的图，尺寸也必须对
python3 -m venv /tmp/v && /tmp/v/bin/pip -q install pillow
/tmp/v/bin/python - "$OUT" <<'PY'
import pathlib, sys
from PIL import Image
for f in sorted(pathlib.Path(sys.argv[1]).rglob("*.png")):
    im = Image.open(f).convert("RGB")
    print(f, im.size)
    assert im.size == (416, 496), "尺寸不对"
    im.save(f)
PY
