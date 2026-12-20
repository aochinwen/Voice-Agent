import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { spawn, execFile } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const PORT = 4120;
const CONFIG_PATH = path.join(__dirname, 'config.json');
const PUBLIC_DIR = path.join(__dirname, 'public');
const BRIDGE_BIN = path.join(__dirname, 'hid_bridge');

const PRESETS = {
  antigravity_ide: {
    name: 'Antigravity IDE (Recommended)',
    description: 'Press Button 4 to focus & dictate into the HUD, Button 3 to send, Button 1 to accept, Button 2 to cancel.',
    buttons: [
      { id: 'btn1', label: 'Approve / Accept', combo: 'm01_k04', displayCombo: 'Ctrl + A', actionType: 'shortcut', value: 'Cmd+Enter', enter: false, color: '#22c55e' },
      { id: 'btn2', label: 'Cancel / Stop', combo: 'm01_k2a', displayCombo: 'Ctrl + Backspace', actionType: 'shortcut', value: 'Esc', enter: false, color: '#ef4444' },
      { id: 'btn3', label: 'Send HUD Reply', combo: 'm01_k28', displayCombo: 'Ctrl + Enter', actionType: 'hud_send', value: '', enter: false, color: '#3b82f6' },
      { id: 'btn4', label: 'Voice Input', combo: 'm01_k07', displayCombo: 'Ctrl + D', actionType: 'hud_dictate', value: '', enter: false, color: '#a855f7' }
    ],
    knob: {
      vol_up: { label: 'Volume Up', actionType: 'system_default', value: 'System Volume Up' },
      vol_down: { label: 'Volume Down', actionType: 'system_default', value: 'System Volume Down' },
      mute: { label: 'Mute / Unmute', actionType: 'system_default', value: 'System Mute' }
    }
  },
  agent_approval: {
    name: 'AI Agent Approval (Recommended)',
    description: 'Fast approve/reject/always-allow + push-to-talk dictation for Antigravity, Claude Code, Cursor & Codex.',
    buttons: [
      { id: 'btn1', label: 'Always Allow', combo: 'm01_k04', displayCombo: 'Ctrl + A', actionType: 'type_text', value: 'always allow', enter: true, color: '#22c55e' },
      { id: 'btn2', label: 'No / Reject', combo: 'm01_k2a', displayCombo: 'Ctrl + Backspace', actionType: 'type_text', value: 'no', enter: true, color: '#ef4444' },
      { id: 'btn3', label: 'Yes / Approve', combo: 'm01_k28', displayCombo: 'Ctrl + Enter', actionType: 'type_text', value: 'yes', enter: true, color: '#3b82f6' },
      { id: 'btn4', label: 'Voice Input (Dictation)', combo: 'm01_k07', displayCombo: 'Ctrl + D', actionType: 'shortcut', value: 'Fn+Fn', enter: false, color: '#a855f7' }
    ],
    knob: {
      vol_up: { label: 'Volume Up', actionType: 'system_default', value: 'System Volume Up' },
      vol_down: { label: 'Volume Down', actionType: 'system_default', value: 'System Volume Down' },
      mute: { label: 'Mute / Unmute', actionType: 'system_default', value: 'System Mute' }
    }
  },
  terminal_agent: {
    name: 'Terminal CLI Agent (Claude / Codex CLI)',
    description: 'Tailored for terminal prompts: y/Enter, n/Enter, Ctrl+C interrupt, and voice input.',
    buttons: [
      { id: 'btn1', label: 'Stop / Interrupt', combo: 'm01_k04', displayCombo: 'Ctrl + A', actionType: 'shortcut', value: 'Ctrl+C', enter: false, color: '#f59e0b' },
      { id: 'btn2', label: 'Reject (n + Enter)', combo: 'm01_k2a', displayCombo: 'Ctrl + Backspace', actionType: 'type_text', value: 'n', enter: true, color: '#ef4444' },
      { id: 'btn3', label: 'Approve (y + Enter)', combo: 'm01_k28', displayCombo: 'Ctrl + Enter', actionType: 'type_text', value: 'y', enter: true, color: '#22c55e' },
      { id: 'btn4', label: 'Dictate Prompt', combo: 'm01_k07', displayCombo: 'Ctrl + D', actionType: 'shortcut', value: 'Fn+Fn', enter: false, color: '#a855f7' }
    ],
    knob: {
      vol_up: { label: 'Volume Up', actionType: 'system_default', value: 'System Volume Up' },
      vol_down: { label: 'Volume Down', actionType: 'system_default', value: 'System Volume Down' },
      mute: { label: 'Mute / Unmute', actionType: 'system_default', value: 'System Mute' }
    }
  },
  review_workflow: {
    name: 'Code Review & Refactor',
    description: 'One-tap prompts to explain, fix tests, commit/accept, or dictate feedback.',
    buttons: [
      { id: 'btn1', label: 'Explain This', combo: 'm01_k04', displayCombo: 'Ctrl + A', actionType: 'type_text', value: 'Explain this concisely.', enter: true, color: '#06b6d4' },
      { id: 'btn2', label: 'Undo / Revert', combo: 'm01_k2a', displayCombo: 'Ctrl + Backspace', actionType: 'shortcut', value: 'Cmd+Z', enter: false, color: '#ef4444' },
      { id: 'btn3', label: 'Run Tests & Fix', combo: 'm01_k28', displayCombo: 'Ctrl + Enter', actionType: 'type_text', value: 'Run the tests and fix any failures.', enter: true, color: '#22c55e' },
      { id: 'btn4', label: 'Voice Feedback', combo: 'm01_k07', displayCombo: 'Ctrl + D', actionType: 'shortcut', value: 'Fn+Fn', enter: false, color: '#a855f7' }
    ],
    knob: {
      vol_up: { label: 'Volume Up', actionType: 'system_default', value: 'System Volume Up' },
      vol_down: { label: 'Volume Down', actionType: 'system_default', value: 'System Volume Down' },
      mute: { label: 'Mute / Unmute', actionType: 'system_default', value: 'System Mute' }
    }
  }
};

