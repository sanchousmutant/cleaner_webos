#!/usr/bin/env node
'use strict';

const http = require('http');
const fs = require('fs');
const path = require('path');
const os = require('os');
const cp = require('child_process');
const crypto = require('crypto');

const ROOT = path.resolve(__dirname, '..');
const DAEMON_DIR = path.join(ROOT, 'daemon');
const DIST_DIR = path.join(ROOT, 'dist');
const DEFAULT_PORT = parseInt(getArg('--port', '9990'), 10) || 9990;
const NO_OPEN = process.argv.includes('--no-open');
const SESSION_TOKEN = crypto.randomBytes(24).toString('hex');

function getArg(prefix, fallback) {
    for (let i = 2; i < process.argv.length; i++) {
        const arg = process.argv[i];
        if (arg === prefix && i + 1 < process.argv.length) {
            return process.argv[i + 1];
        }
        if (arg.indexOf(prefix + '=') === 0) {
            return arg.slice(prefix.length + 1);
        }
    }
    return fallback;
}

function findIpkFile() {
    try {
        const files = fs.readdirSync(DIST_DIR).filter(function (f) {
            return /\.ipk$/i.test(f);
        });
        files.sort();
        return files.length ? path.join(DIST_DIR, files[files.length - 1]) : '';
    } catch (e) {
        return '';
    }
}

function discoverSshKeys() {
    const sshDir = path.join(os.homedir(), '.ssh');
    const skip = {
        config: 1,
        known_hosts: 1,
        'known_hosts.old': 1,
        authorized_keys: 1,
        environment: 1
    };
    const out = [];
    try {
        const names = fs.readdirSync(sshDir);
        names.forEach(function (name) {
            if (skip[name] || /\.(pub|ppk|old|bak)$/i.test(name)) {
                return;
            }
            const full = path.join(sshDir, name);
            try {
                if (fs.statSync(full).isFile()) {
                    out.push(full);
                }
            } catch (e) {}
        });
    } catch (e) {}
    return out;
}

function discoverPresetTv() {
    const preset = { host: '', port: 22, user: 'root', keyPath: '' };
    const candidates = [
        path.join(process.env.APPDATA || '', '.webos', 'tv', 'novacom-devices.json'),
        path.join(os.homedir(), '.webos', 'tv', 'novacom-devices.json')
    ];
    for (let i = 0; i < candidates.length; i++) {
        const p = candidates[i];
        if (!p) {
            continue;
        }
        try {
            const list = JSON.parse(fs.readFileSync(p, 'utf8'));
            if (!Array.isArray(list)) {
                continue;
            }
            const tv = list.find(function (d) {
                return d && d.name === 'tv' && d.host;
            }) || list.find(function (d) {
                return d && d.host && d.host !== '127.0.0.1';
            });
            if (tv) {
                preset.host = String(tv.host || '');
                preset.port = parseInt(tv.port, 10) || 22;
                preset.user = String(tv.username || 'root');
                if (tv.privateKey && tv.privateKey.openSsh) {
                    const keyFile = path.isAbsolute(tv.privateKey.openSsh)
                        ? tv.privateKey.openSsh
                        : path.join(os.homedir(), '.ssh', tv.privateKey.openSsh);
                    if (fs.existsSync(keyFile)) {
                        preset.keyPath = keyFile;
                    }
                }
                break;
            }
        } catch (e) {}
    }
    if (!preset.keyPath) {
        const keys = discoverSshKeys();
        if (keys.length) {
            preset.keyPath = keys[0];
        }
    }
    return preset;
}

function validateConnParams(body) {
    const host = String((body && body.host) || '').trim();
    const user = String((body && body.user) || 'root').trim();
    const port = parseInt((body && body.port) || 22, 10) || 22;
    const authMode = String((body && body.authMode) || 'auto');
    const keyPath = String((body && body.keyPath) || '').trim();
    const password = String((body && body.password) || '');

    if (!host || !/^[a-zA-Z0-9._:-]+$/.test(host)) {
        throw new Error('Укажите корректный IP-адрес или hostname ТВ.');
    }
    if (!user || !/^[a-zA-Z0-9._-]+$/.test(user)) {
        throw new Error('Укажите корректное имя пользователя SSH (обычно root).');
    }
    if (port < 1 || port > 65535) {
        throw new Error('Порт SSH должен быть в диапазоне 1–65535.');
    }
    if (authMode === 'key') {
        if (!keyPath || !fs.existsSync(keyPath)) {
            throw new Error('Файл SSH-ключа не найден: ' + (keyPath || '(пусто)'));
        }
    }
    if (authMode === 'password' && !password) {
        throw new Error('Введите пароль SSH.');
    }
    return {
        host: host,
        user: user,
        port: port,
        authMode: authMode,
        keyPath: keyPath,
        password: password
    };
}

