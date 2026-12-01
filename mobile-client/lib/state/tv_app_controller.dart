import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../models/daemon_logs.dart';
import '../models/discovered_tv.dart';
import '../models/tv_connection.dart';
import '../models/tv_status.dart';
import '../services/browser_service.dart';
import '../services/github_updater_service.dart';
import '../services/settings_service.dart';
import '../services/tv_discovery_service.dart';
import '../services/tv_http_service.dart';
import '../services/tv_ssh_service.dart';

enum MessageLevel { success, info, warning, error }

class ActionMessage {
  const ActionMessage(
    this.text, {
    bool isError = false,
    MessageLevel? level,
  }) : level = level ?? (isError ? MessageLevel.error : MessageLevel.success);

  final String text;
  final MessageLevel level;

  bool get isError => level == MessageLevel.error;
}

class TvAppController extends ChangeNotifier {
  TvAppController({
    SettingsService? settingsService,
    TvSshService? sshService,
    GithubUpdaterService? updaterService,
    TvDiscoveryService? discoveryService,
    TvHttpService? httpService,
    BrowserService? browserService,
  })  : _settingsService = settingsService ?? SettingsService(),
        _ssh = sshService ?? TvSshService(),
        _updater = updaterService ?? GithubUpdaterService(),
        _discovery = discoveryService ?? TvDiscoveryService(),
        _http = httpService ?? TvHttpService(),
        _browser = browserService ?? BrowserService();

  final SettingsService _settingsService;
  final TvSshService _ssh;
  final GithubUpdaterService _updater;
  final TvDiscoveryService _discovery;
  final TvHttpService _http;
  final BrowserService _browser;

  final hostController = TextEditingController();
  final portController = TextEditingController(text: '22');
  final userController = TextEditingController(text: 'root');
  final keyPathController = TextEditingController();
  final passwordController = TextEditingController(text: 'alpine');

  int _currentTab = 0;
  int get currentTab => _currentTab;

  // Spoiler states: all collapsed by default so screen is calm and uncluttered.
  bool _connectExpanded = false;
  bool get connectExpanded => _connectExpanded;
  bool _statusExpanded = false;
  bool get statusExpanded => _statusExpanded;
  bool _installExpanded = false;
  bool get installExpanded => _installExpanded;
  bool _githubExpanded = false;
  bool get githubExpanded => _githubExpanded;
  bool _logsExpanded = false;
  bool get logsExpanded => _logsExpanded;

  String _authMode = 'auto';
  String get authMode => _authMode;

  List<String> _recentHosts = const [];
  List<String> get recentHosts => _recentHosts;

  String? _subnetHint;
  String? get subnetHint => _subnetHint;

  bool _discovering = false;
  bool get discovering => _discovering;
  List<DiscoveredTv> _discoveredTvs = const [];
  List<DiscoveredTv> get discoveredTvs => _discoveredTvs;
  String? _discoveryError;
  String? get discoveryError => _discoveryError;
  bool _discoveryRan = false;
  bool get discoveryRan => _discoveryRan;

  bool _checkingStatus = false;
  bool get checkingStatus => _checkingStatus;
  TvStatus? _status;
  TvStatus? get status => _status;
  String? _statusError;
  String? get statusError => _statusError;

  bool _copyDaemon = true;
  bool get copyDaemon => _copyDaemon;
  bool _setupAutostart = true;
  bool get setupAutostart => _setupAutostart;
  bool _startDaemon = true;
  bool get startDaemon => _startDaemon;
  bool _installIpk = false;
  bool get installIpk => _installIpk;
  bool _launchApp = true;
  bool get launchApp => _launchApp;
  bool _userChangedInstallIpk = false;

  bool _installing = false;
  bool get installing => _installing;
  String _installStepText = '';
  String get installStepText => _installStepText;
  String _installLog = '';
  String get installLog => _installLog;
  bool _installSuccess = false;
  bool get installSuccess => _installSuccess;

  PayloadAssets? _assets;
  PayloadAssets? get assets => _assets;
  bool _syncingAssets = false;
  bool get syncingAssets => _syncingAssets;
  bool _checkingRelease = false;
  bool get checkingRelease => _checkingRelease;
  String? _latestReleaseTag;
  String? get latestReleaseTag => _latestReleaseTag;
  String _assetLog = '';
  String get assetLog => _assetLog;

  Map<String, dynamic>? _scanData;
  Map<String, dynamic>? get scanData => _scanData;
  bool _scanning = false;
  bool get scanning => _scanning;
  bool _cleaning = false;
  bool get cleaning => _cleaning;
  bool _savingAutostart = false;
  bool get savingAutostart => _savingAutostart;
  String? _scanError;
  String? get scanError => _scanError;
  Map<String, dynamic>? _lastCleanResult;
  Map<String, dynamic>? get lastCleanResult => _lastCleanResult;
  bool _autoScannedCleanTab = false;

