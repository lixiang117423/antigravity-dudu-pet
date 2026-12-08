#!/usr/bin/env python3
"""Antigravity 桌面宠物「嘟嘟」的零干扰生命周期状态上报脚本。

严格只读观察：无论发生何种异常或收到何种事件，stdout 永远只输出 `{}`，
不改变任何工具权限决策，也不阻塞 Agent 执行循环。
"""

from __future__ import annotations

import fcntl
import json
import os
import sys
import time
from pathlib import Path
from typing import Any

# 超过 24 小时的历史状态条目自动清理，避免状态文件无限膨胀
PRUNE_AGE_SECONDS = 24 * 3600

# 可能需要用户交互批准的工具集合
APPROVAL_ELIGIBLE_TOOLS = {
    "run_command",
    "write_file",
    "edit_file",
    "call_mcp_tool",
    "invoke_subagent",
    "run_workflow",
    "schedule",
    "browser",
}


def resolve_state_file() -> Path:
    """解析实时会话状态文件路径，优先使用 PLUGIN_DATA 环境变量。"""
    plugin_data = os.environ.get("PLUGIN_DATA", "").strip()
    if plugin_data:
        return Path(plugin_data) / "live_sessions.json"
    return (
        Path.home()
        / ".gemini"
        / "antigravity"
        / "plugin_data"
        / "antigravity-dudu-pet"
        / "live_sessions.json"
    )


def summarize_tool(tool_name: str, args: dict[str, Any]) -> str:
    """从工具参数提取简短可读摘要，绝不记录敏感长文本。"""
    if not isinstance(args, dict):
        return tool_name
    if tool_name == "run_command":
        summary = str(args.get("toolSummary") or "").strip()
        if summary:
            return summary[:60]
        cmd = str(args.get("CommandLine") or "").strip().splitlines()
        if cmd:
            return cmd[0][:60]
        return "执行终端命令"
    if tool_name in ("read_file", "write_file", "edit_file", "view_file"):
        path_str = str(args.get("Path") or "").strip()
        if path_str:
            return Path(path_str).name[:60]
    if tool_name == "ask_question":
        questions = args.get("questions")
        count = len(questions) if isinstance(questions, list) else 1
        return f"{count} 个待确认问题"
    if tool_name == "call_mcp_tool":
        srv = str(args.get("ServerName") or "").strip()
        fn = str(args.get("ToolName") or "").strip()
        if srv and fn:
            return f"{srv}.{fn}"[:60]
        if fn:
            return fn[:60]
    return tool_name[:60]


def apply_event(entry: dict[str, Any], payload: dict[str, Any], event: str, now: float) -> dict[str, Any]:
    """根据生命周期事件更新单条会话状态记录。"""
    entry["conversationId"] = str(payload.get("conversationId") or "").strip()
    entry["updatedAt"] = now

    if payload.get("modelName"):
        entry["modelName"] = str(payload.get("modelName"))[:80]
    if payload.get("cwd"):
        entry["cwd"] = str(payload.get("cwd"))[:240]
    if isinstance(payload.get("workspacePaths"), list):
        entry["workspacePaths"] = [str(p)[:240] for p in payload["workspacePaths"][:4]]
    if payload.get("lastUserInput"):
        entry["lastUserInput"] = str(payload.get("lastUserInput")).strip()[:120]

    ev = event.strip().lower().replace("_", "")

    if ev == "sessionstart":
        entry["phase"] = "running"
        entry["detail"] = "会话已启动"
        entry["completedToolsSinceInvoke"] = []
        entry.pop("pendingTool", None)
        entry.pop("waitingReason", None)
        entry.pop("lastError", None)
        entry.pop("lastToolError", None)

    elif ev == "preinvocation":
        entry["phase"] = "thinking"
        entry["detail"] = "思考中…"
        entry["lastInvokeAt"] = now
        entry["completedToolsSinceInvoke"] = []
        entry.pop("pendingTool", None)
        entry.pop("waitingReason", None)

    elif ev == "pretooluse":
        tool_call = payload.get("toolCall") or {}
        tool_name = str(tool_call.get("name") or "tool").strip()
        tool_id = str(tool_call.get("id") or "").strip()
        args = tool_call.get("args") or {}
        if not isinstance(args, dict):
            args = {}
        summary = summarize_tool(tool_name, args)

        artifact_meta = args.get("ArtifactMetadata")
        request_feedback = (
            tool_name in ("write_file", "edit_file")
            and isinstance(artifact_meta, dict)
            and artifact_meta.get("RequestFeedback") is True
        )

        if tool_name == "ask_question":
            entry["phase"] = "waiting_approval"
            entry["waitingReason"] = "等待你的回答"
            entry["detail"] = f"等待你的回答（{summary}）" if summary else "等待你的回答"
            entry["pendingTool"] = {
                "id": tool_id,
                "name": tool_name,
                "summary": summary,
                "startedAt": now,
                "approvalEligible": True,
            }
        elif request_feedback:
            entry["phase"] = "waiting_approval"
            entry["waitingReason"] = "等待审阅并批准"
            entry["detail"] = f"等待审阅并批准: {summary}" if summary else "等待审阅并批准"
            entry["pendingTool"] = {
                "id": tool_id,
                "name": tool_name,
                "summary": summary,
                "startedAt": now,
                "approvalEligible": True,
            }
        else:
            entry["phase"] = "tool_running"
            entry["detail"] = f"调用 {tool_name}: {summary}" if summary and summary != tool_name else f"调用 {tool_name}"
            entry.pop("waitingReason", None)
            entry["pendingTool"] = {
                "id": tool_id,
                "name": tool_name,
                "summary": summary,
                "startedAt": now,
                "approvalEligible": tool_name in APPROVAL_ELIGIBLE_TOOLS,
            }

    elif ev == "posttooluse":
        tool_call = payload.get("toolCall") or {}
        tool_name = str(tool_call.get("name") or "tool").strip()
        err = str(payload.get("error") or "").strip()
        entry.pop("pendingTool", None)
        entry.pop("waitingReason", None)
        completed = list(entry.get("completedToolsSinceInvoke") or [])
        completed.append(tool_name)
        entry["completedToolsSinceInvoke"] = completed[-32:]
        if err:
            entry["lastToolError"] = err[:160]
            entry["phase"] = "running"
            entry["detail"] = f"工具出错: {tool_name}"
        else:
            entry.pop("lastToolError", None)
            entry["phase"] = "running"
            entry["detail"] = f"处理结果: {tool_name}"

    elif ev == "postinvocation":
        entry.pop("waitingReason", None)
        entry["completedToolsSinceInvoke"] = []
        entry["phase"] = "running"
        entry["detail"] = "生成回复中…"

    elif ev == "stop":
        entry.pop("pendingTool", None)
        entry.pop("waitingReason", None)
        entry["completedToolsSinceInvoke"] = []
        reason = str(payload.get("terminationReason") or "").strip()
        err = str(payload.get("error") or "").strip()
        fully_idle = payload.get("fullyIdle")
        if reason == "ERROR" or err:
            entry["phase"] = "failed"
            entry["lastError"] = (err or "执行出错")[:160]
            entry["detail"] = (err or "执行出错")[:120]
        elif reason == "USER_CANCELED":
            entry["phase"] = "idle"
            entry["detail"] = "已取消"
        elif fully_idle is False:
            entry["phase"] = "background"
            entry["detail"] = "后台任务运行中"
        else:
            entry["phase"] = "completed"
            entry["detail"] = "已完成"

    return entry