function defaultAgents() {
  return {
    antigravity: { name: 'Antigravity', enabled: true, lastSeenAt: null, lastStatus: 'idle', lastResponse: '' },
    claude_code: { name: 'Claude Code', enabled: true, lastSeenAt: null, lastStatus: 'idle', lastResponse: '' },
    devin: { name: 'Devin', enabled: true, lastSeenAt: null, lastStatus: 'idle', lastResponse: '' },
    custom: { name: 'Custom / Webhook', enabled: true, lastSeenAt: null, lastStatus: 'idle', lastResponse: '' }
  };
}

function defaultConfig() {
  return {
    armed: false,
    autoDictate: false,
    windowAnchor: 'bottom-right',
    agentStatus: 'idle',
    lastAgent: 'antigravity',
    lastUserMessage: '',
    lastAgentResponse: '',
    lastAgentUpdatedAt: null,
    activePreset: 'agent_approval',
    agents: defaultAgents(),
    buttons: structuredClone(PRESETS.agent_approval.buttons),
    knob: structuredClone(PRESETS.agent_approval.knob)
  };
}

function loadConfig() {
  try {
    if (fs.existsSync(CONFIG_PATH)) {
      return { ...defaultConfig(), ...JSON.parse(fs.readFileSync(CONFIG_PATH, 'utf8')) };
    }
  } catch (err) {
    console.error('Failed to read config.json:', err.message);
  }
  const cfg = defaultConfig();
  saveConfig(cfg);
  return cfg;
}

function saveConfig(cfg) {
  fs.writeFileSync(CONFIG_PATH, JSON.stringify(cfg, null, 2));
}

let config = loadConfig();
let bridgeStatus = { connected: false, vendorOk: false, kbdOk: false, msg: 'Starting HID bridge...' };
let dictationActive = false;
let bridgeProc = null;