  final Set<String> selectedTargets = <String>{};
  final Set<String> selectedOrphans = <String>{};
  final Set<String> selectedCloseApps = <String>{};
  final Set<String> selectedRemoveApps = <String>{};
  final Set<String> selectedServices = <String>{};
  bool _dropCaches = false;
  bool get dropCaches => _dropCaches;

  final Map<String, bool> autostartEnabled = <String, bool>{};
  final Map<String, bool> _autostartOriginal = <String, bool>{};

  String _logsSource = 'http';
  String get logsSource => _logsSource;
  int _logLinesLimit = 200;
  int get logLinesLimit => _logLinesLimit;
  bool _onlyErrorsInLogs = false;
  bool get onlyErrorsInLogs => _onlyErrorsInLogs;
  bool _autoRefreshLogs = false;
  bool get autoRefreshLogs => _autoRefreshLogs;
  bool _loadingLogs = false;
  bool get loadingLogs => _loadingLogs;
  DaemonLogsSnapshot? _httpLogs;
  DaemonLogsSnapshot? get httpLogs => _httpLogs;
  String _sshLogs = '';
  String get sshLogs => _sshLogs;
  String? _logsError;
  String? get logsError => _logsError;
  bool _autoLoadedLogsTab = false;
  Timer? _logsTimer;

  String _lastCommittedHost = '';
  bool _disposed = false;

  bool get isAnyBusy =>
      _discovering ||
      _checkingStatus ||
      _installing ||
      _syncingAssets ||
      _checkingRelease ||
      _scanning ||
      _cleaning ||
      _savingAutostart ||
      _loadingLogs;

  String get host => hostController.text.trim();

  TvConnection get connection => TvConnection(
        host: host,
        port: int.tryParse(portController.text.trim()) ?? 22,
        user: userController.text.trim().isEmpty
            ? 'root'
            : userController.text.trim(),
        authMode: _authMode,
        keyPath: keyPathController.text.trim().isEmpty
            ? null
            : keyPathController.text.trim(),
        password: passwordController.text,
      );

  Future<void> initialize() async {
    final saved = await _settingsService.load();
    if (_disposed) {
      return;
    }
    if (saved.host.isNotEmpty) {
      hostController.text = saved.host;
      _lastCommittedHost = saved.host;
    }
    if (saved.port > 0) {
      portController.text = '${saved.port}';
    }
    if (saved.user.isNotEmpty) {
      userController.text = saved.user;
    }
    if (saved.authMode.isNotEmpty) {
      _authMode = saved.authMode;
    }
    if (saved.keyPath.isNotEmpty) {
      keyPathController.text = saved.keyPath;
    }
    _recentHosts = saved.recentHosts;
    _notify();

    _discovery.detectLocalSubnetHint().then((hint) {
      if (_disposed || hint == null) {
        return;
      }
      _subnetHint = hint;
      _notify();
    });

    try {
      final loaded = await _updater.loadAssets();
      if (!_disposed) {
        _assets = loaded;
        _notify();
      }
    } catch (_) {
      /* ошибка загрузки ассетов не блокирует старт */
    }
  }

  void setConnectExpanded(bool value) {
    _connectExpanded = value;
    _notify();
  }

  void setStatusExpanded(bool value) {
    _statusExpanded = value;
    _notify();
  }

  void setInstallExpanded(bool value) {
    _installExpanded = value;
    _notify();
  }

  void setGithubExpanded(bool value) {
    _githubExpanded = value;
    _notify();
  }

  void setLogsExpanded(bool value) {
    _logsExpanded = value;
    _notify();
    if (value &&
        host.isNotEmpty &&
        _httpLogs == null &&
        _sshLogs.isEmpty &&
        !_loadingLogs &&
        !_autoLoadedLogsTab) {
      _autoLoadedLogsTab = true;
      loadLogs(quiet: true);
    }
  }

  void openConnectSetup() {
    _connectExpanded = true;
    switchTab(0);
  }

  void openInstallSetup() {
    _installExpanded = true;
    switchTab(0);
  }

  void switchTab(int index) {
    if (index < 0 || index > 2 || _currentTab == index) {
      return;
    }
    _currentTab = index;
    _syncLogsTimer();
    _notify();

    if (index == 1 &&
        host.isNotEmpty &&
        _scanData == null &&
        !_scanning &&
        !_autoScannedCleanTab) {
      _autoScannedCleanTab = true;
      scanTv();
    } else if (index == 2 &&
        host.isNotEmpty &&
        _httpLogs == null &&
        _sshLogs.isEmpty &&
        !_loadingLogs &&
        !_autoLoadedLogsTab) {
      _autoLoadedLogsTab = true;
      loadLogs(quiet: true);
    }
  }

