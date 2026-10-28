#!/bin/zsh
# 界面巡检：起假 Emby → 把 Mac 版 App 的服务器地址临时指过去 → 跑 tour_test.dart 截图 → 还原地址。
# 截图在 _scratch/shots/latest/（不提交）。用法：client/integration_test/run_tour.sh
set -e
HERE=${0:A:h}
REPO=${HERE:h:h}
PREFS=~/Library/Containers/com.localemby.localemby/Data/Library/Preferences/com.localemby.localemby.plist
SHOTS=~/Library/Containers/com.localemby.localemby/Data/tmp/embyjav_shots
OUT=$REPO/_scratch/shots/latest
BACKUP=$(mktemp)

python3 "$HERE/demo_emby.py" 8798 &
SERVER=$!
# 只改服务器地址；令牌、用户 ID 留着（假 Emby 都认），跑完整份还原
[ -f "$PREFS" ] && cp "$PREFS" "$BACKUP"
cleanup() {
  kill $SERVER 2>/dev/null || true
  if [ -s "$BACKUP" ]; then defaults import "$PREFS" "$BACKUP"; fi
  rm -f "$BACKUP"
}
trap cleanup EXIT
defaults write "$PREFS" flutter.server "http://127.0.0.1:8798"
# 没登录过的机器：补上假的登录状态，免得停在登录页
defaults read "$PREFS" flutter.token >/dev/null 2>&1 || defaults write "$PREFS" flutter.token demo-token
defaults read "$PREFS" flutter.userId >/dev/null 2>&1 || defaults write "$PREFS" flutter.userId demo0000user0000demo0000user0000

rm -rf "$SHOTS"
cd "$HERE/.."
~/flutter-sdks/flutter/bin/flutter test integration_test/tour_test.dart -d macos
rm -rf "$OUT" && mkdir -p "$OUT" && cp "$SHOTS"/*.png "$OUT"/
echo "截图在 $OUT"
