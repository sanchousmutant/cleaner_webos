import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/daemon_logs.dart';

class TvHttpService {
  final http.Client _client = http.Client();

  Future<DaemonLogsSnapshot> fetchLogs(String host, {int lines = 200}) async {
    final trimmed = host.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Сначала укажите IP-адрес телевизора.');
    }
    final uri = Uri.parse(
        'http://$trimmed:9989/logs?format=json&lines=$lines&_=${DateTime.now().millisecondsSinceEpoch}');
    final response =
        await _client.get(uri).timeout(const Duration(seconds: 6));
    if (response.statusCode != 200) {
      throw HttpException('Веб-логи :9989 вернули HTTP ${response.statusCode}');
    }
    final data = jsonDecode(response.body);
    if (data is! Map || data['ok'] != true) {
      throw const FormatException('Некорректный ответ сервиса логов :9989.');
    }
    return DaemonLogsSnapshot.fromJson(data.cast<String, dynamic>());
  }

  void dispose() {
    _client.close();
  }
}