  Future<void> saveSettings({String? recordHost}) {
    var recent = List<String>.from(_recentHosts);
    final candidate = recordHost?.trim();
    if (candidate != null && candidate.isNotEmpty) {
      recent.remove(candidate);
      recent.insert(0, candidate);
      if (recent.length > 5) {
        recent = recent.sublist(0, 5);
      }
      _recentHosts = recent;
    }
    return _settingsService.save(SavedSettings(
      host: host,
      port: int.tryParse(portController.text.trim()) ?? 22,
      user: userController.text.trim().isEmpty
          ? 'root'
          : userController.text.trim(),
      authMode: _authMode,
      keyPath: keyPathController.text.trim(),
      recentHosts: recent,
    ));
  }

  void onHostEdited() {
    final current = host;
    if (current != _lastCommittedHost) {
      _lastCommittedHost = current;
      _resetHostBoundState();
    }
    saveSettings();
    _notify();
  }

  void setHost(String value, {bool resetState = false}) {
    hostController.text = value;
    _lastCommittedHost = value.trim();
    if (resetState) {
      _resetHostBoundState();
    }
    saveSettings();
    _notify();
  }

  void _resetHostBoundState() {
    _status = null;
    _statusError = null;
    _scanData = null;
    _scanError = null;
    autostartEnabled.clear();
    _autostartOriginal.clear();
    _httpLogs = null;
    _sshLogs = '';
    _logsError = null;
    _autoScannedCleanTab = false;
    _autoLoadedLogsTab = false;
    _syncLogsTimer();
  }

  void setAuthMode(String mode) {
    _authMode = mode;
    if (mode == 'key' && passwordController.text == 'alpine') {
      passwordController.clear();
    } else if (mode != 'key' && passwordController.text.isEmpty) {
      passwordController.text = 'alpine';
    }
    saveSettings();
    _notify();
  }

  void setInstallOption({
    bool? copyDaemon,
    bool? setupAutostart,
    bool? startDaemon,
    bool? installIpk,
    bool? launchApp,
  }) {
    if (copyDaemon != null) {
      _copyDaemon = copyDaemon;
    }
    if (setupAutostart != null) {
      _setupAutostart = setupAutostart;
    }
    if (startDaemon != null) {
      _startDaemon = startDaemon;
    }
    if (installIpk != null) {
      _installIpk = installIpk;
      _userChangedInstallIpk = true;
    }
    if (launchApp != null) {
      _launchApp = launchApp;
    }
    _notify();
  }

  void applyInstallPreset({required bool fullInstall}) {
    _copyDaemon = true;
    _setupAutostart = true;
    _startDaemon = true;
    _installIpk = fullInstall;
    _launchApp = fullInstall;
    _userChangedInstallIpk = true;
    _notify();
  }

  Future<ActionMessage?> discoverTVs() async {
    if (_discovering) {
      return null;
    }
    _discovering = true;
    _discoveryError = null;
    _notify();
    try {
      final list = await _discovery.discoverTVs();
      if (_disposed) {
        return null;
      }
      _discoveredTvs = list;
      _discoveryRan = true;
      if (list.isEmpty) {
        return const ActionMessage(
          'ТВ не ответили на поиск в сети. Укажите IP вручную.',
          level: MessageLevel.warning,
        );
      }
      return ActionMessage(
        'Найдено устройств в сети: ${list.length}',
        level: MessageLevel.info,
      );
    } catch (err) {
      if (_disposed) {
        return null;
      }
      _discoveryError = _errorText(err);
      _discoveryRan = true;
      return ActionMessage(
        'Ошибка поиска ТВ: ${_errorText(err)}',
        level: MessageLevel.error,
      );
    } finally {
      if (!_disposed) {
        _discovering = false;
        _notify();
      }
    }
  }

  Future<ActionMessage?> pickKey() async {
    try {
      final result = await FilePicker.platform.pickFiles(withData: true);
      if (result == null || result.files.isEmpty) {
        return null;
      }
      final picked = result.files.first;
      final base = await getApplicationSupportDirectory();
      final keysDir = Directory('${base.path}/keys');
      if (!await keysDir.exists()) {
        await keysDir.create(recursive: true);
      }
      final safeName = picked.name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
      final target = File('${keysDir.path}/$safeName');
      if (picked.bytes != null) {
        await target.writeAsBytes(picked.bytes!, flush: true);
      } else if (picked.path != null) {
        final source = File(picked.path!);
        if (!await source.exists()) {
          throw Exception('Не удалось прочитать выбранный файл ключа.');
        }
        await source.copy(target.path);
      } else {
        throw Exception('Не удалось прочитать выбранный файл ключа.');
      }
      if (_disposed) {
        return null;
      }
      keyPathController.text = target.path;
      _authMode = 'key';
      await saveSettings();
      _notify();
      return const ActionMessage('SSH-ключ сохранён в приложении.');
    } catch (err) {
      return ActionMessage(
        'Не удалось выбрать ключ: ${_errorText(err)}',
        level: MessageLevel.error,
      );
    }
  }