function createAskPassHelper(password) {
    const id = crypto.randomBytes(8).toString('hex');
    if (process.platform === 'win32') {
        const file = path.join(os.tmpdir(), 'webos-askpass-' + id + '.cmd');
        const nodeExe = process.execPath.replace(/"/g, '');
        fs.writeFileSync(
            file,
            '@echo off\r\n"' + nodeExe + '" -e "process.stdout.write((process.env.CLEANER_SSH_PASS||\'\')+\'\\n\')"\r\n',
            'utf8'
        );
        return { file: file, password: password };
    }
    const file = path.join(os.tmpdir(), 'webos-askpass-' + id + '.sh');
    fs.writeFileSync(file, '#!/bin/sh\nprintf \'%s\\n\' "$CLEANER_SSH_PASS"\n', { mode: 0o700 });
    return { file: file, password: password };
}

function removeAskPassHelper(helper) {
    if (helper && helper.file) {
        try {
            fs.unlinkSync(helper.file);
        } catch (e) {}
    }
}

function formatSshError(rawMsg, conn) {
    const msg = String(rawMsg || '').trim();
    if (/Connection refused|timed out|No route to host|banner exchange/i.test(msg)) {
        return 'Нет SSH-подключения к ' + conn.host + ':' + conn.port + ' (проверьте, что ТВ включён, в одной сети с ПК и SSH активирован в Homebrew Channel). Детали: ' + msg;
    }
    if (/Permission denied|Authentication failed/i.test(msg)) {
        return 'Ошибка авторизации SSH для ' + conn.user + '@' + conn.host + ' (проверьте SSH-ключ или пароль). Детали: ' + msg;
    }
    return msg;
}

function runSshScript(conn, scriptText, timeoutMs, cb) {
    const args = [
        '-T',
        '-p', String(conn.port),
        '-o', 'ConnectTimeout=8',
        '-o', 'StrictHostKeyChecking=accept-new'
    ];
    const env = Object.assign({}, process.env);
    let askPass = null;

    if (conn.authMode === 'key') {
        args.push('-i', conn.keyPath, '-o', 'BatchMode=yes');
    } else if (conn.authMode === 'password') {
        askPass = createAskPassHelper(conn.password);
        env.SSH_ASKPASS = askPass.file;
        env.SSH_ASKPASS_REQUIRE = 'force';
        env.DISPLAY = env.DISPLAY || '1';
        env.CLEANER_SSH_PASS = askPass.password;
        args.push('-o', 'PubkeyAuthentication=no');
    } else {
        args.push('-o', 'BatchMode=yes');
    }

    args.push(conn.user + '@' + conn.host, '/bin/sh -s');

    const child = cp.spawn('ssh', args, { env: env, stdio: ['pipe', 'pipe', 'pipe'] });
    let stdout = '';
    let stderr = '';
    let finished = false;

    const timer = setTimeout(function () {
        if (finished) {
            return;
        }
        finished = true;
        try {
            child.kill('SIGKILL');
        } catch (e) {}
        removeAskPassHelper(askPass);
        cb(new Error('Превышено время ожидания SSH-команды.'), stdout, stderr);
    }, timeoutMs || 45000);

    child.stdin.on('error', function () {});
    child.stdout.on('data', function (chunk) {
        stdout += chunk.toString('utf8');
    });
    child.stderr.on('data', function (chunk) {
        stderr += chunk.toString('utf8');
    });
    child.on('error', function (err) {
        if (finished) {
            return;
        }
        finished = true;
        clearTimeout(timer);
        removeAskPassHelper(askPass);
        cb(new Error(formatSshError(err.message, conn)), stdout, stderr);
    });
    child.on('close', function (code) {
        if (finished) {
            return;
        }
        finished = true;
        clearTimeout(timer);
        removeAskPassHelper(askPass);
        if (code !== 0) {
            const msg = (stderr || stdout || ('SSH завершился с кодом ' + code)).trim();
            return cb(new Error(formatSshError(msg, conn)), stdout, stderr);
        }
        cb(null, stdout, stderr);
    });

    try {
        child.stdin.write(scriptText.replace(/\r\n/g, '\n'));
        child.stdin.end();
    } catch (e) {}
}

function wrapBase64(buf) {
    const b64 = buf.toString('base64');
    const lines = [];
    for (let i = 0; i < b64.length; i += 76) {
        lines.push(b64.slice(i, i + 76));
    }
    return lines.join('\n');
}

function appendFileWrite(parts, remotePath, buf, executable) {
    const marker = '__EOF_' + crypto.randomBytes(6).toString('hex') + '__';
    parts.push('base64 -d <<\'' + marker + '\' > "' + remotePath + '" || exit 1');
    parts.push(wrapBase64(buf));
    parts.push(marker);
    if (executable) {
        parts.push('chmod +x "' + remotePath + '" || exit 1');
    }
}

function readDaemonTextNormalized(filePath) {
    return Buffer.from(fs.readFileSync(filePath, 'utf8').replace(/\r\n/g, '\n'), 'utf8');
}

function buildStatusScript() {
    return [
        'echo "STATUS_BEGIN"',
        'echo "UNAME=$(uname -a)"',
        'echo "UPTIME=$(cut -d" " -f1 /proc/uptime 2>/dev/null)"',
        'if [ -d /var/lib/webosbrew ]; then echo "WEBOSBREW=1"; else echo "WEBOSBREW=0"; fi',
        'if [ -f /var/lib/webosbrew/cleaner/cleaner-daemon.js ]; then echo "DAEMON_FILES=1"; else echo "DAEMON_FILES=0"; fi',
        'if [ -L /var/lib/webosbrew/init.d/70-cleanerdaemon ]; then echo "AUTOSTART_LINK=$(readlink /var/lib/webosbrew/init.d/70-cleanerdaemon)"; else echo "AUTOSTART_LINK="; fi',
        'if run-parts --test /var/lib/webosbrew/init.d 2>/dev/null | grep -q "/70-cleanerdaemon$"; then echo "RUN_PARTS=1"; else echo "RUN_PARTS=0"; fi',
        'PING=$(curl -s --connect-timeout 2 http://127.0.0.1:9988/ping 2>/dev/null || wget -qO- http://127.0.0.1:9988/ping 2>/dev/null)',
        'echo "PING=$PING"',
        'LOG_PING=$(curl -s --connect-timeout 2 http://127.0.0.1:9989/ping 2>/dev/null || wget -qO- http://127.0.0.1:9989/ping 2>/dev/null)',
        'echo "LOG_PING=$LOG_PING"',
        'if [ -f /media/developer/apps/usr/palm/applications/com.sancho.cleaner/appinfo.json ]; then echo "APP_INSTALLED=1"; else echo "APP_INSTALLED=0"; fi',
        'echo "STATUS_END"'
    ].join('\n');
}

function parseStatusOutput(stdout) {
    const info = {};
    String(stdout || '').split(/\r?\n/).forEach(function (line) {
        const idx = line.indexOf('=');
        if (idx > 0) {
            info[line.slice(0, idx)] = line.slice(idx + 1);
        }
    });
    let pingObj = null;
    let logPingObj = null;
    try { pingObj = info.PING ? JSON.parse(info.PING) : null; } catch (e) {}
    try { logPingObj = info.LOG_PING ? JSON.parse(info.LOG_PING) : null; } catch (e) {}
    return {
        uname: info.UNAME || '',
        uptimeSec: Math.round(parseFloat(info.UPTIME || '0')) || 0,
        webosbrew: info.WEBOSBREW === '1',
        daemonFiles: info.DAEMON_FILES === '1',
        autostartLink: info.AUTOSTART_LINK || '',
        runPartsOk: info.RUN_PARTS === '1',
        ping: pingObj,
        logPing: logPingObj,
        appInstalled: info.APP_INSTALLED === '1'
    };
}

function buildInstallScript(opts) {
    const parts = [
        'set -e',
        'echo "[1/5] Проверка окружения webosbrew..."',
        'mkdir -p /var/lib/webosbrew/cleaner /var/lib/webosbrew/init.d /media/developer/temp'
    ];

    if (opts.copyDaemon) {
        const daemonJs = readDaemonTextNormalized(path.join(DAEMON_DIR, 'cleaner-daemon.js'));
        const startSh = readDaemonTextNormalized(path.join(DAEMON_DIR, 'start.sh'));
        const stopSh = readDaemonTextNormalized(path.join(DAEMON_DIR, 'stop.sh'));
        parts.push('echo "[2/5] Копирование cleaner-daemon.js, start.sh, stop.sh (LF)..."');
        appendFileWrite(parts, '/var/lib/webosbrew/cleaner/cleaner-daemon.js', daemonJs, false);
        appendFileWrite(parts, '/var/lib/webosbrew/cleaner/start.sh', startSh, true);
        appendFileWrite(parts, '/var/lib/webosbrew/cleaner/stop.sh', stopSh, true);
    } else {
        parts.push('echo "[2/5] Копирование файлов демона пропущено."' );
    }

    if (opts.setupAutostart) {
        parts.push('echo "[3/5] Настройка автозапуска /var/lib/webosbrew/init.d/70-cleanerdaemon..."');
        parts.push('ln -sf /var/lib/webosbrew/cleaner/start.sh /var/lib/webosbrew/init.d/70-cleanerdaemon');
        parts.push('if run-parts --test /var/lib/webosbrew/init.d | grep -q "/70-cleanerdaemon$"; then echo "run-parts: OK"; else echo "run-parts: NOT FOUND" >&2; exit 1; fi');
    } else {
        parts.push('echo "[3/5] Настройка автозапуска пропущена."');
    }

    if (opts.startDaemon) {
        parts.push('echo "[4/5] Перезапуск демона..."');
        parts.push('/var/lib/webosbrew/cleaner/stop.sh || true');
        parts.push('/var/lib/webosbrew/cleaner/start.sh');
        parts.push('sleep 2');
        parts.push('PING=$(curl -s --connect-timeout 3 http://127.0.0.1:9988/ping || wget -qO- http://127.0.0.1:9988/ping)');
        parts.push('echo "Ответ /ping (9988): $PING"');
        parts.push('LOG_PING=$(curl -s --connect-timeout 3 http://127.0.0.1:9989/ping || wget -qO- http://127.0.0.1:9989/ping || true)');
        parts.push('echo "Ответ /ping (9989): $LOG_PING"');
    } else {
        parts.push('echo "[4/5] Запуск демона пропущен."');
    }

    if (opts.installIpk) {
        const ipkPath = findIpkFile();
        if (!ipkPath) {
            throw new Error('В каталоге dist/ не найден .ipk пакет.');
        }
        const ipkName = path.basename(ipkPath);
        const remoteIpk = '/media/developer/temp/' + ipkName;
        parts.push('echo "[5/5] Копирование и установка ' + ipkName + '..."');
        appendFileWrite(parts, remoteIpk, fs.readFileSync(ipkPath), false);
        parts.push('rm -f /tmp/cleaner_inst.fifo && mkfifo /tmp/cleaner_inst.fifo');
        parts.push('(luna-send -i luna://com.webos.appInstallService/dev/install \'{"id":"com.sancho.cleaner","ipkUrl":"' + remoteIpk + '","subscribe":true}\' > /tmp/cleaner_inst.fifo 2>&1 & LPID=$!; while IFS= read -r line; do case "$line" in *"installed"*|*"errorCode"*|*"FAILED"*) echo "$line"; break;; esac; done < /tmp/cleaner_inst.fifo; kill "$LPID" 2>/dev/null || true; wait "$LPID" 2>/dev/null || true; rm -f /tmp/cleaner_inst.fifo)');
    } else {
        parts.push('echo "[5/5] Установка .ipk не выбрана."');
    }

    parts.push('echo "DONE"');
    return parts.join('\n');
}

function sendJson(res, code, obj) {
    const body = JSON.stringify(obj);
    res.writeHead(code, {
        'Content-Type': 'application/json; charset=utf-8',
        'Content-Length': Buffer.byteLength(body, 'utf8'),
        'Cache-Control': 'no-store'
    });
    res.end(body);
}

function readJsonBody(req, cb) {
    const chunks = [];
    let total = 0;
    req.on('data', function (c) {
        total += c.length;
        if (total > 1024 * 1024) {
            req.destroy();
            return cb(new Error('Body too large'));
        }
        chunks.push(c);
    });
    req.on('end', function () {
        const raw = Buffer.concat(chunks).toString('utf8');
        try {
            cb(null, raw ? JSON.parse(raw) : {});
        } catch (e) {
            cb(new Error('Invalid JSON'));
        }
    });
    req.on('error', cb);
}

function renderHtml(bootstrap) {
    const dataJson = JSON.stringify(bootstrap).replace(/</g, '\\u003c');
    return `<!DOCTYPE html>
<html lang="ru">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Очистка ТВ — Установка демона по SSH</title>
<style>
  *{box-sizing:border-box}
  body{margin:0;padding:24px 16px 40px;background:#000;color:#F0ECE4;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,Arial,sans-serif;font-size:15px;line-height:1.5}
  .wrap{max-width:920px;margin:0 auto}
  .hdr{display:flex;flex-wrap:wrap;align-items:center;justify-content:space-between;gap:12px;margin-bottom:20px}
  .brand{font-size:28px;font-weight:800;color:#FD312E;letter-spacing:-0.4px}
  .sub{font-size:13px;color:#747A7E;margin-top:2px}
  .pill{display:inline-block;padding:4px 12px;border-radius:999px;background:#262626;border:1px solid #4A4946;color:#CBC8C2;font-size:12px;font-weight:600}
  .card{background:#262626;border:1px solid #4A4946;border-radius:16px;padding:18px;margin-bottom:16px}
  .card h2{margin:0 0 14px;font-size:14px;text-transform:uppercase;letter-spacing:.7px;color:#CBC8C2}
  .row2{display:grid;grid-template-columns:2fr 1fr 1fr;gap:12px}
  .rowAuth{display:grid;grid-template-columns:1fr 2fr;gap:12px;margin-top:12px}
  @media(max-width:680px){.row2,.rowAuth{grid-template-columns:1fr}}
  label{display:block;font-size:12px;font-weight:600;color:#747A7E;margin-bottom:5px}
  input[type=text],input[type=number],input[type=password],select{width:100%;padding:10px 12px;border-radius:10px;border:1px solid #4A4946;background:#141414;color:#FFF;font-size:14px;outline:none}
  input:focus,select:focus{border-color:#FD312E}
  .checks{display:grid;grid-template-columns:1fr;gap:10px}
  .chk{display:flex;align-items:flex-start;gap:10px;padding:10px 12px;border-radius:10px;background:#181818;cursor:pointer}
  .chk input{margin-top:3px;accent-color:#FD312E;width:18px;height:18px;flex:0 0 auto}
  .chk .t{font-weight:600;color:#FFF}
  .chk .d{font-size:13px;color:#747A7E}
  .actions{display:flex;flex-wrap:wrap;gap:10px;margin-top:16px}
  .btn{appearance:none;border:0;border-radius:12px;padding:12px 18px;font-size:14px;font-weight:700;cursor:pointer;background:#4A4946;color:#F0ECE4;text-decoration:none;display:inline-flex;align-items:center;justify-content:center}
  .btn.primary{background:#A50034;color:#FFF}
  .btn.primary:hover{background:#FD312E}
  .btn.secondary:hover{background:#747A7E;color:#FFF}
  .btn:disabled{opacity:.45;cursor:not-allowed}
  .stats{display:grid;grid-template-columns:repeat(auto-fit,minmax(160px,1fr));gap:10px}
  .stat{background:#181818;border:1px solid #353533;border-radius:12px;padding:12px}
  .stat .k{font-size:12px;color:#747A7E}
  .stat .v{font-size:15px;font-weight:700;color:#FFF;margin-top:4px;word-break:break-word}
  .stat .v.ok{color:#F0ECE4}
  .stat .v.warn{color:#FD312E}
  .log{background:#0D0D0D;border:1px solid #4A4946;border-radius:12px;padding:12px;min-height:140px;max-height:360px;overflow:auto;font-family:ui-monospace,SFMono-Regular,Consolas,monospace;font-size:12.5px;line-height:1.5;white-space:pre-wrap;overflow-wrap:anywhere}
  .msg{margin-top:12px;padding:10px 12px;border-radius:10px;font-size:13px;display:none}
  .msg.ok{display:block;background:#1A1A1A;border:1px solid #4A4946;color:#F0ECE4}
  .msg.err{display:block;background:#3B121E;border:1px solid #A50034;color:#FD312E}
  .hint{font-size:12px;color:#747A7E;margin-top:8px}
</style>
</head>
<body>
<div class="wrap">
  <div class="hdr">
    <div>
      <div class="brand">Очистка ТВ · Мастер установки демона</div>
      <div class="sub">Универсальный SSH-установщик для Windows / macOS / Linux (без сторонних зависимостей)</div>
    </div>
    <span class="pill" id="ipkPill"></span>
  </div>

  <div class="card">
    <h2>1. Подключение к ТВ по SSH</h2>
    <div class="row2">
      <div>
        <label for="host">IP-адрес или hostname ТВ</label>
        <input id="host" type="text" placeholder="192.168.1.120">
      </div>
      <div>
        <label for="port">Порт SSH</label>
        <input id="port" type="number" min="1" max="65535" value="22">
      </div>
      <div>
        <label for="user">Пользователь</label>
        <input id="user" type="text" value="root">
      </div>
    </div>
    <div class="rowAuth">
      <div>
        <label for="authMode">Способ авторизации</label>
        <select id="authMode">
          <option value="key">SSH-ключ</option>
          <option value="password">Пароль (например, alpine)</option>
          <option value="auto">SSH-агент / ключ по умолчанию</option>
        </select>
      </div>
      <div id="keyBox">
        <label for="keyPath">Путь к приватному SSH-ключу</label>
        <input id="keyPath" type="text" list="keysList" placeholder="~/.ssh/id_ed25519">
        <datalist id="keysList"></datalist>
      </div>
      <div id="passBox" style="display:none">
        <label for="password">Пароль SSH (не сохраняется на диск)</label>
        <input id="password" type="password" placeholder="alpine">
      </div>
    </div>
    <div class="actions">
      <button class="btn secondary" id="checkBtn" type="button">Проверить подключение и статус ТВ</button>
      <a class="btn" id="openLogsBtn" href="#" target="_blank" style="display:none">Открыть логи ТВ (:9989)</a>
    </div>
    <div class="hint">По умолчанию в webOS Homebrew Channel: пользователь <code>root</code>, порт <code>22</code>, пароль (если не настроен ключ) — <code>alpine</code>.</div>
    <div id="statusMsg" class="msg"></div>
  </div>

  <div class="card" id="statusCard" style="display:none">
    <h2>Состояние ТВ</h2>
    <div class="stats" id="statusGrid"></div>
  </div>

  <div class="card">
    <h2>2. Установка и запуск демона</h2>
    <div class="checks">
      <label class="chk">
        <input id="copyDaemon" type="checkbox" checked>
        <div>
          <div class="t">Скопировать файлы демона на ТВ (с автоисправлением LF)</div>
          <div class="d">Загружает <code>cleaner-daemon.js</code>, <code>start.sh</code> и <code>stop.sh</code> в <code>/var/lib/webosbrew/cleaner/</code> и выдаёт <code>chmod +x</code>.</div>
        </div>
      </label>
      <label class="chk">
        <input id="setupAutostart" type="checkbox" checked>
        <div>
          <div class="t">Добавить демона в автозапуск ТВ</div>
          <div class="d">Создаёт симлинк <code>/var/lib/webosbrew/init.d/70-cleanerdaemon</code> (без <code>.sh</code>) и проверяет через <code>run-parts --test</code>.</div>
        </div>
      </label>
      <label class="chk">
        <input id="startDaemon" type="checkbox" checked>
        <div>
          <div class="t">Запустить / перезапустить демон и проверить /ping</div>
          <div class="d">Выполняет <code>stop.sh &amp;&amp; start.sh</code> и проверяет доступность портов <code>9988</code> и <code>9989</code>.</div>
        </div>
      </label>
      <label class="chk">
        <input id="installIpk" type="checkbox">
        <div>
          <div class="t">Также установить web-приложение (.ipk) через luna-send</div>
          <div class="d" id="ipkDesc">Устанавливает пакет из <code>dist/</code> на ТВ.</div>
        </div>
      </label>
    </div>
    <div class="actions">
      <button class="btn primary" id="installBtn" type="button">Установить и запустить</button>
      <button class="btn secondary" id="restartBtn" type="button">Перезапустить демон</button>
      <button class="btn secondary" id="stopBtn" type="button">Остановить демон</button>
    </div>
  </div>

  <div class="card">
    <h2>Журнал операций</h2>
    <div class="log" id="logBox">Готов к работе. Нажмите «Проверить подключение и статус ТВ» или «Установить и запустить».</div>
  </div>
</div>
<script>
(function(){
  var BOOT = ${dataJson};
  var hostEl = document.getElementById('host');
  var portEl = document.getElementById('port');
  var userEl = document.getElementById('user');
  var authEl = document.getElementById('authMode');
  var keyEl = document.getElementById('keyPath');
  var passEl = document.getElementById('password');
  var keyBox = document.getElementById('keyBox');
  var passBox = document.getElementById('passBox');
  var keysList = document.getElementById('keysList');
  var logBox = document.getElementById('logBox');
  var statusMsg = document.getElementById('statusMsg');
  var statusCard = document.getElementById('statusCard');
  var statusGrid = document.getElementById('statusGrid');
  var openLogsBtn = document.getElementById('openLogsBtn');

  hostEl.value = BOOT.preset.host || '';
  portEl.value = BOOT.preset.port || 22;
  userEl.value = BOOT.preset.user || 'root';
  keyEl.value = BOOT.preset.keyPath || '';
  authEl.value = BOOT.preset.keyPath ? 'key' : 'password';

  (BOOT.keys || []).forEach(function(k){
    var opt = document.createElement('option');
    opt.value = k;
    keysList.appendChild(opt);
  });

  document.getElementById('ipkPill').textContent = BOOT.ipkName ? ('IPK: ' + BOOT.ipkName) : 'IPK в dist/ не найден';
  if (!BOOT.ipkName) {
    document.getElementById('installIpk').disabled = true;
    document.getElementById('ipkDesc').textContent = 'Файл .ipk в каталоге dist/ не найден.';
  } else {
    document.getElementById('ipkDesc').textContent = 'Устанавливает ' + BOOT.ipkName + ' через luna-send.';
  }

  function syncAuthUi(){
    var m = authEl.value;
    keyBox.style.display = (m === 'key') ? '' : 'none';
    passBox.style.display = (m === 'password') ? '' : 'none';
  }
  authEl.onchange = syncAuthUi;
  syncAuthUi();

  function setBusy(busy){
    ['checkBtn','installBtn','restartBtn','stopBtn'].forEach(function(id){
      document.getElementById(id).disabled = busy;
    });
  }

  function connPayload(){
    return {
      host: hostEl.value.trim(),
      port: parseInt(portEl.value, 10) || 22,
      user: userEl.value.trim(),
      authMode: authEl.value,
      keyPath: keyEl.value.trim(),
      password: passEl.value
    };
  }

  function showMsg(kind, text){
    statusMsg.className = 'msg ' + kind;
    statusMsg.textContent = text;
  }

  function renderStatus(st){
    statusCard.style.display = '';
    var items = [
      ['Homebrew / webosbrew', st.webosbrew ? 'Найден' : 'Не найден', st.webosbrew ? 'ok' : 'warn'],
      ['Файлы демона', st.daemonFiles ? 'Установлены' : 'Отсутствуют', st.daemonFiles ? 'ok' : 'warn'],
      ['Демон (:9988)', st.ping ? ('v' + st.ping.version + ' · PID ' + st.ping.pid) : 'Не запущен', st.ping ? 'ok' : 'warn'],
      ['Веб-логи (:9989)', st.logPing ? 'Доступны' : 'Выкл', st.logPing ? 'ok' : 'warn'],
      ['Автозапуск (init.d)', st.runPartsOk ? 'Активен (70-cleanerdaemon)' : 'Не настроен', st.runPartsOk ? 'ok' : 'warn'],
      ['Приложение (.ipk)', st.appInstalled ? 'Установлено' : 'Не установлено', st.appInstalled ? 'ok' : 'warn']
    ];
    statusGrid.innerHTML = '';
    items.forEach(function(it){
      var d = document.createElement('div');
      d.className = 'stat';
      var k = document.createElement('div');
      k.className = 'k';
      k.textContent = it[0];
      var v = document.createElement('div');
      v.className = 'v ' + it[2];
      v.textContent = it[1];
      d.appendChild(k);
      d.appendChild(v);
      statusGrid.appendChild(d);
    });
    if (st.logPing && hostEl.value.trim()) {
      openLogsBtn.href = 'http://' + hostEl.value.trim() + ':9989/';
      openLogsBtn.style.display = '';
    } else {
      openLogsBtn.style.display = 'none';
    }
  }

  function callApi(endpoint, extra, done){
    setBusy(true);
    var body = connPayload();
    for (var k in (extra || {})) { body[k] = extra[k]; }
    fetch(endpoint, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'X-Setup-Token': BOOT.token
      },
      body: JSON.stringify(body)
    }).then(function(r){ return r.json(); }).then(function(data){
      setBusy(false);
      if (!data.ok) {
        showMsg('err', data.error || 'Ошибка выполнения');
        if (data.output) logBox.textContent = data.output;
        return;
      }
      if (data.status) renderStatus(data.status);
      if (data.output) logBox.textContent = data.output;
      if (done) done(data);
    }).catch(function(err){
      setBusy(false);
      showMsg('err', String(err));
    });
  }

  document.getElementById('checkBtn').onclick = function(){
    logBox.textContent = 'Подключение к ТВ...';
    callApi('/api/status', {}, function(d){
      showMsg('ok', 'Подключение по SSH успешно. ' + (d.status.uname || ''));
    });
  };

  document.getElementById('installBtn').onclick = function(){
    logBox.textContent = 'Выполняется установка на ТВ...';
    callApi('/api/install', {
      copyDaemon: document.getElementById('copyDaemon').checked,
      setupAutostart: document.getElementById('setupAutostart').checked,
      startDaemon: document.getElementById('startDaemon').checked,
      installIpk: document.getElementById('installIpk').checked
    }, function(){
      showMsg('ok', 'Установка завершена успешно.');
    });
  };

  document.getElementById('restartBtn').onclick = function(){
    logBox.textContent = 'Перезапуск демона...';
    callApi('/api/control', { action: 'restart' }, function(){
      showMsg('ok', 'Демон перезапущен.');
    });
  };

  document.getElementById('stopBtn').onclick = function(){
    logBox.textContent = 'Остановка демона...';
    callApi('/api/control', { action: 'stop' }, function(){
      showMsg('ok', 'Демон остановлен.');
    });
  };
})();
</script>
</body>
</html>`;
}

function formatStatusSummary(st) {
    return [
        'Система: ' + (st.uname || 'неизвестно'),
        'Uptime ТВ: ' + st.uptimeSec + ' с',
        'webosbrew: ' + (st.webosbrew ? 'да' : 'нет'),
        'Файлы демона: ' + (st.daemonFiles ? 'установлены' : 'отсутствуют'),
        'Демон (:9988): ' + (st.ping ? ('v' + st.ping.version + ', PID ' + st.ping.pid) : 'не запущен'),
        'Веб-логи (:9989): ' + (st.logPing ? 'доступны' : 'недоступны'),
        'Автозапуск (70-cleanerdaemon): ' + (st.runPartsOk ? ('активен -> ' + st.autostartLink) : 'не настроен'),
        'Приложение (.ipk): ' + (st.appInstalled ? 'установлено' : 'не установлено')
    ].join('\n');
}

function handleRequest(req, res) {
    const u = new URL(req.url, 'http://127.0.0.1');
    if (req.method === 'GET' && u.pathname === '/') {
        const ipk = findIpkFile();
        const html = renderHtml({
            token: SESSION_TOKEN,
            preset: discoverPresetTv(),
            keys: discoverSshKeys(),
            ipkName: ipk ? path.basename(ipk) : ''
        });
        const buf = Buffer.from(html, 'utf8');
        res.writeHead(200, {
            'Content-Type': 'text/html; charset=utf-8',
            'Content-Length': buf.length,
            'Cache-Control': 'no-store'
        });
        return res.end(buf);
    }

    if (req.method === 'POST' && u.pathname.indexOf('/api/') === 0) {
        if (req.headers['x-setup-token'] !== SESSION_TOKEN) {
            return sendJson(res, 403, { ok: false, error: 'Недействительный токен сессии.' });
        }
        return readJsonBody(req, function (err, body) {
            if (err) {
                return sendJson(res, 400, { ok: false, error: err.message });
            }
            let conn;
            try {
                conn = validateConnParams(body);
            } catch (e) {
                return sendJson(res, 400, { ok: false, error: e.message });
            }

            if (u.pathname === '/api/status') {
                return runSshScript(conn, buildStatusScript(), 20000, function (e, out) {
                    if (e) {
                        return sendJson(res, 200, { ok: false, error: e.message, output: e.message });
                    }
                    const st = parseStatusOutput(out);
                    sendJson(res, 200, { ok: true, status: st, output: formatStatusSummary(st) });
                });
            }

            if (u.pathname === '/api/install') {
                let script;
                try {
                    script = buildInstallScript({
                        copyDaemon: body.copyDaemon !== false,
                        setupAutostart: body.setupAutostart !== false,
                        startDaemon: body.startDaemon !== false,
                        installIpk: !!body.installIpk
                    });
                } catch (e) {
                    return sendJson(res, 400, { ok: false, error: e.message });
                }
                return runSshScript(conn, script + '\n' + buildStatusScript(), 90000, function (e, out, errOut) {
                    if (e) {
                        return sendJson(res, 200, {
                            ok: false,
                            error: e.message,
                            output: (out + (errOut ? '\n' + errOut : '')).trim()
                        });
                    }
                    const cleanOut = out.split('STATUS_BEGIN')[0].trim();
                    sendJson(res, 200, {
                        ok: true,
                        status: parseStatusOutput(out),
                        output: cleanOut || 'Готово.'
                    });
                });
            }

            if (u.pathname === '/api/control') {
                const action = body.action === 'stop' ? 'stop' : 'restart';
                const cmd = action === 'stop'
                    ? '/var/lib/webosbrew/cleaner/stop.sh && echo "Демон остановлен."'
                    : '/var/lib/webosbrew/cleaner/stop.sh || true; /var/lib/webosbrew/cleaner/start.sh && sleep 2 && echo "Демон перезапущен."';
                return runSshScript(conn, cmd + '\n' + buildStatusScript(), 30000, function (e, out, errOut) {
                    if (e) {
                        return sendJson(res, 200, {
                            ok: false,
                            error: e.message,
                            output: (out + (errOut ? '\n' + errOut : '')).trim()
                        });
                    }
                    const cleanOut = out.split('STATUS_BEGIN')[0].trim();
                    sendJson(res, 200, { ok: true, status: parseStatusOutput(out), output: cleanOut });
                });
            }

            return sendJson(res, 404, { ok: false, error: 'Unknown API endpoint' });
        });
    }

    sendJson(res, 404, { ok: false, error: 'Not found' });
}

function openBrowser(targetUrl) {
    if (NO_OPEN) {
        return;
    }
    try {
        if (process.platform === 'win32') {
            cp.spawn('cmd', ['/c', 'start', '', targetUrl], { detached: true, stdio: 'ignore' }).unref();
        } else if (process.platform === 'darwin') {
            cp.spawn('open', [targetUrl], { detached: true, stdio: 'ignore' }).unref();
        } else {
            cp.spawn('xdg-open', [targetUrl], { detached: true, stdio: 'ignore' }).unref();
        }
    } catch (e) {}
}

function startServer(port) {
    const server = http.createServer(handleRequest);
    server.on('error', function (err) {
        if (err && err.code === 'EADDRINUSE' && port !== 0) {
            return startServer(0);
        }
        console.error('Ошибка запуска веб-сервера:', err.message);
        process.exit(1);
    });
    server.listen(port, '127.0.0.1', function () {
        const addr = server.address();
        const targetUrl = 'http://127.0.0.1:' + addr.port + '/';
        console.log('Веб-установщик демона запущен: ' + targetUrl);
        console.log('Для остановки нажмите Ctrl+C.');
        openBrowser(targetUrl);
    });
}

startServer(DEFAULT_PORT);
