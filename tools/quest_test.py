#!/usr/bin/env python3
"""Quest 播放测试准备：为一部 VR 片生成测试用的播放地址、DeoVR 片单和 adb 命令（DeoVR、Skybox、4XVR），并开一个临时文件服务。

只读 Emby（登录一次，不改任何东西）。生成的东西都放在仓库根目录的 `_quest_test/`：

  {番号}_part{N}.json   DeoVR 单段格式：打开后直接播放这一段，投影方式写在 JSON 里
  {番号}_all.json       DeoVR 片单格式：所有分段放在一个列表里，在 DeoVR 里切换
  commands.txt          要在 PowerShell 里执行的 adb 命令（已经填好地址）

然后在本机 8765 端口开一个文件服务，让同一局域网里的 Quest 能读到这些 JSON。按 Ctrl+C 结束。

用法（在仓库根目录）：
  py -3 tools\\quest_test.py                         默认用 DSVR-047
  py -3 tools\\quest_test.py --code SIVR-033
  py -3 tools\\quest_test.py --projection 360sbs     非 180° 左右分屏的片
"""
from __future__ import annotations

import argparse
import functools
import http.server
import json
import socket
import sys
import urllib.parse

from common import ROOT, load_env
from survey_emby import Emby

OUT = ROOT / "_quest_test"
#: 4XVR 的包名（client/lib/player/vr_handoff.dart 的 QuestPlayer.fourXvr）
FOURXVR = "cn.vr4p.oculus4xvrplayerov"
PORT = 8765
# DeoVR 的投影写法：screenType dome = 180°，sphere = 360°；stereoMode sbs = 左右，tb = 上下
PROJECTIONS = {
    "180sbs": ("dome", "sbs"),
    "180tb": ("dome", "tb"),
    "360sbs": ("sphere", "sbs"),
    "360tb": ("sphere", "tb"),
}


def local_ip(target: str) -> str:
    """本机在局域网里的 IP：朝 Emby 所在主机建一个 UDP 套接字，看用的是哪块网卡（不真的发包）。"""
    host = urllib.parse.urlsplit(target).hostname or "192.168.0.1"
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        s.connect((host, 80))
        return s.getsockname()[0]


def find_work(emby: Emby, code: str) -> dict:
    """按番号找作品：多段片是剧集（Series），单段片是影片（Movie）。"""
    wanted = code.upper()
    for item in emby.items(emby.user_id, Recursive="true", IncludeItemTypes="Series,Movie",
                           Fields="ProviderIds,Path"):
        num = ((item.get("ProviderIds") or {}).get("num") or "").upper()
        if wanted in (num, (item.get("Name") or "").upper()):
            return item
    raise SystemExit(f"Emby 里找不到番号 {code}")


def segments(emby: Emby, work: dict) -> list[dict]:
    if work.get("Type") != "Series":
        return [emby.get(f"/Users/{emby.user_id}/Items/{work['Id']}")]
    body = emby.get(f"/Shows/{work['Id']}/Episodes", UserId=emby.user_id, Fields="MediaSources,Path")
    return sorted(body.get("Items", []), key=lambda e: e.get("IndexNumber") or 0)


def stream_url(emby: Emby, segment: dict) -> str:
    source = (segment.get("MediaSources") or [{}])[0]
    container = (source.get("Container") or "mp4").split(",")[0]
    query = urllib.parse.urlencode({
        "Static": "true",
        "MediaSourceId": source.get("Id", ""),
        "api_key": emby.token,
    })
    return f"{emby.base}/Videos/{segment['Id']}/stream.{container}?{query}"


def video_info(segment: dict) -> tuple[str, int]:
    """(编码名, 高度)，写进 DeoVR JSON 的 encodings。"""
    streams = ((segment.get("MediaSources") or [{}])[0].get("MediaStreams")) or []
    video = next((s for s in streams if s.get("Type") == "Video"), {})
    codec = (video.get("Codec") or "h264").lower()
    return ("h265" if codec in ("hevc", "h265") else codec), int(video.get("Height") or 0)