  Future<ActionMessage> checkStatus({bool silent = false}) async {
    final conn = connection;
    if (conn.host.isEmpty) {
      return const ActionMessage(
        'Сначала укажите IP-адрес телевизора.',
        level: MessageLevel.warning,
      );
    }
    await saveSettings();
    _checkingStatus = true;
    _statusError = null;
    _notify();
    try {
      final st = await _ssh.fetchStatus(conn);
      if (_disposed) {
        return const ActionMessage('');
      }
      _status = st;
      if (!st.appInstalled && !_userChangedInstallIpk) {
        _installIpk = true;
      }
      await saveSettings(recordHost: conn.host);
      _notify();
      final label = st.model.isNotEmpty ? st.model : st.uname;
      return ActionMessage('Подключено к ТВ: $label');
    } catch (err) {
      final msg = _errorText(err);
      if (!_disposed) {
        _statusError = msg;
        _notify();
      }
      return ActionMessage(msg, level: MessageLevel.error);
    } finally {
      if (!_disposed) {
        _checkingStatus = false;
        _notify();
      }
    }
  }

  Future<ActionMessage> install() async {
    final loadedAssets = _assets;
    if (loadedAssets == null) {
      return const ActionMessage(
        'Ассеты установки ещё не загружены.',
        level: MessageLevel.warning,
      );
    }
    if (!_copyDaemon && !_setupAutostart && !_startDaemon && !_installIpk) {
      return const ActionMessage(
        'Выберите хотя бы один шаг установки.',
        level: MessageLevel.warning,
      );
    }
    final conn = connection;
    if (conn.host.isEmpty) {
      return const ActionMessage(
        'Сначала укажите IP-адрес телевизора.',
        level: MessageLevel.warning,
      );
    }
    await saveSettings();

    _installing = true;
    _installSuccess = false;
    _installStepText = 'Подключаемся к ТВ по SSH…';
    _installLog = '';
    _statusError = null;
    _notify();

    try {
      final log = await _ssh.install(
        conn,
        loadedAssets,
        InstallOptions(
          copyDaemon: _copyDaemon,
          setupAutostart: _setupAutostart,
          startDaemon: _startDaemon,
          installIpk: _installIpk,
          launchApp: _launchApp,
        ),
        onProgress: (text) {
          if (_disposed) {
            return;
          }
          final lines = text
              .trim()
              .split('\n')
              .where((line) => line.trim().isNotEmpty)
              .toList();
          _installLog = text;
          if (lines.isNotEmpty) {
            _installStepText = lines.last.trim();
          }
          _notify();
        },
      );
      if (_disposed) {
        return const ActionMessage('');
      }
      _installLog = log;
      _installSuccess = true;
      _installStepText = 'Установка завершена';
      await saveSettings(recordHost: conn.host);

      try {
        final st = await _ssh.fetchStatus(conn);
        if (!_disposed) {
          _status = st;
        }
      } catch (_) {
        /* статус можно обновить отдельно */
      }
      _notify();
      return const ActionMessage('Установка на ТВ завершена успешно!');
    } catch (err) {
      final msg = _errorText(err);
      if (!_disposed) {
        _installLog =
            '$_installLog${_installLog.isEmpty ? '' : '\n'}\nОШИБКА: $msg';
        _installStepText = 'Ошибка установки';
        _notify();
      }
      return ActionMessage(msg, level: MessageLevel.error);
    } finally {
      if (!_disposed) {
        _installing = false;
        _notify();
      }
    }
  }

  Future<ActionMessage> controlDaemon(String action, String label) async {
    final conn = connection;
    if (conn.host.isEmpty) {
      return const ActionMessage(
        'Сначала укажите IP-адрес телевизора.',
        level: MessageLevel.warning,
      );
    }
    await saveSettings();
    _installing = true;
    _installStepText = '$label…';
    _statusError = null;
    _notify();

    try {
      final output = await _ssh.control(conn, action);
      if (_disposed) {
        return const ActionMessage('');
      }
      _installLog = output.trim();
      _installSuccess = true;
      try {
        final st = await _ssh.fetchStatus(conn);
        if (!_disposed) {
          _status = st;
        }
      } catch (_) {
        /* игнорируем */
      }
      _notify();
      return ActionMessage('$label: выполнено.');
    } catch (err) {
      final msg = _errorText(err);
      if (!_disposed) {
        _installLog =
            '$_installLog${_installLog.isEmpty ? '' : '\n'}\nОШИБКА: $msg';
        _notify();
      }
      return ActionMessage(msg, level: MessageLevel.error);
    } finally {
      if (!_disposed) {
        _installing = false;
        _notify();
      }
    }
  }

