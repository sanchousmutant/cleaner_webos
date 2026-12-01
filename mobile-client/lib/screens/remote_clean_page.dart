import 'package:flutter/material.dart';

import '../state/tv_app_controller.dart';
import '../utils/format.dart';
import '../widgets/common_widgets.dart';
import '../widgets/metric_card.dart';
import '../widgets/section_card.dart';

class RemoteCleanPage extends StatefulWidget {
  const RemoteCleanPage({
    super.key,
    required this.controller,
    required this.onMessage,
  });

  final TvAppController controller;
  final ValueChanged<ActionMessage?> onMessage;

  @override
  State<RemoteCleanPage> createState() => _RemoteCleanPageState();
}

class _RemoteCleanPageState extends State<RemoteCleanPage> {
  static const _categoryMeta = <String, _CategoryMeta>{
    'webappmgr_cache': _CategoryMeta(Icons.web_asset, 'Кэш web-приложений'),
    'admanager_cache':
        _CategoryMeta(Icons.campaign_outlined, 'Кэш рекламных баннеров'),
    'tmp_files':
        _CategoryMeta(Icons.folder_delete_outlined, 'Временные файлы и логи'),
    'old_ipk':
        _CategoryMeta(Icons.inventory_2_outlined, 'Старые .ipk пакеты'),
    'dangling_init': _CategoryMeta(Icons.link_off, 'Битые автозапуски'),
  };

  final _appSearchController = TextEditingController();
  bool _hideLastResult = false;

  TvAppController get c => widget.controller;

  @override
  void dispose() {
    _appSearchController.dispose();
    super.dispose();
  }

