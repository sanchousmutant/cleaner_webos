import 'package:flutter/material.dart';

import '../models/discovered_tv.dart';
import '../state/tv_app_controller.dart';
import '../utils/format.dart';
import '../widgets/common_widgets.dart';
import '../widgets/section_card.dart';

class ConnectInstallPage extends StatefulWidget {
  const ConnectInstallPage({
    super.key,
    required this.controller,
    required this.onMessage,
  });

  final TvAppController controller;
  final ValueChanged<ActionMessage?> onMessage;

  @override
  State<ConnectInstallPage> createState() => _ConnectInstallPageState();
}

class _ConnectInstallPageState extends State<ConnectInstallPage> {
  bool _obscurePassword = true;
  bool _authExpanded = false;
  bool _userExpandedAuth = false;
  bool _showPortUser = false;
  bool _showInstallLog = false;

  TvAppController get c => widget.controller;

  bool get _shouldShowAuthPanel {
    if (_userExpandedAuth) {
      return _authExpanded;
    }
    if (c.statusError != null || c.host.isEmpty) {
      return true;
    }
    if (c.status != null) {
      return false;
    }
    return false;
  }

  void _toggleAuthPanel() {
    setState(() {
      final currentlyVisible = _shouldShowAuthPanel;
      _userExpandedAuth = true;
      _authExpanded = !currentlyVisible;
    });
  }

  String _authSummary() {
    final user = c.userController.text.trim().isEmpty
        ? 'root'
        : c.userController.text.trim();
    final port = c.portController.text.trim().isEmpty
        ? '22'
        : c.portController.text.trim();
    final modeLabel = c.authMode == 'key'
        ? 'SSH-ключ'
        : c.authMode == 'password'
            ? 'Пароль'
            : 'Авто (ключ / alpine)';
    return '$user · порт $port · $modeLabel';
  }

  String _keyBaseName(String path) {
    final normalized = path.replaceAll('\\', '/');
    final idx = normalized.lastIndexOf('/');
    return idx >= 0 ? normalized.substring(idx + 1) : normalized;
  }

  String _friendlyErrorHint(String err) {
    final lower = err.toLowerCase();
    if (lower.contains('авторизац') ||
        lower.contains('ключ') ||
        lower.contains('auth')) {
      return '$err\n\nПодсказка: в Homebrew Channel по умолчанию логин root и пароль alpine (либо PEM-ключ из ~/.ssh).';
    }
    if (lower.contains('нет подключения') ||
        lower.contains('превышено время') ||
        lower.contains('timeout') ||
        lower.contains('refused')) {
      return '$err\n\nПодсказка: проверьте, что ТВ включён, находится в той же Wi-Fi сети, а в Homebrew Channel активирован SSH Server.';
    }
    return err;
  }

