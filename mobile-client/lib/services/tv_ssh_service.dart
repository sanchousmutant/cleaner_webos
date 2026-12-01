import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';

import '../models/tv_connection.dart';
import '../models/tv_status.dart';
import 'github_updater_service.dart';

class InstallOptions {
  const InstallOptions({
    this.copyDaemon = true,
    this.setupAutostart = true,
    this.startDaemon = true,
    this.installIpk = false,
    this.launchApp = true,
  });

  final bool copyDaemon;
  final bool setupAutostart;
  final bool startDaemon;
  final bool installIpk;
  final bool launchApp;
}

class TvSshService {
  static const _daemonPath = '/var/lib/webosbrew/cleaner/cleaner-daemon.js';
  static const _startPath = '/var/lib/webosbrew/cleaner/start.sh';
  static const _stopPath = '/var/lib/webosbrew/cleaner/stop.sh';
  static const _tempDir = '/media/developer/temp';
  static const _appId = 'com.sancho.cleaner';

  static const _statusScript = '''
echo "STATUS_BEGIN"
echo "UNAME=\$(uname -a 2>/dev/null)"
echo "UPTIME=\$(cut -d' ' -f1 /proc/uptime 2>/dev/null)"
SYS=\$(luna-send -n 1 luna://com.webos.service.tv.systemproperty/getSystemInfo '{"keys":["modelName","sdkVersion","firmwareVersion"]}' 2>/dev/null)
MODEL=\$(echo "\$SYS" | sed -n 's/.*"modelName"[[:space:]]*:[[:space:]]*"\\([^"]*\\)".*/\\1/p')
SDK=\$(echo "\$SYS" | sed -n 's/.*"sdkVersion"[[:space:]]*:[[:space:]]*"\\([^"]*\\)".*/\\1/p')
FW=\$(echo "\$SYS" | sed -n 's/.*"firmwareVersion"[[:space:]]*:[[:space:]]*"\\([^"]*\\)".*/\\1/p')
echo "MODEL=\$MODEL"
echo "SDK=\$SDK"
echo "FIRMWARE=\$FW"
if [ -d /var/lib/webosbrew ]; then echo "WEBOSBREW=1"; else echo "WEBOSBREW=0"; fi
if [ -f /var/lib/webosbrew/cleaner/cleaner-daemon.js ]; then echo "DAEMON_FILES=1"; else echo "DAEMON_FILES=0"; fi
if [ -L /var/lib/webosbrew/init.d/70-cleanerdaemon ]; then echo "AUTOSTART_LINK=\$(readlink /var/lib/webosbrew/init.d/70-cleanerdaemon)"; else echo "AUTOSTART_LINK="; fi
if run-parts --test /var/lib/webosbrew/init.d 2>/dev/null | grep -q "/70-cleanerdaemon\$"; then echo "RUN_PARTS=1"; else echo "RUN_PARTS=0"; fi
PING=\$(curl -s --connect-timeout 2 http://127.0.0.1:9988/ping 2>/dev/null || wget -q -O - -T 2 http://127.0.0.1:9988/ping 2>/dev/null)
echo "PING=\$PING"
LOG_PING=\$(curl -s --connect-timeout 2 http://127.0.0.1:9989/ping 2>/dev/null || wget -q -O - -T 2 http://127.0.0.1:9989/ping 2>/dev/null)
echo "LOG_PING=\$LOG_PING"
APPINFO=/media/developer/apps/usr/palm/applications/com.sancho.cleaner/appinfo.json
if [ ! -f "\$APPINFO" ]; then APPINFO=/media/cryptofs/apps/usr/palm/applications/com.sancho.cleaner/appinfo.json; fi
if [ -f "\$APPINFO" ]; then echo "APP_INSTALLED=1"; else echo "APP_INSTALLED=0"; fi
APP_VER=\$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\\([^"]*\\)".*/\\1/p' "\$APPINFO" 2>/dev/null | head -n 1)
echo "APP_VERSION=\$APP_VER"
echo "STATUS_END"
''';

