class DaemonLogsSnapshot {
  const DaemonLogsSnapshot({
    required this.version,
    required this.pid,
    required this.uptimeSec,
    required this.tvUptimeSec,
    required this.totalLines,
    required this.linesShown,
    required this.lines,
    required this.logText,
    required this.lastResult,
  });

  final String version;
  final int pid;
  final int uptimeSec;
  final int tvUptimeSec;
  final int totalLines;
  final int linesShown;
  final List<String> lines;
  final String logText;
  final Map<String, dynamic>? lastResult;

  factory DaemonLogsSnapshot.fromJson(Map<String, dynamic> data) {
    final rawLines = data['lines'];
    final lines = rawLines is List
        ? rawLines.map((e) => '$e').toList()
        : '${data['logText'] ?? ''}'
            .split('\n')
            .where((e) => e.isNotEmpty)
            .toList();
    final rawLast = data['lastResult'];
    return DaemonLogsSnapshot(
      version: '${data['version'] ?? ''}',
      pid: (data['pid'] as num?)?.toInt() ?? 0,
      uptimeSec: (data['uptimeSec'] as num?)?.toInt() ?? 0,
      tvUptimeSec: (data['tvUptimeSec'] as num?)?.toInt() ?? 0,
      totalLines: (data['totalLines'] as num?)?.toInt() ?? lines.length,
      linesShown: (data['linesShown'] as num?)?.toInt() ?? lines.length,
      lines: lines,
      logText: '${data['logText'] ?? lines.join('\n')}',
      lastResult: rawLast is Map ? rawLast.cast<String, dynamic>() : null,
    );
  }
}
