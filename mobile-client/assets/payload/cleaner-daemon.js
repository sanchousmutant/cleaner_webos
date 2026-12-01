#!/usr/bin/env node
'use strict';

var http = require('http');
var url = require('url');
var fs = require('fs');
var path = require('path');
var cp = require('child_process');

var VERSION = '1.2.2';
var HOST = '127.0.0.1';
var PORT = 9988;
var LOG_HOST = '0.0.0.0';
var LOG_PORT = 9989;
var LUNA = '/usr/bin/luna-send';
var LOG = '/tmp/cleaner-daemon.log';
var PIDFILE = '/tmp/cleaner-daemon.pid';
var LAST_RESULT = '/var/lib/webosbrew/cleaner/last-result.json';
var AUTOSTART_FILE = '/var/lib/webosbrew/cleaner/autostart.json';
var DISABLED_INITD = '/var/lib/webosbrew/cleaner/disabled-init.d';
var INITD = '/var/lib/webosbrew/init.d';

var APP_BASES = [
    '/media/developer/apps/usr/palm/applications',
    '/media/cryptofs/apps/usr/palm/applications'
];

var SELF_IDS = {
    'com.sancho.cleaner': 1
};

var KEEP_IDS = {
    'org.webosbrew.hbchannel': 1
};

var TARGETS = [
    {
        id: 'webappmgr_cache',
        title: 'Кэш WebAppManager',
        path: '/var/lib/webappmanager2/cache',
        kind: 'dir',
        risk: 'safe',
        enabled: true,
        desc: 'Кэш web-приложений. Безопасно; приложения могут загружаться чуть дольше.'
    },
    {
        id: 'admanager_cache',
        title: 'Кэш рекламы',
        path: '/mnt/lg/cmn_data/admanager/cache',
        kind: 'dir',
        risk: 'safe',
        enabled: true,
        desc: 'Кэш рекламных баннеров. Безопасно.'
    },
    {
        id: 'tmp_files',
        title: 'Временные файлы и логи',
        path: '/tmp',
        kind: 'tmp',
        risk: 'safe',
        enabled: true,
        desc: 'Логи и временные файлы в /tmp. Безопасно.'
    },
    {
        id: 'old_ipk',
        title: 'Старые установочные пакеты',
        path: '/media/developer/temp',
        kind: 'ipk',
        risk: 'safe',
        enabled: true,
        desc: 'Файлы .ipk, оставшиеся после установки. Безопасно.'
    }
];

var SERVICE_DEFS = [
    {
        id: 'second-screen-gateway',
        title: 'Второй экран (LG TV Plus)',
        match: ['second-screen-gateway', 'second-screen-g'],
        upstart: true,
        risk: 'warning',
        desc: 'Трансляция экрана и управление со смартфона.'
    },
    {
        id: 'com.webos.service.dial',
        title: 'Трансляция DIAL (YouTube Cast)',
        match: ['com.webos.service.dial'],
        risk: 'safe',
        desc: 'Приём YouTube и обнаружение ТВ со смартфона.'
    },
    {
        id: 'com.webos.service.membership',
        title: 'Аккаунт LG (Membership)',
        match: ['com.webos.service.membership'],
        risk: 'safe',
        desc: 'Служба учётной записи LG.'
    },
    {
        id: 'sdx',
        title: 'Магазин LG (SDX)',
        match: ['sdx'],
        risk: 'warning',
        desc: 'Фоновая служба LG Content Store и обновлений.'
    },
    {
        id: 'cbox',
        title: 'Contents Box (cbox)',
        match: ['cbox'],
        upstart: true,
        risk: 'safe',
        desc: 'Индексация медиаконтента и поиска.'
    },
    {
        id: 'ajservice',
        title: 'AllJoyn сервис',
        match: ['ajservice'],
        risk: 'safe',
        desc: 'Служба умного дома AllJoyn.'
    },
    {
        id: 'alljoyn',
        title: 'AllJoyn демон',
        match: ['alljoyn'],
        risk: 'safe',
        desc: 'Обмен с устройствами умного дома.'
    },
    {
        id: 'dmr',
        title: 'DLNA рендерер',
        match: ['dmr'],
        upstart: true,
        risk: 'safe',
        desc: 'Приём медиа с других устройств.'
    },
    {
        id: 'upnpd',
        title: 'DLNA/UPnP сервер',
        match: ['upnpd'],
        risk: 'safe',
        desc: 'Доступ к медиафайлам по сети.'
    },
    {
        id: 'pushmanager',
        title: 'Push-уведомления LG',
        match: ['pushmanager'],
        upstart: true,
        risk: 'safe',
        desc: 'Уведомления от сервисов LG.'
    },
    {
        id: 'nlp',
        title: 'Голосовые функции',
        match: ['nlp'],
        upstart: true,
        risk: 'safe',
        desc: 'Обработка голосовых команд.'
    },
    {
        id: 'iepg',
        title: 'Телегид (EPG)',
        match: ['iepg'],
        risk: 'warning',
        desc: 'Обновление программы передач.'
    },
    {
        id: 'rdxd',
        title: 'Телеметрия LG (rdxd)',
        match: ['rdxd'],
        upstart: true,
        risk: 'safe',
        desc: 'Сбор диагностических отчётов LG.'
    },
    {
        id: 'uploadd',
        title: 'Отправка логов (uploadd)',
        match: ['uploadd'],
        risk: 'safe',
        desc: 'Фоновая выгрузка диагностических логов.'
    },
    {
        id: 'admanager',
        title: 'Рекламный сервис (AdManager)',
        match: ['admanager'],
        risk: 'safe',
        desc: 'Загрузка рекламных баннеров LG.'
    },
    {
        id: 'btmngr',
        title: 'Bluetooth',
        match: ['btmngr', 'bsa_server'],
        upstart: true,
        risk: 'danger',
        desc: 'Bluetooth-пульт (Magic Remote), наушники, геймпад.'
    }
];

var scanCache = null;
var cleaning = false;

function log(message) {
    var line = new Date().toISOString() + ' ' + message + '\n';
    try {
        fs.appendFileSync(LOG, line);
    } catch (e) {}
}

function truncateLog() {
    try {
        var st = fs.statSync(LOG);
        if (st.size > 512 * 1024) {
            fs.unlinkSync(LOG);
        }
    } catch (e) {}
}

function ensureDirs() {
    try {
        fs.mkdirSync('/var/lib/webosbrew/cleaner');
    } catch (e) {}
}

function normPath(p) {
    return String(p || '').replace(/\/+$/, '');
}

function exec(cmd, args, opts, cb) {
    if (typeof opts === 'function') {
        cb = opts;
        opts = {};
    }
    opts = opts || {};
    opts.timeout = opts.timeout || 20000;
    opts.maxBuffer = opts.maxBuffer || 8 * 1024 * 1024;
    opts.encoding = 'utf8';
    cp.execFile(cmd, args, opts, function (err, stdout, stderr) {
        cb(err, String(stdout || ''), String(stderr || ''));
    });
}

function sh(cmd, cb) {
    exec('/bin/sh', ['-c', cmd], { timeout: 30000 }, cb);
}

function lastJsonLine(text) {
    var lines = String(text || '').split(/\r?\n/);
    for (var i = lines.length - 1; i >= 0; i--) {
        var s = lines[i].trim();
        if (!s) {
            continue;
        }
        try {
            return JSON.parse(s);
        } catch (e) {}
    }
    return null;
}

function luna(uri, params, cb) {
    var args = ['-n', '1', uri, JSON.stringify(params || {})];
    exec(LUNA, args, { timeout: 15000, maxBuffer: 16 * 1024 * 1024 }, function (err, stdout, stderr) {
        if (err) {
            return cb(new Error('luna ' + uri + ': ' + (err.message || err) + ' ' + stderr));
        }
        var obj = lastJsonLine(stdout);
        if (!obj) {
            return cb(new Error('luna empty: ' + uri));
        }
        cb(null, obj);
    });
}

function listApps(cb) {
    luna('luna://com.webos.applicationManager/listApps', {}, function (err, res) {
        if (err) {
            return cb(err);
        }
        if (!res || !res.apps) {
            return cb(new Error('listApps: no apps'));
        }
        cb(null, res.apps);
    });
}

function getRunning(cb) {
    luna('luna://com.webos.applicationManager/dev/running', {}, function (err, res) {
        if (err) {
            return cb(null, []);
        }
        cb(null, (res && res.running) || []);
    });
}

function closeApp(id, cb) {
    luna('luna://com.webos.applicationManager/dev/closeByAppId', { id: id }, function (err, res) {
        if (!err && res && res.returnValue !== false) {
            return cb(null, res);
        }
        luna('luna://com.webos.applicationManager/closeByAppId', { id: id }, function (e2, r2) {
            if (e2) {
                return cb(e2);
            }
            if (r2 && r2.returnValue === false) {
                return cb(new Error(r2.errorText || 'closeByAppId failed'));
            }
            cb(null, r2);
        });
    });
}

