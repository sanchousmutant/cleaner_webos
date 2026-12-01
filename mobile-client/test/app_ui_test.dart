import 'dart:typed_data';

import 'package:cleaner_tv/main.dart';
import 'package:cleaner_tv/models/daemon_logs.dart';
import 'package:cleaner_tv/models/discovered_tv.dart';
import 'package:cleaner_tv/models/tv_connection.dart';
import 'package:cleaner_tv/models/tv_status.dart';
import 'package:cleaner_tv/services/browser_service.dart';
import 'package:cleaner_tv/services/github_updater_service.dart';
import 'package:cleaner_tv/services/settings_service.dart';
import 'package:cleaner_tv/services/tv_discovery_service.dart';
import 'package:cleaner_tv/services/tv_http_service.dart';
import 'package:cleaner_tv/services/tv_ssh_service.dart';
import 'package:cleaner_tv/state/tv_app_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeSettingsService implements SettingsService {
  SavedSettings stored = const SavedSettings(
    host: '192.168.1.50',
    port: 22,
    user: 'root',
    authMode: 'auto',
    keyPath: '',
    recentHosts: ['192.168.1.50'],
  );

  @override
  Future<SavedSettings> load() async => stored;

  @override
  Future<void> save(SavedSettings settings) async {
    stored = settings;
  }
}

class _FakeDiscoveryService implements TvDiscoveryService {
  @override
  Future<String?> detectLocalSubnetHint() async => '192.168.1.x';

  @override
  Future<List<DiscoveredTv>> discoverTVs({
    Duration waitDuration = const Duration(seconds: 3),
  }) async {
    return const [
      DiscoveredTv(
        ip: '192.168.1.77',
        name: 'LG OLED TV',
        model: 'OLED55C1',
        manufacturer: 'LG Electronics',
        location: 'http://192.168.1.77:1900/desc.xml',
        isLgWebOs: true,
      ),
    ];
  }

  @override
  void dispose() {}
}

class _FakeUpdaterService implements GithubUpdaterService {
  String currentSource = 'bundled';
  bool synced = false;

  PayloadAssets _buildAssets(String source, DateTime? updatedAt) {
    return PayloadAssets(
      daemon: Uint8List.fromList("var VERSION = '1.2.2';".codeUnits),
      startScript: Uint8List.fromList('#!/bin/sh\n'.codeUnits),
      stopScript: Uint8List.fromList('#!/bin/sh\n'.codeUnits),
      ipk: Uint8List.fromList([1, 2, 3, 4]),
      ipkName: 'com.sancho.cleaner_1.2.0_all.ipk',
      source: source,
      updatedAt: updatedAt,
    );
  }

  @override
  Future<PayloadAssets> loadAssets() async =>
      _buildAssets(currentSource, null);

  @override
  Future<AssetSyncResult> syncFromGithub() async {
    synced = true;
    currentSource = 'github';
    return AssetSyncResult(
      assets: _buildAssets('github', DateTime(2026, 12, 1, 10, 30)),
      log: 'Скачано: cleaner-daemon.js\nКэш сохранён.',
    );
  }

  @override
  Future<String?> latestReleaseTag() async => 'v1.3.0';

  @override
  Future<PayloadAssets> clearCache() async {
    currentSource = 'bundled';
    return _buildAssets('bundled', null);
  }

  @override
  void dispose() {}
}

class _FakeHttpService implements TvHttpService {
  @override
  Future<DaemonLogsSnapshot> fetchLogs(String host, {int lines = 200}) async {
    return const DaemonLogsSnapshot(
      version: '1.2.2',
      pid: 4242,
      uptimeSec: 320,
      tvUptimeSec: 1850,
      totalLines: 3,
      linesShown: 3,
      lines: [
        '[2026-12-01] listening on 127.0.0.1:9988',
        '[2026-12-01] clean done freed=2048KB errors=0',
        '[2026-12-01] ERROR failed sample test line',
      ],
      logText: 'line1\nline2\nline3',
      lastResult: {
        'freed': {'storageText': '2.0 МБ', 'ramText': '64 МБ'},
        'errors': [],
      },
    );
  }

  @override
  void dispose() {}
}

class _FakeBrowserService implements BrowserService {
  String? openedUrl;

