import 'package:flutter/material.dart';

class MetricCard extends StatelessWidget {
  const MetricCard({
    super.key,
    required this.label,
    required this.value,
    this.sub,
    this.progress,
    this.highlight = false,
  });

  final String label;
  final String value;
  final String? sub;
  final double? progress;
  final bool highlight;

  Color _progressColor(double pct) {
    if (pct >= 85) {
      return const Color(0xFFFD312E);
    }
    if (pct >= 70) {
      return const Color(0xFFFFB020);
    }
    return const Color(0xFF63D391);
  }

  @override
  Widget build(BuildContext context) {
    final pct = progress;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xFF101010),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF2E2E2C)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF9A9791),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (pct != null)
                Text(
                  '${pct.round()}%',
                  style: TextStyle(
                    color: _progressColor(pct),
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color:
                  highlight ? const Color(0xFFFFD9D8) : const Color(0xFFF0ECE4),
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          if (pct != null) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: (pct / 100).clamp(0, 1).toDouble(),
                minHeight: 6,
                backgroundColor: const Color(0xFF2A2A28),
                valueColor: AlwaysStoppedAnimation<Color>(_progressColor(pct)),
              ),
            ),
          ],
          if (sub != null && sub!.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              sub!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFF8A8781), fontSize: 11),
            ),
          ],
        ],
      ),
    );
  }
}