def deovr_video(emby: Emby, work: dict, segment: dict, index: int, projection: str) -> dict:
    screen, stereo = PROJECTIONS[projection]
    codec, height = video_info(segment)
    seconds = int((segment.get("RunTimeTicks") or 0) / 10_000_000)
    return {
        "id": index,
        "title": f"{work.get('Name')} 第 {index} 段",
        "videoLength": seconds,
        "is3d": True,
        "screenType": screen,
        "stereoMode": stereo,
        "thumbnailUrl": f"{emby.base}/Items/{work['Id']}/Images/Primary?maxWidth=600&api_key={emby.token}",
        "encodings": [{
            "name": codec,
            "videoSources": [{"resolution": height, "url": stream_url(emby, segment)}],
        }],
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="为 Quest 播放测试生成地址、DeoVR JSON 和 adb 命令")
    parser.add_argument("--code", default="DSVR-047", help="测试用的番号，默认 DSVR-047")
    parser.add_argument("--projection", default="180sbs", choices=sorted(PROJECTIONS))
    parser.add_argument("--no-serve", action="store_true", help="只生成文件，不开文件服务")
    args = parser.parse_args()

    env = load_env()
    missing = [k for k in ("EMBY_URL", "EMBY_USER", "EMBY_PASSWORD") if not env.get(k)]
    if missing:
        print(f"缺少配置：{', '.join(missing)}（仓库根目录的 .env 或 .env.txt）", file=sys.stderr)
        return 2

    # 登录后不退出：生成的地址里带着这次登录的令牌，退出就会失效。测完到 Emby「设备」里删掉即可。
    emby = Emby(env["EMBY_URL"], env["EMBY_USER"], env["EMBY_PASSWORD"])
    work = find_work(emby, args.code)
    parts = segments(emby, work)
    if not parts:
        raise SystemExit(f"{args.code} 没有可播放的分段")

    OUT.mkdir(exist_ok=True)
    ip = local_ip(env["EMBY_URL"])
    base = f"http://{ip}:{PORT}"
    code = args.code.upper()

    singles = []
    for i, segment in enumerate(parts, start=1):
        video = deovr_video(emby, work, segment, i, args.projection)
        name = f"{code}_part{i}.json"
        (OUT / name).write_text(json.dumps(video, ensure_ascii=False, indent=2), encoding="utf-8")
        singles.append((name, video))

    playlist = {
        "scenes": [{
            "name": code,
            "list": [
                {"title": v["title"], "videoLength": v["videoLength"], "thumbnailUrl": v["thumbnailUrl"],
                 "video_url": f"{base}/{n}"}
                for n, v in singles
            ],
        }],
    }
    (OUT / f"{code}_all.json").write_text(json.dumps(playlist, ensure_ascii=False, indent=2), encoding="utf-8")

    first_url = singles[0][1]["encodings"][0]["videoSources"][0]["url"]
    adb = "adb"
    lines = [
        f"# 测试作品：{code}（{len(parts)} 段），投影 {args.projection}，本机 {ip}",
        "",
        "# 0. 在 Quest 浏览器里打开下面的地址，确认 Quest 能连到本机文件服务（应显示 JSON 文字）：",
        f"#    {base}/{singles[0][0]}",
        "",
        "# 1. Skybox：把第 1 段的播放地址交给 Skybox（先把 <SKYBOX包名> 换成实际包名）",
        f'{adb} shell am start -a android.intent.action.VIEW -t video/mp4 -d "{first_url}" <SKYBOX包名>',
        "",
        "# 1b. 4XVR：把每一段的播放地址交给 4XVR（docs/Quest4XVR测试.md；和 App 里「用 4XVR」一样的打开方式）",
        *[f'{adb} shell am start -a android.intent.action.VIEW -t video/mp4 -p {FOURXVR} -d "{v["encodings"][0]["videoSources"][0]["url"]}"'
          for _, v in singles],
        "",
        "# 2. DeoVR：单段跳转，直接播放第 1 段",
        f'{adb} shell am start -a android.intent.action.VIEW -d "deovr://{base}/{singles[0][0]}"',
        "",
        "# 3. DeoVR：片单跳转，在 DeoVR 里看到所有分段并切换",
        f'{adb} shell am start -a android.intent.action.VIEW -d "deovr://{base}/{code}_all.json"',
        "",
        "# 第 1 段的原始播放地址（也可以在 Windows 浏览器里打开，确认地址有效）：",
        f"# {first_url}",
    ]
    (OUT / "commands.txt").write_text("\n".join(lines) + "\n", encoding="utf-8")

    print(f"作品：{work.get('Name')}（{work.get('Type')}），{len(parts)} 段")
    print(f"已生成：{OUT}")
    print("\n".join(lines))
    if args.no_serve:
        return 0

    handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=str(OUT))
    with http.server.ThreadingHTTPServer(("0.0.0.0", PORT), handler) as server:
        print(f"\n文件服务已启动：{base}/  （Windows 防火墙弹窗时选「允许」，网络类型选专用网络）")
        print("测试期间不要关这个窗口；测完按 Ctrl+C 结束。")
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            print("\n已停止文件服务。")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