function removeApp(id, cb) {
    var args = [
        '-n',
        '8',
        'luna://com.webos.appInstallService/dev/remove',
        JSON.stringify({ id: id, subscribe: true })
    ];
    exec(LUNA, args, { timeout: 25000, maxBuffer: 16 * 1024 * 1024 }, function (err, stdout) {
        var text = String(stdout || '');
        log('remove ' + id + ': ' + text.replace(/\s+/g, ' ').slice(0, 400));
        listApps(function (e2, apps) {
            var still = false;
            if (!e2 && apps) {
                for (var i = 0; i < apps.length; i++) {
                    if (apps[i].id === id) {
                        still = true;
                        break;
                    }
                }
            }
            if (e2) {
                if (/removed/i.test(text) && !/FAILED/i.test(text)) {
                    return cb(null, { ok: true, verified: false });
                }
                return cb(new Error('remove failed: ' + (err ? err.message : 'unknown')));
            }
            if (still) {
                return cb(new Error('app still installed: ' + id));
            }
            cb(null, { ok: true, verified: true });
        });
    });
}

function readMeminfo() {
    var info = {};
    try {
        var text = fs.readFileSync('/proc/meminfo', 'utf8');
        text.split('\n').forEach(function (line) {
            var m = line.match(/^(\w+):\s+(\d+)/);
            if (m) {
                info[m[1]] = parseInt(m[2], 10);
            }
        });
    } catch (e) {}
    var total = info.MemTotal || 0;
    var free = info.MemFree || 0;
    var buffers = info.Buffers || 0;
    var cached = info.Cached || 0;
    var swapTotal = info.SwapTotal || 0;
    var swapFree = info.SwapFree || 0;
    var available = info.MemAvailable ? info.MemAvailable : free + buffers + cached;
    var used = total - available;
    if (used < 0) {
        used = 0;
    }
    return {
        totalKB: total,
        freeKB: free,
        buffersKB: buffers,
        cachedKB: cached,
        availableKB: available,
        usedKB: used,
        usedPct: total ? Math.round((used * 100) / total) : 0,
        swapTotalKB: swapTotal,
        swapFreeKB: swapFree,
        swapUsedKB: swapTotal - swapFree
    };
}

function readLoad() {
    try {
        var parts = fs.readFileSync('/proc/loadavg', 'utf8').trim().split(/\s+/);
        return [
            parseFloat(parts[0]) || 0,
            parseFloat(parts[1]) || 0,
            parseFloat(parts[2]) || 0
        ];
    } catch (e) {
        return [0, 0, 0];
    }
}

function readUptime() {
    try {
        return Math.round(parseFloat(fs.readFileSync('/proc/uptime', 'utf8').split(/\s+/)[0]));
    } catch (e) {
        return 0;
    }
}

function getProcesses(cb) {
    exec('/bin/ps', ['-o', 'pid,rss,args'], { timeout: 10000 }, function (err, stdout) {
        var list = [];
        var lines = String(stdout || '').split(/\r?\n/);
        for (var i = 1; i < lines.length; i++) {
            var m = lines[i].match(/^\s*(\d+)\s+(\d+)\s+(.*)$/);
            if (!m) {
                continue;
            }
            var pid = parseInt(m[1], 10);
            var rss = parseInt(m[2], 10);
            var args = m[3];
            if (!pid || rss <= 0) {
                continue;
            }
            if (args.charAt(0) === '[') {
                continue;
            }
            var exePath = args.split(/\s+/)[0];
            var base = exePath.substring(exePath.lastIndexOf('/') + 1);
            list.push({ pid: pid, rssKB: rss, name: base, exe: exePath, cmd: args });
        }
        list.sort(function (a, b) {
            return b.rssKB - a.rssKB;
        });
        cb(null, list);
    });
}

function getStorage(cb) {
    var specs = [
        { id: 'root', title: 'Прошивка', path: '/' },
        { id: 'var', title: 'Система', path: '/var' },
        { id: 'media', title: 'Приложения', path: '/media' }
    ];
    var result = [];
    var pending = specs.length;
    specs.forEach(function (spec) {
        exec('/bin/df', ['-k', spec.path], { timeout: 10000 }, function (err, stdout) {
            var item = {
                id: spec.id,
                title: spec.title,
                path: spec.path,
                mount: '',
                totalKB: 0,
                usedKB: 0,
                freeKB: 0,
                usedPct: 0
            };
            var lines = String(stdout || '').trim().split(/\r?\n/);
            if (lines.length >= 2) {
                var f = lines[lines.length - 1].split(/\s+/);
                if (f.length >= 6) {
                    item.mount = f[5];
                    item.totalKB = parseInt(f[1], 10) || 0;
                    item.usedKB = parseInt(f[2], 10) || 0;
                    item.freeKB = parseInt(f[3], 10) || 0;
                    item.usedPct = parseInt(String(f[4]).replace('%', ''), 10) || 0;
                }
            }
            result.push(item);
            if (--pending === 0) {
                cb(null, result);
            }
        });
    });
}

function dirSizeKB(p, cb) {
    exec('/usr/bin/du', ['-sk', p], { timeout: 25000 }, function (err, stdout) {
        var m = String(stdout || '').match(/^(\d+)/);
        cb(null, m ? parseInt(m[1], 10) : 0);
    });
}

function rmrfSync(p) {
    var st;
    try {
        st = fs.lstatSync(p);
    } catch (e) {
        return;
    }
    if (st.isDirectory()) {
        var names = [];
        try {
            names = fs.readdirSync(p);
        } catch (e) {
            names = [];
        }
        names.forEach(function (name) {
            rmrfSync(path.join(p, name));
        });
        try {
            fs.rmdirSync(p);
        } catch (e) {
            log('rmdir failed ' + p + ': ' + e.message);
        }
    } else {
        try {
            fs.unlinkSync(p);
        } catch (e) {
            log('unlink failed ' + p + ': ' + e.message);
        }
    }
}

function deleteContents(dir, cb) {
    var names;
    try {
        names = fs.readdirSync(dir);
    } catch (e) {
        if (e.code === 'ENOENT') {
            return cb(null);
        }
        return cb(e);
    }
    names.forEach(function (name) {
        rmrfSync(path.join(dir, name));
    });
    cb(null);
}

function collectTmpFiles() {
    var out = [];
    function addDir(dir) {
        var names;
        try {
            names = fs.readdirSync(dir);
        } catch (e) {
            return;
        }
        names.forEach(function (name) {
            if (!/\.(log|tmp|dmp)$/i.test(name)) {
                return;
            }
            var p = path.join(dir, name);
            if (p === LOG) {
                return;
            }
            try {
                var st = fs.lstatSync(p);
                if (!st.isFile()) {
                    return;
                }
                out.push({ path: p, sizeKB: Math.ceil(st.size / 1024) });
            } catch (e) {}
        });
    }
    addDir('/tmp');
    addDir('/tmp/var/log');
    return out;
}

function collectIpkFiles() {
    var out = [];
    ['/media/developer/temp', '/tmp'].forEach(function (dir) {
        var names;
        try {
            names = fs.readdirSync(dir);
        } catch (e) {
            return;
        }
        names.forEach(function (name) {
            if (!/\.ipk$/i.test(name)) {
                return;
            }
            var p = path.join(dir, name);
            try {
                var st = fs.lstatSync(p);
                if (!st.isFile()) {
                    return;
                }
                out.push({ path: p, sizeKB: Math.ceil(st.size / 1024) });
            } catch (e) {}
        });
    });
    return out;
}

function sumFiles(files) {
    var total = 0;
    (files || []).forEach(function (f) {
        total += f.sizeKB || 0;
    });
    return total;
}

function deleteFiles(files, cb) {
    var freed = 0;
    var errors = [];
    (files || []).forEach(function (f) {
        try {
            fs.unlinkSync(f.path);
            freed += f.sizeKB || 0;
        } catch (e) {
            errors.push(f.path + ': ' + e.message);
        }
    });
    cb(errors, freed);
}

function getDanglingInit() {
    var out = [];
    var names;
    try {
        names = fs.readdirSync(INITD);
    } catch (e) {
        return out;
    }
    names.forEach(function (name) {
        var p = path.join(INITD, name);
        var st;
        try {
            st = fs.lstatSync(p);
        } catch (e) {
            return;
        }
        if (!st.isSymbolicLink()) {
            return;
        }
        var target;
        try {
            target = fs.readlinkSync(p);
        } catch (e) {
            return;
        }
        var abs = target.charAt(0) === '/' ? target : path.join(INITD, target);
        if (!fs.existsSync(abs)) {
            out.push({ name: name, path: p, target: target });
        }
    });
    return out;
}

function getSystemInfo(cb) {
    var info = {
        model: 'LG webOS TV',
        firmware: '',
        webos: '',
        country: '',
        language: ''
    };
    try {
        var version = fs.readFileSync('/etc/version', 'utf8').trim();
        if (version) {
            info.webos = version;
        }
    } catch (e) {}
    luna('luna://com.webos.service.update/getCurrentSWInformation', {}, function (err, res) {
        if (res) {
            info.model = res.model || res.modelName || info.model;
            info.firmware = res.firmware || res.firmwareVersion || info.firmware;
            info.webos = res.product || res.webos || info.webos;
            info.country = res.country || info.country;
            info.language = res.language || info.language;
        }
        luna('luna://com.webos.service.tv.systemproperty/getSystemInfo', {
            keys: ['modelName', 'firmwareVersion', 'sdkVersion']
        }, function (e2, r2) {
            if (r2) {
                if (r2.modelName) {
                    info.model = r2.modelName;
                }
                if (r2.firmwareVersion) {
                    info.firmware = r2.firmwareVersion;
                }
                if (r2.sdkVersion) {
                    info.webos = r2.sdkVersion;
                }
            }
            cb(null, info);
        });
    });
}