  static const _pingScript = '''
sleep 2
PING=\$(curl -s --connect-timeout 3 http://127.0.0.1:9988/ping 2>/dev/null || wget -q -O - -T 3 http://127.0.0.1:9988/ping 2>/dev/null)
echo "Ответ /ping (9988): \$PING"
LOG_PING=\$(curl -s --connect-timeout 3 http://127.0.0.1:9989/ping 2>/dev/null || wget -q -O - -T 3 http://127.0.0.1:9989/ping 2>/dev/null)
echo "Ответ /ping (9989): \$LOG_PING"
''';

  static const _scanScript = '''
( curl -s --connect-timeout 3 http://127.0.0.1:9988/scan 2>/dev/null || wget -q -O - -T 20 http://127.0.0.1:9988/scan 2>/dev/null || /usr/bin/node -e 'var h=require("http");var q=h.get("http://127.0.0.1:9988/scan",function(r){var d="";r.on("data",function(c){d+=c});r.on("end",function(){process.stdout.write(d)})});q.on("error",function(e){process.stdout.write(JSON.stringify({ok:false,error:e.message}))});' )
''';

  Future<TvStatus> fetchStatus(TvConnection connection) {
    return _withClient(connection, (client) async {
      final out = await _runScript(client, _statusScript,
          timeout: const Duration(seconds: 40));
      return TvStatus.parse(out);
    });
  }

  Future<String> install(
    TvConnection connection,
    PayloadAssets assets,
    InstallOptions options, {
    void Function(String text)? onProgress,
  }) {
    if (!options.copyDaemon &&
        !options.setupAutostart &&
        !options.startDaemon &&
        !options.installIpk) {
      throw const FormatException('Выберите хотя бы один шаг установки.');
    }
    return _withClient(connection, (client) async {
      final log = StringBuffer();
      void step(String text) {
        log.writeln(text);
        onProgress?.call(log.toString());
      }

      step('[1/5] Проверка окружения webosbrew и создание каталогов...');
      await _runScript(
        client,
        'set -e\nmkdir -p /var/lib/webosbrew/cleaner /var/lib/webosbrew/init.d $_tempDir',
        timeout: const Duration(seconds: 30),
      );

      if (options.copyDaemon) {
        step(
            '[2/5] Загрузка cleaner-daemon.js, start.sh, stop.sh (LF, cat >)...');
        final files = <MapEntry<String, Uint8List>>[
          MapEntry(_daemonPath, _normalize(assets.daemon)),
          MapEntry(_startPath, _normalize(assets.startScript)),
          MapEntry(_stopPath, _normalize(assets.stopScript)),
        ];
        for (final file in files) {
          await _upload(client, file.key, file.value);
          final size = await _remoteSize(client, file.key);
          if (size != file.value.length) {
            throw Exception(
                'Размер ${file.key} на ТВ не совпал (ожидалось ${file.value.length}, получено $size).');
          }
          step('  загружено: ${file.key} (${file.value.length} байт)');
        }
        await _runScript(client, 'set -e\nchmod +x $_startPath $_stopPath',
            timeout: const Duration(seconds: 20));
        step('  права на запуск установлены');
      } else {
        step('[2/5] Копирование файлов демона пропущено.');
      }

      if (options.setupAutostart) {
        step(
            '[3/5] Настройка автозапуска /var/lib/webosbrew/init.d/70-cleanerdaemon...');
        final out = await _runScript(
          client,
          '''set -e
ln -sf /var/lib/webosbrew/cleaner/start.sh /var/lib/webosbrew/init.d/70-cleanerdaemon
if run-parts --test /var/lib/webosbrew/init.d | grep -q "/70-cleanerdaemon\$"; then
  echo "run-parts: OK"
else
  echo "run-parts: NOT FOUND" >&2
  exit 1
fi''',
          timeout: const Duration(seconds: 20),
        );
        step(out.trim());
      } else {
        step('[3/5] Настройка автозапуска пропущена.');
      }

      if (options.startDaemon) {
        step('[4/5] Перезапуск демона...');
        final out = await _runScript(
          client,
          '($_startPath >/dev/null 2>&1 || true)\n($_stopPath >/dev/null 2>&1 || true)\n$_startPath >/dev/null 2>&1\n$_pingScript',
          timeout: const Duration(seconds: 35),
        );
        step(out.trim());
      } else {
        step('[4/5] Запуск демона пропущен.');
      }

      if (options.installIpk) {
        final remoteIpk = '$_tempDir/${assets.ipkName}';
        step('[5/5] Загрузка и установка ${assets.ipkName}...');
        await _upload(client, remoteIpk, assets.ipk);
        final size = await _remoteSize(client, remoteIpk);
        if (size != assets.ipk.length) {
          throw Exception(
              'Размер .ipk на ТВ не совпал (ожидалось ${assets.ipk.length}, получено $size).');
        }
        step('  загружено: $remoteIpk ($size байт)');
        final out = await _runScript(
          client,
          _ipkInstallScript(remoteIpk),
          timeout: const Duration(seconds: 180),
        );
        step(out.trim());
        if (options.launchApp) {
          final launch = await _runScript(
            client,
            "luna-send -n 1 luna://com.webos.applicationManager/launch '{\"id\":\"$_appId\"}' 2>&1 || true",
            timeout: const Duration(seconds: 20),
          );
          step(launch.trim().isEmpty
              ? '  приложение запущено'
              : '  ${launch.trim()}');
        }
      } else {
        step('[5/5] Установка .ipk не выбрана.');
      }

      step('DONE');
      return log.toString();
    });
  }

