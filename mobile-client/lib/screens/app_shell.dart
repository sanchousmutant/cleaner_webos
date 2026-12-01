import 'package:flutter/material.dart';

import '../state/tv_app_controller.dart';
import '../widgets/common_widgets.dart';
import 'connect_install_page.dart';
import 'remote_clean_page.dart';
import 'sync_logs_page.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key, this.controller});

  final TvAppController? controller;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late final TvAppController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? TvAppController();
    _controller.initialize();
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  void _showMessage(ActionMessage? msg) {
    if (!mounted || msg == null || msg.text.isEmpty) {
      return;
    }
    final hasFloatingCleanBar =
        _controller.currentTab == 1 && _controller.scanData != null;

    final Color bgColor;
    final Color borderColor;
    final IconData iconData;
    switch (msg.level) {
      case MessageLevel.success:
        bgColor = const Color(0xFF15803D);
        borderColor = const Color(0xFF86EFAC);
        iconData = Icons.check_circle_rounded;
        break;
      case MessageLevel.info:
        bgColor = const Color(0xFF1D4ED8);
        borderColor = const Color(0xFF93C5FD);
        iconData = Icons.info_rounded;
        break;
      case MessageLevel.warning:
        bgColor = const Color(0xFFB45309);
        borderColor = const Color(0xFFFDE047);
        iconData = Icons.warning_rounded;
        break;
      case MessageLevel.error:
        bgColor = const Color(0xFFD91E2A);
        borderColor = const Color(0xFFFFB4B2);
        iconData = Icons.error_rounded;
        break;
    }

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        elevation: 12,
        showCloseIcon: true,
        closeIconColor: Colors.white,
        backgroundColor: bgColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: borderColor, width: 1.5),
        ),
        margin: EdgeInsets.fromLTRB(
            14, 0, 14, hasFloatingCleanBar ? 84 : 14),
        duration: Duration(seconds: msg.isError ? 6 : 4),
        content: Row(
          children: [
            Icon(iconData, color: Colors.white, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                msg.text,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  height: 1.35,
                ),
              ),
            ),
          ],
        ),
      ));
  }

  String _pageTitle(int index) {
    switch (index) {
      case 0:
        return 'Подключение и установка';
      case 1:
        return 'Пульт очистки';
      case 2:
        return 'Git и логи';
      default:
        return 'Очистка ТВ';
    }
  }

  String _headerSubtitle() {
    final host = _controller.host;
    final model = _controller.status?.model ?? '';
    if (host.isEmpty) {
      return 'Укажите или найдите ТВ в Wi-Fi';
    }
    if (model.isNotEmpty) {
      return '$model · $host';
    }
    return host;
  }

  Widget _buildStatusPill() {
    final c = _controller;
    if (c.checkingStatus || c.installing || c.scanning || c.cleaning) {
      return const StatusPill(
        label: 'Работает…',
        tone: StatusTone.warn,
        icon: Icons.sync,
      );
    }
    final status = c.status;
    if (status != null) {
      if (status.ping != null) {
        return StatusPill(
          label: 'Демон v${status.ping!.version}',
          tone: StatusTone.ok,
          icon: Icons.check_circle_outline,
          onTap: () => c.checkStatus().then(_showMessage),
        );
      }
      return StatusPill(
        label: 'SSH · демон выкл',
        tone: StatusTone.warn,
        icon: Icons.warning_amber_rounded,
        onTap: () => c.switchTab(0),
      );
    }
    if (c.statusError != null) {
      return StatusPill(
        label: 'Нет связи',
        tone: StatusTone.error,
        icon: Icons.error_outline,
        onTap: () => c.switchTab(0),
      );
    }
    return StatusPill(
      label: c.host.isEmpty ? 'Не настроен' : 'Проверить',
      tone: StatusTone.neutral,
      icon: Icons.tv_outlined,
      onTap: () {
        if (c.host.isEmpty) {
          c.switchTab(0);
        } else {
          c.checkStatus().then(_showMessage);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final tab = _controller.currentTab;
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => FocusScope.of(context).unfocus(),
          child: Scaffold(
            appBar: AppBar(
              titleSpacing: 14,
              title: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: Colors.black,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFF2E2E2C)),
                    ),
                    child: Image.asset(
                      'assets/icon.png',
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) =>
                          const Icon(Icons.tv, color: Colors.white, size: 19),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _pageTitle(tab),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFFF0ECE4),
                          ),
                        ),
                        Text(
                          _headerSubtitle(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: Color(0xFF9A9791),
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _buildStatusPill(),
                ],
              ),
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(3),
                child: _controller.isAnyBusy
                    ? const LinearProgressIndicator(
                        minHeight: 2.5,
                        backgroundColor: Color(0xFF262624),
                        valueColor:
                            AlwaysStoppedAnimation<Color>(Color(0xFFFD312E)),
                      )
                    : const Divider(height: 1, color: Color(0xFF262624)),
              ),
            ),
            body: IndexedStack(
              index: tab,
              children: [
                ConnectInstallPage(
                  controller: _controller,
                  onMessage: _showMessage,
                ),
                RemoteCleanPage(
                  controller: _controller,
                  onMessage: _showMessage,
                ),
                SyncLogsPage(
                  controller: _controller,
                  onMessage: _showMessage,
                ),
              ],
            ),
            bottomNavigationBar: _MobileBottomNav(
              currentIndex: tab,
              cleanBadgeCount: _controller.scanData != null
                  ? _controller.selectedCleanCount
                  : 0,
              hasGithubUpdateAsset:
                  _controller.assets?.source == 'github',
              onTap: (index) {
                FocusScope.of(context).unfocus();
                ScaffoldMessenger.of(context).hideCurrentSnackBar();
                _controller.switchTab(index);
              },
            ),
          ),
        );
      },
    );
  }
}

