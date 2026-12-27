"""Writes docs/CONVERSATION.md: the user's prompts and Claude's replies from every Claude Code session of this
project (~/.claude/projects/<project>/*.jsonl), oldest first. No thinking, no tool calls or tool output, no
system / harness messages. Rerun it from time to time to bring the file up to date:

    python3 tools/transcript.py [out=docs/CONVERSATION.md]
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SESSIONS = Path.home() / ".claude" / "projects" / re.sub(r"[^A-Za-z0-9]", "-", str(ROOT))
OUT = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "docs" / "CONVERSATION.md"

# User strings that are harness messages, not something the user typed.
SKIP_PREFIXES = ("<local-command", "<command-", "<task-notification", "Caveat:", "<system-reminder")
PASTE = re.compile(r"<pasted_content[^>]*>\n?(.*?)\n?</pasted_content[^>]*>", re.S)


def clean_user(text: str) -> str:
    text = re.sub(r"<system-reminder>.*?</system-reminder>", "", text, flags=re.S)
    # Pasted text (logs, errors) as a fenced block.
    text = PASTE.sub(lambda m: "\n```text\n" + m.group(1).strip("\n") + "\n```\n", text)
    text = re.sub(r"<bash-input>(.*?)</bash-input>", r"`! \1`", text, flags=re.S)
    return text.strip()


def demote(text: str) -> str:
    """Claude's own headings two levels down (outside code fences), under the session / speaker headings."""
    lines, fence = [], False
    for ln in text.split("\n"):
        if ln.lstrip().startswith("```"):
            fence = not fence
        elif not fence and re.match(r"#{1,4} ", ln):
            ln = "##" + ln
        lines.append(ln)
    return "\n".join(lines)


def is_setup(ev: list) -> bool:
    """A session that only ran Claude Code commands (e.g. adding an MCP server): not about the game."""
    users = [t for _, r, t in ev if r in ("user", "user_mid")]
    return all(t.startswith("claude ") for t in users)


def events(path: Path):
    """(timestamp, role, text) of one session file."""
    seen = set()
    for line in path.open(encoding="utf-8"):
        try:
            e = json.loads(line)
        except json.JSONDecodeError:
            continue
        t, ts = e.get("type"), e.get("timestamp", "")
        if e.get("isSidechain"):
            continue
        if t == "user" and not e.get("isMeta") and not e.get("isCompactSummary"):
            c = e["message"]["content"]
            texts = [c] if isinstance(c, str) else [b.get("text", "") for b in c if b.get("type") == "text"]
            for s in texts:
                if s.startswith(SKIP_PREFIXES) or s.startswith("<bash-stdout") or s.startswith("<bash-stderr"):
                    continue
                if s.startswith("[Request interrupted"):
                    yield ts, "note", "*(interrupted by the user)*"
                    continue
                s = clean_user(s)
                if s:
                    yield ts, "user", s
        elif t == "attachment" and e.get("attachment", {}).get("type") == "queued_command":
            p = e["attachment"].get("prompt", "")
            if isinstance(p, str) and not p.startswith(SKIP_PREFIXES):
                s = clean_user(p)
                if s:
                    yield ts, "user_mid", s
        elif t == "assistant":
            msg = e["message"]
            for i, b in enumerate(msg.get("content", [])):
                if b.get("type") != "text" or not b.get("text", "").strip():
                    continue
                key = (msg.get("id"), b["text"])
                if key in seen:
                    continue
                seen.add(key)
                yield ts, "claude", demote(b["text"].strip())


def main() -> None:
    files = sorted(SESSIONS.glob("*.jsonl"))
    if not files:
        sys.exit(f"no sessions in {SESSIONS}")
    sessions = []
    for f in files:
        ev = list(events(f))
        if any(r in ("user", "user_mid") for _, r, _ in ev) and not is_setup(ev):
            sessions.append(ev)
    sessions.sort(key=lambda ev: ev[0][0])
    out = ["# Heroes of Slop and Magic: the conversation", "",
           "The user's prompts and Claude's replies, from every Claude Code session of this project, oldest first",
           "(no thinking, tool calls or tool output). Rebuilt by `python3 tools/transcript.py`.", ""]
    for n, ev in enumerate(sessions, 1):
        out += ["---", "", f"## Session {n} ({ev[0][0][:10]})", ""]
        last = None
        for ts, role, text in ev:
            if role in ("user", "user_mid"):
                head = "### 🧑 User" + (" *(while Claude was working)*" if role == "user_mid" else "")
                out += [head, f"<sub>{ts[:16].replace('T', ' ')} UTC</sub>", "", text, ""]
            elif role == "note":
                out += [text, ""]
            else:
                if last != "claude":
                    out += ["### 🤖 Claude", ""]
                out += [text, ""]
            last = role
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text("\n".join(out), encoding="utf-8")
    users = sum(r in ("user", "user_mid") for ev in sessions for _, r, _ in ev)
    print(f"{OUT}: {len(sessions)} sessions, {users} user messages, {OUT.stat().st_size // 1024} KiB")


if __name__ == "__main__":
    main()