  Future<String> control(TvConnection connection, String action) {
    return _withClient(connection, (client) async {
      String script;
      Duration timeout;
      switch (action) {
        case 'start':
          script = '$_startPath\n$_pingScript';
          timeout = const Duration(seconds: 40);
          break;
        case 'stop':
          script = '$_stopPath && echo "Демон остановлен."';
          timeout = const Duration(seconds: 30);
          break;
        case 'restart':
          script =
              '($_startPath || true)\n($_stopPath || true)\n$_startPath\n$_pingScript';
          timeout = const Duration(seconds: 45);
          break;
        case 'uninstall':
          script = '''($_stopPath || true)
rm -f /var/lib/webosbrew/init.d/70-cleanerdaemon
rm -rf /var/lib/webosbrew/cleaner
luna-send -n 1 luna://com.webos.appInstallService/dev/remove '{"id":"$_appId"}' 2>&1 || true
echo "Удаление завершено."''';
          timeout = const Duration(seconds: 60);
          break;
        default:
          throw FormatException('Неизвестное действие: $action');
      }
      return _runScript(client, script, timeout: timeout);
    });
  }

  Future<Map<String, dynamic>> scan(TvConnection connection) {
    return _withClient(connection, (client) async {
      final out = await _runScript(client, _scanScript,
          timeout: const Duration(seconds: 150));
      return _extractJson(out);
    });
  }

  Future<Map<String, dynamic>> clean(
      TvConnection connection, Map<String, dynamic> request) {
    return _postLoopbackJson(
      connection,
      '/clean',
      request,
      timeout: const Duration(seconds: 180),
    );
  }

  Future<Map<String, dynamic>> saveAutostart(
      TvConnection connection, List<String> disabledIds) {
    return _postLoopbackJson(
      connection,
      '/autostart',
      {'disabled': disabledIds},
      timeout: const Duration(seconds: 60),
    );
  }