  @override
  Future<bool> openUrl(String url) async {
    openedUrl = url;
    return true;
  }
}

class _FakeSshService implements TvSshService {
  bool cleanCalled = false;
  List<String>? savedDisabledAutostart;

  @override
  Future<TvStatus> fetchStatus(TvConnection connection) async {
    return const TvStatus(
      uname: 'Linux webOS',
      model: '42LB671V-ZF',
      sdkVersion: '1.4.0',
      firmware: '05.05.70',
      uptimeSec: 720,
      webosbrew: true,
      daemonFiles: true,
      runPartsOk: true,
      autostartLink: '/var/lib/webosbrew/cleaner/start.sh',
      ping: PingInfo(version: '1.2.2', pid: 1234, uptimeSec: 300),
      logPing: PingInfo(version: '1.2.2', pid: 1234, uptimeSec: 300),
      appInstalled: true,
      appVersion: '1.2.0',
    );
  }

  @override
  Future<String> install(
    TvConnection connection,
    PayloadAssets assets,
    InstallOptions options, {
    void Function(String text)? onProgress,
  }) async {
    onProgress?.call('[1/5] Проверка...\nDONE');
    return 'DONE';
  }

  @override
  Future<String> control(TvConnection connection, String action) async =>
      'OK: $action';

  @override
  Future<String> readLogs(TvConnection connection) async => 'SSH LOG LINE';

  @override
  Future<Map<String, dynamic>> scan(TvConnection connection) async {
    return {
      'ok': true,
      'ts': DateTime(2026, 12, 1, 10, 0).millisecondsSinceEpoch,
      'version': '1.2.2',
      'uptimeSec': 900,
      'load': [0.42, 0.35, 0.28],
      'extras': {'processCount': 142},
      'memory': {
        'totalKB': 1024000,
        'usedKB': 716800,
        'availableKB': 307200,
        'usedPct': 70,
        'cachedKB': 102400,
        'buffersKB': 20480,
        'swapTotalKB': 262144,
        'swapUsedKB': 65536,
      },
      'storage': [
        {
          'id': 'var',
          'totalKB': 512000,
          'usedKB': 256000,
          'freeKB': 256000,
          'usedPct': 50,
        },
        {
          'id': 'media',
          'totalKB': 2048000,
          'usedKB': 1024000,
          'freeKB': 1024000,
          'usedPct': 50,
        },
      ],
      'targets': [
        {
          'id': 'webappmgr_cache',
          'title': 'Кэш WebAppManager',
          'desc': 'Кэш web-приложений',
          'risk': 'safe',
          'enabled': true,
          'sizeKB': 20480,
          'count': 120,
        },
        {
          'id': 'tmp_files',
          'title': 'Временные файлы и логи',
          'desc': 'Файлы в /tmp',
          'risk': 'safe',
          'enabled': true,
          'sizeKB': 4096,
          'count': 15,
        },
      ],
      'orphans': [],
      'running': [
        {
          'id': 'youtube.leanback.v4',
          'title': 'YouTube',
          'pid': 888,
          'rssKB': 81920,
        },
      ],
      // Note: daemon getServices() omits 'running' field — verify both services show up!
      'services': [
        {
          'id': 'rdxd',
          'title': 'Телеметрия LG (rdxd)',
          'desc': 'Фоновая телеметрия LG',
          'pids': [310, 311],
          'rssKB': 16384,
          'enabled': false,
          'risk': 'warning',
        },
        {
          'id': 'btmngr',
          'title': 'Bluetooth (Magic Remote)',
          'desc': 'Magic Remote и аксессуары',
          'pids': [412],
          'rssKB': 12288,
          'enabled': false,
          'risk': 'danger',
        },
      ],
      'autostart': [
        {
          'id': 'initd:50-retroarch',
          'title': 'RetroArch',
          'desc': 'Скрипт автозапуска (50-retroarch)',
          'kind': 'initd',
          'enabled': true,
          'running': false,
          'rssKB': 0,
          'risk': 'safe',
        },
        {
          'id': 'rdxd',
          'title': 'Телеметрия LG (rdxd)',
          'desc': 'Фоновая телеметрия LG',
          'kind': 'service',
          'enabled': true,
          'running': true,
          'rssKB': 16384,
          'risk': 'safe',
        },
      ],
      'apps': [
        {
          'id': 'com.example.demo',
          'title': 'Demo App',
          'running': false,
          'sizeKB': 10240,
        },
      ],
    };
  }

