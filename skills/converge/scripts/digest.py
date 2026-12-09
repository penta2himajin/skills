"""セッションの transcript から、ユーザーの発言と Claude の応答文だけを時刻付きで抜き出す。

usage: python3 -I digest.py <session_id> [--since 1d|12h|all]

期間は、transcript の最後の発言から遡って数える。compaction が起きた位置には、それを示す行を出力する。
ツールの呼び出しと結果、サブエージェントの発言、フックが注入した文は除く。
"""
import argparse
import glob
import json
import os
import re
import sys
from datetime import datetime, timedelta

USER_CHARS = 400
ASSISTANT_HEAD = 150
ASSISTANT_TAIL = 200
INJECTED = re.compile(
    r"^\s*<(local-command|command-name|command-message|system-reminder|task-notification|agent-message)"
)


def parse_since(s):
    if s == "all":
        return None
    m = re.fullmatch(r"(\d+)([hd])", s)
    if not m:
        sys.exit(f"--since は 12h、3d、all のどれかの形で指定する: {s}")
    n = int(m.group(1))
    return timedelta(hours=n) if m.group(2) == "h" else timedelta(days=n)


def text_of(content):
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        return "\n".join(
            b.get("text", "") for b in content if isinstance(b, dict) and b.get("type") == "text"
        )
    return ""


def records(path):
    with open(path, encoding="utf-8") as f:
        for line in f:
            try:
                r = json.loads(line)
            except json.JSONDecodeError:
                continue
            if not isinstance(r, dict) or r.get("type") not in ("user", "assistant"):
                continue
            if r.get("isMeta") or r.get("isSidechain") or not r.get("timestamp"):
                continue
            ts = datetime.fromisoformat(r["timestamp"].replace("Z", "+00:00"))
            if r.get("isCompactSummary"):
                yield ts, "C", ""
                continue
            t = text_of((r.get("message") or {}).get("content"))
            if not t.strip() or INJECTED.match(t):
                continue
            yield ts, "U" if r["type"] == "user" else "A", t


def main():
    p = argparse.ArgumentParser()
    p.add_argument("session_id")
    p.add_argument("--since", default="1d")
    a = p.parse_args()

    found = glob.glob(os.path.expanduser(f"~/.claude/projects/*/{a.session_id}.jsonl"))
    if not found:
        sys.exit(f"セッション {a.session_id} の transcript が見つからない")
    rows = list(records(found[0]))
    if not rows:
        sys.exit("transcript に発言がない")

    window = parse_since(a.since)
    start = rows[-1][0] - window if window else rows[0][0]
    rows = [r for r in rows if r[0] >= start]
    local = lambda ts: ts.astimezone().strftime("%m-%d %H:%M")

    print(f"# transcript: {found[0]}")
    print(f"# 期間: {local(rows[0][0])} 〜 {local(rows[-1][0])}（--since {a.since}）")
    print(f"# ユーザーの発言: {sum(1 for r in rows if r[1] == 'U')} 件")
    for ts, role, t in rows:
        if role == "C":
            print(f"[{local(ts)}] === compaction ===")
            continue
        t = re.sub(r"\s+", " ", t)
        if role == "U":
            t = t[:USER_CHARS]
        elif len(t) > ASSISTANT_HEAD + ASSISTANT_TAIL:
            # 質問や提案は応答の最後にあることが多いので、末尾も残す。
            t = f"{t[:ASSISTANT_HEAD]} … {t[-ASSISTANT_TAIL:]}"
        print(f"[{local(ts)}] {role}: {t}")


if __name__ == "__main__":
    main()