  Future<ActionMessage> syncAssets() async {
    _syncingAssets = true;
    _notify();
    try {
      final result = await _updater.syncFromGithub();
      if (_disposed) {
        return const ActionMessage('');
      }
      _assets = result.assets;
      _assetLog = result.log;
      _notify();
      return const ActionMessage('Ассеты успешно обновлены с GitHub!');
    } catch (err) {
      return ActionMessage(_errorText(err), level: MessageLevel.error);
    } finally {
      if (!_disposed) {
        _syncingAssets = false;
        _notify();
      }
    }
  }

  Future<ActionMessage> checkRelease() async {
    _checkingRelease = true;
    _notify();
    try {
      final tag = await _updater.latestReleaseTag();
      if (_disposed) {
        return const ActionMessage('');
      }
      _latestReleaseTag = tag;
      _notify();
      return ActionMessage(
        tag == null
            ? 'В репозитории пока нет опубликованных релизов.'
            : 'Последний релиз GitHub: $tag',
        level: tag == null ? MessageLevel.info : MessageLevel.success,
      );
    } catch (err) {
      return ActionMessage(_errorText(err), level: MessageLevel.error);
    } finally {
      if (!_disposed) {
        _checkingRelease = false;
        _notify();
      }
    }
  }

  Future<ActionMessage> resetAssetsCache() async {
    _syncingAssets = true;
    _notify();
    try {
      final bundled = await _updater.clearCache();
      if (_disposed) {
        return const ActionMessage('');
      }
      _assets = bundled;
      _assetLog = 'Кэш GitHub очищен. Используются встроенные файлы APK.';
      _notify();
      return const ActionMessage(
        'Кэш очищен — используются встроенные файлы APK.',
        level: MessageLevel.info,
      );
    } catch (err) {
      return ActionMessage(_errorText(err), level: MessageLevel.error);
    } finally {
      if (!_disposed) {
        _syncingAssets = false;
        _notify();
      }
    }
  }

  List<Map<String, dynamic>> scanList(String key) {
    final raw = _scanData?[key];
    if (raw is! List) {
      return const [];
    }
    return raw
        .whereType<Map>()
        .map((item) => item.cast<String, dynamic>())
        .toList();
  }

  /// Note: daemon's getServices() already includes only active processes (no 'running' key).
  List<Map<String, dynamic>> get runningServices =>
      scanList('services').where((s) => s['running'] != false).toList();

  double get totalServicesRssKB => runningServices.fold<double>(
      0, (sum, s) => sum + ((s['rssKB'] as num?)?.toDouble() ?? 0));

  int get totalOsProcessCount {
    final extras = _scanData?['extras'];
    if (extras is Map) {
      return (extras['processCount'] as num?)?.toInt() ?? 0;
    }
    return 0;
  }

  List<Map<String, dynamic>> get autostartItems => scanList('autostart');

  int get autostartDirtyCount {
    var dirty = 0;
    for (final item in autostartItems) {
      final id = '${item['id']}';
      final cur = autostartEnabled[id] ?? (item['enabled'] != false);
      final orig = _autostartOriginal[id] ?? (item['enabled'] != false);
      if (cur != orig) {
        dirty++;
      }
    }
    return dirty;
  }

  int get autostartNewlyDisabledCount {
    var count = 0;
    for (final item in autostartItems) {
      final id = '${item['id']}';
      final cur = autostartEnabled[id] ?? (item['enabled'] != false);
      final orig = _autostartOriginal[id] ?? (item['enabled'] != false);
      if (!cur && orig) {
        count++;
      }
    }
    return count;
  }

  int get autostartNewlyEnabledCount {
    var count = 0;
    for (final item in autostartItems) {
      final id = '${item['id']}';
      final cur = autostartEnabled[id] ?? (item['enabled'] != false);
      final orig = _autostartOriginal[id] ?? (item['enabled'] != false);
      if (cur && !orig) {
        count++;
      }
    }
    return count;
  }

  bool get autostartHasDangerDisable {
    for (final item in autostartItems) {
      final id = '${item['id']}';
      final cur = autostartEnabled[id] ?? (item['enabled'] != false);
      final orig = _autostartOriginal[id] ?? (item['enabled'] != false);
      if (!cur && orig && (id == 'btmngr' || item['risk'] == 'danger')) {
        return true;
      }
    }
    return false;
  }

  void toggleAutostart(String id, bool enabled) {
    autostartEnabled[id] = enabled;
    _notify();
  }