function isPreinstalled(app) {
    if (!app || !app.folderPath) {
        return true;
    }
    if (app.folderPath.indexOf('/media/developer/') === 0) {
        return false;
    }
    if (app.folderPath.indexOf('/media/cryptofs/') !== 0) {
        return true;
    }
    var vendor = String(app.vendor || '');
    if (/LG Electronics|^lge$|^LG$/i.test(vendor)) {
        return true;
    }
    try {
        var ai = JSON.parse(fs.readFileSync(path.join(app.folderPath, 'appinfo.json'), 'utf8'));
        if (ai.internalInstallationOnly === true) {
            return true;
        }
        if (/LG Electronics|^lge$|^LG$/i.test(String(ai.vendor || ''))) {
            return true;
        }
    } catch (e) {}
    return false;
}

function isRemovable(app) {
    if (!app || !app.id) {
        return false;
    }
    if (SELF_IDS[app.id] || KEEP_IDS[app.id]) {
        return false;
    }
    if (
        app.id.indexOf('com.webos.') === 0 ||
        app.id.indexOf('com.palm.') === 0 ||
        app.id.indexOf('com.lge.') === 0
    ) {
        return false;
    }
    if (!app.folderPath) {
        return false;
    }
    if (app.folderPath.indexOf('/media/developer/') === 0) {
        return true;
    }
    if (app.folderPath.indexOf('/media/cryptofs/') === 0) {
        return !isPreinstalled(app);
    }
    return false;
}

function kindOf(app) {
    if (!app || !app.folderPath) {
        return 'system';
    }
    if (app.folderPath.indexOf('/media/developer/') === 0) {
        return 'dev';
    }
    if (app.folderPath.indexOf('/media/cryptofs/') === 0) {
        return 'store';
    }
    return 'system';
}

function parsePid(value) {
    var m = String(value || '').match(/(\d+)/);
    return m ? parseInt(m[1], 10) : 0;
}

function buildRemovableApps(apps, running, pidMap, cb) {
    var candidates = [];
    apps.forEach(function (app) {
        if (isRemovable(app)) {
            candidates.push(app);
        }
    });
    var runMap = {};
    running.forEach(function (r) {
        runMap[r.id] = parsePid(r.processid);
    });
    var tasks = candidates.map(function (app) {
        return function (done) {
            if (app.appsize) {
                return done(null, Math.round(app.appsize / 1024));
            }
            dirSizeKB(app.folderPath, done);
        };
    });
    parallel(tasks, function (err, sizes) {
        var out = candidates.map(function (app, i) {
            var pid = runMap[app.id] || 0;
            return {
                id: app.id,
                title: app.title || app.id,
                version: app.version || '',
                vendor: app.vendor || '',
                sizeKB: sizes[i] || 0,
                kind: kindOf(app),
                path: app.folderPath,
                running: !!pid,
                pid: pid,
                rssKB: pidMap[pid] || 0,
                enabled: false
            };
        });
        out.sort(function (a, b) {
            return b.sizeKB - a.sizeKB;
        });
        cb(null, out);
    });
}

function buildRunningList(apps, running, pidMap) {
    var byId = {};
    apps.forEach(function (app) {
        byId[app.id] = app;
    });
    var out = [];
    running.forEach(function (r) {
        var app = byId[r.id];
        if (!app) {
            return;
        }
        if (SELF_IDS[app.id]) {
            return;
        }
        if (app.id.indexOf('com.webos.') === 0 || app.id.indexOf('com.palm.') === 0) {
            return;
        }
        if (!isRemovable(app) && !KEEP_IDS[app.id]) {
            return;
        }
        var pid = parsePid(r.processid);
        out.push({
            id: app.id,
            title: app.title || app.id,
            pid: pid,
            rssKB: pidMap[pid] || 0,
            kind: kindOf(app),
            enabled: false
        });
    });
    out.sort(function (a, b) {
        return b.rssKB - a.rssKB;
    });
    return out;
}

function procMatches(p, token) {
    var name = String(p.name || '').toLowerCase();
    var exe = String(p.exe || p.cmd || '').toLowerCase();
    if (name === token) {
        return true;
    }
    if (name.indexOf(token) === 0) {
        return true;
    }
    if (exe.indexOf('/' + token) >= 0) {
        return true;
    }
    return false;
}

function matchServiceProcs(procs, def) {
    var pids = [];
    var rss = 0;
    (procs || []).forEach(function (p) {
        for (var i = 0; i < def.match.length; i++) {
            if (procMatches(p, def.match[i])) {
                if (pids.indexOf(p.pid) < 0) {
                    pids.push(p.pid);
                    rss += p.rssKB;
                }
                break;
            }
        }
    });
    return { pids: pids, rssKB: rss };
}

function getServices(procs, cb) {
    var out = [];
    SERVICE_DEFS.forEach(function (def) {
        var m = matchServiceProcs(procs, def);
        if (m.pids.length) {
            out.push({
                id: def.id,
                title: def.title,
                desc: def.desc,
                pids: m.pids,
                rssKB: m.rssKB,
                enabled: false,
                risk: def.risk === 'danger' ? 'danger' : 'warning'
            });
        }
    });
    out.sort(function (a, b) {
        return b.rssKB - a.rssKB;
    });
    cb(null, out);
}

function loadAutostartConfig() {
    var cfg = { disabled: [], initd: {} };
    try {
        var raw = JSON.parse(fs.readFileSync(AUTOSTART_FILE, 'utf8'));
        if (raw && Array.isArray(raw.disabled)) {
            cfg.disabled = raw.disabled.slice();
        }
        if (raw && raw.initd && typeof raw.initd === 'object') {
            cfg.initd = raw.initd;
        }
    } catch (e) {}
    return cfg;
}

function saveAutostartConfig(cfg) {
    ensureDirs();
    fs.writeFileSync(AUTOSTART_FILE, JSON.stringify(cfg));
}

function isSelfInitd(name, target) {
    if (name === '70-cleanerdaemon') {
        return true;
    }
    if (target && String(target).indexOf('/var/lib/webosbrew/cleaner') >= 0) {
        return true;
    }
    return false;
}

function resolveInitdMeta(name, target) {
    var title = name;
    var appDir = '';
    if (target) {
        var abs = target.charAt(0) === '/' ? target : path.join(INITD, target);
        var dir = path.dirname(abs);
        try {
            var ai = JSON.parse(fs.readFileSync(path.join(dir, 'appinfo.json'), 'utf8'));
            if (ai && ai.title) {
                title = ai.title;
            }
            appDir = normPath(dir);
        } catch (e) {
            if (dir.indexOf('/applications/') >= 0) {
                appDir = normPath(dir);
            }
        }
    }
    return { title: title, appDir: appDir };
}

function matchInitdProcs(procs, appDir) {
    var pids = [];
    var rss = 0;
    if (!appDir) {
        return { pids: pids, rssKB: rss };
    }
    var prefix = appDir + '/';
    (procs || []).forEach(function (p) {
        var exe = String(p.exe || p.cmd || '');
        if (exe.indexOf(prefix) === 0 || exe === appDir) {
            if (pids.indexOf(p.pid) < 0) {
                pids.push(p.pid);
                rss += p.rssKB;
            }
        }
    });
    return { pids: pids, rssKB: rss };
}

function scanInitdEntries(procs, cfg) {
    var entries = [];
    var seen = {};
    var names = [];
    try {
        names = fs.readdirSync(INITD);
    } catch (e) {}
    names.forEach(function (name) {
        var p = path.join(INITD, name);
        var st;
        try {
            st = fs.lstatSync(p);
        } catch (e) {
            return;
        }
        var target = '';
        if (st.isSymbolicLink()) {
            try {
                target = fs.readlinkSync(p);
            } catch (e) {
                return;
            }
            var abs = target.charAt(0) === '/' ? target : path.join(INITD, target);
            if (!fs.existsSync(abs)) {
                return;
            }
        }
        if (isSelfInitd(name, target)) {
            return;
        }
        seen[name] = true;
        var meta = resolveInitdMeta(name, target);
        var m = matchInitdProcs(procs, meta.appDir);
        entries.push({
            id: 'initd:' + name,
            name: name,
            kind: 'initd',
            title: meta.title,
            desc: 'Скрипт автозапуска (' + name + ')',
            target: target,
            appDir: meta.appDir,
            pids: m.pids,
            rssKB: m.rssKB,
            risk: 'safe'
        });
    });
    Object.keys(cfg.initd || {}).forEach(function (name) {
        if (seen[name]) {
            return;
        }
        var info = cfg.initd[name];
        if (!info || isSelfInitd(name, info.target)) {
            return;
        }
        var meta = resolveInitdMeta(name, info.target || '');
        var m = matchInitdProcs(procs, meta.appDir);
        entries.push({
            id: 'initd:' + name,
            name: name,
            kind: 'initd',
            title: meta.title,
            desc: 'Скрипт автозапуска (' + name + ')',
            target: info.target || '',
            appDir: meta.appDir,
            pids: m.pids,
            rssKB: m.rssKB,
            risk: 'safe'
        });
    });
    return entries;
}

