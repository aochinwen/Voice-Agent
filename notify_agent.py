#!/usr/bin/env python3
import argparse
import json
import re
import sys
import urllib.request
from pathlib import Path

ENDPOINT = "http://127.0.0.1:4120/api/agent-event"
DEBUG_LOG = Path(__file__).resolve().parent / "last_hook_payload.json"


def extract_from_transcript(transcript_path):
    assistant_text = ""
    user_text = ""
    try:
        p = Path(transcript_path)
        if not p.exists():
            return "", ""
        lines = p.read_text(encoding="utf-8", errors="replace").splitlines()
        for line in reversed(lines):
            line = line.strip()
            if not line:
                continue
            try:
                obj = json.loads(line)
            except Exception:
                continue
            role = str(obj.get("role") or obj.get("type") or "").lower()
            if not assistant_text and role in ("assistant", "model", "planner_response"):
                for k in ("content", "text", "message", "response"):
                    val = obj.get(k)
                    if isinstance(val, str) and val.strip():
                        assistant_text = val.strip()[:8000]
                        break
                    if isinstance(val, list):
                        parts = []
                        for item in val:
                            if isinstance(item, dict) and isinstance(item.get("text"), str):
                                parts.append(item["text"])
                            elif isinstance(item, str):
                                parts.append(item)
                        joined = "\n".join(parts).strip()
                        if joined:
                            assistant_text = joined[:8000]
                            break
            if not user_text and role in ("user", "user_input"):
                val = obj.get("content") or obj.get("text") or obj.get("message") or ""
                if isinstance(val, str) and val.strip():
                    m = re.search(r"<USER_REQUEST>\s*(.*?)\s*</USER_REQUEST>", val, re.S)
                    cleaned = (m.group(1) if m else val).strip()
                    if cleaned:
                        user_text = cleaned[:1000]
            if assistant_text and user_text:
                break
    except Exception:
        pass
    return assistant_text, user_text


def extract_texts(payload):
    if not isinstance(payload, dict):
        return "", ""
    direct = ""
    for key in ("last_assistant_message", "response", "assistant_message", "message", "summary", "text", "output", "final_response"):
        val = payload.get(key)
        if isinstance(val, str) and val.strip():
            direct = val.strip()[:8000]
            break
    tp = payload.get("transcript_path") or payload.get("transcriptPath")
    t_assistant, t_user = "", ""
    if isinstance(tp, str) and tp.strip():
        t_assistant, t_user = extract_from_transcript(tp.strip())
    if not (t_assistant and t_user):
        conv_id = payload.get("conversation_id") or payload.get("conversationId")
        if isinstance(conv_id, str) and conv_id.strip():
            t_path = Path.home() / ".gemini/antigravity/brain" / conv_id.strip() / ".system_generated/logs/transcript.jsonl"
            a2, u2 = extract_from_transcript(str(t_path))
            t_assistant = t_assistant or a2
            t_user = t_user or u2
    return (direct or t_assistant), t_user


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--agent", default="antigravity")
    parser.add_argument("--status", default="done")
    parser.add_argument("--message", default="")
    args = parser.parse_args()

    raw = ""
    try:
        if not sys.stdin.isatty():
            raw = sys.stdin.read()
    except Exception:
        pass

    payload = {}
    if raw.strip():
        try:
            payload = json.loads(raw)
        except Exception:
            payload = {"raw": raw.strip()[:1000]}

    try:
        DEBUG_LOG.write_text(json.dumps({
            "agent": args.agent,
            "status": args.status,
            "keys": list(payload.keys()) if isinstance(payload, dict) else [],
            "payload": payload,
        }, indent=2, default=str)[:8000])
    except Exception:
        pass

    extracted_assistant, extracted_user = extract_texts(payload)
    text = args.message.strip() or extracted_assistant
    # Only send empty text for "thinking" so the HUD keeps showing the previous response while thinking
    if not text and args.status == "done":
        text = ""

    body = json.dumps({
        "agent": args.agent,
        "status": args.status,
        "response": text,
        "userMessage": extracted_user,
    }).encode("utf-8")

    try:
        req = urllib.request.Request(
            ENDPOINT,
            data=body,
            headers={"Content-Type": "application/json"},
            method="POST",
        )
        urllib.request.urlopen(req, timeout=1.5).read()
    except Exception:
        pass

    return 0


if __name__ == "__main__":
    sys.exit(main())