  void resetAutostartChanges() {
    autostartEnabled
      ..clear()
      ..addAll(_autostartOriginal);
    _notify();
  }

  Future<ActionMessage> saveAutostart() async {
    if (autostartDirtyCount == 0) {
      return const ActionMessage(
        'Изменений в автозапуске нет.',
        level: MessageLevel.info,
      );
    }
    final conn = connection;
    if (conn.host.isEmpty) {
      return const ActionMessage(
        'Сначала укажите IP-адрес телевизора.',
        level: MessageLevel.warning,
      );
    }
    final disabled = <String>[];
    for (final item in autostartItems) {
      final id = '${item['id']}';
      if (!(autostartEnabled[id] ?? (item['enabled'] != false))) {
        disabled.add(id);
      }
    }

    _savingAutostart = true;
    _notify();
    try {
      final resp = await _ssh.saveAutostart(conn, disabled);
      if (_disposed) {
        return const ActionMessage('');
      }
      final stopped = resp['stopped'] is List ? resp['stopped'] as List : [];
      final errors = resp['errors'] is List ? resp['errors'] as List : [];
      if (resp['ok'] == false && errors.isEmpty) {
        throw Exception('${resp['error'] ?? 'Не удалось сохранить автозапуск.'}');
      }
      await scanTv();
      if (errors.isNotEmpty) {
        return ActionMessage(
          'Автозапуск сохранён с предупреждениями: ${errors.join('; ')}',
          level: MessageLevel.warning,
        );
      }
      return ActionMessage(
        'Автозапуск обновлён: отключено ${disabled.length}${stopped.isNotEmpty ? ', остановлено ${stopped.length}' : ''}.',
      );
    } catch (err) {
      return ActionMessage(_errorText(err), level: MessageLevel.error);
    } finally {
      if (!_disposed) {
        _savingAutostart = false;
        _notify();
      }
    }
  }

  Map<String, dynamic>? scanStorage(String id) {
    for (final item in scanList('storage')) {
      if ('${item['id']}' == id) {
        return item;
      }
    }
    return null;
  }

  Map<String, dynamic>? scanTargetById(String id) {
    for (final item in scanList('targets')) {
      if ('${item['id']}' == id) {
        return item;
      }
    }
    return null;
  }

  int get selectedCleanCount =>
      selectedTargets.length +
      selectedOrphans.length +
      selectedCloseApps.length +
      selectedRemoveApps.length +
      selectedServices.length +
      (_dropCaches ? 1 : 0);

  double get estimatedFlashFreedKB {
    double total = 0;
    for (final t in scanList('targets')) {
      if (selectedTargets.contains('${t['id']}')) {
        total += (t['sizeKB'] as num?)?.toDouble() ?? 0;
      }
    }
    for (final o in scanList('orphans')) {
      if (selectedOrphans.contains('${o['id']}')) {
        total += (o['sizeKB'] as num?)?.toDouble() ?? 0;
      }
    }
    for (final a in scanList('apps')) {
      if (selectedRemoveApps.contains('${a['id']}')) {
        total += (a['sizeKB'] as num?)?.toDouble() ?? 0;
      }
    }
    return total;
  }

  double get estimatedRamFreedKB {
    double total = 0;
    for (final a in scanList('running')) {
      if (selectedCloseApps.contains('${a['id']}')) {
        total += (a['rssKB'] as num?)?.toDouble() ?? 0;
      }
    }
    for (final s in runningServices) {
      if (selectedServices.contains('${s['id']}')) {
        total += (s['rssKB'] as num?)?.toDouble() ?? 0;
      }
    }
    if (_dropCaches) {
      final mem = _scanData?['memory'];
      if (mem is Map) {
        total += ((mem['cachedKB'] as num?)?.toDouble() ?? 0) +
            ((mem['buffersKB'] as num?)?.toDouble() ?? 0);
      }
    }
    return total;
  }

  double get safeJunkTotalKB {
    double total = 0;
    for (final t in scanList('targets')) {
      if (t['enabled'] != false && t['risk'] == 'safe') {
        total += (t['sizeKB'] as num?)?.toDouble() ?? 0;
      }
    }
    for (final o in scanList('orphans')) {
      if (o['enabled'] != false) {
        total += (o['sizeKB'] as num?)?.toDouble() ?? 0;
      }
    }
    return total;
  }

  void toggleTarget(String id, bool selected) {
    if (selected) {
      selectedTargets.add(id);
    } else {
      selectedTargets.remove(id);
    }
    _notify();
  }

