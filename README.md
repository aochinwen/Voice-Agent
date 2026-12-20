# Voice Agent

A native macOS floating **Liquid Glass** companion app + local web control panel for 4-button + rotary-knob AI coding keypads (Jieli Technology wired `0x514c:0x8850` and wireless dongle `0x4c4a:0x4155`).

## Features
- **Floating Liquid Glass HUD (`Voice Agent.app`):** Borderless, resizable, always-on-top frosted chat bubbles showing your last message, dynamically expanding colored Markdown agent responses (up to half screen height), and an auto-growing reply box.
- **Continuous On-Device Speech-to-Text:** Built-in `AVAudioEngine` + Apple `SFSpeechRecognizer` with live mic level meter, automatic pause-append handling, and stall recovery.
- **Native Hardware Bridge (`hid_bridge`):** Zero-dependency macOS `IOKit` HID listener supporting both USB-C wired (`0x514c:0x8850`) and 2.4 GHz wireless dongle (`0x4c4a:0x4155`) modes, plus raw vendor HID (`0xff00:0x01`, Report ID `0x03`) probing.
- **Local Web Control Panel (`http://127.0.0.1:4120`):** Remap all 4 buttons and knob actions, switch presets, monitor mic levels, probe LED packets, and copy ready-to-use hook snippets for **Antigravity**, **Claude Code**, **Devin**, and custom CLI agents.

---

## Requirements (macOS)
- **macOS 13+** (Apple Silicon or Intel)
- **Xcode Command Line Tools** (`xcode-select --install`) for `clang` and `swiftc`
- **Node.js 18+** (`node --version`)
- **Python 3** (for `notify_agent.py` agent hooks)

---

## How to Build & Run Locally

### 1. Clone and build native binaries
```bash
git clone https://github.com/aochinwen/Voice-Agent.git
cd Voice-Agent
chmod +x build.sh
./build.sh
```
This compiles `hid_bridge`, `click_send`, and `Voice Agent.app`.

### 2. Start the local control server
```bash
node server.mjs
```
Keep this terminal running (it serves the control panel at **http://127.0.0.1:4120** and bridges your USB/wireless keypad).

### 3. Launch the floating HUD
In a second terminal (or Finder):
```bash
open "Voice Agent.app"
```
Use the **`🎛`** menu bar icon (or the **`⚙︎`** button in the floating header) to toggle **Pin on Top**, **Hardware Buttons Armed**, **Auto-Dictate on Done**, or open **Web Settings**.

### 4. Grant macOS permissions (first run)
- **Microphone & Speech Recognition:** Prompted automatically the first time you press Button 4 (`Voice Input`).
- **Accessibility** (*System Settings → Privacy & Security → Accessibility*): Allow your terminal / `Antigravity IDE` / `node` so `Voice Agent` can paste and click `Send message`.
- **Input Monitoring** (*System Settings → Privacy & Security → Input Monitoring*): Allow your terminal / `hid_bridge` if keyboard/knob HID events aren't detected.

### 5. Connect coding agents (optional)
Open **http://127.0.0.1:4120 → Agent Integrations** for ready-to-copy hook configs:
- **Antigravity:** Add the `macropad_hud` block to `~/.gemini/config/hooks.json` pointing to `notify_agent.py`.
- **Claude Code:** Add the `Stop` / `Notification` hook snippet to `~/.claude/settings.json`.
- **Devin / Custom CLI:** `POST` JSON (`{"agent":"devin","status":"done","response":"..."}`) to `http://127.0.0.1:4120/api/agent-event`.

---

## Project Structure
- `MacropadHUD.swift` — Native macOS Liquid Glass floating app (`Voice Agent.app`) + continuous speech controller
- `hid_bridge.c` — Native `IOKit` USB/wireless HID bridge (`0x514c:0x8850` & `0x4c4a:0x4155`)
- `click_send.swift` — macOS Accessibility helper to focus `Message input` and click `Send message` in Antigravity IDE
- `server.mjs` — Zero-dependency Node.js HTTP/SSE control server
- `public/index.html` — Local web control panel & Agent Integrations settings UI
- `notify_agent.py` — Lifecycle hook script syncing agent status, responses, and user messages to the HUD
- `build.sh` — One-command macOS build script
