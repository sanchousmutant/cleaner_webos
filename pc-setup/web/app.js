(function () {
  'use strict';

  var tokenMeta = document.querySelector('meta[name="cleaner-token"]');
  var TOKEN = tokenMeta ? tokenMeta.content : '';
  var CONN_KEY = 'cleaner-webos-conn';

  var state = {
    boot: null,
    status: null,
    scan: null,
    logsLoaded: false,
    busyDepth: 0
  };

  function $(id) {
    return document.getElementById(id);
  }

  function clear(node) {
    while (node.firstChild) {
      node.removeChild(node.firstChild);
    }
  }

  function el(tag, className, text) {
    var node = document.createElement(tag);
    if (className) {
      node.className = className;
    }
    if (text !== undefined && text !== null) {
      node.textContent = String(text);
    }
    return node;
  }

  function showMsg(node, kind, text) {
    node.className = 'msg ' + (kind || '');
    node.textContent = text;
  }

  function hideMsg(node) {
    node.className = 'msg hidden';
    node.textContent = '';
  }

  function busy(text) {
    state.busyDepth += 1;
    $('overlayText').textContent = text || 'Выполняется…';
    $('overlay').classList.remove('hidden');
  }

  function idle() {
    state.busyDepth = Math.max(0, state.busyDepth - 1);
    if (state.busyDepth === 0) {
      $('overlay').classList.add('hidden');
    }
  }

  async function withBusy(text, fn) {
    busy(text);
    try {
      return await fn();
    } finally {
      idle();
    }
  }

  async function api(path, payload) {
    var resp = await fetch(path, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'X-Setup-Token': TOKEN
      },
      body: JSON.stringify(payload || {})
    });
    var data = null;
    try {
      data = await resp.json();
    } catch (err) {
      throw new Error('Сервер вернул некорректный ответ (HTTP ' + resp.status + ').');
    }
    if (!data || data.ok === undefined) {
      if (data && data.error) {
        throw new Error(data.error);
      }
      throw new Error('Некорректный ответ сервера (HTTP ' + resp.status + ').');
    }
    return data;
  }

  function fmtKB(kb) {
    var n = Number(kb) || 0;
    if (n <= 0) {
      return '0 КБ';
    }
    if (n < 1024) {
      return Math.round(n) + ' КБ';
    }
    var mb = n / 1024;
    if (mb < 1024) {
      return (mb < 10 ? mb.toFixed(1) : String(Math.round(mb))) + ' МБ';
    }
    return (mb / 1024).toFixed(2) + ' ГБ';
  }

  function fmtDuration(sec) {
    var s = Math.max(0, Math.round(Number(sec) || 0));
    var h = Math.floor(s / 3600);
    var m = Math.floor((s % 3600) / 60);
    var rest = s % 60;
    if (h > 0) {
      return h + ' ч ' + m + ' мин';
    }
    if (m > 0) {
      return m + ' мин ' + rest + ' с';
    }
    return rest + ' с';
  }

  function connPayload() {
    return {
      host: $('host').value.trim(),
      port: parseInt($('port').value, 10) || 22,
      user: $('user').value.trim() || 'root',
      authMode: $('authMode').value || 'auto',
      keyPath: $('keyPath').value.trim(),
      keyPem: '',
      password: $('password').value
    };
  }

  function saveConn() {
    try {
      localStorage.setItem(CONN_KEY, JSON.stringify({
        host: $('host').value.trim(),
        port: $('port').value,
        user: $('user').value.trim(),
        authMode: $('authMode').value,
        keyPath: $('keyPath').value.trim()
      }));
    } catch (err) {
      /* локальное хранилище может быть недоступно */
    }
  }

  function restoreConn() {
    var saved = null;
    try {
      saved = JSON.parse(localStorage.getItem(CONN_KEY) || 'null');
    } catch (err) {
      saved = null;
    }
    if (!saved) {
      return false;
    }
    if (saved.host) {
      $('host').value = saved.host;
    }
    if (saved.port) {
      $('port').value = saved.port;
    }
    if (saved.user) {
      $('user').value = saved.user;
    }
    if (saved.authMode) {
      $('authMode').value = saved.authMode;
    }
    if (saved.keyPath) {
      $('keyPath').value = saved.keyPath;
    }
    return !!saved.host;
  }

  function syncAuthRows() {
    var mode = $('authMode').value;
    $('keyRow').classList.toggle('hidden', mode === 'password');
    $('passRow').classList.toggle('hidden', mode === 'key');
    $('password').placeholder = mode === 'auto' ? 'необязательно (по умолчанию alpine)' : 'alpine';
  }

  function setConnState(kind, text) {
    var node = $('connState');
    node.className = 'state-dot' + (kind ? ' ' + kind : '');
    node.textContent = text;
  }

  function addStat(grid, key, value, kind, sub) {
    var card = el('div', 'stat');
    card.appendChild(el('div', 'k', key));
    card.appendChild(el('div', 'v' + (kind ? ' ' + kind : ''), value));
    if (sub) {
      card.appendChild(el('div', 'sub', sub));
    }
    grid.appendChild(card);
    return card;
  }

  function addProgressStat(grid, key, value, pct, sub) {
    var card = addStat(grid, key, value, '', sub);
    var progress = document.createElement('progress');
    progress.max = 100;
    progress.value = Math.max(0, Math.min(100, Number(pct) || 0));
    card.appendChild(progress);
    return card;
  }

  function makeCheck(config) {
    var label = el('label', 'check');
    var input = document.createElement('input');
    input.type = 'checkbox';
    input.checked = !!config.checked;
    if (config.kind) {
      input.dataset.kind = config.kind;
    }
    if (config.id) {
      input.dataset.id = config.id;
    }
    if (config.disabled) {
      input.disabled = true;
      label.classList.add('disabled');
    }
    var body = el('span', 'check-body');
    var title = el('span', 'check-title', config.title);
    if (config.risk) {
      title.appendChild(document.createTextNode(' '));
      title.appendChild(el('span', 'risk risk-' + config.risk, config.risk === 'danger' ? 'важно' : 'внимание'));
    }
    body.appendChild(title);
    if (config.desc) {
      body.appendChild(el('span', 'check-desc', config.desc));
    }
    label.appendChild(input);
    label.appendChild(body);
    if (config.meta) {
      var meta = el('span', 'check-meta', config.meta);
      if (config.metaSub) {
        meta.appendChild(el('small', '', config.metaSub));
      }
      label.appendChild(meta);
    }
    return label;
  }

  function renderStatus() {
    var st = state.status;
    var grid = $('statusGrid');
    clear(grid);
    if (!st) {
      grid.appendChild(el('p', 'hint', 'Нажмите «Проверить подключение», чтобы увидеть модель, демон и автозапуск.'));
      $('refreshStatusBtn').classList.add('hidden');
      return;
    }
    $('refreshStatusBtn').classList.remove('hidden');
    addStat(grid, 'Модель ТВ', st.model || 'не определена', st.model ? 'ok' : 'warn',
      st.sdkVersion || st.firmware ? ('webOS SDK ' + (st.sdkVersion || '—') + (st.firmware ? ' · прошивка ' + st.firmware : '')) : '');
    addStat(grid, 'Homebrew / webosbrew', st.webosbrew ? 'найден' : 'не найден', st.webosbrew ? 'ok' : 'warn',
      st.uptimeSec ? 'ТВ работает ' + fmtDuration(st.uptimeSec) : '');
    if (st.ping) {
      addStat(grid, 'Демон :9988', 'v' + st.ping.version + ' · PID ' + st.ping.pid, 'ok', 'работает ' + fmtDuration(st.ping.uptimeSec));
    } else {
      addStat(grid, 'Демон :9988', 'не запущен', 'warn', 'порт 127.0.0.1:9988');
    }
    addStat(grid, 'Веб-логи :9989', st.logPing ? 'доступны' : 'недоступны', st.logPing ? 'ok' : 'warn',
      'просмотр логов из локальной сети');
    addStat(grid, 'Автозапуск', st.runPartsOk ? 'активен' : 'не настроен', st.runPartsOk ? 'ok' : 'warn',
      st.autostartLink || 'init.d/70-cleanerdaemon');
    addStat(grid, 'Приложение', st.appInstalled ? ('v' + (st.appVersion || '?')) : 'не установлено', st.appInstalled ? 'ok' : 'warn',
      'com.sancho.cleaner');
    updateLogsLink();
  }

  function updateLogsLink() {
    var host = $('host').value.trim();
    var link = $('logsLink');
    if (host && state.status && state.status.logPing) {
      link.href = 'http://' + host + ':9989/';
      link.classList.remove('hidden');
    } else {
      link.classList.add('hidden');
    }
  }

  function renderAssets(assets) {
    if (!assets) {
      return;
    }
    var sourceText = assets.source === 'bundled' ? 'встроенные' : assets.source === 'github' ? 'GitHub (кэш)' : (assets.source || 'неизвестно');
    $('assetPill').textContent = 'Ассеты: ' + sourceText;
    var grid = $('assetsGrid');
    clear(grid);
    addStat(grid, 'Версия демона', assets.daemonVersion ? 'v' + assets.daemonVersion : '—', 'accent');
    addStat(grid, 'Установочный пакет', assets.ipkName || '—', '');
    addStat(grid, 'Источник ассетов', sourceText, assets.source === 'bundled' ? 'warn' : 'ok',
      assets.cacheDir || '');
    addStat(grid, 'Обновлено с GitHub', assets.updatedAt || 'ещё не обновлялось', '', '');
    if (assets.ipkName) {
      $('ipkDesc').textContent = 'Устанавливает ' + assets.ipkName + ' через luna-send.';
    }
  }

  async function loadBootstrap() {
    var hadSaved = restoreConn();
    try {
      var resp = await fetch('/api/bootstrap', { cache: 'no-store' });
      var data = await resp.json();
      if (!data || !data.ok) {
        throw new Error('Не удалось получить параметры клиента.');
      }
      state.boot = data;
      var keys = $('keysList');
      clear(keys);
      (data.keys || []).forEach(function (key) {
        var option = document.createElement('option');
        option.value = key;
        keys.appendChild(option);
      });
      if (!hadSaved && data.preset) {
        if (data.preset.host) {
          $('host').value = data.preset.host;
        }
        if (data.preset.port) {
          $('port').value = data.preset.port;
        }
        if (data.preset.user) {
          $('user').value = data.preset.user;
        }
        if (data.preset.keyPath) {
          $('keyPath').value = data.preset.keyPath;
          $('authMode').value = 'key';
        }
      }
      $('versionPill').textContent = 'клиент v' + (data.clientVersion || '1.0.0');
      $('footerVersion').textContent = 'клиент v' + (data.clientVersion || '1.0.0');
      renderAssets(data.assets);
      syncAuthRows();
    } catch (err) {
      showMsg($('connMsg'), 'err', 'Не удалось загрузить параметры клиента: ' + err.message);
    }
  }

  async function checkStatus() {
    var host = $('host').value.trim();
    if (!host) {
      showMsg($('connMsg'), 'err', 'Сначала укажите IP-адрес телевизора.');
      $('host').focus();
      return false;
    }
    saveConn();
    setConnState('busy', 'подключение…');
    hideMsg($('connMsg'));
    try {
      var data = await withBusy('Проверяем SSH-подключение и состояние ТВ…', function () {
        return api('/api/status', { conn: connPayload() });
      });
      if (!data.ok) {
        setConnState('err', 'ошибка подключения');
        showMsg($('connMsg'), 'err', data.error || 'Не удалось подключиться к ТВ.');
        if (data.output) {
          showMsg($('connMsg'), 'err', data.output);
        }
        return false;
      }
      state.status = data.status;
      renderStatus();
      setConnState('ok', 'подключено');
      showMsg($('connMsg'), 'ok', data.output || 'Подключение успешно.');
      return true;
    } catch (err) {
      setConnState('err', 'ошибка');
      showMsg($('connMsg'), 'err', err.message);
      return false;
    }
  }

  async function discoverTVs() {
    hideMsg($('connMsg'));
    try {
      var data = await withBusy('Ищем телевизоры в локальной сети (SSDP)…', function () {
        return api('/api/discover', {});
      });
      var list = $('discoverList');
      clear(list);
      list.classList.remove('hidden');
      if (!data.ok) {
        list.appendChild(el('p', 'hint', data.error || 'Не удалось выполнить поиск.'));
        return;
      }
      var devices = data.devices || [];
      if (!devices.length) {
        list.appendChild(el('p', 'hint', 'Ничего не найдено. Проверьте, что ТВ включён и находится в той же сети, либо укажите IP вручную.'));
        return;
      }
      devices.forEach(function (dev) {
        var item = document.createElement('button');
        item.type = 'button';
        item.className = 'discover-item';
        var left = document.createElement('strong');
        left.textContent = dev.name || dev.ip;
        var right = document.createElement('span');
        right.textContent = [dev.ip, dev.model].filter(Boolean).join(' · ');
        item.appendChild(left);
        item.appendChild(right);
        item.addEventListener('click', function () {
          $('host').value = dev.ip;
          saveConn();
          list.classList.add('hidden');
          showMsg($('connMsg'), 'ok', 'Выбран ТВ ' + dev.ip + '. Нажмите «Проверить подключение».');
        });
        list.appendChild(item);
      });
    } catch (err) {
      showMsg($('connMsg'), 'err', err.message);
    }
  }

  function installOptions() {
    return {
      copyDaemon: $('optCopyDaemon').checked,
      setupAutostart: $('optSetupAutostart').checked,
      startDaemon: $('optStartDaemon').checked,
      installIpk: $('optInstallIpk').checked,
      launchApp: $('optLaunchApp').checked
    };
  }

  async function runInstall() {
    var options = installOptions();
    if (!options.copyDaemon && !options.setupAutostart && !options.startDaemon && !options.installIpk) {
      showMsg($('installMsg'), 'warn', 'Выберите хотя бы один шаг установки.');
      return;
    }
    hideMsg($('installMsg'));
    $('installLog').classList.remove('hidden');
    $('installLog').textContent = 'Выполняется установка. Не выключайте телевизор…';
    try {
      var data = await withBusy('Установка на ТВ. Это может занять до нескольких минут…', function () {
        return api('/api/install', { conn: connPayload(), options: options });
      });
      if (data.output) {
        $('installLog').textContent = data.output;
      }
      if (data.status) {
        state.status = data.status;
        renderStatus();
        setConnState('ok', 'подключено');
      }
      if (data.ok) {
        showMsg($('installMsg'), 'ok', 'Установка завершена успешно.');
      } else {
        showMsg($('installMsg'), 'err', data.error || 'Установка завершилась с ошибкой.');
      }
    } catch (err) {
      showMsg($('installMsg'), 'err', err.message);
    }
  }

  async function runControl(action, label) {
    if (action === 'uninstall' && !window.confirm('Удалить демон, автозапуск и приложение «Очистка ТВ» с телевизора?')) {
      return;
    }
    hideMsg($('installMsg'));
    $('installLog').classList.remove('hidden');
    $('installLog').textContent = label + '…';
    try {
      var data = await withBusy(label + '…', function () {
        return api('/api/control', { conn: connPayload(), action: action });
      });
      if (data.output) {
        $('installLog').textContent = data.output;
      }
      if (data.status) {
        state.status = data.status;
        renderStatus();
        setConnState('ok', 'подключено');
      }
      if (data.ok) {
        showMsg($('installMsg'), 'ok', label + ': готово.');
      } else {
        showMsg($('installMsg'), 'err', data.error || (label + ': ошибка.'));
      }
    } catch (err) {
      showMsg($('installMsg'), 'err', err.message);
    }
  }

  function renderMetrics() {
    var scan = state.scan || {};
    var mem = scan.memory || {};
    var storage = (scan.storage || []).filter(function (s) { return s.id === 'var'; })[0] || {};
    var swapPct = mem.swapTotalKB ? Math.round((mem.swapUsedKB * 100) / mem.swapTotalKB) : 0;
    var grid = $('metrics');
    clear(grid);
    addProgressStat(grid, 'ОЗУ', (mem.usedPct || 0) + '%', mem.usedPct || 0,
      'свободно ' + fmtKB(mem.availableKB));
    addProgressStat(grid, '/var (система)', (storage.usedPct || 0) + '%', storage.usedPct || 0,
      'свободно ' + fmtKB(storage.freeKB));
    addProgressStat(grid, 'Swap', swapPct + '%', swapPct, 'использовано ' + fmtKB(mem.swapUsedKB));
    addStat(grid, 'Демон', scan.version ? 'v' + scan.version : '—', 'accent',
      'uptime ' + fmtDuration(scan.uptimeSec) + ' · процессов ' + ((scan.extras && scan.extras.processCount) || 0));
    var when = scan.ts ? new Date(scan.ts).toLocaleTimeString('ru-RU') : '—';
    $('scanMeta').textContent = 'Данные получены в ' + when + '. Сканирование выполняется на самом телевизоре.';
  }

  function renderCategories() {
    var scan = state.scan || {};
    var targets = scan.targets || [];
    var byId = {};
    targets.forEach(function (t) { byId[t.id] = t; });
    var orphans = scan.orphans || [];
    var enabledOrphans = orphans.filter(function (o) { return o.enabled !== false; });
    var container = $('categories');
    clear(container);

    var defs = [
      { target: 'webappmgr_cache', title: 'Кэш web-приложений', desc: 'Кэш WebAppManager. Безопасно; приложения могут загружаться чуть дольше.' },
      { target: 'admanager_cache', title: 'Кэш рекламы', desc: 'Кэш рекламных баннеров AdManager. Безопасно.' },
      { target: 'tmp_files', title: 'Временные файлы и логи', desc: 'Логи и временные файлы в /tmp, кроме лога демона. Безопасно.' },
      { target: 'old_ipk', title: 'Старые установочные пакеты', desc: 'Файлы .ipk, оставшиеся после установки. Безопасно.' },
      { target: 'dangling_init', title: 'Битые автозапуски', desc: 'Ссылки init.d на удалённые приложения. Безопасно.' }
    ];

    var any = false;
    defs.forEach(function (def) {
      var t = byId[def.target];
      if (!t) {
        return;
      }
      any = true;
      var meta = fmtKB(t.sizeKB);
      if (t.count) {
        meta += ' · ' + t.count;
      }
      container.appendChild(makeCheck({
        kind: 'target',
        id: t.id,
        title: def.title,
        desc: def.desc,
        meta: meta,
        metaSub: t.path || '',
        checked: true
      }));
    });

    if (orphans.length) {
      any = true;
      var size = 0;
      orphans.forEach(function (o) { size += Number(o.sizeKB) || 0; });
      container.appendChild(makeCheck({
        kind: 'orphans',
        title: 'Остатки удалённых приложений',
        desc: 'Неактивные копии, скрытые предустановленные приложения и папки без appinfo.json.',
        meta: fmtKB(size) + ' · ' + orphans.length,
        metaSub: enabledOrphans.length + ' можно удалить',
        checked: enabledOrphans.length > 0,
        disabled: enabledOrphans.length === 0
      }));
    }

    container.appendChild(makeCheck({
      kind: 'drop',
      title: 'Кэш ОЗУ (drop_caches)',
      desc: 'Выполняет sync и сброс кэша ядра. Освобождает оперативную память без перезагрузки.',
      meta: 'ОЗУ',
      checked: true
    }));

    if (!any && !orphans.length) {
      container.appendChild(el('p', 'hint', 'Категории не найдены. Проверьте, что демон обновлён.'));
    }

    renderRunning();
    renderServices();
    $('cleanBtn').disabled = false;
  }

  function renderRunning() {
    var scan = state.scan || {};
    var running = scan.running || [];
    var container = $('runningList');
    clear(container);
    $('runningCount').textContent = String(running.length);
    if (!running.length) {
      container.appendChild(el('p', 'hint', 'Запущенных пользовательских приложений нет.'));
      return;
    }
    running.forEach(function (app) {
      container.appendChild(makeCheck({
        kind: 'app',
        id: app.id,
        title: app.title || app.id,
        desc: (app.kind === 'store' ? 'Магазин' : app.kind === 'user' ? 'Пользовательское' : 'Приложение') + ' · ' + app.id,
        meta: fmtKB(app.rssKB),
        checked: false
      }));
    });
  }

  function renderServices() {
    var scan = state.scan || {};
    var services = scan.services || [];
    var container = $('servicesList');
    clear(container);
    $('servicesCount').textContent = String(services.length);
    if (!services.length) {
      container.appendChild(el('p', 'hint', 'Активные фоновые службы не найдены.'));
      return;
    }
    services.forEach(function (svc) {
      container.appendChild(makeCheck({
        kind: 'service',
        id: svc.id,
        title: svc.title || svc.id,
        desc: svc.desc || svc.id,
        risk: svc.risk,
        meta: fmtKB(svc.rssKB),
        checked: false
      }));
    });
  }

  async function loadScan() {
    var host = $('host').value.trim();
    if (!host) {
      showMsg($('connMsg'), 'err', 'Сначала укажите IP-адрес телевизора.');
      return;
    }
    hideMsg($('cleanMsg'));
    try {
      var data = await withBusy('Сканируем память, разделы и приложения на ТВ…', function () {
        return api('/api/scan', { conn: connPayload() });
      });
      if (!data.ok) {
        showMsg($('cleanMsg'), 'err', data.error || 'Не удалось получить данные с ТВ.');
        return;
      }
      state.scan = data.scan;
      renderMetrics();
      renderCategories();
    } catch (err) {
      showMsg($('cleanMsg'), 'err', err.message);
    }
  }

  function collectCleanRequest() {
    var req = { targets: [], orphans: [], closeApps: [], removeApps: [], services: [], dropCaches: false };
    var selected = document.querySelectorAll('#categories input[type="checkbox"]:checked');
    Array.prototype.forEach.call(selected, function (cb) {
      if (cb.dataset.kind === 'target') {
        req.targets.push(cb.dataset.id);
      } else if (cb.dataset.kind === 'drop') {
        req.dropCaches = true;
      } else if (cb.dataset.kind === 'orphans') {
        (state.scan.orphans || []).forEach(function (o) {
          if (o.enabled !== false) {
            req.orphans.push(o.id);
          }
        });
      }
    });
    Array.prototype.forEach.call(document.querySelectorAll('#runningList input[type="checkbox"]:checked'), function (cb) {
      req.closeApps.push(cb.dataset.id);
    });
    Array.prototype.forEach.call(document.querySelectorAll('#servicesList input[type="checkbox"]:checked'), function (cb) {
      req.services.push(cb.dataset.id);
    });
    return req;
  }

  function renderCleanResult(result) {
    var card = $('resultCard');
    card.classList.remove('hidden');
    var box = $('resultBox');
    clear(box);
    var summary = el('div', 'result-summary');
    function chip(label, value) {
      var c = el('div', 'result-chip', label);
      c.appendChild(el('strong', '', value));
      summary.appendChild(c);
      return c;
    }
    chip('Освобождено в /var', (result.freed && result.freed.storageText) || '0 КБ');
    chip('Освобождено ОЗУ', (result.freed && result.freed.ramText) || '0 КБ');
    chip('Ошибок', String((result.errors || []).length));
    box.appendChild(summary);

    var list = el('div', 'result-list');
    (result.results || []).forEach(function (item) {
      var row = el('div', 'result-row');
      var name = el('span', '', item.title || item.id || 'Операция');
      var right = el('span', item.ok ? 'ok' : 'fail', item.ok ? '+' + fmtKB(item.freedKB) : 'ошибка');
      row.appendChild(name);
      row.appendChild(right);
      if (item.message) {
        row.appendChild(el('span', 'hint', item.message));
      }
      list.appendChild(row);
    });
    if (!result.results || !result.results.length) {
      list.appendChild(el('p', 'hint', 'Операции выполнены.'));
    }
    box.appendChild(list);
    (result.errors || []).forEach(function (errText) {
      box.appendChild(el('p', 'msg err', errText));
    });
  }

  async function runClean() {
    var request = collectCleanRequest();
    var total = request.targets.length + request.orphans.length + request.closeApps.length + request.services.length + (request.dropCaches ? 1 : 0);
    if (!total) {
      showMsg($('cleanMsg'), 'warn', 'Ничего не выбрано.');
      return;
    }
    var dangerService = request.services.some(function (id) {
      var found = (state.scan.services || []).filter(function (s) { return s.id === id; })[0];
      return found && found.risk === 'danger';
    });
    if (dangerService && !window.confirm('Среди выбранных служб есть Bluetooth. Это может отключить Magic Remote. Продолжить?')) {
      return;
    }
    hideMsg($('cleanMsg'));
    try {
      var data = await withBusy('Выполняется очистка на телевизоре…', function () {
        return api('/api/clean', { conn: connPayload(), request: request });
      });
      if (!data.ok) {
        showMsg($('cleanMsg'), 'err', data.error || 'Очистка завершилась с ошибкой.');
        return;
      }
      renderCleanResult(data.result || {});
      showMsg($('cleanMsg'), 'ok', 'Очистка выполнена.');
      state.scan = null;
      await loadScan();
    } catch (err) {
      showMsg($('cleanMsg'), 'err', err.message);
    }
  }

  async function loadLogs() {
    try {
      var data = await withBusy('Читаем логи демона по SSH…', function () {
        return api('/api/logs', { conn: connPayload() });
      });
      if (!data.ok) {
        $('logsBox').textContent = data.error || 'Не удалось получить логи.';
        return;
      }
      $('logsBox').textContent = data.log || '(пусто)';
      state.logsLoaded = true;
    } catch (err) {
      $('logsBox').textContent = err.message;
    }
  }

  async function updateAssets() {
    hideMsg($('assetsMsg'));
    $('assetsLog').classList.remove('hidden');
    $('assetsLog').textContent = 'Скачиваем daemon/ и dist/ из GitHub…';
    try {
      var data = await withBusy('Скачиваем ассеты с GitHub…', function () {
        return api('/api/assets/update', {});
      });
      if (data.output) {
        $('assetsLog').textContent = data.output;
      }
      renderAssets(data.assets);
      if (data.ok) {
        showMsg($('assetsMsg'), 'ok', 'Ассеты обновлены и сохранены в кэш.');
      } else {
        showMsg($('assetsMsg'), 'err', data.error || 'Не удалось обновить ассеты.');
      }
    } catch (err) {
      showMsg($('assetsMsg'), 'err', err.message);
    }
  }

  async function checkRelease() {
    hideMsg($('assetsMsg'));
    try {
      var data = await withBusy('Проверяем последний релиз GitHub…', function () {
        return api('/api/assets/check', {});
      });
      if (!data.ok) {
        showMsg($('assetsMsg'), 'warn', data.error || 'Не удалось проверить релизы.');
        return;
      }
      var version = state.boot && state.boot.assets ? state.boot.assets.daemonVersion : '';
      showMsg($('assetsMsg'), 'ok', 'Последний релиз: ' + data.tag + (version ? ' · установленный демон v' + version : ''));
    } catch (err) {
      showMsg($('assetsMsg'), 'err', err.message);
    }
  }

  function switchTab(name) {
    Array.prototype.forEach.call(document.querySelectorAll('.tab'), function (tab) {
      tab.classList.toggle('active', tab.dataset.tab === name);
    });
    Array.prototype.forEach.call(document.querySelectorAll('.tab-panel'), function (panel) {
      panel.classList.toggle('active', panel.id === 'tab-' + name);
    });
    if (name === 'clean' && !state.scan && $('host').value.trim()) {
      loadScan();
    }
    if (name === 'logs' && !state.logsLoaded) {
      loadLogs();
    }
  }

  function heartbeat() {
    fetch('/api/heartbeat', { method: 'POST', keepalive: true, cache: 'no-store' }).catch(function () {});
  }

  function bindEvents() {
    $('statusBtn').addEventListener('click', checkStatus);
    $('refreshStatusBtn').addEventListener('click', checkStatus);
    $('discoverBtn').addEventListener('click', discoverTVs);
    $('installBtn').addEventListener('click', runInstall);
    $('restartBtn').addEventListener('click', function () { runControl('restart', 'Перезапуск демона'); });
    $('stopBtn').addEventListener('click', function () { runControl('stop', 'Остановка демона'); });
    $('uninstallBtn').addEventListener('click', function () { runControl('uninstall', 'Удаление с ТВ'); });
    $('scanBtn').addEventListener('click', loadScan);
    $('cleanBtn').addEventListener('click', runClean);
    $('loadLogsBtn').addEventListener('click', loadLogs);
    $('updateAssetsBtn').addEventListener('click', updateAssets);
    $('checkReleaseBtn').addEventListener('click', checkRelease);

    Array.prototype.forEach.call(document.querySelectorAll('.tab'), function (tab) {
      tab.addEventListener('click', function () { switchTab(tab.dataset.tab); });
    });

    $('authMode').addEventListener('change', function () {
      syncAuthRows();
      saveConn();
    });

    ['host', 'port', 'user', 'keyPath'].forEach(function (id) {
      $(id).addEventListener('input', function () {
        saveConn();
        updateLogsLink();
      });
    });

    window.addEventListener('pagehide', function (event) {
      if (event.persisted) {
        return;
      }
      fetch('/api/close?token=' + encodeURIComponent(TOKEN), { method: 'POST', keepalive: true }).catch(function () {});
    });
  }

  bindEvents();
  syncAuthRows();
  loadBootstrap();
  heartbeat();
  window.setInterval(heartbeat, 3000);
})();
