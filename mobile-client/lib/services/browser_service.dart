import 'package:flutter/services.dart';

class BrowserService {
  static const _channel = MethodChannel('com.sancho.cleanertv/browser');

  Future<bool> openUrl(String url) async {
    try {
      final result = await _channel.invokeMethod<bool>('openUrl', {'url': url});
      return result == true;
    } catch (_) {
      return false;
    }
  }
}