  void toggleAllSafeTargets() {
    final safeIds = scanList('targets')
        .where((t) => t['enabled'] != false && t['risk'] == 'safe')
        .map((t) => '${t['id']}')
        .toList();
    if (safeIds.isNotEmpty && selectedTargets.length == safeIds.length) {
      selectedTargets.clear();
    } else {
      selectedTargets
        ..clear()
        ..addAll(safeIds);
    }
    _notify();
  }

  void toggleOrphan(String id, bool selected) {
    if (selected) {
      selectedOrphans.add(id);
    } else {
      selectedOrphans.remove(id);
    }
    _notify();
  }

  void toggleAllOrphans() {
    final deletable = scanList('orphans')
        .where((o) => o['enabled'] != false)
        .map((o) => '${o['id']}')
        .toList();
    if (deletable.isNotEmpty && selectedOrphans.length == deletable.length) {
      selectedOrphans.clear();
    } else {
      selectedOrphans
        ..clear()
        ..addAll(deletable);
    }
    _notify();
  }

  void toggleCloseApp(String id, bool selected) {
    if (selected) {
      selectedCloseApps.add(id);
    } else {
      selectedCloseApps.remove(id);
    }
    _notify();
  }

  void toggleAllRunningApps() {
    final ids = scanList('running').map((a) => '${a['id']}').toList();
    if (ids.isNotEmpty && selectedCloseApps.length == ids.length) {
      selectedCloseApps.clear();
    } else {
      selectedCloseApps
        ..clear()
        ..addAll(ids);
    }
    _notify();
  }

  void toggleRemoveApp(String id, bool selected) {
    if (selected) {
      selectedRemoveApps.add(id);
    } else {
      selectedRemoveApps.remove(id);
    }
    _notify();
  }

  void toggleService(String id, bool selected) {
    if (selected) {
      selectedServices.add(id);
    } else {
      selectedServices.remove(id);
    }
    _notify();
  }

  void toggleAllSafeServices() {
    final safeIds = runningServices
        .where((s) => s['risk'] != 'danger')
        .map((s) => '${s['id']}')
        .toList();
    if (safeIds.isNotEmpty &&
        safeIds.every((id) => selectedServices.contains(id))) {
      selectedServices.removeAll(safeIds);
    } else {
      selectedServices.addAll(safeIds);
    }
    _notify();
  }

  void setDropCaches(bool value) {
    _dropCaches = value;
    _notify();
  }

  void selectSafePreset() {
    selectedTargets
      ..clear()
      ..addAll(scanList('targets')
          .where((t) => t['enabled'] != false && t['risk'] == 'safe')
          .map((t) => '${t['id']}'));
    selectedOrphans
      ..clear()
      ..addAll(scanList('orphans')
          .where((o) => o['enabled'] != false)
          .map((o) => '${o['id']}'));
    selectedCloseApps.clear();
    selectedRemoveApps.clear();
    selectedServices.clear();
    _dropCaches = true;
    _notify();
  }

  void clearCleanSelections() {
    selectedTargets.clear();
    selectedOrphans.clear();
    selectedCloseApps.clear();
    selectedRemoveApps.clear();
    selectedServices.clear();
    _dropCaches = false;
    _notify();
  }

  Future<ActionMessage?> scanTv() async {
    final conn = connection;
    if (conn.host.isEmpty) {
      _scanError = 'Сначала укажите IP-адрес телевизора.';
      _notify();
      return const ActionMessage(
        'Сначала укажите IP-адрес телевизора.',
        level: MessageLevel.warning,
      );
    }
    await saveSettings();
    _scanning = true;
    _scanError = null;
    _notify();
    try {
      final scan = await _ssh.scan(conn);
      if (_disposed) {
        return null;
      }
      if (scan['ok'] != true) {
        throw Exception(
            '${scan['error'] ?? 'Демон вернул ошибку сканирования.'}');
      }
      _scanData = scan;
      selectedTargets.clear();
      for (final target in scanList('targets')) {
        if (target['enabled'] != false && target['risk'] == 'safe') {
          selectedTargets.add('${target['id']}');
        }
      }
      selectedOrphans.clear();
      selectedCloseApps.clear();
      selectedRemoveApps.clear();
      selectedServices.clear();
      _dropCaches = false;

      autostartEnabled.clear();
      _autostartOriginal.clear();
      for (final item in scanList('autostart')) {
        final id = '${item['id']}';
        final enabled = item['enabled'] != false;
        autostartEnabled[id] = enabled;
        _autostartOriginal[id] = enabled;
      }

      await saveSettings(recordHost: conn.host);
      _notify();
      return null;
    } catch (err) {
      final msg = _friendlyScanError(_errorText(err));
      if (!_disposed) {
        _scanError = msg;
        _notify();
      }
      return ActionMessage(msg, level: MessageLevel.error);
    } finally {
      if (!_disposed) {
        _scanning = false;
        _notify();
      }
    }
  }

