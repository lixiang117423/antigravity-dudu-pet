#!/usr/bin/env python3
"""测试 dudu_hook.py：验证零干扰 stdout `{}`、6 种事件状态流转及异常容错。"""

from __future__ import annotations

import json
import os
import subprocess
import sys
from pathlib import Path

REPO_HOOK = Path(__file__).resolve().parent.parent / "plugin" / "scripts" / "dudu_hook.py"
HOOK_SCRIPT = REPO_HOOK if REPO_HOOK.exists() else (
    Path.home() / ".gemini" / "config" / "plugins" / "antigravity-dudu-pet" / "scripts" / "dudu_hook.py"
)


def run_hook(scratch_dir: Path, event: str, payload: dict | str) -> tuple[int, str]:
    env = dict(os.environ)
    env["PLUGIN_DATA"] = str(scratch_dir)
    stdin_text = payload if isinstance(payload, str) else json.dumps(payload)
    proc = subprocess.run(
        ["/usr/bin/python3", "-S", str(HOOK_SCRIPT), "--event", event],
        input=stdin_text,
        text=True,
        capture_output=True,
        env=env,
        timeout=5,
    )
    return proc.returncode, proc.stdout.strip()


def main() -> int:
    scratch = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(".")
    scratch.mkdir(parents=True, exist_ok=True)
    state_file = scratch / "live_sessions.json"

    cid = "test-conv-1234"
    cases = [
        ("SessionStart", {"conversationId": cid, "modelName": "gemini-4"}, "running"),
        ("PreInvocation", {"conversationId": cid, "lastUserInput": "检查代码"}, "thinking"),
        (
            "PreToolUse",
            {"conversationId": cid, "toolCall": {"id": "t1", "name": "run_command", "args": {"CommandLine": "ls -la"}}},
            "tool_running",
        ),
        (
            "PreToolUse",
            {"conversationId": cid, "toolCall": {"id": "t2", "name": "ask_question", "args": {"questions": [1, 2]}}},
            "waiting_approval",
        ),
        (
            "PreToolUse",
            {
                "conversationId": cid,
                "toolCall": {
                    "id": "t3",
                    "name": "write_file",
                    "args": {"Path": "/a/plan.md", "ArtifactMetadata": {"RequestFeedback": True}},
                },
            },
            "waiting_approval",
        ),
        ("PostToolUse", {"conversationId": cid, "toolCall": {"id": "t3", "name": "write_file"}}, "running"),
        ("PostInvocation", {"conversationId": cid}, "running"),
        ("Stop", {"conversationId": cid, "terminationReason": "ERROR", "error": "boom", "fullyIdle": True}, "failed"),
        ("Stop", {"conversationId": cid, "terminationReason": "NO_TOOL_CALL", "fullyIdle": False}, "background"),
        ("Stop", {"conversationId": cid, "terminationReason": "NO_TOOL_CALL", "fullyIdle": True}, "completed"),
    ]

    for event, payload, expected_phase in cases:
        rc, out = run_hook(scratch, event, payload)
        assert rc == 0, f"{event} exited with {rc}"
        expected_out = '{"decision": "allow"}' if event == "PreToolUse" else "{}"
        assert out == expected_out, f"{event} stdout must be {expected_out!r}, got {out!r}"
        data = json.loads(state_file.read_text(encoding="utf-8"))
        phase = data["sessions"][cid]["phase"]
        assert phase == expected_phase, f"{event}: expected {expected_phase}, got {phase}"
        if event == "PostToolUse":
            assert "write_file" in data["sessions"][cid]["completedToolsSinceInvoke"]
        elif event == "PreInvocation":
            assert data["sessions"][cid]["completedToolsSinceInvoke"] == []

    # 畸形输入容错测试
    rc, out = run_hook(scratch, "PreToolUse", "{not-json")
    assert rc == 0 and out == '{"decision": "allow"}', "Malformed PreToolUse stdin must fail-open with allow"

    print(f"Python hook tests: {len(cases) + 1} passed, 0 failed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