function getAutostart(procs, cb) {
    var cfg = loadAutostartConfig();
    var disabledMap = {};
    (cfg.disabled || []).forEach(function (id) {
        disabledMap[id] = true;
    });
    var out = [];
    scanInitdEntries(procs, cfg).forEach(function (entry) {
        out.push({
            id: entry.id,
            title: entry.title,
            desc: entry.desc,
            kind: 'initd',
            enabled: !disabledMap[entry.id],
            running: entry.pids.length > 0,
            rssKB: entry.rssKB,
            risk: entry.risk
        });
    });
    SERVICE_DEFS.forEach(function (def) {
        var m = matchServiceProcs(procs, def);
        out.push({
            id: def.id,
            title: def.title,
            desc: def.desc,
            kind: 'service',
            enabled: !disabledMap[def.id],
            running: m.pids.length > 0,
            rssKB: m.rssKB,
            risk: def.risk || 'warning'
        });
    });
    out.sort(function (a, b) {
        if (a.running !== b.running) {
            return a.running ? -1 : 1;
        }
        if (b.rssKB !== a.rssKB) {
            return b.rssKB - a.rssKB;
        }
        if (a.enabled !== b.enabled) {
            return a.enabled ? 1 : -1;
        }
        return a.title < b.title ? -1 : (a.title > b.title ? 1 : 0);
    });
    cb(null, out);
}

function getTargets(cb) {
    var defs = TARGETS.slice();
    var dangling = getDanglingInit();
    if (dangling.length) {
        defs.push({
            id: 'dangling_init',
            title: 'Битые автозапуски',
            path: INITD,
            kind: 'dangling',
            risk: 'safe',
            enabled: true,
            desc: 'Ссылки на удалённые приложения. Безопасно.'
        });
    }
    var tasks = defs.map(function (def) {
        return function (done) {
            if (def.kind === 'tmp') {
                var files = collectTmpFiles();
                return done(null, {
                    id: def.id,
                    title: def.title,
                    desc: def.desc,
                    kind: def.kind,
                    path: def.path,
                    risk: def.risk,
                    enabled: def.enabled,
                    sizeKB: sumFiles(files),
                    count: files.length
                });
            }
            if (def.kind === 'ipk') {
                var ipks = collectIpkFiles();
                return done(null, {
                    id: def.id,
                    title: def.title,
                    desc: def.desc,
                    kind: def.kind,
                    path: def.path,
                    risk: def.risk,
                    enabled: def.enabled,
                    sizeKB: sumFiles(ipks),
                    count: ipks.length
                });
            }
            if (def.kind === 'dangling') {
                return done(null, {
                    id: def.id,
                    title: def.title,
                    desc: def.desc,
                    kind: def.kind,
                    path: def.path,
                    risk: def.risk,
                    enabled: def.enabled,
                    sizeKB: 0,
                    count: dangling.length
                });
            }
            dirSizeKB(def.path, function (e, size) {
                done(null, {
                    id: def.id,
                    title: def.title,
                    desc: def.desc,
                    kind: def.kind,
                    path: def.path,
                    risk: def.risk,
                    enabled: def.enabled,
                    sizeKB: size
                });
            });
        };
    });
    parallel(tasks, function (err, items) {
        cb(null, items);
    });
}

function getOrphans(apps, runningIds, cb) {
    var active = {};
    apps.forEach(function (app) {
        active[app.id] = normPath(app.folderPath);
    });
    var dirs = [];
    APP_BASES.forEach(function (base) {
        var names;
        try {
            names = fs.readdirSync(base);
        } catch (e) {
            return;
        }
        names.forEach(function (name) {
            var p = path.join(base, name);
            try {
                var st = fs.lstatSync(p);
                if (!st.isDirectory()) {
                    return;
                }
            } catch (e) {
                return;
            }
            dirs.push({ id: name, path: p });
        });
    });
    var tasks = dirs.map(function (d) {
        return function (done) {
            var info = null;
            try {
                info = JSON.parse(fs.readFileSync(path.join(d.path, 'appinfo.json'), 'utf8'));
            } catch (e) {}
            dirSizeKB(d.path, function (e, size) {
                var activePath = active[d.id] || (info && active[info.id]);
                var isActive = activePath && activePath === normPath(d.path);
                if (isActive) {
                    return done(null, null);
                }
                var kind;
                var enabled;
                var risk;
                var title = info && info.title ? info.title : d.id;
                var desc;
                if (!info) {
                    if (active[d.id]) {
                        kind = 'shadowed';
                        enabled = false;
                        risk = 'warning';
                        desc = 'Неактивная копия приложения (активна другая версия).';
                    } else {
                        kind = 'leftover';
                        enabled = true;
                        risk = 'safe';
                        desc = 'Остатки приложения (нет appinfo.json).';
                    }
                } else {
                    var vendor = String(info.vendor || '');
                    var pre =
                        info.internalInstallationOnly === true ||
                        /LG Electronics|^lge$|^LG$/i.test(vendor) ||
                        String(info.type || '') === 'stub';
                    if (active[d.id] || active[info.id]) {
                        kind = 'shadowed';
                        enabled = false;
                        risk = 'warning';
                        desc = 'Неактивная копия приложения (активна другая версия).';
                    } else if (pre) {
                        kind = 'preinstalled';
                        enabled = false;
                        risk = 'warning';
                        desc = 'Скрытое предустановленное приложение.';
                    } else {
                        kind = 'leftover';
                        enabled = true;
                        risk = 'safe';
                        desc = 'Приложение не зарегистрировано. Остатки.';
                    }
                }
                if (runningIds[d.id] || (info && runningIds[info.id])) {
                    enabled = false;
                    risk = 'warning';
                    desc = 'Приложение запущено. ' + desc;
                }
                done(null, {
                    id: d.id,
                    title: title,
                    path: d.path,
                    sizeKB: size,
                    kind: kind,
                    enabled: enabled,
                    risk: risk,
                    desc: desc
                });
            });
        };
    });
    parallel(tasks, function (err, items) {
        items = (items || []).filter(function (x) {
            return !!x;
        });
        items.sort(function (a, b) {
            if (a.enabled !== b.enabled) {
                return a.enabled ? -1 : 1;
            }
            return b.sizeKB - a.sizeKB;
        });
        cb(null, items);
    });
}

function parallel(tasks, cb) {
    var results = new Array(tasks.length);
    var pending = tasks.length;
    var done = false;
    if (!pending) {
        return cb(null, results);
    }
    tasks.forEach(function (fn, i) {
        fn(function (err, res) {
            if (done) {
                return;
            }
            results[i] = res;
            if (--pending === 0) {
                done = true;
                cb(null, results);
            }
        });
    });
}

function series(tasks, cb) {
    var i = 0;
    function next(err) {
        if (err) {
            return cb(err);
        }
        if (i >= tasks.length) {
            return cb(null);
        }
        var fn = tasks[i++];
        try {
            fn(next);
        } catch (e) {
            next(e);
        }
    }
    next();
}

function scan(cb) {
    var now = Date.now();
    if (scanCache && now - scanCache.ts < 5000) {
        return cb(null, scanCache.data);
    }
    listApps(function (err, apps) {
        apps = apps || [];
        getRunning(function (e1, running) {
            running = running || [];
            getProcesses(function (e2, procs) {
                procs = procs || [];
                var pidMap = {};
                procs.forEach(function (p) {
                    pidMap[p.pid] = p.rssKB;
                });
                var runningIds = {};
                running.forEach(function (r) {
                    runningIds[r.id] = true;
                });
                var mem = readMeminfo();
                var load = readLoad();
                var uptime = readUptime();
                var runningList = buildRunningList(apps, running, pidMap);
                parallel(
                    [
                        function (done) {
                            getStorage(done);
                        },
                        function (done) {
                            getSystemInfo(done);
                        },
                        function (done) {
                            getTargets(done);
                        },
                        function (done) {
                            getOrphans(apps, runningIds, done);
                        },
                        function (done) {
                            getServices(procs, done);
                        },
                        function (done) {
                            buildRemovableApps(apps, running, pidMap, done);
                        },
                        function (done) {
                            getAutostart(procs, done);
                        }
                    ],
                    function (e3, results) {
                        var data = {
                            ok: true,
                            ts: Date.now(),
                            version: VERSION,
                            system: results[1] || {},
                            memory: mem,
                            load: load,
                            uptimeSec: uptime,
                            storage: results[0] || [],
                            targets: results[2] || [],
                            orphans: results[3] || [],
                            services: results[4] || [],
                            apps: results[5] || [],
                            autostart: results[6] || [],
                            running: runningList,
                            extras: { processCount: procs.length }
                        };
                        scanCache = { ts: Date.now(), data: data };
                        cb(null, data);
                    }
                );
            });
        });
    });
}

