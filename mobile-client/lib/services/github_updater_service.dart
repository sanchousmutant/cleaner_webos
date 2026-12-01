import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

class PayloadAssets {
  const PayloadAssets({
    required this.daemon,
    required this.startScript,
    required this.stopScript,
    required this.ipk,
    required this.ipkName,
    required this.source,
    required this.updatedAt,
  });

  final Uint8List daemon;
  final Uint8List startScript;
  final Uint8List stopScript;
  final Uint8List ipk;
  final String ipkName;
  final String source;
  final DateTime? updatedAt;

  String get daemonVersion {
    final text = utf8.decode(daemon, allowMalformed: true);
    final match = RegExp(r"VERSION\s*=\s*'([^']+)'").firstMatch(text);
    return match?.group(1) ?? '';
  }
}

class AssetSyncResult {
  const AssetSyncResult({required this.assets, required this.log});

  final PayloadAssets assets;
  final String log;
}

class GithubUpdaterService {
  static const repoOwner = 'sanchousmutant';
  static const repoName = 'cleaner_webos';
  static const _bundledIpk = 'com.sancho.cleaner_1.2.0_all.ipk';

  static const _daemonAsset = 'assets/payload/cleaner-daemon.js';
  static const _startAsset = 'assets/payload/start.sh';
  static const _stopAsset = 'assets/payload/stop.sh';

  final http.Client _client = http.Client();
  Directory? _cacheDir;

  Future<PayloadAssets> loadAssets() async {
    final cached = await _loadCache();
    if (cached != null) {
      return cached;
    }
    return _loadBundled();
  }

  Future<PayloadAssets> clearCache() async {
    final dir = await _cacheDirectory();
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
    _cacheDir = null;
    return _loadBundled();
  }

  Future<PayloadAssets> _loadBundled() async {
    final daemon = await rootBundle.load(_daemonAsset);
    final start = await rootBundle.load(_startAsset);
    final stop = await rootBundle.load(_stopAsset);
    final ipk = await rootBundle.load('assets/payload/$_bundledIpk');
    return PayloadAssets(
      daemon:
          daemon.buffer.asUint8List(daemon.offsetInBytes, daemon.lengthInBytes),
      startScript:
          start.buffer.asUint8List(start.offsetInBytes, start.lengthInBytes),
      stopScript:
          stop.buffer.asUint8List(stop.offsetInBytes, stop.lengthInBytes),
      ipk: ipk.buffer.asUint8List(ipk.offsetInBytes, ipk.lengthInBytes),
      ipkName: _bundledIpk,
      source: 'bundled',
      updatedAt: null,
    );
  }

  Future<Directory> _cacheDirectory() async {
    final existing = _cacheDir;
    if (existing != null) {
      return existing;
    }
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/payload-cache');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _cacheDir = dir;
    return dir;
  }

  Future<PayloadAssets?> _loadCache() async {
    try {
      final dir = await _cacheDirectory();
      final metaFile = File('${dir.path}/meta.json');
      if (!await metaFile.exists()) {
        return null;
      }
      final meta = jsonDecode(await metaFile.readAsString());
      if (meta is! Map) {
        return null;
      }
      final ipkName = '${meta['ipkName'] ?? ''}';
      if (ipkName.isEmpty) {
        return null;
      }
      final daemon = File('${dir.path}/cleaner-daemon.js');
      final start = File('${dir.path}/start.sh');
      final stop = File('${dir.path}/stop.sh');
      final ipk = File('${dir.path}/$ipkName');
      if (!await daemon.exists() ||
          !await start.exists() ||
          !await stop.exists() ||
          !await ipk.exists()) {
        return null;
      }
      final updatedRaw = '${meta['updatedAt'] ?? ''}';
      return PayloadAssets(
        daemon: await daemon.readAsBytes(),
        startScript: await start.readAsBytes(),
        stopScript: await stop.readAsBytes(),
        ipk: await ipk.readAsBytes(),
        ipkName: ipkName,
        source: '${meta['source'] ?? 'github-cache'}',
        updatedAt: DateTime.tryParse(updatedRaw),
      );
    } catch (_) {
      return null;
    }
  }