  @override
  Future<Map<String, dynamic>> clean(
    TvConnection connection,
    Map<String, dynamic> request,
  ) async {
    cleanCalled = true;
    return {
      'ok': true,
      'freed': {
        'storageKB': 24576,
        'storageText': '24 МБ',
        'ramKB': 122880,
        'ramText': '120 МБ',
      },
      'results': [
        {
          'id': 'webappmgr_cache',
          'title': 'Кэш WebAppManager',
          'ok': true,
          'freedKB': 20480,
          'message': 'Очищено',
        },
      ],
      'errors': [],
    };
  }

  @override
  Future<Map<String, dynamic>> saveAutostart(
    TvConnection connection,
    List<String> disabledIds,
  ) async {
    savedDisabledAutostart = disabledIds;
    return {
      'ok': true,
      'disabled': disabledIds,
      'stopped': disabledIds,
      'errors': [],
    };
  }
}

TvAppController _createTestController({
  _FakeSettingsService? settings,
  _FakeSshService? ssh,
  _FakeUpdaterService? updater,
  _FakeDiscoveryService? discovery,
  _FakeHttpService? http,
  _FakeBrowserService? browser,
}) {
  return TvAppController(
    settingsService: settings ?? _FakeSettingsService(),
    sshService: ssh ?? _FakeSshService(),
    updaterService: updater ?? _FakeUpdaterService(),
    discoveryService: discovery ?? _FakeDiscoveryService(),
    httpService: http ?? _FakeHttpService(),
    browserService: browser ?? _FakeBrowserService(),
  );
}

