String formatKB(num? kb) {
  final value = (kb ?? 0).toDouble();
  if (value <= 0) {
    return '0 КБ';
  }
  if (value < 1024) {
    return '${value.round()} КБ';
  }
  final mb = value / 1024;
  if (mb < 1024) {
    return '${mb < 10 ? mb.toStringAsFixed(1) : mb.round()} МБ';
  }
  return '${(mb / 1024).toStringAsFixed(2)} ГБ';
}

String formatDuration(int seconds) {
  final value = seconds < 0 ? 0 : seconds;
  final hours = value ~/ 3600;
  final minutes = (value % 3600) ~/ 60;
  final rest = value % 60;
  if (hours > 0) {
    return '$hours ч $minutes мин';
  }
  if (minutes > 0) {
    return '$minutes мин $rest с';
  }
  return '$rest с';
}

String formatInt(num? value) {
  final n = (value ?? 0).toInt();
  if (n >= 1000000) {
    return '${(n / 1000000).toStringAsFixed(1)}M';
  }
  if (n >= 1000) {
    return '${(n / 1000).toStringAsFixed(1)}K';
  }
  return '$n';
}
