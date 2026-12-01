import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/discovered_tv.dart';

class TvDiscoveryService {
  static final _multicastAddress = InternetAddress('239.255.255.250');
  static const _ssdpPort = 1900;
  static const _searchTargets = <String>[
    'urn:lge-com:service:webos-second-screen:1',
    'urn:schemas-upnp-org:device:MediaRenderer:1',
    'ssdp:all',
  ];

  final http.Client _client = http.Client();

  Future<String?> detectLocalSubnetHint() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLinkLocal: false,
      );
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (addr.isLoopback) {
            continue;
          }
          if (ip.startsWith('192.168.') ||
              ip.startsWith('10.') ||
              _isPrivate172(ip)) {
            final parts = ip.split('.');
            if (parts.length == 4) {
              return '${parts[0]}.${parts[1]}.${parts[2]}.x';
            }
          }
        }
      }
    } catch (_) {
      /* игнорируем, подсказка необязательна */
    }
    return null;
  }

  bool _isPrivate172(String ip) {
    if (!ip.startsWith('172.')) {
      return false;
    }
    final parts = ip.split('.');
    if (parts.length != 4) {
      return false;
    }
    final second = int.tryParse(parts[1]) ?? -1;
    return second >= 16 && second <= 31;
  }

  Future<List<DiscoveredTv>> discoverTVs({
    Duration waitDuration = const Duration(seconds: 3),
  }) async {
    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    socket.broadcastEnabled = true;

    final locations = <String, String>{};
    final servers = <String, String>{};
    final sts = <String, String>{};

    final sub = socket.listen((event) {
      if (event != RawSocketEvent.read) {
        return;
      }
      Datagram? datagram;
      while ((datagram = socket.receive()) != null) {
        final packet = utf8.decode(datagram!.data, allowMalformed: true);
        final headers = _parseHeaders(packet);
        final location = headers['location'] ?? '';
        var ip = datagram.address.address;
        if (location.isNotEmpty) {
          final uri = Uri.tryParse(location);
          if (uri != null && uri.host.isNotEmpty) {
            ip = uri.host;
          }
        }
        if (ip.isEmpty || ip == '127.0.0.1') {
          continue;
        }
        locations.putIfAbsent(ip, () => location);
        if ((headers['server'] ?? '').isNotEmpty) {
          servers.putIfAbsent(ip, () => headers['server']!);
        }
        if ((headers['st'] ?? '').isNotEmpty) {
          sts.putIfAbsent(ip, () => headers['st']!);
        }
      }
    });

    try {
      for (final st in _searchTargets) {
        final msg = 'M-SEARCH * HTTP/1.1\r\n'
            'HOST: 239.255.255.250:1900\r\n'
            'MAN: "ssdp:discover"\r\n'
            'MX: 2\r\n'
            'ST: $st\r\n\r\n';
        socket.send(utf8.encode(msg), _multicastAddress, _ssdpPort);
      }
      await Future<void>.delayed(waitDuration);
    } finally {
      await sub.cancel();
      socket.close();
    }

    if (locations.isEmpty) {
      return const [];
    }

    final entries = locations.entries.take(14).toList();
    final results = await Future.wait(entries.map((entry) async {
      final ip = entry.key;
      final loc = entry.value;
      var name = ip;
      var model = '';
      var manufacturer = '';
      var isLg = (servers[ip] ?? '').toLowerCase().contains('webos') ||
          (sts[ip] ?? '').toLowerCase().contains('lge-com');

      if (loc.isNotEmpty) {
        try {
          final resp = await _client
              .get(Uri.parse(loc))
              .timeout(const Duration(milliseconds: 2400));
          if (resp.statusCode == 200 && resp.body.isNotEmpty) {
            final friendly = _xmlTag(resp.body, 'friendlyName');
            final modelName = _xmlTag(resp.body, 'modelName');
            final modelNumber = _xmlTag(resp.body, 'modelNumber');
            final mfg = _xmlTag(resp.body, 'manufacturer');
            if (friendly.isNotEmpty) {
              name = friendly;
            }
            model = [modelName, modelNumber]
                .where((s) => s.isNotEmpty)
                .toSet()
                .join(' ');
            manufacturer = mfg;
            final combined =
                '$name $model $manufacturer ${resp.body}'.toLowerCase();
            if (combined.contains('webos') ||
                combined.contains('lg electronics') ||
                combined.contains('lge-com')) {
              isLg = true;
            }
          }
        } catch (_) {
          /* описание UPnP недоступно — оставляем IP */
        }
      }

      return DiscoveredTv(
        ip: ip,
        name: name,
        model: model,
        manufacturer: manufacturer,
        location: loc,
        isLgWebOs: isLg,
      );
    }));

    results.sort((a, b) {
      if (a.isLgWebOs != b.isLgWebOs) {
        return a.isLgWebOs ? -1 : 1;
      }
      return a.ip.compareTo(b.ip);
    });
    return results;
  }

  Map<String, String> _parseHeaders(String raw) {
    final out = <String, String>{};
    for (final line in raw.replaceAll('\r\n', '\n').split('\n')) {
      final idx = line.indexOf(':');
      if (idx <= 0) {
        continue;
      }
      out[line.substring(0, idx).trim().toLowerCase()] =
          line.substring(idx + 1).trim();
    }
    return out;
  }

  String _xmlTag(String xml, String tag) {
    final match = RegExp(
      '<$tag[^>]*>([^<]*)</$tag>',
      caseSensitive: false,
    ).firstMatch(xml);
    if (match == null) {
      return '';
    }
    return (match.group(1) ?? '')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .trim();
  }

  void dispose() {
    _client.close();
  }
}