  Future<void> _confirmAndUninstall() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Удалить с телевизора?'),
        content: const Text(
          'С телевизора будут удалены фоновый демон, автозапуск и приложение «Очистка ТВ».',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text(
              'Удалить',
              style: TextStyle(color: Color(0xFFFD312E)),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      setState(() => _showInstallLog = true);
      final msg = await c.controlDaemon('uninstall', 'Удаление с ТВ');
      widget.onMessage(msg);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 28),
      children: [
        _connectionCard(),
        _statusCard(),
        _installCard(),
      ],
    );
  }

  Widget _connectionCard() {
    final busy = c.checkingStatus || c.installing || c.discovering;
    final ipHint = c.subnetHint != null
        ? 'Например, ${c.subnetHint!.replaceAll('x', '120')}'
        : '192.168.1.120';
    final showAuth = _shouldShowAuthPanel;

    final String summary;
    final StatusTone pillTone;
    final String pillLabel;
    if (c.host.isEmpty) {
      summary = 'IP не указан · нажмите для настройки или поиска ТВ';
      pillTone = StatusTone.neutral;
      pillLabel = 'Не задан';
    } else if (c.statusError != null) {
      summary = '${c.host} · ошибка подключения';
      pillTone = StatusTone.error;
      pillLabel = 'Ошибка';
    } else if (c.status != null) {
      summary = '${c.host} · ${_authSummary()}';
      pillTone = StatusTone.ok;
      pillLabel = 'Подключено';
    } else {
      summary = c.subnetHint != null
          ? '${c.host} · сеть ${c.subnetHint}'
          : '${c.host} · нажмите для проверки';
      pillTone = StatusTone.neutral;
      pillLabel = 'Настроен';
    }

    return SectionCard(
      title: 'Подключение к ТВ',
      icon: Icons.wifi_tethering,
      subtitle: summary,
      subtitleColor:
          c.statusError != null ? const Color(0xFFFFB4B2) : null,
      collapsible: true,
      expanded: c.connectExpanded,
      onToggle: c.setConnectExpanded,
      trailing: StatusPill(label: pillLabel, tone: pillTone),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (c.statusError != null)
            MessageBanner(
              text: _friendlyErrorHint(c.statusError!),
              tone: StatusTone.error,
              icon: Icons.error_outline,
              actionLabel: 'Повторить',
              onAction: c.isAnyBusy
                  ? null
                  : () => c.checkStatus().then(widget.onMessage),
              secondaryLabel: showAuth ? null : 'Параметры входа',
              onSecondary: showAuth
                  ? null
                  : () => setState(() {
                        _userExpandedAuth = true;
                        _authExpanded = true;
                      }),
            ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: c.hostController,
                  keyboardType: TextInputType.url,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    labelText: 'IP-адрес или имя ТВ',
                    hintText: ipHint,
                    prefixIcon: const Icon(Icons.tv_outlined,
                        size: 20, color: Color(0xFF9A9791)),
                    suffixIcon: c.host.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Очистить IP',
                            icon: const Icon(Icons.close,
                                size: 18, color: Color(0xFF9A9791)),
                            onPressed: () => c.setHost('', resetState: true),
                          ),
                  ),
                  onChanged: (_) => c.onHostEdited(),
                  onSubmitted: (_) {
                    if (!busy) {
                      c.checkStatus().then(widget.onMessage);
                    }
                  },
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 48,
                child: OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () async {
                          FocusScope.of(context).unfocus();
                          final msg = await c.discoverTVs();
                          widget.onMessage(msg);
                        },
                  icon: Icon(
                    c.discovering ? Icons.hourglass_top : Icons.radar,
                    size: 17,
                  ),
                  label: Text(c.discovering ? 'Поиск…' : 'Найти ТВ'),
                ),
              ),
            ],
          ),
          if (c.recentHosts.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final recent in c.recentHosts)
                  SelectChip(
                    label: recent,
                    selected: recent == c.host,
                    icon: Icons.history,
                    onTap: busy
                        ? null
                        : () {
                            c.setHost(recent, resetState: recent != c.host);
                          },
                  ),
              ],
            ),
          ],
          if (c.discoveryRan) ...[
            const SizedBox(height: 10),
            _discoveredSection(),
          ],
          const SizedBox(height: 12),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: _toggleAuthPanel,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFF141413),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF2E2E2C)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.key_outlined,
                      size: 17, color: Color(0xFF9A9791)),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Параметры входа (SSH)',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFFF0ECE4),
                          ),
                        ),
                        Text(
                          _authSummary(),
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: Color(0xFF8A8781),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    showAuth ? Icons.expand_less : Icons.expand_more,
                    color: const Color(0xFF9A9791),
                  ),
                ],
              ),
            ),
          ),
          if (showAuth) ...[
            const SizedBox(height: 12),
            _authModeChips(),
            if (c.authMode != 'password') ...[
              const SizedBox(height: 10),
              _keyPickerTile(),
            ],
            const SizedBox(height: 10),
            TextField(
              controller: c.passwordController,
              obscureText: _obscurePassword,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                labelText: c.authMode == 'key'
                    ? 'Пароль-фраза ключа (если есть)'
                    : 'Пароль SSH',
                helperText: c.authMode == 'key'
                    ? 'Оставьте пустым для ключа без пароля'
                    : 'По умолчанию alpine (не сохраняется на диск)',
                suffixIcon: IconButton(
                  tooltip: _obscurePassword ? 'Показать' : 'Скрыть',
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 20,
                    color: const Color(0xFF9A9791),
                  ),
                  onPressed: () =>
                      setState(() => _obscurePassword = !_obscurePassword),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => _showPortUser = !_showPortUser),
                icon: Icon(
                  _showPortUser ? Icons.expand_less : Icons.tune,
                  size: 16,
                ),
                label: Text(_showPortUser
                    ? 'Скрыть порт и пользователя'
                    : 'Изменить порт (${c.portController.text}) или логин (${c.userController.text})'),
              ),
            ),
            if (_showPortUser) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: c.userController,
                      textInputAction: TextInputAction.next,
                      decoration:
                          const InputDecoration(labelText: 'Пользователь'),
                      onChanged: (_) => c.saveSettings(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: c.portController,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.done,
                      decoration: const InputDecoration(labelText: 'Порт'),
                      onChanged: (_) => c.saveSettings(),
                    ),
                  ),
                ],
              ),
            ],
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: busy
                  ? null
                  : () {
                      FocusScope.of(context).unfocus();
                      c.checkStatus().then(widget.onMessage);
                    },
              icon: Icon(
                c.checkingStatus ? Icons.sync : Icons.power_settings_new,
                size: 19,
              ),
              label: Text(c.checkingStatus
                  ? 'Проверяем подключение…'
                  : 'Подключиться и проверить ТВ'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _discoveredSection() {
    if (c.discoveryError != null) {
      return MessageBanner(
        text: 'Поиск в сети не удался: ${c.discoveryError}',
        tone: StatusTone.warn,
        icon: Icons.wifi_off,
      );
    }
    if (c.discoveredTvs.isEmpty) {
      return const MessageBanner(
        text:
            'Телевизоры не ответили на SSDP-поиск. Посмотрите IP в настройках сети на ТВ и введите вручную.',
        tone: StatusTone.neutral,
        icon: Icons.info_outline,
      );
    }
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF101010),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF2E2E2C)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Найденные устройства (нажмите для выбора):',
            style: TextStyle(
              color: Color(0xFF9A9791),
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          for (final DiscoveredTv tv in c.discoveredTvs)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Material(
                color: tv.ip == c.host
                    ? const Color(0xFFFD312E).withOpacity(0.14)
                    : const Color(0xFF1B1B1A),
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: c.isAnyBusy
                      ? null
                      : () {
                          c.setHost(tv.ip, resetState: tv.ip != c.host);
                          c.checkStatus().then(widget.onMessage);
                        },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 11, vertical: 9),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: tv.ip == c.host
                            ? const Color(0xFFFD312E)
                            : const Color(0xFF2E2E2C),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          tv.isLgWebOs ? Icons.tv : Icons.devices_other,
                          size: 18,
                          color: tv.isLgWebOs
                              ? const Color(0xFFFD312E)
                              : const Color(0xFF9A9791),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tv.displayTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                tv.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: Color(0xFF8A8781),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (tv.isLgWebOs)
                          const StatusPill(
                            label: 'LG webOS',
                            tone: StatusTone.ok,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _authModeChips() {
    const modes = <MapEntry<String, String>>[
      MapEntry('auto', 'Авто'),
      MapEntry('password', 'Пароль'),
      MapEntry('key', 'SSH-ключ'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Способ входа',
          style: TextStyle(
            fontSize: 12,
            color: Color(0xFF9A9791),
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            for (var i = 0; i < modes.length; i++) ...[
              Expanded(
                child: SelectChip(
                  label: modes[i].value,
                  selected: c.authMode == modes[i].key,
                  centered: true,
                  onTap: () => c.setAuthMode(modes[i].key),
                ),
              ),
              if (i < modes.length - 1) const SizedBox(width: 8),
            ],
          ],
        ),
      ],
    );
  }

  Widget _keyPickerTile() {
    final path = c.keyPathController.text.trim();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF0D0D0D),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF3B3B39)),
      ),
      child: Row(
        children: [
          const Icon(Icons.vpn_key_outlined,
              size: 18, color: Color(0xFF9A9791)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Приватный PEM-ключ',
                  style: TextStyle(fontSize: 11, color: Color(0xFF9A9791)),
                ),
                Text(
                  path.isEmpty ? 'Файл не выбран' : _keyBaseName(path),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: path.isEmpty
                        ? const Color(0xFF6E6B66)
                        : const Color(0xFFF0ECE4),
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => c.pickKey().then(widget.onMessage),
            child: Text(path.isEmpty ? 'Выбрать' : 'Заменить'),
          ),
        ],
      ),
    );
  }

  Widget _statusCard() {
    final status = c.status;
    final readyForClean = status != null &&
        status.webosbrew &&
        status.daemonFiles &&
        status.ping != null &&
        status.appInstalled;

    final String summary;
    final StatusTone pillTone;
    final String pillLabel;
    if (status == null) {
      summary = 'Нажмите, чтобы проверить модель, демон и автозапуск';
      pillTone = StatusTone.neutral;
      pillLabel = 'Не проверено';
    } else if (readyForClean) {
      summary =
          '${status.model.isNotEmpty ? status.model : 'ТВ'} · Демон v${status.ping!.version} · App v${status.appVersion}';
      pillTone = StatusTone.ok;
      pillLabel = 'Готово';
    } else {
      summary =
          '${status.model.isNotEmpty ? status.model : 'ТВ'} · требуется установка или запуск';
      pillTone = StatusTone.warn;
      pillLabel = 'Настроить';
    }

    return SectionCard(
      title: 'Состояние ТВ',
      icon: Icons.monitor_heart_outlined,
      subtitle: summary,
      collapsible: true,
      expanded: c.statusExpanded,
      onToggle: c.setStatusExpanded,
      trailing: StatusPill(label: pillLabel, tone: pillTone),
      child: status == null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Статус ещё не получен. Проверьте подключение, чтобы увидеть модель, версию демона, автозапуск и приложение.',
                  style: TextStyle(
                    color: Color(0xFF9A9791),
                    fontSize: 12.5,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: c.isAnyBusy
                        ? null
                        : () {
                            if (c.host.isEmpty) {
                              c.setConnectExpanded(true);
                            }
                            c.checkStatus().then(widget.onMessage);
                          },
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('Проверить состояние ТВ'),
                  ),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!status.webosbrew)
                  const MessageBanner(
                    text:
                        'Каталог webosbrew не найден. Убедитесь, что на ТВ установлен Homebrew Channel с root-доступом.',
                    tone: StatusTone.warn,
                    icon: Icons.warning_amber_rounded,
                  )
                else if (!readyForClean)
                  MessageBanner(
                    text:
                        'На ТВ не всё настроено для работы. Используйте установку ниже (пресет «Полная установка»).',
                    tone: StatusTone.warn,
                    icon: Icons.build_circle_outlined,
                    actionLabel: 'Открыть установку',
                    onAction: () {
                      c.applyInstallPreset(fullInstall: true);
                      c.setInstallExpanded(true);
                    },
                  )
                else
                  MessageBanner(
                    text: 'Демон и приложение готовы к работе.',
                    tone: StatusTone.ok,
                    icon: Icons.check_circle_outline,
                    actionLabel: 'Открыть пульт очистки',
                    onAction: () => c.switchTab(1),
                  ),
                ResponsiveTwoColumnGrid(
                  children: [
                    InfoTile(
                      label: 'Модель',
                      value: status.model.isNotEmpty
                          ? status.model
                          : 'не определена',
                      sub: status.sdkVersion.isNotEmpty
                          ? 'webOS SDK ${status.sdkVersion}'
                          : null,
                      valueColor: status.model.isNotEmpty
                          ? const Color(0xFFC8F4DA)
                          : const Color(0xFFFFB4B2),
                    ),
                    InfoTile(
                      label: 'Root / webosbrew',
                      value: status.webosbrew ? 'найден' : 'не найден',
                      sub: status.uptimeSec > 0
                          ? 'ТВ включён ${formatDuration(status.uptimeSec)}'
                          : null,
                      valueColor: status.webosbrew
                          ? const Color(0xFFC8F4DA)
                          : const Color(0xFFFFB4B2),
                    ),
                    InfoTile(
                      label: 'Демон :9988',
                      value: status.ping == null
                          ? 'не запущен'
                          : 'v${status.ping!.version} · работает',
                      sub: status.ping != null
                          ? 'PID ${status.ping!.pid}'
                          : 'нужен запуск',
                      valueColor: status.ping != null
                          ? const Color(0xFFC8F4DA)
                          : const Color(0xFFFFB4B2),
                    ),
                    InfoTile(
                      label: 'Автозапуск',
                      value: status.runPartsOk ? 'настроен' : 'не настроен',
                      sub: status.runPartsOk
                          ? '70-cleanerdaemon'
                          : 'при включении ТВ',
                      valueColor: status.runPartsOk
                          ? const Color(0xFFC8F4DA)
                          : const Color(0xFFFFB4B2),
                    ),
                    InfoTile(
                      label: 'Приложение на ТВ',
                      value: status.appInstalled
                          ? 'v${status.appVersion}'
                          : 'не установлено',
                      sub: 'com.sancho.cleaner',
                      valueColor: status.appInstalled
                          ? const Color(0xFFC8F4DA)
                          : const Color(0xFFFFB4B2),
                    ),
                    InfoTile(
                      label: 'Веб-логи :9989',
                      value:
                          status.logPing != null ? 'доступны' : 'недоступны',
                      sub: status.logPing != null ? 'порт 9989 открыт' : null,
                      valueColor: status.logPing != null
                          ? const Color(0xFFC8F4DA)
                          : const Color(0xFFFFB4B2),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: c.isAnyBusy
                        ? null
                        : () => c.checkStatus().then(widget.onMessage),
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('Обновить статус'),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _installCard() {
    final busy = c.installing || c.checkingStatus;
    final assets = c.assets;
    final fullPresetSelected = c.copyDaemon &&
        c.setupAutostart &&
        c.startDaemon &&
        c.installIpk &&
        c.launchApp;
    final updateDaemonPresetSelected = c.copyDaemon &&
        c.setupAutostart &&
        c.startDaemon &&
        !c.installIpk;

    return SectionCard(
      title: 'Установка и управление',
      icon: Icons.system_update_alt,
      collapsible: true,
      expanded: c.installExpanded,
      onToggle: c.setInstallExpanded,
      subtitle: assets == null
          ? 'Загрузка встроенных файлов…'
          : 'Демон v${assets.daemonVersion.isEmpty ? '—' : assets.daemonVersion} · ${assets.source == 'bundled' ? 'встроенный в APK' : 'из GitHub'}',
      trailing: StatusPill(
        label: c.installing ? 'Установка…' : 'Скрипты и IPK',
        tone: c.installing ? StatusTone.warn : StatusTone.neutral,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: SelectChip(
                  label: 'Полная установка',
                  selected: fullPresetSelected,
                  centered: true,
                  onTap: busy
                      ? null
                      : () => c.applyInstallPreset(fullInstall: true),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SelectChip(
                  label: 'Обновить демон',
                  selected: updateDaemonPresetSelected,
                  centered: true,
                  onTap: busy
                      ? null
                      : () => c.applyInstallPreset(fullInstall: false),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _stepTile(
            value: c.copyDaemon,
            onChanged: busy ? null : (v) => c.setInstallOption(copyDaemon: v),
            title: 'Загрузить файлы демона',
            subtitle: 'cleaner-daemon.js, start.sh, stop.sh (без SFTP)',
          ),
          _stepTile(
            value: c.setupAutostart,
            onChanged:
                busy ? null : (v) => c.setInstallOption(setupAutostart: v),
            title: 'Настроить автозапуск',
            subtitle: 'Автоматический старт демона при включении ТВ',
          ),
          _stepTile(
            value: c.startDaemon,
            onChanged: busy ? null : (v) => c.setInstallOption(startDaemon: v),
            title: 'Запустить / перезапустить демон',
            subtitle: 'Проверка портов 9988 и 9989 после запуска',
          ),
          _stepTile(
            value: c.installIpk,
            onChanged: busy ? null : (v) => c.setInstallOption(installIpk: v),
            title: 'Установить приложение на ТВ (.ipk)',
            subtitle: assets == null
                ? 'Файлы ещё загружаются'
                : 'Пакет ${assets.ipkName}',
          ),
          _stepTile(
            value: c.launchApp,
            onChanged: busy ? null : (v) => c.setInstallOption(launchApp: v),
            title: 'Открыть приложение после установки',
            subtitle: 'Запустит «Очистка ТВ» на экране телевизора',
          ),
          if (c.installing) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF101010),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFFD312E)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const LinearProgressIndicator(
                    minHeight: 4,
                    backgroundColor: Color(0xFF2B2B29),
                    valueColor:
                        AlwaysStoppedAnimation<Color>(Color(0xFFFD312E)),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    c.installStepText.isEmpty
                        ? 'Выполняется… Не выключайте телевизор.'
                        : c.installStepText,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFFF0ECE4),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: busy
                  ? null
                  : () async {
                      FocusScope.of(context).unfocus();
                      setState(() => _showInstallLog = true);
                      final msg = await c.install();
                      widget.onMessage(msg);
                    },
              icon: const Icon(Icons.download_done, size: 19),
              label: Text(
                  c.installing ? 'Установка на ТВ…' : 'Установить на ТВ'),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () async {
                          setState(() => _showInstallLog = true);
                          final msg = await c.controlDaemon(
                              'restart', 'Перезапуск демона');
                          widget.onMessage(msg);
                        },
                  icon: const Icon(Icons.restart_alt, size: 17),
                  label: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Рестарт'),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () async {
                          setState(() => _showInstallLog = true);
                          final msg = await c.controlDaemon(
                              'stop', 'Остановка демона');
                          widget.onMessage(msg);
                        },
                  icon: const Icon(Icons.stop_circle_outlined, size: 17),
                  label: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Стоп'),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: busy ? null : _confirmAndUninstall,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFFF9C9A),
                    side: const BorderSide(color: Color(0xFF6B2630)),
                  ),
                  icon: const Icon(Icons.delete_outline, size: 17),
                  label: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Удалить'),
                  ),
                ),
              ),
            ],
          ),
          if (c.installLog.isNotEmpty) ...[
            const SizedBox(height: 10),
            InkWell(
              onTap: () => setState(() => _showInstallLog = !_showInstallLog),
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Icon(
                      _showInstallLog ? Icons.expand_less : Icons.expand_more,
                      size: 18,
                      color: const Color(0xFF9A9791),
                    ),
                    const SizedBox(width: 6),
                    const Text(
                      'Журнал установки',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF9A9791),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_showInstallLog) ...[
              const SizedBox(height: 6),
              ConsoleBox(text: c.installLog, maxHeight: 200),
            ],
          ],
        ],
      ),
    );
  }

  Widget _stepTile({
    required bool value,
    required ValueChanged<bool>? onChanged,
    required String title,
    required String subtitle,
  }) {
    return InkWell(
      onTap: onChanged == null ? null : () => onChanged(!value),
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Checkbox(
              value: value,
              onChanged:
                  onChanged == null ? null : (v) => onChanged(v ?? false),
              activeColor: const Color(0xFFFD312E),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFF0ECE4),
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Color(0xFF8A8781),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