  Future<Map<String, dynamic>> _postLoopbackJson(
    TvConnection connection,
    String path,
    Map<String, dynamic> payload, {
    required Duration timeout,
  }) {
    return _withClient(connection, (client) async {
      final encoded = base64Encode(utf8.encode(jsonEncode(payload)));
      final js = 'var h=require("http"),b=new Buffer("$encoded","base64");'
          'var r=h.request({host:"127.0.0.1",port:9988,path:"$path",method:"POST",'
          'headers:{"Content-Type":"application/json","Content-Length":b.length}},'
          'function(s){var d="";s.on("data",function(c){d+=c});s.on("end",function(){process.stdout.write(d)})});'
          'r.on("error",function(e){process.stdout.write(JSON.stringify({ok:false,error:e.message}))});r.end(b);';
      final script = "/usr/bin/node -e '$js' || node -e '$js'";
      final out = await _runScript(client, script, timeout: timeout);
      return _extractJson(out);
    });
  }

  Future<String> readLogs(TvConnection connection) {
    return _withClient(connection, (client) async {
      return _runScript(
        client,
        '''echo "===== tail -n 150 /tmp/cleaner-daemon.log ====="
tail -n 150 /tmp/cleaner-daemon.log 2>/dev/null || echo "(лог недоступен)"
echo ""
echo "===== last-result.json ====="
cat /var/lib/webosbrew/cleaner/last-result.json 2>/dev/null || echo "(отчётов пока нет)"''',
        timeout: const Duration(seconds: 40),
      );
    });
  }

  Future<T> _withClient<T>(TvConnection connection,
      Future<T> Function(SSHClient client) action) async {
    if (connection.host.trim().isEmpty) {
      throw const FormatException('Укажите IP-адрес телевизора.');
    }
    final client = await _connect(connection);
    try {
      return await action(client);
    } finally {
      client.close();
    }
  }

  Future<SSHClient> _connect(TvConnection connection) async {
    SSHSocket socket;
    try {
      socket = await SSHSocket.connect(
        connection.host.trim(),
        connection.port,
        timeout: const Duration(seconds: 12),
      );
    } on SocketException catch (err) {
      throw Exception(
          'Нет подключения к ${connection.host}:${connection.port}: ${err.message}');
    }

    List<SSHKeyPair>? identities;
    if (connection.authMode != 'password') {
      final keyPath = connection.keyPath;
      if (keyPath != null && keyPath.isNotEmpty) {
        final file = File(keyPath);
        if (!await file.exists()) {
          throw Exception('Файл SSH-ключа не найден: $keyPath');
        }
        final pem = await file.readAsString();
        try {
          final passphrase = connection.password;
          final encrypted = SSHKeyPair.isEncryptedPem(pem);
          if (encrypted &&
              (passphrase == null || passphrase.isEmpty)) {
            throw Exception(
                'SSH-ключ зашифрован: укажите пароль-фразу в поле пароля.');
          }
          identities = SSHKeyPair.fromPem(
            pem,
            encrypted ? passphrase : null,
          );
        } catch (err) {
          throw Exception('Не удалось прочитать SSH-ключ: $err');
        }
      } else if (connection.authMode == 'key') {
        throw const FormatException(
            'Выберите файл SSH-ключа или переключитесь на пароль.');
      }
    }

    final password = connection.effectivePassword;
    final client = SSHClient(
      socket,
      username: connection.user,
      identities: identities,
      onPasswordRequest: connection.usesPassword ? () => password : null,
      onUserInfoRequest: connection.usesPassword
          ? (request) => List<String>.filled(request.prompts.length, password)
          : null,
    );
    try {
      await client.authenticated.timeout(const Duration(seconds: 25));
    } catch (err) {
      client.close();
      throw Exception(
          'Ошибка SSH-авторизации ${connection.user}@${connection.host}: $err');
    }
    return client;
  }

  Future<String> _runScript(SSHClient client, String script,
      {required Duration timeout}) {
    final bytes =
        Uint8List.fromList(utf8.encode(script.replaceAll('\r\n', '\n')));
    return _execute(client, '/bin/sh -s', stdinBytes: bytes, timeout: timeout);
  }