function setDictation(active) {
  if (dictationActive === active) return;
  dictationActive = active;
  broadcast('dictation', { active: dictationActive });
}
const sseClients = new Set();
let lastRawHex = new Map();

function broadcast(event, data) {
  const payload = `event: ${event}\ndata: ${JSON.stringify(data)}\n\n`;
  for (const res of sseClients) {
    res.write(payload);
  }
}

function escapeAppleScript(str) {
  return String(str).replaceAll('\\', '\\\\').replaceAll('"', '\\"');
}

function executeAction(target, kind) {
  if (!config.armed) return;
  if (!target || target.actionType === 'noop' || target.actionType === 'system_default') return;

  if (target.actionType === 'hud_send') {
    broadcast('hud_cmd', { command: 'send' });
    broadcast('log', { level: 'info', msg: `HUD command: send reply (${kind})` });
    return;
  }

  if (target.actionType === 'hud_dictate') {
    broadcast('hud_cmd', { command: 'toggle_speech' });
    broadcast('log', { level: 'info', msg: `HUD command: toggle continuous speech (${kind})` });
    return;
  }

  if (target.actionType === 'type_text') {
    const text = escapeAppleScript(target.value || '');
    const enterLine = target.enter ? 'key code 36' : '';
    const script = `tell application "System Events"\nkeystroke "${text}"\n${enterLine}\nend tell`;
    execFile('osascript', ['-e', script], (err) => {
      if (err) broadcast('log', { level: 'error', msg: `Action error (${kind}): ${err.message}` });
      else broadcast('log', { level: 'info', msg: `Typed "${target.value}"${target.enter ? ' + Enter' : ''}` });
    });
  } else if (target.actionType === 'shortcut') {
    const val = (target.value || '').trim();
    if (val === 'Fn+Fn') {
      execFile('osascript', ['-e', 'tell application "System Events" to key code 63'], (err) => {
        if (err) broadcast('log', { level: 'error', msg: `Dictation shortcut error: ${err.message}` });
        else broadcast('log', { level: 'info', msg: 'Triggered Dictation (Fn key)' });
      });
      return;
    }
    const parts = val.split('+').map(s => s.trim().toLowerCase());
    const key = parts.pop();
    const modMap = {
      cmd: 'command down',
      command: 'command down',
      ctrl: 'control down',
      control: 'control down',
      alt: 'option down',
      option: 'option down',
      shift: 'shift down'
    };
    const mods = parts.map(p => modMap[p]).filter(Boolean);
    const modClause = mods.length ? ` using {${mods.join(', ')}}` : '';
    let keyCmd = `keystroke "${escapeAppleScript(key)}"${modClause}`;
    if (key === 'enter' || key === 'return') keyCmd = `key code 36${modClause}`;
    else if (key === 'esc' || key === 'escape') keyCmd = `key code 53${modClause}`;
    else if (key === 'tab') keyCmd = `key code 48${modClause}`;
    else if (key === 'space') keyCmd = `key code 49${modClause}`;
    else if (key === 'backspace') keyCmd = `key code 51${modClause}`;
    execFile('osascript', ['-e', `tell application "System Events" to ${keyCmd}`], (err) => {
      if (err) broadcast('log', { level: 'error', msg: `Shortcut error (${val}): ${err.message}` });
      else broadcast('log', { level: 'info', msg: `Sent shortcut ${val}` });
    });
  } else if (target.actionType === 'shell') {
    const cmd = target.value || '';
    if (!cmd) return;
    execFile('/bin/zsh', ['-lc', cmd], { timeout: 10000 }, (err, stdout, stderr) => {
      if (err) broadcast('log', { level: 'error', msg: `Shell error: ${err.message}` });
      else broadcast('log', { level: 'info', msg: `Ran shell: ${cmd}${(stdout || stderr).trim() ? ' -> ' + (stdout || stderr).trim().slice(0, 80) : ''}` });
    });
  }
}