function isAllowedOrphanPath(p) {
    var n = normPath(p);
    if (!n) {
        return false;
    }
    if (n === '/media/developer/apps/usr/palm/applications/com.sancho.cleaner') {
        return false;
    }
    for (var i = 0; i < APP_BASES.length; i++) {
        var base = APP_BASES[i] + '/';
        if (n.indexOf(base) === 0) {
            var rest = n.substring(base.length);
            if (rest && rest.indexOf('/') === -1) {
                return true;
            }
        }
    }
    return false;
}

function removeAppInitLinks(appPath) {
    var base = normPath(appPath);
    var names;
    try {
        names = fs.readdirSync(INITD);
    } catch (e) {
        return;
    }
    names.forEach(function (name) {
        var p = path.join(INITD, name);
        var st;
        try {
            st = fs.lstatSync(p);
        } catch (e) {
            return;
        }
        if (!st.isSymbolicLink()) {
            return;
        }
        var target;
        try {
            target = fs.readlinkSync(p);
        } catch (e) {
            return;
        }
        var abs = target.charAt(0) === '/' ? target : path.join(INITD, target);
        abs = normPath(abs);
        if (abs === base || abs.indexOf(base + '/') === 0) {
            try {
                fs.unlinkSync(p);
                log('removed init link ' + p + ' -> ' + target);
            } catch (e) {
                log('remove init link failed ' + p + ': ' + e.message);
            }
        }
    });
}

function alivePids(pids) {
    var alive = [];
    (pids || []).forEach(function (pid) {
        try {
            process.kill(pid, 0);
            alive.push(pid);
        } catch (e) {}
    });
    return alive;
}

function killPids(pids, cb) {
    (pids || []).forEach(function (pid) {
        try {
            process.kill(pid, 'SIGTERM');
        } catch (e) {}
    });
    setTimeout(function () {
        var alive = alivePids(pids);
        if (!alive.length) {
            return cb(null, []);
        }
        alive.forEach(function (pid) {
            try {
                process.kill(pid, 'SIGKILL');
            } catch (e) {}
        });
        setTimeout(function () {
            cb(null, alivePids(pids));
        }, 1000);
    }, 2000);
}

function stopService(id, pids, cb) {
    exec('/sbin/initctl', ['stop', id], { timeout: 5000 }, function (err) {
        if (!err) {
            log('initctl stop ' + id + ': ok');
        }
        setTimeout(function () {
            var alive = alivePids(pids);
            if (!alive.length) {
                return cb(null, []);
            }
            killPids(alive, cb);
        }, err ? 0 : 400);
    });
}

function formatKB(kb) {
    kb = Number(kb) || 0;
    if (kb >= 1024 * 1024) {
        return (kb / (1024 * 1024)).toFixed(1).replace('.', ',') + ' ГБ';
    }
    if (kb >= 1024) {
        return Math.round(kb / 1024) + ' МБ';
    }
    return Math.round(kb) + ' КБ';
}

function saveLastResult(result) {
    try {
        fs.writeFileSync(LAST_RESULT, JSON.stringify(result));
    } catch (e) {
        log('save last result failed: ' + e.message);
    }
}

function clean(req, cb) {
    scanCache = null;
    scan(function (err, data) {
        if (err) {
            return cb(err);
        }
        var startedAt = Date.now();
        var beforeMem = data.memory;
        var beforeStorage = data.storage;
        var results = [];
        var errors = [];
        var removedApps = [];
        var closedApps = [];
        var stoppedServices = [];
        var flashFreedKB = 0;
        var ramFreedKB = 0;
        var targetMap = {};
        var orphanMap = {};
        var appMap = {};
        var runningMap = {};
        var serviceMap = {};
        data.targets.forEach(function (t) {
            targetMap[t.id] = t;
        });
        data.orphans.forEach(function (o) {
            orphanMap[o.id] = o;
        });
        data.apps.forEach(function (a) {
            appMap[a.id] = a;
        });
        data.running.forEach(function (r) {
            runningMap[r.id] = r;
        });
        data.services.forEach(function (s) {
            serviceMap[s.id] = s;
        });
        function addResult(type, id, title, ok, freedKB, message) {
            results.push({
                type: type,
                id: id,
                title: title,
                ok: !!ok,
                freedKB: freedKB || 0,
                message: message || ''
            });
        }
        function closeTask(id) {
            return function (next) {
                var r = runningMap[id];
                if (!r) {
                    errors.push('Приложение не запущено: ' + id);
                    return next();
                }
                var rss = r.rssKB || 0;
                closeApp(id, function (e) {
                    if (e) {
                        errors.push('Не удалось закрыть ' + r.title + ': ' + e.message);
                        return next();
                    }
                    setTimeout(function () {
                        getRunning(function (e2, list) {
                            var still = false;
                            (list || []).forEach(function (x) {
                                if (x.id === id) {
                                    still = true;
                                }
                            });
                            if (still) {
                                addResult('close', id, r.title, false, 0, 'Приложение всё ещё запущено');
                            } else {
                                ramFreedKB += rss;
                                closedApps.push(id);
                                addResult('close', id, r.title, true, 0, 'Закрыто');
                            }
                            next();
                        });
                    }, 1200);
                });
            };
        }
        function targetTask(id) {
            return function (next) {
                var t = targetMap[id];
                if (!t) {
                    errors.push('Неизвестная цель: ' + id);
                    return next();
                }
                if (t.kind === 'dir') {
                    dirSizeKB(t.path, function (e, before) {
                        deleteContents(t.path, function (e2) {
                            dirSizeKB(t.path, function (e3, after) {
                                var freed = Math.max(0, before - after);
                                if (e2) {
                                    errors.push('Не удалось очистить ' + t.title + ': ' + e2.message);
                                    addResult('target', id, t.title, false, freed, e2.message);
                                } else {
                                    flashFreedKB += freed;
                                    addResult('target', id, t.title, true, freed, 'Очищено');
                                }
                                next();
                            });
                        });
                    });
                } else if (t.kind === 'tmp') {
                    var tmpFiles = collectTmpFiles();
                    deleteFiles(tmpFiles, function (errs, freed) {
                        flashFreedKB += freed;
                        if (errs.length) {
                            errors.push('Не удалось удалить часть временных файлов: ' + errs.join('; '));
                            addResult('target', id, t.title, false, freed, 'Удалено частично');
                        } else {
                            addResult('target', id, t.title, true, freed, 'Удалено файлов: ' + tmpFiles.length);
                        }
                        next();
                    });
                } else if (t.kind === 'ipk') {
                    var ipkFiles = collectIpkFiles();
                    deleteFiles(ipkFiles, function (errs, freed) {
                        flashFreedKB += freed;
                        if (errs.length) {
                            errors.push('Не удалось удалить часть пакетов: ' + errs.join('; '));
                            addResult('target', id, t.title, false, freed, 'Удалено частично');
                        } else {
                            addResult('target', id, t.title, true, freed, 'Удалено пакетов: ' + ipkFiles.length);
                        }
                        next();
                    });
                } else if (t.kind === 'dangling') {
                    var items = getDanglingInit();
                    var removed = 0;
                    items.forEach(function (item) {
                        try {
                            fs.unlinkSync(item.path);
                            removed++;
                        } catch (e) {
                            errors.push('Не удалось удалить ' + item.path + ': ' + e.message);
                        }
                    });
                    addResult('target', id, t.title, removed === items.length, 0, 'Удалено ссылок: ' + removed);
                    next();
                } else {
                    next();
                }
            };
        }
        function orphanTask(id) {
            return function (next) {
                var o = orphanMap[id];
                if (!o) {
                    errors.push('Остатки не найдены: ' + id);
                    return next();
                }
                if (!isAllowedOrphanPath(o.path)) {
                    errors.push('Недопустимый путь: ' + o.path);
                    return next();
                }
                dirSizeKB(o.path, function (e, before) {
                    rmrfSync(o.path);
                    if (fs.existsSync(o.path)) {
                        addResult('orphan', id, o.title, false, 0, 'Не удалось удалить');
                        errors.push('Не удалось удалить ' + o.title);
                        return next();
                    }
                    flashFreedKB += before;
                    addResult('orphan', id, o.title, true, before, 'Удалено');
                    next();
                });
            };
        }
        function removeAppTask(id) {
            return function (next) {
                var a = appMap[id];
                if (!a) {
                    errors.push('Приложение не найдено: ' + id);
                    return next();
                }
                var doRemove = function () {
                    dirSizeKB(a.path, function (e, before) {
                        removeApp(id, function (err) {
                            setTimeout(function () {
                                dirSizeKB(a.path, function (e2, after) {
                                    var gone = !fs.existsSync(a.path);
                                    var freed = gone ? before : Math.max(0, before - after);
                                    listApps(function (e3, apps) {
                                        var still = false;
                                        (apps || []).forEach(function (x) {
                                            if (x.id === id) {
                                                still = true;
                                            }
                                        });
                                        if (still) {
                                            errors.push('Не удалось удалить приложение ' + a.title + ': ' + (err ? err.message : 'всё ещё установлено'));
                                            addResult('remove', id, a.title, false, 0, 'Приложение всё ещё установлено');
                                        } else {
                                            flashFreedKB += freed;
                                            removedApps.push(id);
                                            addResult('remove', id, a.title, true, freed, 'Удалено');
                                            removeAppInitLinks(a.path);
                                        }
                                        next();
                                    });
                                });
                            }, 800);
                        });
                    });
                };
                if (a.running) {
                    ramFreedKB += a.rssKB || 0;
                    closeApp(id, function () {
                        setTimeout(doRemove, 1200);
                    });
                } else {
                    doRemove();
                }
            };
        }
        function serviceResult(id, title, pids, rss, next) {
            stopService(id, pids, function (e, still) {
                if (still && still.length) {
                    addResult('service', id, title, false, 0, 'Не удалось остановить');
                    errors.push('Не удалось остановить службу ' + title);
                } else {
                    ramFreedKB += rss;
                    stoppedServices.push(id);
                    addResult('service', id, title, true, 0, 'Остановлено');
                }
                next();
            });
        }
        function serviceTask(id) {
            return function (next) {
                var s = serviceMap[id];
                if (s) {
                    return serviceResult(id, s.title, s.pids, s.rssKB || 0, next);
                }
                var def = null;
                SERVICE_DEFS.forEach(function (d) {
                    if (d.id === id) {
                        def = d;
                    }
                });
                if (!def) {
                    errors.push('Неизвестная служба: ' + id);
                    return next();
                }
                getProcesses(function (e, procs) {
                    var m = matchServiceProcs(procs || [], def);
                    if (!m.pids.length) {
                        addResult('service', id, def.title, true, 0, 'Уже остановлено');
                        return next();
                    }
                    serviceResult(id, def.title, m.pids, m.rssKB, next);
                });
            };
        }
        function dropCachesTask(next) {
            var m1 = readMeminfo();
            sh('sync; echo 3 > /proc/sys/vm/drop_caches', function (e) {
                var m2 = readMeminfo();
                var freed = Math.max(0, m2.availableKB - m1.availableKB);
                if (e) {
                    errors.push('Не удалось очистить кэш ОЗУ: ' + (e.message || e));
                    addResult('action', 'drop_caches', 'Кэш ОЗУ', false, 0, 'Ошибка');
                } else {
                    ramFreedKB += freed;
                    addResult('action', 'drop_caches', 'Кэш ОЗУ', true, 0, 'Очищено');
                }
                next();
            });
        }
        var tasks = [];
        (req.closeApps || []).forEach(function (id) {
            tasks.push(closeTask(id));
        });
        (req.targets || []).forEach(function (id) {
            tasks.push(targetTask(id));
        });
        (req.orphans || []).forEach(function (id) {
            tasks.push(orphanTask(id));
        });
        (req.removeApps || []).forEach(function (id) {
            tasks.push(removeAppTask(id));
        });
        (req.services || []).forEach(function (id) {
            tasks.push(serviceTask(id));
        });
        if (req.dropCaches) {
            tasks.push(dropCachesTask);
        }
        series(tasks, function (e) {
            if (e) {
                return cb(e);
            }
            setTimeout(function () {
                getStorage(function (e2, afterStorage) {
                    var afterMem = readMeminfo();
                    var result = {
                        ok: errors.length === 0,
                        startedAt: startedAt,
                        finishedAt: Date.now(),
                        before: { memory: beforeMem, storage: beforeStorage },
                        after: { memory: afterMem, storage: afterStorage },
                        freed: {
                            storageKB: flashFreedKB,
                            ramKB: ramFreedKB,
                            storageText: formatKB(flashFreedKB),
                            ramText: formatKB(ramFreedKB)
                        },
                        results: results,
                        errors: errors,
                        removedApps: removedApps,
                        closedApps: closedApps,
                        stoppedServices: stoppedServices
                    };
                    saveLastResult(result);
                    log(
                        'clean done: flash=' +
                            formatKB(flashFreedKB) +
                            ' ram=' +
                            formatKB(ramFreedKB) +
                            ' errors=' +
                            errors.length
                    );
                    cb(null, result);
                });
            }, 1200);
        });
    });
}

