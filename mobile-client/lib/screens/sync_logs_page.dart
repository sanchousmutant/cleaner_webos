import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../state/tv_app_controller.dart';
import '../utils/format.dart';
import '../widgets/common_widgets.dart';
import '../widgets/section_card.dart';

class SyncLogsPage extends StatefulWidget {
  const SyncLogsPage({
    super.key,
    required this.controller,
    required this.onMessage,
  });

  final TvAppController controller;
  final ValueChanged<ActionMessage?> onMessage;

  @override
  State<SyncLogsPage> createState() => _SyncLogsPageState();
}

class _SyncLogsPageState extends State<SyncLogsPage> {
  final _logScrollController = ScrollController();

  TvAppController get c => widget.controller;

  @override
  void dispose() {
    _logScrollController.dispose();
    super.dispose();
  }

  String _formatDate(DateTime dt) {
    final local = dt.toLocal();
    final d = local.day.toString().padLeft(2, '0');
    final m = local.month.toString().padLeft(2, '0');
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$d.$m.${local.year} $hh:$mm';
  }

  String _currentLogsRawText() {
    if (c.logsSource == 'http') {
      final snap = c.httpLogs;
      if (snap == null) {
        return '';
      }
      final lines = _filteredLines(snap.lines);
      return lines.join('\n');
    }
    if (!c.onlyErrorsInLogs) {
      return c.sshLogs;
    }
    final lines = _filteredLines(c.sshLogs.split('\n'));
    return lines.join('\n');
  }

  List<String> _filteredLines(List<String> lines) {
    if (!c.onlyErrorsInLogs) {
      return lines;
    }
    final errPattern = RegExp(r'(error|ошибка|failed|\bfail\b)', caseSensitive: false);
    final ignoreZero = RegExp(r'\berrors=0\b', caseSensitive: false);
    return lines
        .where((line) => errPattern.hasMatch(line) && !ignoreZero.hasMatch(line))
        .toList();
  }

  Future<void> _copyText(String text, String okMessage) async {
    if (text.trim().isEmpty) {
      widget.onMessage(const ActionMessage('Нечего копировать.', isError: true));
      return;
    }
    await Clipboard.setData(ClipboardData(text: text));
    widget.onMessage(ActionMessage(okMessage));
  }

  Future<void> _openBrowserLogs() async {
    final url = 'http://${c.host}:9989/';
    final opened = await c.openWebLogsInBrowser();
    if (!opened) {
      await _copyText(url, 'Ссылка скопирована: $url');
    }
  }