  Future<void> _upload(
      SSHClient client, String remotePath, Uint8List data) async {
    await _execute(
      client,
      'cat > ${_quote(remotePath)}',
      stdinBytes: data,
      timeout: const Duration(seconds: 120),
    );
  }

  Uint8List _normalize(Uint8List input) {
    final text = utf8.decode(input, allowMalformed: true);
    return Uint8List.fromList(
        utf8.encode(text.replaceAll('\r\n', '\n').replaceAll('\r', '\n')));
  }

  Future<int> _remoteSize(SSHClient client, String remotePath) async {
    final out = await _runScript(
      client,
      "wc -c < ${_quote(remotePath)} 2>/dev/null | tr -d ' '",
      timeout: const Duration(seconds: 20),
    );
    return int.tryParse(out.trim()) ?? -1;
  }

  Future<String> _execute(
    SSHClient client,
    String command, {
    Uint8List? stdinBytes,
    required Duration timeout,
  }) async {
    final session = await client.execute(command);
    final out = BytesBuilder(copy: false);
    final err = BytesBuilder(copy: false);
    final stdoutFuture = session.stdout.listen(out.add).asFuture<void>();
    final stderrFuture = session.stderr.listen(err.add).asFuture<void>();
    if (stdinBytes != null && stdinBytes.isNotEmpty) {
      session.stdin.add(stdinBytes);
    }
    await session.stdin.close();
    try {
      await session.done.timeout(
        timeout,
        onTimeout: () {
          client.close();
          throw TimeoutException('Превышено время ожидания SSH-команды.');
        },
      );
    } finally {
      await Future.wait([stdoutFuture, stderrFuture]);
    }
    final stdoutText = utf8.decode(out.takeBytes(), allowMalformed: true);
    final stderrText = utf8.decode(err.takeBytes(), allowMalformed: true);
    final exitCode = session.exitCode;
    if (exitCode != null && exitCode != 0) {
      final message =
          stderrText.trim().isNotEmpty ? stderrText.trim() : stdoutText.trim();
      throw Exception(message.isEmpty
          ? 'SSH-команда завершилась с кодом $exitCode.'
          : message);
    }
    if (stderrText.trim().isEmpty) {
      return stdoutText;
    }
    return '$stdoutText\n$stderrText';
  }

  Map<String, dynamic> _extractJson(String raw) {
    final start = raw.indexOf('{');
    final end = raw.lastIndexOf('}');
    if (start < 0 || end <= start) {
      throw FormatException('Демон вернул некорректный ответ: ${raw.trim()}');
    }
    final data = jsonDecode(raw.substring(start, end + 1));
    if (data is! Map) {
      throw const FormatException('Демон вернул неожиданный JSON.');
    }
    return data.cast<String, dynamic>();
  }

  String _ipkInstallScript(String remoteIpk) {
    final quoted = _quote(remoteIpk);
    return '''IPK=$quoted
rm -f /tmp/cleaner_inst.fifo && mkfifo /tmp/cleaner_inst.fifo
( luna-send -i luna://com.webos.appInstallService/dev/install '{"id":"$_appId","ipkUrl":"'"\$IPK"'","subscribe":true}' > /tmp/cleaner_inst.fifo 2>&1 & LPID=\$!
  FOUND=0
  while IFS= read -r line; do
    case "\$line" in
      *'"state":"installed"'*) echo "\$line"; FOUND=1; break ;;
      *errorCode*|*FAILED*) echo "\$line"; break ;;
      *) echo "\$line" ;;
    esac
  done < /tmp/cleaner_inst.fifo
  kill "\$LPID" 2>/dev/null || true
  wait "\$LPID" 2>/dev/null || true
  rm -f /tmp/cleaner_inst.fifo
  [ "\$FOUND" = "1" ] || exit 1
)''';
  }

  String _quote(String value) {
    if (RegExp(r'^[a-zA-Z0-9._/:@%+=,-]+$').hasMatch(value)) {
      return value;
    }
    return "'${value.replaceAll("'", "'\\''")}'";
  }
}