  Future<ActionMessage> cleanTv() async {
    if (selectedCleanCount == 0) {
      return const ActionMessage(
        'Выберите хотя бы один пункт для очистки.',
        level: MessageLevel.warning,
      );
    }
    final conn = connection;
    _cleaning = true;
    _notify();
    try {
      final request = <String, dynamic>{
        'targets': selectedTargets.toList(),
        'orphans': selectedOrphans.toList(),
        'closeApps': selectedCloseApps.toList(),
        'removeApps': selectedRemoveApps.toList(),
        'services': selectedServices.toList(),
        'dropCaches': _dropCaches,
      };
      final result = await _ssh.clean(conn, request);
      if (_disposed) {
        return const ActionMessage('');
      }
      if (result['ok'] == false) {
        throw Exception('${result['error'] ?? 'Очистка завершилась ошибкой.'}');
      }
      _lastCleanResult = result;
      _notify();
      await scanTv();
      return const ActionMessage('Очистка ТВ успешно выполнена!');
    } catch (err) {
      return ActionMessage(_errorText(err), level: MessageLevel.error);
    } finally {
      if (!_disposed) {
        _cleaning = false;
        _notify();
      }
    }
  }

  void setLogsSource(String source) {
    if (_logsSource == source) {
      return;
    }
    _logsSource = source;
    _logsError = null;
    if (source != 'http' && _autoRefreshLogs) {
      _autoRefreshLogs = false;
    }
    _syncLogsTimer();
    _notify();
    if (host.isNotEmpty) {
      loadLogs();
    }
  }

  void setLogLinesLimit(int lines) {
    if (_logLinesLimit == lines) {
      return;
    }
    _logLinesLimit = lines;
    _notify();
    if (host.isNotEmpty && _logsSource == 'http') {
      loadLogs();
    }
  }

  void setOnlyErrorsInLogs(bool value) {
    _onlyErrorsInLogs = value;
    _notify();
  }

  void setAutoRefreshLogs(bool enabled) {
    _autoRefreshLogs = enabled;
    if (enabled && _logsSource != 'http') {
      _logsSource = 'http';
    }
    _syncLogsTimer();
    _notify();
  }

  void _syncLogsTimer() {
    _logsTimer?.cancel();
    _logsTimer = null;
    if (_autoRefreshLogs &&
        _currentTab == 2 &&
        _logsSource == 'http' &&
        host.isNotEmpty) {
      _logsTimer = Timer.periodic(const Duration(seconds: 5), (_) {
        if (!_disposed && !_loadingLogs) {
          loadLogs(quiet: true);
        }
      });
    }
  }

  Future<ActionMessage?> loadLogs({bool quiet = false}) async {
    if (host.isEmpty) {
      _logsError = 'Укажите IP-адрес телевизора на вкладке «Подкл. / Уст.».';
      _notify();
      return quiet
          ? null
          : const ActionMessage(
              'Сначала укажите IP-адрес телевизора.',
              level: MessageLevel.warning,
            );
    }
    _loadingLogs = true;
    if (!quiet) {
      _logsError = null;
    }
    _notify();
    try {
      if (_logsSource == 'http') {
        final snapshot = await _http.fetchLogs(host, lines: _logLinesLimit);
        if (_disposed) {
          return null;
        }
        _httpLogs = snapshot;
        _logsError = null;
        await saveSettings(recordHost: host);
      } else {
        final raw = await _ssh.readLogs(connection);
        if (_disposed) {
          return null;
        }
        _sshLogs = raw;
        _logsError = null;
        await saveSettings(recordHost: host);
      }
      _notify();
      return null;
    } catch (err) {
      final msg = _errorText(err);
      if (!_disposed) {
        _logsError = msg;
        _notify();
      }
      return quiet ? null : ActionMessage(msg, level: MessageLevel.error);
    } finally {
      if (!_disposed) {
        _loadingLogs = false;
        _notify();
      }
    }
  }

  Future<bool> openWebLogsInBrowser() {
    if (host.isEmpty) {
      return Future.value(false);
    }
    return _browser.openUrl('http://$host:9989/');
  }

  String _friendlyScanError(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('econnrefused') && lower.contains('9988')) {
      return 'Демон очистки не запущен на ТВ (127.0.0.1:9988). Перейдите на вкладку «Подкл. / Уст.» и запустите его.';
    }
    return raw;
  }

  String _errorText(Object err) {
    final text = err.toString();
    return text.startsWith('Exception: ') ? text.substring(11) : text;
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _logsTimer?.cancel();
    hostController.dispose();
    portController.dispose();
    userController.dispose();
    keyPathController.dispose();
    passwordController.dispose();
    _updater.dispose();
    _discovery.dispose();
    _http.dispose();
    super.dispose();
  }
}