function sendJson(res, code, obj, noCors) {
    var body = JSON.stringify(obj);
    var headers = {
        'Content-Type': 'application/json; charset=utf-8',
        'Content-Length': Buffer.byteLength(body, 'utf8'),
        'Cache-Control': 'no-cache'
    };
    if (!noCors) {
        headers['Access-Control-Allow-Origin'] = '*';
        headers['Access-Control-Allow-Methods'] = 'GET, POST, OPTIONS';
        headers['Access-Control-Allow-Headers'] = 'Content-Type';
    }
    res.writeHead(code, headers);
    res.end(body);
}

function sendText(res, code, contentType, body) {
    var text = String(body || '');
    res.writeHead(code, {
        'Content-Type': contentType,
        'Content-Length': Buffer.byteLength(text, 'utf8'),
        'Cache-Control': 'no-cache'
    });
    res.end(text);
}

function isLocalRequest(req) {
    var addr = '';
    if (req && req.connection && req.connection.remoteAddress) {
        addr = String(req.connection.remoteAddress);
    } else if (req && req.socket && req.socket.remoteAddress) {
        addr = String(req.socket.remoteAddress);
    }
    return addr === '127.0.0.1' || addr === '::1' || addr === '::ffff:127.0.0.1';
}

function readLastResultSafe() {
    try {
        return JSON.parse(fs.readFileSync(LAST_RESULT, 'utf8'));
    } catch (e) {
        return null;
    }
}

function readLogTail(limitParam) {
    var raw = '';
    try {
        raw = fs.readFileSync(LOG, 'utf8');
    } catch (e) {
        return { totalLines: 0, lines: [], text: '' };
    }
    var all = raw.split(/\r?\n/);
    if (all.length && all[all.length - 1] === '') {
        all.pop();
    }
    var total = all.length;
    var lines = all;
    if (limitParam !== 'all') {
        var n = parseInt(limitParam, 10);
        if (!n || n < 1) {
            n = 200;
        }
        if (n > 2000) {
            n = 2000;
        }
        if (all.length > n) {
            lines = all.slice(all.length - n);
        }
    }
    return {
        totalLines: total,
        lines: lines,
        text: lines.join('\n')
    };
}

function buildLogsPayload(query) {
    var tail = readLogTail(query && query.lines);
    return {
        ok: true,
        version: VERSION,
        pid: process.pid,
        uptimeSec: Math.round(process.uptime()),
        tvUptimeSec: readUptime(),
        logFile: LOG,
        totalLines: tail.totalLines,
        linesShown: tail.lines.length,
        lines: tail.lines,
        logText: tail.text,
        lastResult: readLastResultSafe()
    };
}