function startBridge() {
  if (!fs.existsSync(BRIDGE_BIN)) {
    bridgeStatus = { connected: false, vendorOk: false, kbdOk: false, msg: 'hid_bridge binary missing' };
    return;
  }
  bridgeProc = spawn(BRIDGE_BIN, [], { stdio: ['pipe', 'pipe', 'pipe'] });
  let buffer = '';

  bridgeProc.stdout.on('data', (chunk) => {
    buffer += chunk.toString('utf8');
    let nl;
    while ((nl = buffer.indexOf('\n')) !== -1) {
      const line = buffer.slice(0, nl).trim();
      buffer = buffer.slice(nl + 1);
      if (!line) continue;
      try {
        const msg = JSON.parse(line);
        if (msg.type === 'status') {
          bridgeStatus = msg;
          broadcast('status', msg);
        } else if (msg.type === 'key_down') {
          const btn = config.buttons.find(b => b.combo === msg.combo);
          if (btn && btn.id === 'btn2') {
            broadcast('hud_cmd', { command: 'stop_speech' });
            setDictation(false);
          } else if (btn && btn.id === 'btn3') {
            setDictation(false);
          }
          broadcast('hid', { ...msg, matchedButtonId: btn ? btn.id : null, matchedLabel: btn ? btn.label : null });
          if (btn) executeAction(btn, btn.label);
        } else if (msg.type === 'knob') {
          const k = config.knob[msg.action];
          broadcast('hid', { ...msg, matchedLabel: k ? k.label : msg.action });
          if (k) executeAction(k, k.label);
        } else if (msg.type === 'vendor_in' || msg.type === 'vendor_out') {
          broadcast('vendor', msg);
        } else if (msg.type === 'raw') {
          lastRawHex.set(msg.iface + ':' + msg.reportId, msg.hex);
          broadcast('raw', msg);
        } else {
          broadcast('hid', msg);
        }
      } catch {
        // ignore non-JSON
      }
    }
  });

  bridgeProc.on('exit', (code) => {
    bridgeStatus = { connected: false, vendorOk: false, kbdOk: false, msg: `Bridge exited (${code}), retrying...` };
    broadcast('status', bridgeStatus);
    setTimeout(startBridge, 2500);
  });
}

function sendVendorHex(hexString) {
  if (!bridgeProc || !bridgeProc.stdin.writable) {
    return { ok: false, error: 'HID bridge not running' };
  }
  const clean = String(hexString).replace(/[^0-9a-fA-F]/g, '');
  if (clean.length < 2 || clean.length % 2 !== 0) {
    return { ok: false, error: 'Hex string must have an even number of hex digits (e.g. 03 fe 01 ...)' };
  }
  const pairs = clean.match(/.{2}/g).join(' ');
  bridgeProc.stdin.write(`SEND ${pairs}\n`);
  return { ok: true, sent: pairs };
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    let data = '';
    req.on('data', chunk => {
      data += chunk;
      if (data.length > 1_000_000) reject(new Error('Body too large'));
    });
    req.on('end', () => resolve(data));
    req.on('error', reject);
  });
}

function sendJson(res, status, obj) {
  res.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8' });
  res.end(JSON.stringify(obj));
}