  Future<void> _confirmAndClean() async {
    if (c.selectedCleanCount == 0) {
      widget.onMessage(const ActionMessage(
        'Выберите хотя бы один пункт для очистки.',
        level: MessageLevel.warning,
      ));
      return;
    }

    final dangerous = c.selectedOrphans.isNotEmpty ||
        c.selectedCloseApps.isNotEmpty ||
        c.selectedRemoveApps.isNotEmpty ||
        c.selectedServices.isNotEmpty;

    final hasDangerService = c.runningServices.any((s) =>
        c.selectedServices.contains('${s['id']}') && s['risk'] == 'danger');

    if (dangerous) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Выполнить очистку?'),
          content: Text(
            'Будет затронуто элементов: ${c.selectedCleanCount}.\n\n'
            '${c.selectedOrphans.isNotEmpty ? '• Удаление папок: ${c.selectedOrphans.length}\n' : ''}'
            '${c.selectedCloseApps.isNotEmpty ? '• Закрытие приложений: ${c.selectedCloseApps.length}\n' : ''}'
            '${c.selectedRemoveApps.isNotEmpty ? '• Необратимое удаление приложений: ${c.selectedRemoveApps.length}\n' : ''}'
            '${c.selectedServices.isNotEmpty ? '• Остановка фоновых служб: ${c.selectedServices.length}\n' : ''}'
            '${hasDangerService ? '\nВНИМАНИЕ: выбрана критичная служба (например, Bluetooth), что может отключить пульт Magic Remote до перезагрузки.\n' : ''}'
            '${c.dropCaches ? '• Сброс кэша ОЗУ\n' : ''}'
            '\nНе выключайте телевизор во время операции.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Отмена'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text(
                'Очистить',
                style: TextStyle(color: Color(0xFFFD312E)),
              ),
            ),
          ],
        ),
      );
      if (confirmed != true) {
        return;
      }
    }

    setState(() => _hideLastResult = false);
    final msg = await c.cleanTv();
    widget.onMessage(msg);
  }

  Future<void> _confirmAndSaveAutostart() async {
    if (c.autostartDirtyCount == 0) {
      widget.onMessage(const ActionMessage(
        'Изменений в автозапуске нет.',
        level: MessageLevel.info,
      ));
      return;
    }

    final newlyOff = c.autostartNewlyDisabledCount;
    final newlyOn = c.autostartNewlyEnabledCount;
    final dangerBt = c.autostartHasDangerDisable;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Сохранить автозапуск?'),
        content: Text(
          '${newlyOff > 0 ? '• Отключить из автозапуска и остановить сейчас: $newlyOff\n' : ''}'
          '${newlyOn > 0 ? '• Вернуть в автозапуск (заработает после перезагрузки): $newlyOn\n' : ''}'
          '${dangerBt ? '\nВНИМАНИЕ: отключение Bluetooth может отключить пульт Magic Remote!\n' : ''}'
          '\nНастройки сохранятся на телевизоре.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text(
              'Сохранить',
              style: TextStyle(color: Color(0xFFFD312E)),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      final msg = await c.saveAutostart();
      widget.onMessage(msg);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (c.host.isEmpty) {
      return _emptyHostState();
    }

    final scan = c.scanData;
    return Stack(
      children: [
        RefreshIndicator(
          color: const Color(0xFFFD312E),
          onRefresh: () async {
            final msg = await c.scanTv();
            if (msg != null) {
              widget.onMessage(msg);
            }
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
                14, 10, 14, scan != null ? 96 : 28),
            children: [
              if (c.scanning && scan == null) _loadingCard(),
              if (c.scanError != null)
                MessageBanner(
                  text: c.scanError!,
                  tone: StatusTone.error,
                  icon: Icons.error_outline,
                  actionLabel: 'Повторить скан',
                  onAction: c.scanning || c.cleaning || c.savingAutostart
                      ? null
                      : () async {
                          final msg = await c.scanTv();
                          if (msg != null) {
                            widget.onMessage(msg);
                          }
                        },
                  secondaryLabel: 'К подключению',
                  onSecondary: c.openConnectSetup,
                ),
              if (scan == null && !c.scanning && c.scanError == null)
                _readyToScanCard(),
              if (scan != null) ...[
                if (c.cleaning || c.savingAutostart)
                  MessageBanner(
                    text: c.savingAutostart
                        ? 'Сохраняем настройки автозапуска на ТВ…'
                        : 'Выполняется очистка телевизора… Не выключайте питание ТВ.',
                    tone: StatusTone.warn,
                    icon: Icons.hourglass_top,
                  ),
                if (c.lastCleanResult != null && !_hideLastResult)
                  _resultCard(c.lastCleanResult!),
                _overviewCard(scan),
                _quickPresetStrip(),
                _targetsCard(),
                if (c.scanList('orphans').isNotEmpty) _orphansCard(),
                if (c.scanList('running').isNotEmpty) _runningCard(),
                _servicesCard(),
                if (c.autostartItems.isNotEmpty) _autostartCard(),
                if (c.scanList('apps').isNotEmpty) _removeAppsCard(),
              ],
            ],
          ),
        ),
        if (scan != null) _floatingBottomBar(),
      ],
    );
  }

  Widget _emptyHostState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: const Color(0xFF1D1D1C),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFF2E2E2C)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: const Color(0xFFFD312E).withOpacity(0.14),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(Icons.tv_off,
                    size: 28, color: Color(0xFFFD312E)),
              ),
              const SizedBox(height: 14),
              const Text(
                'Телевизор не подключён',
                style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              const Text(
                'Укажите IP-адрес или найдите ТВ в Wi-Fi на первой вкладке, затем вернитесь в пульт очистки.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Color(0xFF9A9791),
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: c.openConnectSetup,
                  icon: const Icon(Icons.settings_input_hdmi, size: 18),
                  label: const Text('Перейти к подключению'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _loadingCard() {
    return const SectionCard(
      title: 'Сканирование ТВ',
      icon: Icons.radar,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 28),
        child: Column(
          children: [
            CircularProgressIndicator(color: Color(0xFFFD312E)),
            SizedBox(height: 14),
            Text(
              'Собираем данные о памяти, кэше и приложениях…',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFF9A9791), fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }

  Widget _readyToScanCard() {
    return SectionCard(
      title: 'Пульт очистки',
      icon: Icons.cleaning_services_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Сканирование проверяет занятую ОЗУ, память /var, кэш приложений и фоновые процессы прямо на телевизоре.',
            style: TextStyle(
              color: Color(0xFF9A9791),
              fontSize: 13,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () async {
                final msg = await c.scanTv();
                if (msg != null) {
                  widget.onMessage(msg);
                }
              },
              icon: const Icon(Icons.radar, size: 19),
              label: const Text('Сканировать телевизор'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _overviewCard(Map<String, dynamic> scan) {
    final memory = scan['memory'];
    final varStorage = c.scanStorage('var');
    final mediaStorage = c.scanStorage('media');
    final version = '${scan['version'] ?? ''}';
    final ts = scan['ts'];
    String scannedAt = '';
    if (ts is num) {
      final dt = DateTime.fromMillisecondsSinceEpoch(ts.toInt()).toLocal();
      final hh = dt.hour.toString().padLeft(2, '0');
      final mm = dt.minute.toString().padLeft(2, '0');
      final ss = dt.second.toString().padLeft(2, '0');
      scannedAt = '$hh:$mm:$ss';
    }

    final swapTotalKB =
        memory is Map ? (memory['swapTotalKB'] as num?)?.toDouble() ?? 0 : 0.0;
    final swapUsedKB =
        memory is Map ? (memory['swapUsedKB'] as num?)?.toDouble() ?? 0 : 0.0;
    final swapPct =
        swapTotalKB > 0 ? (swapUsedKB * 100 / swapTotalKB) : 0.0;

    final load = scan['load'];
    final load1m = (load is List && load.isNotEmpty && load[0] is num)
        ? (load[0] as num).toStringAsFixed(2)
        : '';

    return SectionCard(
      title: 'Снимок памяти ТВ',
      icon: Icons.speed,
      trailing: Text(
        version.isEmpty ? '' : 'v$version',
        style: const TextStyle(color: Color(0xFF8A8781), fontSize: 11.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ResponsiveTwoColumnGrid(
            children: [
              if (memory is Map)
                MetricCard(
                  label: 'ОЗУ',
                  value:
                      '${formatKB(memory['usedKB'] as num?)} / ${formatKB(memory['totalKB'] as num?)}',
                  progress: (memory['usedPct'] as num?)?.toDouble(),
                  sub: 'Свободно ${formatKB(memory['availableKB'] as num?)}',
                ),
              if (varStorage != null)
                MetricCard(
                  label: 'Система (/var)',
                  value:
                      '${formatKB(varStorage['usedKB'] as num?)} / ${formatKB(varStorage['totalKB'] as num?)}',
                  progress: (varStorage['usedPct'] as num?)?.toDouble(),
                  sub: 'Свободно ${formatKB(varStorage['freeKB'] as num?)}',
                ),
              if (mediaStorage != null)
                MetricCard(
                  label: 'Приложения (/media)',
                  value:
                      '${formatKB(mediaStorage['usedKB'] as num?)} / ${formatKB(mediaStorage['totalKB'] as num?)}',
                  progress: (mediaStorage['usedPct'] as num?)?.toDouble(),
                  sub: 'Свободно ${formatKB(mediaStorage['freeKB'] as num?)}',
                ),
              if (swapTotalKB > 0)
                MetricCard(
                  label: 'Swap',
                  value:
                      '${formatKB(swapUsedKB)} / ${formatKB(swapTotalKB)}',
                  progress: swapPct,
                  sub: 'Файл подкачки',
                ),
            ],
          ),
          if (scannedAt.isNotEmpty ||
              scan['uptimeSec'] is num ||
              c.totalOsProcessCount > 0) ...[
            const SizedBox(height: 10),
            Text(
              [
                if (scannedAt.isNotEmpty) 'Скан $scannedAt',
                if (scan['uptimeSec'] is num)
                  'Uptime ${formatDuration((scan['uptimeSec'] as num).toInt())}',
                if (c.totalOsProcessCount > 0)
                  'Процессов: ${c.totalOsProcessCount}',
                if (load1m.isNotEmpty) 'CPU: $load1m',
              ].join(' · '),
              style: const TextStyle(color: Color(0xFF747A7E), fontSize: 11.5),
            ),
          ],
        ],
      ),
    );
  }

  Widget _quickPresetStrip() {
    final safeJunk = c.safeJunkTotalKB;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1A19),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF2E2E2C)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_fix_high,
                  size: 15, color: Color(0xFF63D391)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  safeJunk > 0
                      ? 'Безопасный мусор: ${formatKB(safeJunk)}'
                      : 'Кэш почти пуст — проверьте ОЗУ и процессы',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFF0ECE4),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: c.cleaning ? null : c.selectSafePreset,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  icon: const Icon(Icons.verified_user_outlined, size: 15),
                  label: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Безопасный набор'),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: c.cleaning ? null : c.clearCleanSelections,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  icon: const Icon(Icons.deselect, size: 15),
                  label: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Снять выбор'),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _targetsCard() {
    final targets = c.scanList('targets');
    final safeCount = targets
        .where((t) => t['enabled'] != false && t['risk'] == 'safe')
        .length;
    final allSafeSelected =
        safeCount > 0 && c.selectedTargets.length == safeCount;

    final mem = c.scanData?['memory'];
    final ramCacheKB = mem is Map
        ? ((mem['cachedKB'] as num?)?.toDouble() ?? 0) +
            ((mem['buffersKB'] as num?)?.toDouble() ?? 0)
        : 0.0;

    return SectionCard(
      title: 'Кэш и память',
      icon: Icons.cleaning_services,
      trailing: targets.isEmpty
          ? null
          : TextButton(
              onPressed: c.cleaning ? null : c.toggleAllSafeTargets,
              child: Text(allSafeSelected ? 'Снять' : 'Все безопасные'),
            ),
      child: Column(
        children: [
          for (final target in targets) _targetTile(target),
          if (targets.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                'Демон не вернул категории кэша.',
                style: TextStyle(color: Color(0xFF747A7E), fontSize: 12.5),
              ),
            ),
          const Divider(height: 16),
          _selectableRow(
            checked: c.dropCaches,
            enabled: !c.cleaning,
            icon: Icons.memory,
            title: 'Сбросить кэш ОЗУ (drop_caches)',
            subtitle:
                'Безопасно освобождает оперативную память без перезагрузки ТВ',
            sizeText: ramCacheKB > 0 ? formatKB(ramCacheKB) : 'ОЗУ',
            badge: const StatusPill(label: 'Безопасно', tone: StatusTone.ok),
            onChanged: c.setDropCaches,
          ),
        ],
      ),
    );
  }

  Widget _targetTile(Map<String, dynamic> target) {
    final id = '${target['id']}';
    final meta = _categoryMeta[id];
    final sizeKB = (target['sizeKB'] as num?)?.toDouble() ?? 0;
    final count = target['count'];
    final desc = '${target['desc'] ?? meta?.fallbackTitle ?? ''}';
    final subParts = <String>[
      if (desc.isNotEmpty) desc,
      if (count is num && count > 0) 'файлов: ${formatInt(count)}',
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _selectableRow(
        checked: c.selectedTargets.contains(id),
        enabled: !c.cleaning && target['enabled'] != false,
        icon: meta?.icon ?? Icons.cleaning_services_outlined,
        title: '${target['title'] ?? meta?.fallbackTitle ?? id}',
        subtitle: subParts.join(' · '),
        sizeText: formatKB(sizeKB),
        dimSize: sizeKB <= 0,
        onChanged: (v) => c.toggleTarget(id, v),
      ),
    );
  }

  Widget _orphansCard() {
    final orphans = c.scanList('orphans');
    final deletable = orphans.where((o) => o['enabled'] != false).toList();
    final allSelected =
        deletable.isNotEmpty && c.selectedOrphans.length == deletable.length;

    return SectionCard(
      title: 'Осиротевшие папки (${orphans.length})',
      icon: Icons.folder_off_outlined,
      subtitle: c.selectedOrphans.isEmpty
          ? 'Остатки удалённых приложений'
          : 'Выбрано: ${c.selectedOrphans.length}',
      collapsible: true,
      initiallyExpanded: false,
      child: Column(
        children: [
          if (deletable.isNotEmpty)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: c.cleaning ? null : c.toggleAllOrphans,
                child: Text(allSelected ? 'Снять все' : 'Выбрать все'),
              ),
            ),
          for (final orphan in orphans) ...[
            _selectableRow(
              checked: c.selectedOrphans.contains('${orphan['id']}'),
              enabled: !c.cleaning && orphan['enabled'] != false,
              icon: Icons.folder_outlined,
              title: '${orphan['title'] ?? orphan['id']}',
              subtitle: [
                if ('${orphan['desc'] ?? ''}'.isNotEmpty) '${orphan['desc']}',
                if ('${orphan['path'] ?? ''}'.isNotEmpty) '${orphan['path']}',
              ].join(' · '),
              sizeText: orphan['enabled'] != false
                  ? formatKB(orphan['sizeKB'] as num?)
                  : 'защищено',
              dimSize: orphan['enabled'] == false,
              onChanged: (v) => c.toggleOrphan('${orphan['id']}', v),
            ),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }

  Widget _runningCard() {
    final running = c.scanList('running');
    final totalRss = running.fold<double>(
        0, (sum, a) => sum + ((a['rssKB'] as num?)?.toDouble() ?? 0));
    final allSelected =
        running.isNotEmpty && c.selectedCloseApps.length == running.length;

    return SectionCard(
      title: 'Запущенные приложения (${running.length})',
      icon: Icons.apps,
      subtitle: c.selectedCloseApps.isEmpty
          ? 'В ОЗУ: ${formatKB(totalRss)} · нажмите для закрытия'
          : 'Выбрано для закрытия: ${c.selectedCloseApps.length}',
      collapsible: true,
      initiallyExpanded: false,
      child: Column(
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: c.cleaning ? null : c.toggleAllRunningApps,
              child: Text(allSelected ? 'Снять все' : 'Выбрать все'),
            ),
          ),
          for (final app in running) ...[
            _selectableRow(
              checked: c.selectedCloseApps.contains('${app['id']}'),
              enabled: !c.cleaning,
              icon: Icons.open_in_new,
              title: '${app['title'] ?? app['id']}',
              subtitle: 'PID ${app['pid'] ?? '—'} · ${app['id']}',
              sizeText: formatKB(app['rssKB'] as num?),
              onChanged: (v) => c.toggleCloseApp('${app['id']}', v),
            ),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }

  Widget _servicesCard() {
    final services = c.runningServices;
    final totalRss = c.totalServicesRssKB;
    final safeServices = services.where((s) => s['risk'] != 'danger').toList();
    final allSafeSelected = safeServices.isNotEmpty &&
        safeServices.every((s) => c.selectedServices.contains('${s['id']}'));

    return SectionCard(
      title: 'Фоновые процессы (${services.length})',
      icon: Icons.miscellaneous_services,
      subtitle: services.isEmpty
          ? (c.totalOsProcessCount > 0
              ? 'Всего процессов ОС: ${c.totalOsProcessCount} · лишних служб не найдено'
              : 'Активные фоновые службы LG не обнаружены')
          : (c.selectedServices.isEmpty
              ? 'В ОЗУ: ${formatKB(totalRss)} · процессов ОС: ${c.totalOsProcessCount}'
              : 'К остановке: ${c.selectedServices.length} · ${formatKB(totalRss)}'),
      collapsible: true,
      initiallyExpanded: false,
      trailing: services.isNotEmpty && c.selectedServices.isNotEmpty
          ? StatusPill(
              label: '${c.selectedServices.length}',
              tone: StatusTone.warn,
            )
          : null,
      child: services.isEmpty
          ? const Text(
              'Дополнительные фоновые службы LG из отслеживаемого списка сейчас не запущены.',
              style: TextStyle(color: Color(0xFF8A8781), fontSize: 12.5),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Остановка служб освобождает ОЗУ до перезагрузки ТВ.',
                        style: TextStyle(
                            color: Color(0xFF9A9791), fontSize: 12),
                      ),
                    ),
                    if (safeServices.isNotEmpty)
                      TextButton(
                        onPressed: c.cleaning ? null : c.toggleAllSafeServices,
                        child: Text(
                            allSafeSelected ? 'Снять безопасные' : 'Безопасные'),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                for (final service in services) ...[
                  _serviceRow(service),
                  const SizedBox(height: 8),
                ],
              ],
            ),
    );
  }

  Widget _serviceRow(Map<String, dynamic> service) {
    final pidsRaw = service['pids'];
    final pids = pidsRaw is List ? pidsRaw.map((p) => '$p').toList() : const [];
    final pidText = pids.isEmpty
        ? ''
        : 'PID ${pids.take(3).join(', ')}${pids.length > 3 ? '…' : ''}';
    final desc = '${service['desc'] ?? service['id']}';
    final subtitle = [desc, if (pidText.isNotEmpty) pidText].join(' · ');

    return _selectableRow(
      checked: c.selectedServices.contains('${service['id']}'),
      enabled: !c.cleaning,
      icon: service['risk'] == 'danger'
          ? Icons.bluetooth_disabled
          : Icons.settings_applications_outlined,
      title: '${service['title'] ?? service['id']}',
      subtitle: subtitle,
      sizeText: formatKB(service['rssKB'] as num?),
      badge: service['risk'] == 'danger'
          ? const StatusPill(label: 'Критично', tone: StatusTone.error)
          : service['risk'] == 'warning'
              ? const StatusPill(label: 'Внимание', tone: StatusTone.warn)
              : const StatusPill(label: 'Безопасно', tone: StatusTone.ok),
      onChanged: (v) => c.toggleService('${service['id']}', v),
    );
  }

  Widget _autostartCard() {
    final items = c.autostartItems;
    final dirty = c.autostartDirtyCount;
    final enabledCount = items
        .where((item) =>
            c.autostartEnabled['${item['id']}'] ?? (item['enabled'] != false))
        .length;
    final disabledCount = items.length - enabledCount;

    return SectionCard(
      title: 'Автозапуск (${items.length})',
      icon: Icons.rocket_launch_outlined,
      subtitle: dirty > 0
          ? 'Вкл: $enabledCount · Откл: $disabledCount · Изменено: $dirty'
          : 'Вкл: $enabledCount · Откл: $disabledCount',
      subtitleColor: dirty > 0 ? const Color(0xFFFFCA62) : null,
      collapsible: true,
      initiallyExpanded: false,
      trailing: dirty > 0
          ? StatusPill(label: 'Изм: $dirty', tone: StatusTone.warn)
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Отключённые службы автоматически останавливаются после включения ТВ. Скрипты init.d переносятся в disabled-init.d.',
            style: TextStyle(
              color: Color(0xFF9A9791),
              fontSize: 12,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 10),
          for (final item in items) ...[
            _autostartRow(item),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 4),
          Row(
            children: [
              if (dirty > 0) ...[
                OutlinedButton(
                  onPressed: c.savingAutostart ? null : c.resetAutostartChanges,
                  child: const Text('Сбросить'),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: c.savingAutostart || dirty == 0
                      ? null
                      : _confirmAndSaveAutostart,
                  icon: Icon(
                    c.savingAutostart ? Icons.sync : Icons.save_outlined,
                    size: 18,
                  ),
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      c.savingAutostart
                          ? 'Сохранение…'
                          : dirty == 0
                              ? 'Изменений нет'
                              : 'Сохранить автозапуск ($dirty)',
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _autostartRow(Map<String, dynamic> item) {
    final id = '${item['id']}';
    final enabled = c.autostartEnabled[id] ?? (item['enabled'] != false);
    final original = item['enabled'] != false;
    final dirty = enabled != original;
    final running = item['running'] == true;
    final isInitd = item['kind'] == 'initd';
    final isDanger = item['risk'] == 'danger' || id == 'btmngr';
    final rssKB = (item['rssKB'] as num?)?.toDouble() ?? 0;

    return Material(
      color: dirty
          ? const Color(0xFFB45309).withOpacity(0.16)
          : const Color(0xFF121211),
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        onTap: c.savingAutostart
            ? null
            : () => c.toggleAutostart(id, !enabled),
        borderRadius: BorderRadius.circular(13),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: dirty
                  ? const Color(0xFFFCD34D).withOpacity(0.7)
                  : const Color(0xFF2B2B29),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${item['title'] ?? id}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: enabled
                            ? const Color(0xFFF0ECE4)
                            : const Color(0xFF9A9791),
                      ),
                    ),
                    if ('${item['desc'] ?? ''}'.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        '${item['desc']}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF8A8781),
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        StatusPill(
                          label: isInitd ? 'init.d' : 'Служба',
                          tone: StatusTone.neutral,
                        ),
                        StatusPill(
                          label: running
                              ? (rssKB > 0
                                  ? 'Работает · ${formatKB(rssKB)}'
                                  : 'Работает')
                              : 'Не запущена',
                          tone: running ? StatusTone.ok : StatusTone.neutral,
                        ),
                        if (isDanger)
                          const StatusPill(
                            label: 'Критично',
                            tone: StatusTone.error,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Switch(
                value: enabled,
                onChanged: c.savingAutostart
                    ? null
                    : (v) => c.toggleAutostart(id, v),
                activeColor: const Color(0xFF63D391),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _removeAppsCard() {
    final allApps = c.scanList('apps');
    final query = _appSearchController.text.trim().toLowerCase();
    final filtered = query.isEmpty
        ? allApps
        : allApps
            .where((a) =>
                '${a['title'] ?? ''}'.toLowerCase().contains(query) ||
                '${a['id'] ?? ''}'.toLowerCase().contains(query))
            .toList();

    return SectionCard(
      title: 'Удаление приложений (${allApps.length})',
      icon: Icons.delete_sweep_outlined,
      subtitle: c.selectedRemoveApps.isEmpty
          ? 'Необратимое удаление с ТВ'
          : 'Отмечено на удаление: ${c.selectedRemoveApps.length}',
      subtitleColor: c.selectedRemoveApps.isNotEmpty
          ? const Color(0xFFFFB4B2)
          : null,
      collapsible: true,
      initiallyExpanded: false,
      trailing: c.selectedRemoveApps.isNotEmpty
          ? StatusPill(
              label: '${c.selectedRemoveApps.length}',
              tone: StatusTone.error,
            )
          : null,
      child: Column(
        children: [
          const MessageBanner(
            text:
                'Удаление необратимо! Системные службы LG и Homebrew Channel защищены.',
            tone: StatusTone.error,
            icon: Icons.warning_amber_rounded,
          ),
          if (allApps.length > 5) ...[
            TextField(
              controller: _appSearchController,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Поиск приложения',
                prefixIcon: const Icon(Icons.search, size: 19),
                suffixIcon: query.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () {
                          _appSearchController.clear();
                          setState(() {});
                        },
                      ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          for (final app in filtered) ...[
            _selectableRow(
              checked: c.selectedRemoveApps.contains('${app['id']}'),
              enabled: !c.cleaning,
              icon: Icons.delete_outline,
              title: '${app['title'] ?? app['id']}',
              subtitle:
                  '${app['id']}${app['running'] == true ? ' · запущено' : ''}',
              sizeText: formatKB(app['sizeKB'] as num?),
              onChanged: (v) => c.toggleRemoveApp('${app['id']}', v),
            ),
            const SizedBox(height: 8),
          ],
          if (filtered.isEmpty)
            const Text(
              'Ничего не найдено по запросу.',
              style: TextStyle(color: Color(0xFF747A7E), fontSize: 12.5),
            ),
        ],
      ),
    );
  }

  Widget _resultCard(Map<String, dynamic> result) {
    final freed = result['freed'] is Map
        ? (result['freed'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};
    final results = (result['results'] is List)
        ? (result['results'] as List)
            .whereType<Map>()
            .map((e) => e.cast<String, dynamic>())
            .toList()
        : const <Map<String, dynamic>>[];
    final errors = (result['errors'] is List)
        ? (result['errors'] as List).map((e) => '$e').toList()
        : const <String>[];

    final flashText =
        '${freed['storageText'] ?? formatKB(freed['storageKB'] as num?)}';
    final ramText =
        '${freed['ramText'] ?? formatKB(freed['ramKB'] as num?)}';

    return SectionCard(
      title: 'Результат очистки',
      icon: Icons.task_alt,
      trailing: IconButton(
        tooltip: 'Скрыть отчёт',
        icon: const Icon(Icons.close, size: 18),
        onPressed: () => setState(() => _hideLastResult = true),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ResponsiveTwoColumnGrid(
            children: [
              MetricCard(
                label: 'Освобождено флеш',
                value: flashText,
                highlight: true,
              ),
              MetricCard(
                label: 'Освобождено ОЗУ',
                value: ramText,
                highlight: true,
              ),
            ],
          ),
          if (results.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final item in results)
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Row(
                  children: [
                    Icon(
                      item['ok'] == false
                          ? Icons.cancel_outlined
                          : Icons.check_circle_outline,
                      size: 15,
                      color: item['ok'] == false
                          ? const Color(0xFFFF8E8C)
                          : const Color(0xFF8AE6B1),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        '${item['title'] ?? item['id'] ?? 'Операция'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ),
                    Text(
                      item['ok'] == false
                          ? 'ошибка'
                          : (item['freedKB'] is num &&
                                  (item['freedKB'] as num) > 0)
                              ? '+${formatKB(item['freedKB'] as num?)}'
                              : '${item['message'] ?? 'готово'}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: item['ok'] == false
                            ? const Color(0xFFFF8E8C)
                            : const Color(0xFF8AE6B1),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          if (errors.isNotEmpty) ...[
            const SizedBox(height: 8),
            MessageBanner(
              text: errors.join('\n'),
              tone: StatusTone.error,
              icon: Icons.error_outline,
            ),
          ],
        ],
      ),
    );
  }

  Widget _selectableRow({
    required bool checked,
    required bool enabled,
    required IconData icon,
    required String title,
    required String subtitle,
    required String sizeText,
    required ValueChanged<bool> onChanged,
    bool dimSize = false,
    Widget? badge,
  }) {
    return Material(
      color: checked
          ? const Color(0xFFFD312E).withOpacity(0.10)
          : const Color(0xFF121211),
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        onTap: enabled ? () => onChanged(!checked) : null,
        borderRadius: BorderRadius.circular(13),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: checked
                  ? const Color(0xFFFD312E).withOpacity(0.65)
                  : const Color(0xFF2B2B29),
            ),
          ),
          child: Row(
            children: [
              Checkbox(
                value: checked,
                onChanged: enabled ? (v) => onChanged(v ?? false) : null,
                activeColor: const Color(0xFFFD312E),
                visualDensity:
                    const VisualDensity(horizontal: -3, vertical: -3),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              const SizedBox(width: 2),
              Icon(
                icon,
                size: 18,
                color: enabled
                    ? const Color(0xFFCFCAC1)
                    : const Color(0xFF5D5A55),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: enabled
                                  ? const Color(0xFFF0ECE4)
                                  : const Color(0xFF747A7E),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF8A8781),
                          height: 1.3,
                        ),
                      ),
                    ],
                    if (badge != null) ...[
                      const SizedBox(height: 5),
                      badge,
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF1D1D1C),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFF2E2E2C)),
                ),
                child: Text(
                  sizeText,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: dimSize
                        ? const Color(0xFF747A7E)
                        : const Color(0xFFF0ECE4),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _floatingBottomBar() {
    final busy = c.scanning || c.cleaning;
    final count = c.selectedCleanCount;
    final estTotalKB = c.estimatedFlashFreedKB + c.estimatedRamFreedKB;
    final estText = estTotalKB > 0 ? ' · ~${formatKB(estTotalKB)}' : '';

    return Positioned(
      left: 12,
      right: 12,
      bottom: 10,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0xFF1D1D1C).withOpacity(0.96),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFF3A3A38)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.55),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          children: [
            SizedBox(
              height: 46,
              child: OutlinedButton.icon(
                onPressed: busy
                    ? null
                    : () async {
                        final msg = await c.scanTv();
                        if (msg != null) {
                          widget.onMessage(msg);
                        }
                      },
                icon: Icon(
                  c.scanning ? Icons.sync : Icons.radar,
                  size: 18,
                ),
                label: const Text('Скан'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ElevatedButton.icon(
                onPressed: busy || count == 0 ? null : _confirmAndClean,
                icon: Icon(
                  c.cleaning
                      ? Icons.hourglass_top
                      : Icons.cleaning_services_outlined,
                  size: 18,
                ),
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    c.cleaning
                        ? 'Очищаем ТВ…'
                        : count == 0
                            ? 'Выберите пункты'
                            : 'Очистить ($count)$estText',
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryMeta {
  const _CategoryMeta(this.icon, this.fallbackTitle);

  final IconData icon;
  final String fallbackTitle;
}