function renderLogsHtml() {
    return [
        '<!DOCTYPE html>',
        '<html lang="ru">',
        '<head>',
        '<meta charset="utf-8">',
        '<meta name="viewport" content="width=device-width,initial-scale=1">',
        '<title>Очистка ТВ — Логи</title>',
        '<style>',
        '*{box-sizing:border-box}',
        'html,body{max-width:100%;overflow-x:hidden}',
        'body{margin:0;padding:16px;background:#000;color:#F0ECE4;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,Arial,sans-serif;font-size:14px;line-height:1.45}',
        '.wrap{width:100%;max-width:980px;margin:0 auto}',
        '.top{display:flex;flex-wrap:wrap;align-items:center;justify-content:space-between;gap:10px;margin-bottom:14px}',
        '.title{font-size:22px;font-weight:800;color:#FD312E}',
        '.badge{display:inline-block;padding:3px 10px;border-radius:999px;background:#262626;border:1px solid #4A4946;color:#747A7E;font-size:12px;font-weight:600}',
        '.meta{color:#747A7E;font-size:13px;margin-bottom:14px;overflow-wrap:anywhere}',
        '.bar{display:flex;flex-wrap:wrap;gap:8px;margin-bottom:14px}',
        '.btn{appearance:none;border:0;border-radius:10px;padding:9px 14px;font-size:13px;font-weight:700;cursor:pointer;background:#4A4946;color:#F0ECE4;text-decoration:none;display:inline-block}',
        '.btn.primary{background:#A50034;color:#FFF}',
        '.btn.active{background:#FD312E;color:#FFF}',
        '.card{width:100%;min-width:0;background:#262626;border:1px solid #4A4946;border-radius:14px;padding:14px;margin-bottom:14px}',
        '.card h2{margin:0 0 10px;font-size:14px;text-transform:uppercase;letter-spacing:.6px;color:#CBC8C2;display:flex;flex-wrap:wrap;gap:6px;justify-content:space-between;align-items:center}',
        '.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(96px,1fr));gap:8px}',
        '.stat{min-width:0;background:#181818;border-radius:10px;padding:10px}',
        '.stat .v{font-size:18px;font-weight:700;color:#FFF}',
        '.stat .l{font-size:12px;color:#747A7E;margin-top:2px}',
        '.err{color:#FD312E;margin-top:8px;font-size:13px}',
        '.logbox{width:100%;max-width:100%;background:#0D0D0D;border:1px solid #4A4946;border-radius:10px;padding:10px;max-height:62vh;overflow:auto;font-family:ui-monospace,SFMono-Regular,Consolas,monospace;font-size:12px;line-height:1.45;white-space:pre-wrap;overflow-wrap:anywhere;word-break:break-word}',
        '.line{padding:1px 0}',
        '.line.err{color:#FD312E}',
        '.line.ok{color:#FFF}',
        '.line.dim{color:#CBC8C2}',
        '</style>',
        '</head>',
        '<body>',
        '<div class="wrap">',
        '  <div class="top">',
        '    <div class="title">Очистка ТВ · Логи</div>',
        '    <span class="badge">READ-ONLY · PORT ' + LOG_PORT + '</span>',
        '  </div>',
        '  <div class="meta" id="meta">Загрузка...</div>',
        '  <div class="bar">',
        '    <button class="btn primary" id="refreshBtn" type="button">Обновить</button>',
        '    <button class="btn active" id="autoBtn" type="button">Авто: 5с</button>',
        '    <button class="btn" id="bottomBtn" type="button">Вниз</button>',
        '    <select class="btn" id="limitSel">',
        '      <option value="100">100 строк</option>',
        '      <option value="200" selected>200 строк</option>',
        '      <option value="500">500 строк</option>',
        '      <option value="all">Все строки</option>',
        '    </select>',
        '    <a class="btn" href="/logs?format=json" target="_blank">JSON</a>',
        '    <a class="btn" href="/logs?raw=1" target="_blank">RAW</a>',
        '    <a class="btn" href="/last-result" target="_blank">last-result</a>',
        '  </div>',
        '  <div class="card">',
        '    <h2><span>Последний результат очистки</span><span id="resTime" style="font-weight:400;color:#747A7E;text-transform:none"></span></h2>',
        '    <div id="lastRes" style="color:#747A7E">Загрузка...</div>',
        '  </div>',
        '  <div class="card">',
        '    <h2><span>Журнал демона</span><span id="logCount" style="font-weight:400;color:#747A7E;text-transform:none"></span></h2>',
        '    <div class="logbox" id="logBox">Загрузка...</div>',
        '  </div>',
        '</div>',
        '<script>',
        '(function(){',
        '  var autoOn = true;',
        '  var timer = null;',
        '  var limitSel = document.getElementById("limitSel");',
        '  var logBox = document.getElementById("logBox");',
        '  var meta = document.getElementById("meta");',
        '  var lastRes = document.getElementById("lastRes");',
        '  var resTime = document.getElementById("resTime");',
        '  var logCount = document.getElementById("logCount");',
        '  var autoBtn = document.getElementById("autoBtn");',
        '  function fmtUptime(s){s=Number(s)||0;var h=Math.floor(s/3600),m=Math.floor((s%3600)/60),sec=s%60;return (h?h+"ч ":"")+(m?m+"м ":"")+sec+"с";}',
        '  function esc(s){return String(s||"").replace(/&/g,"&amp;").replace(/</g,"&lt;").replace(/>/g,"&gt;");}',
        '  function renderResult(r){',
        '    if(!r){resTime.textContent="";lastRes.innerHTML="<span style=\\"color:#747A7E\\">Очистка ещё не выполнялась.</span>";return;}',
        '    resTime.textContent=r.finishedAt?new Date(r.finishedAt).toLocaleString():"";',
        '    var f=r.freed||{};',
        '    var html="<div class=\\"grid\\">"+',
        '      "<div class=\\"stat\\"><div class=\\"v\\">"+esc(f.storageText||"0 КБ")+"</div><div class=\\"l\\">Flash</div></div>"+',
        '      "<div class=\\"stat\\"><div class=\\"v\\">"+esc(f.ramText||"0 КБ")+"</div><div class=\\"l\\">ОЗУ</div></div>"+',
        '      "<div class=\\"stat\\"><div class=\\"v\\">"+((r.removedApps&&r.removedApps.length)||0)+"</div><div class=\\"l\\">Удалено прил.</div></div>"+',
        '      "<div class=\\"stat\\"><div class=\\"v\\">"+((r.closedApps&&r.closedApps.length)||0)+"</div><div class=\\"l\\">Закрыто прил.</div></div>"+',
        '      "<div class=\\"stat\\"><div class=\\"v\\">"+((r.stoppedServices&&r.stoppedServices.length)||0)+"</div><div class=\\"l\\">Остановлено</div></div>"+',
        '      "</div>";',
        '    if(r.errors&&r.errors.length){html+="<div class=\\"err\\">Ошибки: "+esc(r.errors.join(" · "))+"</div>";}',
        '    lastRes.innerHTML=html;',
        '  }',
        '  function renderLogs(lines){',
        '    var atBottom=(logBox.scrollHeight-logBox.scrollTop-logBox.clientHeight)<40;',
        '    if(!lines||!lines.length){logBox.innerHTML="<span style=\\"color:#747A7E\\">Лог пуст.</span>";return;}',
        '    var out=[];',
        '    for(var i=0;i<lines.length;i++){',
        '      var ln=lines[i];',
        '      var cls="dim";',
        '      if(/error|ошибка|failed|\\bfail\\b/i.test(ln)&&!/\\berrors=0\\b/i.test(ln)){cls="err";}',
        '      else if(/listening|clean done|autostart/i.test(ln)){cls="ok";}',
        '      out.push("<div class=\\"line "+cls+"\\">"+esc(ln)+"</div>");',
        '    }',
        '    logBox.innerHTML=out.join("");',
        '    if(atBottom){logBox.scrollTop=logBox.scrollHeight;}',
        '  }',
        '  function load(){',
        '    var x=new XMLHttpRequest();',
        '    x.open("GET","/logs?format=json&lines="+encodeURIComponent(limitSel.value)+"&_="+Date.now(),true);',
        '    x.onreadystatechange=function(){',
        '      if(x.readyState!==4)return;',
        '      if(x.status!==200){meta.textContent="Ошибка загрузки: HTTP "+x.status;return;}',
        '      try{',
        '        var d=JSON.parse(x.responseText);',
        '        meta.textContent="Демон v"+d.version+" · PID "+d.pid+" · аптайм демона "+fmtUptime(d.uptimeSec)+" · аптайм ТВ "+fmtUptime(d.tvUptimeSec);',
        '        logCount.textContent=d.linesShown+" из "+d.totalLines+" строк";',
        '        renderResult(d.lastResult);',
        '        renderLogs(d.lines);',
        '      }catch(e){meta.textContent="Ошибка разбора ответа";}',
        '    };',
        '    x.send();',
        '  }',
        '  function resetTimer(){',
        '    if(timer){clearInterval(timer);timer=null;}',
        '    if(autoOn){timer=setInterval(load,5000);}',
        '  }',
        '  document.getElementById("refreshBtn").onclick=load;',
        '  document.getElementById("bottomBtn").onclick=function(){logBox.scrollTop=logBox.scrollHeight;};',
        '  limitSel.onchange=load;',
        '  autoBtn.onclick=function(){',
        '    autoOn=!autoOn;',
        '    autoBtn.textContent=autoOn?"Авто: 5с":"Авто: Выкл";',
        '    autoBtn.className=autoOn?"btn active":"btn";',
        '    resetTimer();',
        '  };',
        '  load();',
        '  resetTimer();',
        '})();',
        '</script>',
        '</body>',
        '</html>'
    ].join('\n');
}

function serveLogsRequest(req, res, u, noCors) {
    var q = u.query || {};
    var fmt = String(q.format || '').toLowerCase();
    var raw = String(q.raw || '');
    var accept = String((req.headers && req.headers.accept) || '').toLowerCase();
    if (u.pathname === '/logs.txt' || raw === '1' || raw === 'true' || fmt === 'text' || fmt === 'raw') {
        return sendText(res, 200, 'text/plain; charset=utf-8', readLogTail(q.lines).text);
    }
    if (u.pathname === '/logs.json' || fmt === 'json' || (u.pathname === '/logs' && accept.indexOf('text/html') < 0)) {
        return sendJson(res, 200, buildLogsPayload(q), noCors);
    }
    return sendText(res, 200, 'text/html; charset=utf-8', renderLogsHtml());
}

function readBody(req, cb) {
    var chunks = [];
    var size = 0;
    req.on('data', function (chunk) {
        size += chunk.length;
        if (size > 1024 * 1024) {
            req.destroy();
            return cb(new Error('body too large'));
        }
        chunks.push(chunk);
    });
    req.on('end', function () {
        var text = Buffer.concat(chunks).toString('utf8');
        if (!text) {
            return cb(null, {});
        }
        try {
            cb(null, JSON.parse(text));
        } catch (e) {
            cb(new Error('invalid json'));
        }
    });
    req.on('error', function (e) {
        cb(e);
    });
}

