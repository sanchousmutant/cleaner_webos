import 'package:shared_preferences/shared_preferences.dart';

class SavedSettings {
  const SavedSettings({
    required this.host,
    required this.port,
    required this.user,
    required this.authMode,
    required this.keyPath,
    this.recentHosts = const [],
  });

  final String host;
  final int port;
  final String user;
  final String authMode;
  final String keyPath;
  final List<String> recentHosts;

  static const empty = SavedSettings(
    host: '',
    port: 22,
    user: 'root',
    authMode: 'auto',
    keyPath: '',
    recentHosts: [],
  );
}

class SettingsService {
  static const _hostKey = 'tv_host';
  static const _portKey = 'tv_port';
  static const _userKey = 'tv_user';
  static const _authKey = 'tv_auth_mode';
  static const _keyPathKey = 'tv_key_path';
  static const _recentHostsKey = 'tv_recent_hosts';

  Future<SavedSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    return SavedSettings(
      host: prefs.getString(_hostKey) ?? '',
      port: prefs.getInt(_portKey) ?? 22,
      user: prefs.getString(_userKey) ?? 'root',
      authMode: prefs.getString(_authKey) ?? 'auto',
      keyPath: prefs.getString(_keyPathKey) ?? '',
      recentHosts: prefs.getStringList(_recentHostsKey) ?? const [],
    );
  }

  Future<void> save(SavedSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_hostKey, settings.host);
    await prefs.setInt(_portKey, settings.port);
    await prefs.setString(_userKey, settings.user);
    await prefs.setString(_authKey, settings.authMode);
    await prefs.setString(_keyPathKey, settings.keyPath);
    await prefs.setStringList(_recentHostsKey, settings.recentHosts);
  }
}
