import 'package:flutter/material.dart';

class SectionCard extends StatefulWidget {
  const SectionCard({
    super.key,
    required this.title,
    required this.child,
    this.trailing,
    this.icon,
    this.subtitle,
    this.subtitleColor,
    this.padding = const EdgeInsets.all(13),
    this.collapsible = false,
    this.initiallyExpanded = true,
    this.expanded,
    this.onToggle,
  });

  final String title;
  final Widget child;
  final Widget? trailing;
  final IconData? icon;
  final String? subtitle;
  final Color? subtitleColor;
  final EdgeInsetsGeometry padding;
  final bool collapsible;
  final bool initiallyExpanded;
  final bool? expanded;
  final ValueChanged<bool>? onToggle;

  @override
  State<SectionCard> createState() => _SectionCardState();
}

class _SectionCardState extends State<SectionCard> {
  late bool _localExpanded;

  @override
  void initState() {
    super.initState();
    _localExpanded = widget.initiallyExpanded;
  }

  bool get _isExpanded =>
      widget.collapsible ? (widget.expanded ?? _localExpanded) : true;

  void _handleToggle() {
    if (!widget.collapsible) {
      return;
    }
    final next = !_isExpanded;
    if (widget.expanded == null) {
      setState(() => _localExpanded = next);
    }
    widget.onToggle?.call(next);
  }

  @override
  Widget build(BuildContext context) {
    final open = _isExpanded;
    final resolvedPadding =
        widget.padding.resolve(Directionality.of(context));
    final headerContent = Row(
      children: [
        if (widget.icon != null) ...[
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: const Color(0xFFFD312E).withOpacity(0.12),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(
              widget.icon,
              size: 16,
              color: const Color(0xFFFD312E),
            ),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.title.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFFE5E0D6),
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.85,
                ),
              ),
              if (widget.subtitle != null && widget.subtitle!.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  widget.subtitle!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: widget.subtitleColor ?? const Color(0xFF8A8781),
                    fontSize: 11.5,
                    height: 1.25,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (widget.trailing != null) ...[
          const SizedBox(width: 6),
          widget.trailing!,
        ],
        if (widget.collapsible) ...[
          const SizedBox(width: 4),
          AnimatedRotation(
            turns: open ? 0.5 : 0.0,
            duration: const Duration(milliseconds: 180),
            child: const Icon(
              Icons.keyboard_arrow_down,
              size: 21,
              color: Color(0xFF9A9791),
            ),
          ),
        ],
      ],
    );

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF1D1D1C),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: open && widget.collapsible
              ? const Color(0xFF3E3E3B)
              : const Color(0xFF2E2E2C),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.collapsible)
            Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: _handleToggle,
                child: Padding(
                  padding: widget.padding,
                  child: headerContent,
                ),
              ),
            )
          else
            Padding(
              padding: widget.padding,
              child: headerContent,
            ),
          if (!widget.collapsible)
            Padding(
              padding: EdgeInsets.fromLTRB(
                resolvedPadding.left,
                0,
                resolvedPadding.right,
                resolvedPadding.bottom,
              ),
              child: widget.child,
            )
          else
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeInOut,
              alignment: Alignment.topCenter,
              child: open
                  ? Padding(
                      padding: EdgeInsets.fromLTRB(
                        resolvedPadding.left,
                        0,
                        resolvedPadding.right,
                        resolvedPadding.bottom,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Divider(height: 1, color: Color(0xFF2B2B29)),
                          const SizedBox(height: 12),
                          widget.child,
                        ],
                      ),
                    )
                  : const SizedBox(width: double.infinity, height: 0),
            ),
        ],
      ),
    );
  }
}
