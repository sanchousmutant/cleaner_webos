import 'dart:convert';

class PingInfo {
  const PingInfo({
    required this.version,
    required this.pid,
    required this.uptimeSec,
  });

  final String version;
  final int pid;
  final int uptimeSec;

  static PingInfo? parse(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return null;
    }
    try {
      final data = jsonDecode(raw.trim());
      if (data is! Map || data['ok'] != true) {
        return null;
      }
      return PingInfo(
        version: '${data['version'] ?? ''}',
        pid: int.tryParse('${data['pid'] ?? 0}') ?? 0,
        uptimeSec: int.tryParse('${data['uptimeSec'] ?? 0}') ?? 0,
      );
    } catch (_) {
      return null;
    }
  }
}

class TvStatus {
  const TvStatus({
    required this.uname,
    required this.model,
    required this.sdkVersion,
    required this.firmware,
    required this.uptimeSec,
    required this.webosbrew,
    required this.daemonFiles,
    required this.runPartsOk,
    required this.autostartLink,
    required this.ping,
    required this.logPing,
    required this.appInstalled,
    required this.appVersion,
  });

  final String uname;
  final String model;
  final String sdkVersion;
  final String firmware;
  final int uptimeSec;
  final bool webosbrew;
  final bool daemonFiles;
  final bool runPartsOk;
  final String autostartLink;
  final PingInfo? ping;
  final PingInfo? logPing;
  final bool appInstalled;
  final String appVersion;

  factory TvStatus.parse(String output) {
    final map = <String, String>{};
    for (final line in output.replaceAll('\r\n', '\n').split('\n')) {
      final index = line.indexOf('=');
      if (index <= 0) {
        continue;
      }
      map[line.substring(0, index)] = line.substring(index + 1);
    }
    return TvStatus(
      uname: map['UNAME'] ?? '',
      model: map['MODEL'] ?? '',
      sdkVersion: map['SDK'] ?? '',
      firmware: map['FIRMWARE'] ?? '',
      uptimeSec: double.tryParse((map['UPTIME'] ?? '').trim())?.toInt() ?? 0,
      webosbrew: map['WEBOSBREW'] == '1',
      daemonFiles: map['DAEMON_FILES'] == '1',
      runPartsOk: map['RUN_PARTS'] == '1',
      autostartLink: map['AUTOSTART_LINK'] ?? '',
      ping: PingInfo.parse(map['PING']),
      logPing: PingInfo.parse(map['LOG_PING']),
      appInstalled: map['APP_INSTALLED'] == '1',
      appVersion: map['APP_VERSION'] ?? '',
    );
  }
}