const server = http.createServer(async (req, res) => {
  const url = new URL(req.url, `http://localhost:${PORT}`);

  if (url.pathname === '/api/events' && req.method === 'GET') {
    res.writeHead(200, {
      'Content-Type': 'text/event-stream',
      'Cache-Control': 'no-cache',
      'Connection': 'keep-alive'
    });
    res.write(`event: status\ndata: ${JSON.stringify(bridgeStatus)}\n\n`);
    res.write(`event: config\ndata: ${JSON.stringify(config)}\n\n`);
    res.write(`event: dictation\ndata: ${JSON.stringify({ active: dictationActive })}\n\n`);
    sseClients.add(res);
    req.on('close', () => sseClients.delete(res));
    return;
  }

  if (url.pathname === '/api/state' && req.method === 'GET') {
    return sendJson(res, 200, { config, status: bridgeStatus, presets: PRESETS });
  }

  if (url.pathname === '/api/config' && req.method === 'POST') {
    try {
      const body = JSON.parse(await readBody(req));
      config = {
        ...config,
        ...body,
        buttons: Array.isArray(body.buttons) ? body.buttons : config.buttons,
        knob: body.knob && typeof body.knob === 'object' ? body.knob : config.knob
      };
      saveConfig(config);
      broadcast('config', config);
      return sendJson(res, 200, { ok: true, config });
    } catch (err) {
      return sendJson(res, 400, { ok: false, error: err.message });
    }
  }

  if (url.pathname === '/api/vendor-send' && req.method === 'POST') {
    try {
      const body = JSON.parse(await readBody(req));
      const result = sendVendorHex(body.hex || '');
      return sendJson(res, result.ok ? 200 : 400, result);
    } catch (err) {
      return sendJson(res, 400, { ok: false, error: err.message });
    }
  }

  if (url.pathname === '/api/integrations' && req.method === 'GET') {
    const hooksPath = path.join(process.env.HOME || '', '.gemini', 'config', 'hooks.json');
    let antigravityInstalled = false;
    try {
      if (fs.existsSync(hooksPath)) {
        const parsed = JSON.parse(fs.readFileSync(hooksPath, 'utf8'));
        antigravityInstalled = !!(parsed.macropad_hud && parsed.macropad_hud.enabled);
      }
    } catch {}
    const scriptPath = path.join(__dirname, 'notify_agent.py');
    const snippets = {
      antigravity: {
        title: 'Antigravity (Global Hooks)',
        file: '~/.gemini/config/hooks.json',
        installed: antigravityInstalled,
        note: 'Already installed as "macropad_hud" (existing hooks preserved). Fires on PreInvocation (thinking) and Stop (done).',
        code: JSON.stringify({
          macropad_hud: {
            enabled: true,
            PreInvocation: [{ type: 'command', command: `python3 ${scriptPath} --agent antigravity --status thinking`, timeout: 5 }],
            Stop: [{ type: 'command', command: `python3 ${scriptPath} --agent antigravity --status done`, timeout: 5 }]
          }
        }, null, 2)
      },
      claude_code: {
        title: 'Claude Code',
        file: '~/.claude/settings.json',
        installed: false,
        note: 'Add this under your top-level "hooks" key in ~/.claude/settings.json.',
        code: JSON.stringify({
          hooks: {
            Stop: [
              {
                hooks: [
                  {
                    type: 'command',
                    command: `python3 ${scriptPath} --agent claude_code --status done`
                  }
                ]
              }
            ],
            Notification: [
              {
                hooks: [
                  {
                    type: 'command',
                    command: `python3 ${scriptPath} --agent claude_code --status waiting`
                  }
                ]
              }
            ]
          }
        }, null, 2)
      },
      devin: {
        title: 'Devin / Remote Agent Webhook',
        file: 'Shell wrapper or webhook URL',
        installed: false,
        note: 'Send a POST request when a Devin session finishes or needs input (use a tunnel if Devin runs remotely).',
        code: `curl -X POST http://127.0.0.1:${PORT}/api/agent-event \\\n  -H 'Content-Type: application/json' \\\n  -d '{"agent":"devin","status":"done","response":"PR ready for review"}'`
      },
      custom: {
        title: 'Any CLI / Custom Agent',
        file: 'Terminal / script',
        installed: false,
        note: 'Call notify_agent.py or POST JSON directly from Cursor, Codex CLI, Aider, or any script.',
        code: `python3 ${scriptPath} --agent custom --status done --message "Build finished and tests passed"`
      }
    };
    return sendJson(res, 200, { snippets, agents: config.agents || defaultAgents() });
  }

  if (url.pathname === '/api/agent-event' && req.method === 'POST') {
    try {
      const body = JSON.parse(await readBody(req));
      const agentId = String(body.agent || 'antigravity').toLowerCase().replace(/[^a-z0-9_-]/g, '_');
      if (!config.agents) config.agents = defaultAgents();
      if (!config.agents[agentId]) {
        config.agents[agentId] = { name: agentId, enabled: true, lastSeenAt: null, lastStatus: 'idle', lastResponse: '' };
      }
      const agentEntry = config.agents[agentId];
      const status = body.status ? String(body.status) : 'done';
      const responseText = typeof body.response === 'string' ? body.response.slice(0, 8000) : '';
      const userMsgText = typeof body.userMessage === 'string' ? body.userMessage.trim().slice(0, 1000) : '';

      agentEntry.lastSeenAt = Date.now();
      agentEntry.lastStatus = status;
      if (responseText && status !== 'thinking') agentEntry.lastResponse = responseText;

      if (agentEntry.enabled !== false) {
        config.lastAgent = agentId;
        config.agentStatus = status;
        if (userMsgText) {
          config.lastUserMessage = userMsgText;
          broadcast('user_msg', { text: config.lastUserMessage, ts: Date.now() });
        }
        if (responseText && status !== 'thinking') {
          config.lastAgentResponse = responseText;
          config.lastAgentUpdatedAt = Date.now();
        }
        saveConfig(config);
        broadcast('agent', {
          agent: agentId,
          status: config.agentStatus,
          response: config.lastAgentResponse,
          updatedAt: config.lastAgentUpdatedAt
        });
        broadcast('log', { level: 'info', msg: `[${agentEntry.name}] status=${status}${responseText ? ' · ' + responseText.slice(0, 60) : ''}` });

        if (config.autoDictate && (status === 'done' || status === 'waiting')) {
          broadcast('hud_cmd', { command: 'start_speech' });
        }
      } else {
        saveConfig(config);
      }
      return sendJson(res, 200, { ok: true, agent: agentId, status });
    } catch (err) {
      return sendJson(res, 400, { ok: false, error: err.message });
    }
  }

  if (url.pathname === '/api/send-prompt' && req.method === 'POST') {
    try {
      const body = JSON.parse(await readBody(req));
      const text = String(body.text || '').trim();
      const rawPaths = Array.isArray(body.imagePaths)
        ? body.imagePaths
        : (typeof body.imagePath === 'string' ? [body.imagePath] : []);
      const imagePaths = rawPaths.filter(p => typeof p === 'string' && fs.existsSync(p));
      const requested = String(body.targetApp || 'auto').replace(/[^a-zA-Z0-9 ._-]/g, '');
      const submit = body.submit !== false;
      if (!text && imagePaths.length === 0) return sendJson(res, 400, { ok: false, error: 'Empty prompt and no images' });

      setDictation(false);
      const imgTag = imagePaths.length > 0 ? `[${imagePaths.length} image${imagePaths.length > 1 ? 's' : ''}]` : '';
      config.lastUserMessage = (imgTag && text ? `${imgTag} ${text}` : (text || imgTag)).slice(0, 1000);
      saveConfig(config);
      broadcast('user_msg', { text: config.lastUserMessage, ts: Date.now() });

      const runOsa = (script) => new Promise((resolve, reject) => {
        execFile('osascript', ['-e', script], { timeout: 8000 }, (err, out, stderr) => {
          if (err) reject(new Error((stderr || err.message).trim()));
          else resolve(out);
        });
      });

      const pasteCmd = [
        `tell application "System Events"`,
        `  set fp to first application process whose frontmost is true`,
        `  try`,
        `    click menu item "Paste" of menu "Edit" of menu bar 1 of fp`,
        `  on error`,
        `    key code 9 using command down`,
        `  end try`,
        `end tell`
      ].join('\n');

      const resolveApp = () => new Promise((resolve) => {
        if (requested && requested !== 'auto' && requested !== 'Antigravity') return resolve(requested);
        execFile('pgrep', ['-f', '/Applications/Antigravity IDE.app/'], (err) => {
          if (!err) return resolve('Antigravity IDE');
          resolve('Antigravity');
        });
      });

      const targetApp = await resolveApp();
      (async () => {
        try {
          await runOsa(`tell application "${targetApp}" to activate`);
          await new Promise(r => setTimeout(r, 250));
          await new Promise(r => execFile(path.join(__dirname, 'click_send'), ['--focus-input'], { timeout: 3000 }, () => r()));
          await new Promise(r => setTimeout(r, 120));

          for (const imgPath of imagePaths) {
            const safePath = escapeAppleScript(imgPath);
            await runOsa(`set the clipboard to (read (POSIX file "${safePath}") as «class PNGf»)`);
            await new Promise(r => setTimeout(r, 100));
            await runOsa(pasteCmd);
            await new Promise(r => setTimeout(r, 420));
            try { fs.unlinkSync(imgPath); } catch {}
          }

          if (text) {
            await new Promise((resolve, reject) => {
              const pb = spawn('pbcopy', [], { stdio: ['pipe', 'ignore', 'ignore'] });
              pb.on('error', reject);
              pb.on('exit', () => resolve());
              pb.stdin.write(text, 'utf8');
              pb.stdin.end();
            });
            await new Promise(r => setTimeout(r, 80));
            await runOsa(pasteCmd);
            await new Promise(r => setTimeout(r, 280));
          }

          if (submit) {
            execFile(path.join(__dirname, 'click_send'), [], { timeout: 4000 }, (e2, stdout, stderr2) => {
              if (!e2) {
                const detail = (stdout || '').trim();
                const msg = `${detail || 'Clicked Send'} in ${targetApp}: "${config.lastUserMessage.slice(0, 60)}"`;
                console.log(msg);
                broadcast('log', { level: 'info', msg });
                return;
              }
              console.log(`click_send miss (${(stderr2 || e2.message).trim()}), using Enter fallback`);
              execFile('osascript', ['-e', 'tell application "System Events" to key code 36'], () => {
                const msg = `Sent prompt (Enter fallback) to ${targetApp}: "${config.lastUserMessage.slice(0, 60)}"`;
                console.log(msg);
                broadcast('log', { level: 'info', msg });
              });
            });
          }
        } catch (err) {
          const msg = `Send to ${targetApp} failed: ${err.message}`;
          console.error(msg);
          broadcast('log', { level: 'error', msg });
        }
      })();
      return sendJson(res, 200, { ok: true, targetApp, imageCount: imagePaths.length });
    } catch (err) {
      return sendJson(res, 400, { ok: false, error: err.message });
    }
  }

  if (url.pathname === '/api/test-action' && req.method === 'POST') {
    try {
      const body = JSON.parse(await readBody(req));
      const wasArmed = config.armed;
      config.armed = true;
      executeAction(body, 'UI Test');
      config.armed = wasArmed;
      return sendJson(res, 200, { ok: true });
    } catch (err) {
      return sendJson(res, 400, { ok: false, error: err.message });
    }
  }

  // Static files
  let filePath = path.join(PUBLIC_DIR, url.pathname === '/' ? 'index.html' : url.pathname);
  if (!filePath.startsWith(PUBLIC_DIR)) {
    res.writeHead(403);
    res.end('Forbidden');
    return;
  }
  if (fs.existsSync(filePath) && fs.statSync(filePath).isFile()) {
    const ext = path.extname(filePath);
    const mime = {
      '.html': 'text/html; charset=utf-8',
      '.js': 'text/javascript; charset=utf-8',
      '.css': 'text/css; charset=utf-8',
      '.svg': 'image/svg+xml'
    }[ext] || 'application/octet-stream';
    res.writeHead(200, { 'Content-Type': mime });
    fs.createReadStream(filePath).pipe(res);
    return;
  }

  res.writeHead(404);
  res.end('Not found');
});

startBridge();
server.listen(PORT, '127.0.0.1', () => {
  console.log(`Macropad Control Panel running at http://127.0.0.1:${PORT}`);
});