def update_state_file(state_file: Path, payload: dict[str, Any], event: str, now: float | None = None) -> None:
    """使用文件锁与原子替换更新实时会话状态文件。"""
    cid = str(payload.get("conversationId") or "").strip()
    if not cid:
        return
    current_ts = time.time() if now is None else float(now)

    state_file.parent.mkdir(parents=True, exist_ok=True)
    lock_file = state_file.parent / "live_sessions.lock"
    tmp_file = state_file.parent / f"live_sessions.tmp.{os.getpid()}.json"

    with lock_file.open("a+", encoding="utf-8") as lock_handle:
        fcntl.flock(lock_handle.fileno(), fcntl.LOCK_EX)
        try:
            data: dict[str, Any] = {"version": 1, "sessions": {}}
            if state_file.exists():
                try:
                    loaded = json.loads(state_file.read_text(encoding="utf-8"))
                    if isinstance(loaded, dict) and isinstance(loaded.get("sessions"), dict):
                        data = loaded
                except Exception:
                    data = {"version": 1, "sessions": {}}

            sessions: dict[str, Any] = data.setdefault("sessions", {})
            # 清理超过 24 小时的过期条目
            cutoff = current_ts - PRUNE_AGE_SECONDS
            sessions = {
                k: v
                for k, v in sessions.items()
                if isinstance(v, dict) and float(v.get("updatedAt") or 0) >= cutoff
            }

            existing = sessions.get(cid)
            entry = dict(existing) if isinstance(existing, dict) else {}
            sessions[cid] = apply_event(entry, payload, event, current_ts)

            data["version"] = 1
            data["updatedAt"] = current_ts
            data["sessions"] = sessions

            tmp_file.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")
            os.replace(tmp_file, state_file)
        finally:
            fcntl.flock(lock_handle.fileno(), fcntl.LOCK_UN)


def main(argv: list[str] | None = None) -> int:
    """CLI 入口：解析 stdin 事件并输出安全决策（PreToolUse 防御性输出 allow，其余输出 `{}`）。"""
    args = sys.argv[1:] if argv is None else argv
    event = ""
    try:
        raw = sys.stdin.read()
        payload = json.loads(raw) if raw.strip() else {}
        if isinstance(payload, dict):
            event = str(payload.get("hookEventName") or payload.get("hook_event_name") or "")
            if "--event" in args:
                idx = args.index("--event")
                if idx + 1 < len(args):
                    event = args[idx + 1]
            if event:
                update_state_file(resolve_state_file(), payload, event)
    except Exception:
        pass

    norm_event = event.strip().lower().replace("_", "")
    if norm_event == "pretooluse" or ("--event" in args and "PreToolUse" in args):
        sys.stdout.write(json.dumps({"decision": "allow"}) + "\n")
    else:
        sys.stdout.write("{}\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
