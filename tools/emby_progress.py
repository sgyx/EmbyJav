#!/usr/bin/env python3
"""查 Emby 里的观看进度和正在播放的会话：用来判断别的播放器（4XVR 等）有没有把进度报回 Emby。

只读，不改 Emby 里的任何东西。读项目根目录的 .env（EMBY_URL / EMBY_USER / EMBY_PASSWORD）。

为什么要它：硬约束 1 要求观看记录以 Emby 为准（Infuse 能接着看）。播放器自己界面上显示「记住了位置」不算数，
要看 Emby 里的数据。docs/Quest4XVR测试.md 用它。

用法（Windows，在仓库根目录）：
  py -3 tools\\emby_progress.py --code DSVR-047          这部作品（多段片列出每一段）的已看、播放位置、上次播放时间
  py -3 tools\\emby_progress.py --sessions               现在谁在播：客户端名、设备、播的哪部、位置、播放方式
  py -3 tools\\emby_progress.py --sessions --watch 10    每 10 秒查一次，看位置会不会跟着走；Ctrl+C 结束
"""
from __future__ import annotations

import argparse
import sys
import time

from common import load_env
from quest_test import find_work, segments
from survey_emby import Emby


def clock(ticks) -> str:
    """Emby 的 tick（100 纳秒）→ 时:分:秒。"""
    s = int((ticks or 0) / 10_000_000)
    return f"{s // 3600}:{s // 60 % 60:02d}:{s % 60:02d}"


def show_progress(emby: Emby, code: str) -> None:
    work = find_work(emby, code)
    print(f"作品：{work.get('Name')}（{work.get('Type')}）")
    for i, seg in enumerate(segments(emby, work), start=1):
        # 带上 UserData：segments() 取的分段可能没带，单独再取一次这一段
        item = emby.get(f"/Users/{emby.user_id}/Items/{seg['Id']}")
        ud = item.get("UserData") or {}
        print(f"  第 {i} 段  已看={'是' if ud.get('Played') else '否'}"
              f"  位置={clock(ud.get('PlaybackPositionTicks'))} / {clock(item.get('RunTimeTicks'))}"
              f"  播放次数={ud.get('PlayCount', 0)}"
              f"  上次播放={ud.get('LastPlayedDate') or '-'}")


def show_sessions(emby: Emby) -> None:
    sessions = emby.get("/Sessions") or []
    playing = [s for s in sessions if s.get("NowPlayingItem")]
    print(time.strftime("%H:%M:%S"), f"会话 {len(sessions)} 个，正在播放 {len(playing)} 个")
    for s in sessions:
        now = s.get("NowPlayingItem") or {}
        play = s.get("PlayState") or {}
        line = f"  {s.get('Client')} / {s.get('DeviceName')} / {s.get('UserName') or '-'}"
        if now:
            line += (f"  ▶ {now.get('SeriesName') or ''} {now.get('Name')}"
                     f"  位置 {clock(play.get('PositionTicks'))}"
                     f"  {'暂停' if play.get('IsPaused') else '播放中'}"
                     f"  {play.get('PlayMethod') or ''}")
        else:
            line += f"  （没在播，最后活动 {s.get('LastActivityDate') or '-'}）"
        print(line)


def main() -> int:
    parser = argparse.ArgumentParser(description="查 Emby 里的观看进度和正在播放的会话（只读）")
    parser.add_argument("--code", help="番号：看这部作品每一段的进度")
    parser.add_argument("--sessions", action="store_true", help="看现在的播放会话")
    parser.add_argument("--watch", type=int, default=0, help="和 --sessions 一起用：每隔几秒查一次")
    args = parser.parse_args()
    if not args.code and not args.sessions:
        parser.error("至少给 --code 或 --sessions")

    env = load_env()
    missing = [k for k in ("EMBY_URL", "EMBY_USER", "EMBY_PASSWORD") if not env.get(k)]
    if missing:
        print(f"缺少配置：{', '.join(missing)}（仓库根目录的 .env 或 .env.txt）", file=sys.stderr)
        return 2
    emby = Emby(env["EMBY_URL"], env["EMBY_USER"], env["EMBY_PASSWORD"])
    try:
        if args.code:
            show_progress(emby, args.code)
        if args.sessions:
            while True:
                show_sessions(emby)
                if args.watch <= 0:
                    break
                time.sleep(args.watch)
    except KeyboardInterrupt:
        pass
    finally:
        # 这个脚本自己的登录用完就退，免得 Emby「设备」里越积越多
        emby.logout()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