class _MobileBottomNav extends StatelessWidget {
  const _MobileBottomNav({
    required this.currentIndex,
    required this.cleanBadgeCount,
    required this.hasGithubUpdateAsset,
    required this.onTap,
  });

  final int currentIndex;
  final int cleanBadgeCount;
  final bool hasGithubUpdateAsset;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF181817),
        border: Border(top: BorderSide(color: Color(0xFF2E2E2C))),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            children: [
              _NavItem(
                selected: currentIndex == 0,
                icon: Icons.settings_input_hdmi_outlined,
                selectedIcon: Icons.settings_input_hdmi,
                label: 'Подкл. / Уст.',
                onTap: () => onTap(0),
              ),
              _NavItem(
                selected: currentIndex == 1,
                icon: Icons.cleaning_services_outlined,
                selectedIcon: Icons.cleaning_services,
                label: 'Пульт очистки',
                badgeText:
                    cleanBadgeCount > 0 ? '$cleanBadgeCount' : null,
                onTap: () => onTap(1),
              ),
              _NavItem(
                selected: currentIndex == 2,
                icon: Icons.cloud_sync_outlined,
                selectedIcon: Icons.cloud_sync,
                label: 'Git и логи',
                showDot: hasGithubUpdateAsset,
                onTap: () => onTap(2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.selected,
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.onTap,
    this.badgeText,
    this.showDot = false,
  });

  final bool selected;
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final VoidCallback onTap;
  final String? badgeText;
  final bool showDot;

  @override
  Widget build(BuildContext context) {
    const activeColor = Color(0xFFFD312E);
    const inactiveColor = Color(0xFF9A9791);
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
            decoration: BoxDecoration(
              color: selected
                  ? const Color(0xFFFD312E).withOpacity(0.14)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(
                      selected ? selectedIcon : icon,
                      size: 22,
                      color: selected ? activeColor : inactiveColor,
                    ),
                    if (badgeText != null)
                      Positioned(
                        right: -11,
                        top: -5,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(
                            color: activeColor,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            badgeText!,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      )
                    else if (showDot)
                      Positioned(
                        right: -4,
                        top: -2,
                        child: Container(
                          width: 7,
                          height: 7,
                          decoration: const BoxDecoration(
                            color: Color(0xFF63D391),
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                      color: selected ? const Color(0xFFF0ECE4) : inactiveColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