  void _scrollLogsToBottom() {
    if (!_logScrollController.hasClients) {
      return;
    }
    _logScrollController.animateTo(
      _logScrollController.position.maxScrollExtent,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 28),
      children: [
        _githubSyncCard(),
        _logsCard(),
      ],
    );
  }

  Widget _githubSyncCard() {
    final assets = c.assets;
    final busy = c.syncingAssets || c.checkingRelease;
    final fromGithub = assets != null && assets.source != 'bundled';

    final String summary;
    if (assets == null) {
      summary = 'Загрузка встроенных файлов…';
    } else {
      final ver = assets.daemonVersion.isEmpty ? '—' : 'v${assets.daemonVersion}';
      summary =
          '${fromGithub ? 'GitHub кэш' : 'Встроенные в APK'} · демон $ver';
    }

    return SectionCard(
      title: 'Синхронизация с GitHub',
      icon: Icons.cloud_sync_outlined,
      subtitle: summary,
      collapsible: true,
      expanded: c.githubExpanded,
      onToggle: c.setGithubExpanded,
      trailing: assets == null
          ? null
          : StatusPill(
              label: fromGithub ? 'GitHub кэш' : 'Встроенные',
              tone: fromGithub ? StatusTone.ok : StatusTone.neutral,
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (assets == null)
            const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: Text(
                'Загрузка встроенных файлов…',
                style: TextStyle(color: Color(0xFF747A7E), fontSize: 13),
              ),
            )
          else
            ResponsiveTwoColumnGrid(
              children: [
                InfoTile(
                  label: 'Версия демона',
                  value: assets.daemonVersion.isEmpty
                      ? '—'
                      : 'v${assets.daemonVersion}',
                ),
                InfoTile(
                  label: 'Обновлено',
                  value: assets.updatedAt == null
                      ? 'из APK'
                      : _formatDate(assets.updatedAt!),
                ),
                InfoTile(
                  label: 'IPK-пакет',
                  value: assets.ipkName,
                ),
                InfoTile(
                  label: 'Релиз GitHub',
                  value: c.latestReleaseTag ?? 'не проверялся',
                ),
              ],
            ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: busy ? null : () => c.syncAssets().then(widget.onMessage),
              icon: Icon(
                c.syncingAssets ? Icons.sync : Icons.cloud_download_outlined,
                size: 19,
              ),
              label: Text(
                c.syncingAssets
                    ? 'Скачиваем с GitHub…'
                    : 'Скачать актуальные с GitHub',
              ),
            ),
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () => c.checkRelease().then(widget.onMessage),
                  icon: const Icon(Icons.new_releases_outlined, size: 17),
                  label: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Проверить релиз'),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: busy || !fromGithub
                      ? null
                      : () => c.resetAssetsCache().then(widget.onMessage),
                  icon: const Icon(Icons.restore, size: 17),
                  label: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Сбросить кэш'),
                  ),
                ),
              ),
            ],
          ),
          if (c.assetLog.isNotEmpty) ...[
            const SizedBox(height: 10),
            ConsoleBox(text: c.assetLog, maxHeight: 150),
          ],
        ],
      ),
    );
  }

  Widget _logsCard() {
    final host = c.host;
    final webUrl = 'http://$host:9989/';
    final snap = c.httpLogs;

    final String summary;
    final StatusTone pillTone;
    final String pillLabel;
    if (host.isEmpty) {
      summary = 'Укажите IP телевизора для просмотра журнала';
      pillTone = StatusTone.neutral;
      pillLabel = 'Нет ТВ';
    } else if (c.logsError != null) {
      summary = '${c.logsSource == 'http' ? 'HTTP :9989' : 'SSH'} · ошибка чтения';
      pillTone = StatusTone.error;
      pillLabel = 'Ошибка';
    } else if (c.logsSource == 'http' && snap != null) {
      summary = 'HTTP :9989 · ${snap.linesShown} из ${snap.totalLines} строк';
      pillTone = StatusTone.ok;
      pillLabel = ':9989';
    } else if (c.logsSource == 'ssh' && c.sshLogs.isNotEmpty) {
      summary = 'Загружены по SSH';
      pillTone = StatusTone.ok;
      pillLabel = 'SSH';
    } else {
      summary =
          '${c.logsSource == 'http' ? 'HTTP :9989' : 'По SSH'} · нажмите для просмотра';
      pillTone = StatusTone.neutral;
      pillLabel = c.logsSource == 'http' ? ':9989' : 'SSH';
    }

    return SectionCard(
      title: 'Логи демона на ТВ',
      icon: Icons.receipt_long_outlined,
      subtitle: summary,
      collapsible: true,
      expanded: c.logsExpanded,
      onToggle: c.setLogsExpanded,
      trailing: StatusPill(label: pillLabel, tone: pillTone),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (host.isEmpty)
            MessageBanner(
              text:
                  'IP-адрес телевизора не указан. Настройте подключение на первой вкладке.',
              tone: StatusTone.neutral,
              icon: Icons.tv_off,
              actionLabel: 'Перейти к подключению',
              onAction: c.openConnectSetup,
            )
          else ...[
            Row(
              children: [
                Expanded(
                  child: _ModePill(
                    label: 'HTTP :9989',
                    subtitle: 'быстро, без SSH',
                    selected: c.logsSource == 'http',
                    onTap: () => c.setLogsSource('http'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _ModePill(
                    label: 'По SSH',
                    subtitle: 'tail + last-result',
                    selected: c.logsSource == 'ssh',
                    onTap: () => c.setLogsSource('ssh'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFF101010),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF2E2E2C)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.public, size: 17, color: Color(0xFF9A9791)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      webUrl,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        color: Color(0xFFD8D3CA),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Скопировать ссылку',
                    visualDensity: VisualDensity.compact,
                    onPressed: () =>
                        _copyText(webUrl, 'Ссылка $webUrl скопирована'),
                    icon: const Icon(Icons.copy, size: 17),
                  ),
                  TextButton(
                    onPressed: _openBrowserLogs,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('Открыть'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ElevatedButton.icon(
                  onPressed: c.loadingLogs
                      ? null
                      : () async {
                          final msg = await c.loadLogs();
                          if (msg != null) {
                            widget.onMessage(msg);
                          }
                        },
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 13),
                  ),
                  icon: Icon(
                    c.loadingLogs ? Icons.sync : Icons.refresh,
                    size: 17,
                  ),
                  label: Text(c.loadingLogs ? 'Загрузка…' : 'Обновить'),
                ),
                if (c.logsSource == 'http')
                  SelectChip(
                    label: 'Авто 5с',
                    icon: Icons.autorenew,
                    pill: true,
                    selected: c.autoRefreshLogs,
                    onTap: () => c.setAutoRefreshLogs(!c.autoRefreshLogs),
                  ),
                SelectChip(
                  label: 'Ошибки',
                  icon: Icons.error_outline,
                  pill: true,
                  selected: c.onlyErrorsInLogs,
                  onTap: () => c.setOnlyErrorsInLogs(!c.onlyErrorsInLogs),
                ),
                OutlinedButton.icon(
                  onPressed: () => _copyText(
                    _currentLogsRawText(),
                    'Логи скопированы в буфер обмена.',
                  ),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 11),
                  ),
                  icon: const Icon(Icons.copy_all, size: 17),
                  label: const Text('Копировать'),
                ),
              ],
            ),
            if (c.logsSource == 'http') ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text(
                    'Строк:',
                    style: TextStyle(color: Color(0xFF9A9791), fontSize: 12),
                  ),
                  for (final limit in const [100, 200, 500])
                    SelectChip(
                      label: '$limit',
                      pill: true,
                      selected: c.logLinesLimit == limit,
                      onTap: () => c.setLogLinesLimit(limit),
                    ),
                  TextButton.icon(
                    onPressed: _scrollLogsToBottom,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.arrow_downward, size: 15),
                    label: const Text('Вниз'),
                  ),
                ],
              ),
            ],
            if (c.logsError != null) ...[
              const SizedBox(height: 10),
              MessageBanner(
                text: c.logsError!,
                tone: StatusTone.error,
                icon: Icons.error_outline,
                actionLabel: 'Повторить',
                onAction: c.loadingLogs
                    ? null
                    : () async {
                        final msg = await c.loadLogs();
                        if (msg != null) {
                          widget.onMessage(msg);
                        }
                      },
                secondaryLabel:
                    c.logsSource == 'http' ? 'Загрузить по SSH' : null,
                onSecondary: c.logsSource == 'http'
                    ? () => c.setLogsSource('ssh')
                    : null,
              ),
            ],
            if (c.logsSource == 'http' && snap != null) ...[
              const SizedBox(height: 8),
              Text(
                'Демон v${snap.version} · PID ${snap.pid} · Аптайм ТВ ${formatDuration(snap.tvUptimeSec)} · ${snap.linesShown} из ${snap.totalLines} строк',
                style:
                    const TextStyle(color: Color(0xFF8A8781), fontSize: 11.5),
              ),
              if (snap.lastResult != null) ...[
                const SizedBox(height: 10),
                _lastResultSummary(snap.lastResult!),
              ],
            ],
            const SizedBox(height: 10),
            _buildLogsConsole(),
          ],
        ],
      ),
    );
  }

  Widget _lastResultSummary(Map<String, dynamic> lastResult) {
    final freed = lastResult['freed'] is Map
        ? (lastResult['freed'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};
    final errors = lastResult['errors'] is List
        ? (lastResult['errors'] as List).length
        : 0;
    final finishedRaw = '${lastResult['finishedAt'] ?? ''}';
    final finishedDt = DateTime.tryParse(finishedRaw);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: const Color(0xFF101010),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF2E2E2C)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.cleaning_services,
                  size: 15, color: Color(0xFF8AE6B1)),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  'Последняя очистка на ТВ',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
              if (finishedDt != null)
                Text(
                  _formatDate(finishedDt),
                  style:
                      const TextStyle(fontSize: 11, color: Color(0xFF8A8781)),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              StatusPill(
                label:
                    'Флеш: ${freed['storageText'] ?? formatKB(freed['storageKB'] as num?)}',
                tone: StatusTone.ok,
              ),
              StatusPill(
                label:
                    'ОЗУ: ${freed['ramText'] ?? formatKB(freed['ramKB'] as num?)}',
                tone: StatusTone.ok,
              ),
              if (errors > 0)
                StatusPill(
                  label: 'Ошибок: $errors',
                  tone: StatusTone.error,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLogsConsole() {
    if (c.logsSource == 'ssh') {
      final raw = _currentLogsRawText();
      return ConsoleBox(
        text: raw,
        maxHeight: 340,
        placeholder: c.loadingLogs
            ? 'Читаем логи по SSH…'
            : 'Нажмите «Обновить», чтобы загрузить логи с телевизора.',
      );
    }

    final snap = c.httpLogs;
    if (snap == null) {
      return ConsoleBox(
        text: '',
        maxHeight: 220,
        placeholder: c.loadingLogs
            ? 'Загружаем логи с :9989…'
            : 'Нажмите «Обновить», чтобы получить журнал демона.',
      );
    }

    final lines = _filteredLines(snap.lines);
    if (lines.isEmpty) {
      return ConsoleBox(
        text: '',
        maxHeight: 160,
        placeholder: c.onlyErrorsInLogs
            ? 'Ошибок в выбранном фрагменте лога нет.'
            : 'Лог пуст.',
      );
    }

    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(maxHeight: 360),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: const Color(0xFF0A0A0A),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF2E2E2C)),
      ),
      child: ListView.builder(
        controller: _logScrollController,
        shrinkWrap: true,
        itemCount: lines.length,
        itemBuilder: (context, index) {
          final line = lines[index];
          return Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: SelectableText(
              line,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 11.2,
                height: 1.4,
                color: _lineColor(line),
              ),
            ),
          );
        },
      ),
    );
  }

  Color _lineColor(String line) {
    final err = RegExp(r'(error|ошибка|failed|\bfail\b)', caseSensitive: false);
    final zeroErr = RegExp(r'\berrors=0\b', caseSensitive: false);
    if (err.hasMatch(line) && !zeroErr.hasMatch(line)) {
      return const Color(0xFFFF8E8C);
    }
    if (RegExp(r'(listening|clean done|autostart)', caseSensitive: false)
        .hasMatch(line)) {
      return const Color(0xFF8AE6B1);
    }
    return const Color(0xFFD8D3CA);
  }
}

class _ModePill extends StatelessWidget {
  const _ModePill({
    required this.label,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? const Color(0xFFFD312E).withOpacity(0.16)
          : const Color(0xFF121211),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? const Color(0xFFFD312E)
                  : const Color(0xFF343432),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: selected
                      ? const Color(0xFFF0ECE4)
                      : const Color(0xFFB5B0A6),
                ),
              ),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 10.5,
                  color: Color(0xFF8A8781),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