void main() {
  testWidgets(
      'spoilers start collapsed, bright snacks work, services & autostart work on 360x740',
      (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ssh = _FakeSshService();
    final updater = _FakeUpdaterService();
    final browser = _FakeBrowserService();
    final controller = _createTestController(
      ssh: ssh,
      updater: updater,
      browser: browser,
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(CleanerTvApp(controller: controller));
    await tester.pumpAndSettle();

    // Page 1: spoilers start collapsed by default
    expect(find.text('ПОДКЛЮЧЕНИЕ К ТВ'), findsOneWidget);
    expect(find.text('СОСТОЯНИЕ ТВ'), findsOneWidget);
    expect(find.text('УСТАНОВКА И УПРАВЛЕНИЕ'), findsOneWidget);
    expect(find.text('Найти ТВ'), findsNothing);

    // Expand Connection spoiler -> discover & connect
    await tester.tap(find.text('ПОДКЛЮЧЕНИЕ К ТВ'));
    await tester.pumpAndSettle();
    expect(find.text('Найти ТВ'), findsOneWidget);

    await tester.tap(find.text('Найти ТВ'));
    await tester.pumpAndSettle();
    expect(find.text('LG OLED TV'), findsOneWidget);

    await tester.tap(find.text('LG OLED TV'));
    await tester.pumpAndSettle();
    expect(controller.host, '192.168.1.77');

    // Expand Status spoiler -> see TV model
    await tester.tap(find.text('СОСТОЯНИЕ ТВ'));
    await tester.pumpAndSettle();
    expect(find.text('42LB671V-ZF'), findsOneWidget);

    // Switch to Page 2: Пульт очистки (auto-scans)
    await tester.tap(find.text('Пульт очистки'));
    await tester.pumpAndSettle();
    expect(find.text('СНИМОК ПАМЯТИ ТВ'), findsOneWidget);
    expect(find.textContaining('Процессов: 142'), findsOneWidget);

    final cleanListView = find.descendant(
      of: find.byType(RefreshIndicator),
      matching: find.byType(Scrollable),
    );

    // Expand Background Processes spoiler -> verify services without 'running' key show up!
    await tester.scrollUntilVisible(
      find.text('ФОНОВЫЕ ПРОЦЕССЫ (2)'),
      150,
      scrollable: cleanListView,
    );
    await tester.drag(cleanListView, const Offset(0, -140));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ФОНОВЫЕ ПРОЦЕССЫ (2)'));
    await tester.pumpAndSettle();
    await tester.drag(cleanListView, const Offset(0, -140));
    await tester.pumpAndSettle();
    expect(find.text('Телеметрия LG (rdxd)'), findsWidgets);
    expect(find.textContaining('PID 310, 311'), findsOneWidget);

    // Expand Autostart spoiler -> toggle service off -> Save autostart
    await tester.scrollUntilVisible(
      find.text('АВТОЗАПУСК (2)'),
      150,
      scrollable: cleanListView,
    );
    await tester.drag(cleanListView, const Offset(0, -140));
    await tester.pumpAndSettle();
    await tester.tap(find.text('АВТОЗАПУСК (2)'));
    await tester.pumpAndSettle();
    await tester.drag(cleanListView, const Offset(0, -180));
    await tester.pumpAndSettle();
    expect(find.text('RetroArch'), findsOneWidget);

    await tester.tap(find.text('RetroArch'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Сохранить автозапуск (1)'),
      150,
      scrollable: cleanListView,
    );
    await tester.drag(cleanListView, const Offset(0, -120));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сохранить автозапуск (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Сохранить автозапуск?'), findsOneWidget);
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(ssh.savedDisabledAutostart, ['initd:50-retroarch']);

    // Run Clean (targets selected by default)
    await tester.tap(find.textContaining('Очистить (2)'));
    await tester.pumpAndSettle();
    expect(ssh.cleanCalled, isTrue);

    // Switch to Page 3: Git и логи -> spoilers start collapsed
    await tester.tap(find.text('Git и логи'));
    await tester.pumpAndSettle();
    expect(find.text('СИНХРОНИЗАЦИЯ С GITHUB'), findsOneWidget);
    expect(find.text('ЛОГИ ДЕМОНА НА ТВ'), findsOneWidget);
    expect(find.text('Скачать актуальные с GitHub'), findsNothing);

    // Expand GitHub sync spoiler & verify bright notification SnackBar
    await tester.tap(find.text('СИНХРОНИЗАЦИЯ С GITHUB'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Скачать актуальные с GitHub'));
    await tester.pumpAndSettle();
    expect(updater.synced, isTrue);
    expect(find.text('Ассеты успешно обновлены с GitHub!'), findsOneWidget);

    // Dismiss SnackBar via close button, collapse GitHub spoiler, then open Logs spoiler
    await tester.tap(find.byIcon(Icons.close).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('СИНХРОНИЗАЦИЯ С GITHUB'));
    await tester.pumpAndSettle();

    // Expand Logs spoiler
    await tester.ensureVisible(find.text('ЛОГИ ДЕМОНА НА ТВ'));
    await tester.tap(find.text('ЛОГИ ДЕМОНА НА ТВ'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Ошибки'));
    await tester.pumpAndSettle();
    expect(
        find.textContaining('listening on 127.0.0.1:9988'), findsOneWidget);

    await tester.tap(find.text('Ошибки'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ERROR failed sample test line'), findsOneWidget);
    expect(find.textContaining('listening on 127.0.0.1:9988'), findsNothing);

    await tester.ensureVisible(find.text('Открыть'));
    await tester.tap(find.text('Открыть'));
    await tester.pumpAndSettle();
    expect(browser.openedUrl, 'http://192.168.1.77:9989/');
  });

  testWidgets('narrow 320px viewport has no overflow errors with spoilers open',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = _createTestController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(CleanerTvApp(controller: controller));
    await tester.pumpAndSettle();

    await controller.checkStatus();
    controller.setConnectExpanded(true);
    controller.setStatusExpanded(true);
    controller.setInstallExpanded(true);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Пульт очистки'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Git и логи'));
    await tester.pumpAndSettle();
    controller.setGithubExpanded(true);
    controller.setLogsExpanded(true);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  test('editing host resets stale scan, status and logs', () async {
    final controller = _createTestController();
    addTearDown(controller.dispose);
    await controller.initialize();

    await controller.checkStatus();
    await controller.scanTv();
    await controller.loadLogs();
    expect(controller.status, isNotNull);
    expect(controller.scanData, isNotNull);
    expect(controller.httpLogs, isNotNull);

    controller.hostController.text = '192.168.1.99';
    controller.onHostEdited();

    expect(controller.status, isNull);
    expect(controller.scanData, isNull);
    expect(controller.httpLogs, isNull);
  });
}
