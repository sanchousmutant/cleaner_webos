class TvConnection {
  const TvConnection({
    required this.host,
    this.port = 22,
    this.user = 'root',
    this.authMode = 'auto',
    this.keyPath,
    this.password,
  });

  final String host;
  final int port;
  final String user;
  final String authMode;
  final String? keyPath;
  final String? password;

  bool get usesPassword => authMode != 'key';

  String get effectivePassword {
    final value = password;
    if (value == null || value.isEmpty) {
      return 'alpine';
    }
    return value;
  }
}