  Future<AssetSyncResult> syncFromGithub() async {
    final log = StringBuffer();
    final dist = await _fetchContents('dist');
    final daemonFiles = await _fetchContents('daemon');

    final ipks = dist
        .where((item) =>
            _isFile(item) && '${item['name']}'.toLowerCase().endsWith('.ipk'))
        .toList();
    ipks.sort((a, b) => '${a['name']}'.compareTo('${b['name']}'));
    if (ipks.isEmpty) {
      throw const FormatException(
          'В каталоге dist/ репозитория не найден .ipk.');
    }
    final ipkItem = ipks.last;
    final daemonItem = _findByName(daemonFiles, 'cleaner-daemon.js');
    final startItem = _findByName(daemonFiles, 'start.sh');
    final stopItem = _findByName(daemonFiles, 'stop.sh');
    if (daemonItem == null || startItem == null || stopItem == null) {
      throw const FormatException(
          'В каталоге daemon/ репозитория не хватает файлов демона.');
    }

    final daemon = await _download(daemonItem);
    log.writeln('Скачано: cleaner-daemon.js (${daemon.length} байт)');
    final start = await _download(startItem);
    log.writeln('Скачано: start.sh (${start.length} байт)');
    final stop = await _download(stopItem);
    log.writeln('Скачано: stop.sh (${stop.length} байт)');
    final ipk = await _download(ipkItem);
    final ipkName = '${ipkItem['name']}';
    log.writeln('Скачано: $ipkName (${ipk.length} байт)');

    final now = DateTime.now();
    final assets = PayloadAssets(
      daemon: daemon,
      startScript: start,
      stopScript: stop,
      ipk: ipk,
      ipkName: ipkName,
      source: 'github',
      updatedAt: now,
    );
    await _saveCache(assets);
    log.writeln('Кэш сохранён.');
    return AssetSyncResult(assets: assets, log: log.toString().trimRight());
  }

  Future<String?> latestReleaseTag() async {
    final uri = Uri.parse(
        'https://api.github.com/repos/$repoOwner/$repoName/releases/latest');
    final response = await _client
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 20));
    if (response.statusCode == 404) {
      return null;
    }
    if (response.statusCode != 200) {
      throw HttpException('GitHub API: HTTP ${response.statusCode}');
    }
    final data = jsonDecode(response.body);
    if (data is Map && data['tag_name'] != null) {
      return '${data['tag_name']}';
    }
    return null;
  }

  Map<String, String> get _headers => const {
        'Accept': 'application/vnd.github+json',
        'User-Agent': 'cleaner-tv-mobile',
      };

  bool _isFile(Map<String, dynamic> item) => '${item['type'] ?? ''}' != 'dir';

  Map<String, dynamic>? _findByName(
      List<Map<String, dynamic>> list, String name) {
    for (final item in list) {
      if ('${item['name']}' == name && _isFile(item)) {
        return item;
      }
    }
    return null;
  }

  Future<List<Map<String, dynamic>>> _fetchContents(String dir) async {
    final uri = Uri.parse(
        'https://api.github.com/repos/$repoOwner/$repoName/contents/$dir');
    final response = await _client
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) {
      final hint = response.statusCode == 403
          ? ' (возможно, исчерпан лимит GitHub API)'
          : '';
      throw HttpException('GitHub API $dir: HTTP ${response.statusCode}$hint');
    }
    final data = jsonDecode(response.body);
    if (data is! List) {
      throw const FormatException('GitHub API вернул неожиданный ответ.');
    }
    return data
        .whereType<Map>()
        .map((item) => item.cast<String, dynamic>())
        .toList();
  }

  Future<Uint8List> _download(Map<String, dynamic> item) async {
    var target = '${item['download_url'] ?? ''}';
    if (target.isEmpty) {
      final path = '${item['path'] ?? ''}';
      final encoded = path.split('/').map(Uri.encodeComponent).join('/');
      target =
          'https://raw.githubusercontent.com/$repoOwner/$repoName/HEAD/$encoded';
    }
    final response = await _client
        .get(Uri.parse(target), headers: _headers)
        .timeout(const Duration(seconds: 40));
    if (response.statusCode != 200) {
      throw HttpException(
          'HTTP ${response.statusCode} при загрузке ${item['name']}');
    }
    if (response.bodyBytes.isEmpty) {
      throw FormatException('Пустой файл ${item['name']}');
    }
    return response.bodyBytes;
  }

  Future<void> _saveCache(PayloadAssets assets) async {
    final dir = await _cacheDirectory();
    final existing = await dir.list().toList();
    for (final entry in existing) {
      if (entry is File && entry.path.toLowerCase().endsWith('.ipk')) {
        await entry.delete();
      }
    }
    await File('${dir.path}/cleaner-daemon.js')
        .writeAsBytes(assets.daemon, flush: true);
    await File('${dir.path}/start.sh')
        .writeAsBytes(assets.startScript, flush: true);
    await File('${dir.path}/stop.sh')
        .writeAsBytes(assets.stopScript, flush: true);
    await File('${dir.path}/${assets.ipkName}')
        .writeAsBytes(assets.ipk, flush: true);
    final meta = jsonEncode({
      'source': assets.source,
      'ipkName': assets.ipkName,
      'updatedAt': assets.updatedAt?.toIso8601String() ??
          DateTime.now().toIso8601String(),
    });
    await File('${dir.path}/meta.json').writeAsString(meta, flush: true);
  }

  void dispose() {
    _client.close();
  }
}