function handle(req, res) {
    var u = url.parse(req.url, true);
    if (req.method === 'OPTIONS') {
        res.writeHead(204, {
            'Access-Control-Allow-Origin': '*',
            'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
            'Access-Control-Allow-Headers': 'Content-Type'
        });
        return res.end();
    }
    if (req.method === 'GET' && u.pathname === '/ping') {
        return sendJson(res, 200, {
            ok: true,
            version: VERSION,
            pid: process.pid,
            uptimeSec: Math.round(process.uptime())
        });
    }
    if (req.method === 'GET' && u.pathname === '/scan') {
        if (!isLocalRequest(req)) {
            return sendJson(res, 403, { ok: false, error: 'local access only' });
        }
        return scan(function (err, data) {
            if (err) {
                return sendJson(res, 500, { ok: false, error: String(err.message || err) });
            }
            sendJson(res, 200, data);
        });
    }
    if (req.method === 'GET' && u.pathname === '/last-result') {
        return sendJson(res, 200, { ok: true, result: readLastResultSafe() });
    }
    if (req.method === 'GET' && (u.pathname === '/logs' || u.pathname === '/logs.json' || u.pathname === '/logs.txt')) {
        return serveLogsRequest(req, res, u, false);
    }
    if (req.method === 'GET' && u.pathname === '/report') {
        if (!isLocalRequest(req)) {
            return sendJson(res, 403, { ok: false, error: 'local access only' });
        }
        log('REPORT: ' + (u.query.msg || ''));
        return sendJson(res, 200, { ok: true });
    }
    if (req.method === 'POST' && u.pathname === '/clean') {
        if (!isLocalRequest(req)) {
            return sendJson(res, 403, { ok: false, error: 'local access only' });
        }
        if (cleaning) {
            return sendJson(res, 409, { ok: false, error: 'Очистка уже выполняется' });
        }
        return readBody(req, function (err, body) {
            if (err) {
                return sendJson(res, 400, { ok: false, error: String(err.message || err) });
            }
            cleaning = true;
            clean(body, function (e, result) {
                cleaning = false;
                if (e) {
                    return sendJson(res, 500, { ok: false, error: String(e.message || e) });
                }
                sendJson(res, 200, result);
            });
        });
    }
    if (req.method === 'POST' && u.pathname === '/autostart') {
        if (!isLocalRequest(req)) {
            return sendJson(res, 403, { ok: false, error: 'local access only' });
        }
        if (cleaning) {
            return sendJson(res, 409, { ok: false, error: 'Выполняется очистка, повторите позже' });
        }
        return readBody(req, function (err, body) {
            if (err) {
                return sendJson(res, 400, { ok: false, error: String(err.message || err) });
            }
            var list = body && Array.isArray(body.disabled) ? body.disabled : [];
            applyAutostart(list, function (e, result) {
                if (e) {
                    return sendJson(res, 500, { ok: false, error: String(e.message || e) });
                }
                sendJson(res, 200, result);
            });
        });
    }
    sendJson(res, 404, { ok: false, error: 'not found' });
}

function handleReadOnly(req, res) {
    var u = url.parse(req.url, true);
    if (u.pathname === '/clean' || u.pathname === '/autostart' || u.pathname === '/scan' || u.pathname === '/report') {
        return sendJson(res, 403, { ok: false, error: 'read-only port: use 127.0.0.1:' + PORT }, true);
    }
    if (req.method !== 'GET') {
        return sendJson(res, 405, { ok: false, error: 'method not allowed: GET only' }, true);
    }
    if (u.pathname === '/ping') {
        return sendJson(res, 200, {
            ok: true,
            version: VERSION,
            pid: process.pid,
            uptimeSec: Math.round(process.uptime()),
            readOnly: true
        }, true);
    }
    if (u.pathname === '/last-result') {
        return sendJson(res, 200, { ok: true, result: readLastResultSafe() }, true);
    }
    if (u.pathname === '/' || u.pathname === '/logs' || u.pathname === '/logs.json' || u.pathname === '/logs.txt') {
        return serveLogsRequest(req, res, u, true);
    }
    sendJson(res, 404, { ok: false, error: 'not found' }, true);
}

function stopDisabledAutostart(cfg, cb) {
    var disabledMap = {};
    (cfg.disabled || []).forEach(function (id) {
        disabledMap[id] = true;
    });
    if (!Object.keys(disabledMap).length) {
        return cb(null, [], []);
    }
    getProcesses(function (err, procs) {
        procs = procs || [];
        var stopped = [];
        var errors = [];
        var tasks = [];
        scanInitdEntries(procs, cfg).forEach(function (entry) {
            if (!disabledMap[entry.id] || !entry.pids.length) {
                return;
            }
            tasks.push(function (next) {
                killPids(entry.pids, function (e, still) {
                    if (still && still.length) {
                        errors.push('Не удалось остановить ' + entry.title);
                    } else {
                        stopped.push(entry.id);
                    }
                    next();
                });
            });
        });
        SERVICE_DEFS.forEach(function (def) {
            if (!disabledMap[def.id]) {
                return;
            }
            var m = matchServiceProcs(procs, def);
            if (!m.pids.length) {
                return;
            }
            tasks.push(function (next) {
                stopService(def.id, m.pids, function (e, still) {
                    if (still && still.length) {
                        errors.push('Не удалось остановить ' + def.title);
                    } else {
                        stopped.push(def.id);
                    }
                    next();
                });
            });
        });
        series(tasks, function () {
            cb(null, stopped, errors);
        });
    });
}

function applyAutostart(disabledIds, cb) {
    var cfg = loadAutostartConfig();
    var valid = {};
    var defMap = {};
    SERVICE_DEFS.forEach(function (def) {
        valid[def.id] = true;
        defMap[def.id] = def;
    });
    getProcesses(function (e0, procs) {
        procs = procs || [];
        var initdEntries = scanInitdEntries(procs, cfg);
        initdEntries.forEach(function (entry) {
            valid[entry.id] = true;
        });
        var nextDisabled = [];
        var seen = {};
        (disabledIds || []).forEach(function (id) {
            if (valid[id] && !seen[id]) {
                seen[id] = true;
                nextDisabled.push(id);
            }
        });
        var disabledMap = {};
        nextDisabled.forEach(function (id) {
            disabledMap[id] = true;
        });
        var errors = [];
        initdEntries.forEach(function (entry) {
            var p = path.join(INITD, entry.name);
            var wantDisabled = !!disabledMap[entry.id];
            if (wantDisabled) {
                if (fs.existsSync(p) || (function () { try { fs.lstatSync(p); return true; } catch (e) { return false; } })()) {
                    try {
                        var st = fs.lstatSync(p);
                        if (st.isSymbolicLink()) {
                            var target = fs.readlinkSync(p);
                            cfg.initd[entry.name] = { type: 'symlink', target: target };
                            fs.unlinkSync(p);
                        } else {
                            try { fs.mkdirSync(DISABLED_INITD); } catch (e2) {}
                            fs.renameSync(p, path.join(DISABLED_INITD, entry.name));
                            cfg.initd[entry.name] = { type: 'file', target: '' };
                        }
                    } catch (e) {
                        errors.push('init.d ' + entry.name + ': ' + e.message);
                    }
                }
            } else if (cfg.initd[entry.name]) {
                var saved = cfg.initd[entry.name];
                try {
                    if (!fs.existsSync(p)) {
                        if (saved.type === 'symlink' && saved.target) {
                            fs.symlinkSync(saved.target, p);
                        } else if (saved.type === 'file') {
                            var backup = path.join(DISABLED_INITD, entry.name);
                            if (fs.existsSync(backup)) {
                                fs.renameSync(backup, p);
                            }
                        }
                    }
                    delete cfg.initd[entry.name];
                } catch (e) {
                    errors.push('init.d restore ' + entry.name + ': ' + e.message);
                }
            }
        });
        cfg.disabled = nextDisabled;
        try {
            saveAutostartConfig(cfg);
        } catch (e) {
            return cb(e);
        }
        stopDisabledAutostart(cfg, function (e2, stopped, stopErrs) {
            errors = errors.concat(stopErrs || []);
            scanCache = null;
            log('autostart saved: disabled=' + nextDisabled.length + ' stopped=' + stopped.length + ' errors=' + errors.length);
            cb(null, {
                ok: errors.length === 0,
                disabled: nextDisabled,
                stopped: stopped,
                errors: errors
            });
        });
    });
}

function scheduleBootAutostart() {
    if (readUptime() > 180) {
        return;
    }
    [15000, 40000, 80000, 125000].forEach(function (delay) {
        setTimeout(function () {
            if (cleaning) {
                return;
            }
            var cfg = loadAutostartConfig();
            if (!cfg.disabled || !cfg.disabled.length) {
                return;
            }
            stopDisabledAutostart(cfg, function (e, stopped) {
                if (stopped && stopped.length) {
                    scanCache = null;
                    log('boot autostart stopped (' + Math.round(delay / 1000) + 's): ' + stopped.join(','));
                }
            });
        }, delay);
    });
}

function shutdown() {
    log('shutdown');
    try {
        fs.unlinkSync(PIDFILE);
    } catch (e) {}
    process.exit(0);
}

function main() {
    truncateLog();
    ensureDirs();
    try {
        fs.writeFileSync(PIDFILE, String(process.pid));
    } catch (e) {}
    var server = http.createServer(handle);
    server.on('error', function (e) {
        log('server error: ' + e.message);
        process.exit(1);
    });
    server.listen(PORT, HOST, function () {
        log('cleaner-daemon ' + VERSION + ' listening on ' + HOST + ':' + PORT + ' pid=' + process.pid);
        scheduleBootAutostart();
    });
    var logServer = http.createServer(handleReadOnly);
    logServer.on('error', function (e) {
        log('readonly log server error: ' + e.message);
    });
    logServer.listen(LOG_PORT, LOG_HOST, function () {
        log('cleaner-daemon readonly logs listening on ' + LOG_HOST + ':' + LOG_PORT);
    });
    process.on('SIGTERM', shutdown);
    process.on('SIGINT', shutdown);
}

main();
