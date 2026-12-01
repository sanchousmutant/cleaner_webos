package main

import (
	"bytes"
	"context"
	"fmt"
	"strings"
	"time"

	"golang.org/x/crypto/ssh"
)

type InstallOptions struct {
	CopyDaemon     bool `json:"copyDaemon"`
	SetupAutostart bool `json:"setupAutostart"`
	StartDaemon    bool `json:"startDaemon"`
	InstallIpk     bool `json:"installIpk"`
	LaunchApp      bool `json:"launchApp"`
}

const pingCheckScript = `sleep 2
PING=$(curl -s --connect-timeout 3 http://127.0.0.1:9988/ping 2>/dev/null || wget -q -O - -T 3 http://127.0.0.1:9988/ping 2>/dev/null)
echo "Ответ /ping (9988): $PING"
LOG_PING=$(curl -s --connect-timeout 3 http://127.0.0.1:9989/ping 2>/dev/null || wget -q -O - -T 3 http://127.0.0.1:9989/ping 2>/dev/null)
echo "Ответ /ping (9989): $LOG_PING"`

func installOnTV(ctx context.Context, client *ssh.Client, p Payload, opts InstallOptions) (string, error) {
	var log strings.Builder
	logf := func(format string, args ...any) {
		fmt.Fprintf(&log, format+"\n", args...)
	}

	if !opts.CopyDaemon && !opts.SetupAutostart && !opts.StartDaemon && !opts.InstallIpk {
		return "", fmt.Errorf("не выбран ни один шаг установки")
	}

	logf("[1/5] Проверка окружения webosbrew и создание каталогов...")
	if out, err := runScript(ctx, client, "set -e\nmkdir -p /var/lib/webosbrew/cleaner /var/lib/webosbrew/init.d /media/developer/temp", 30*time.Second); err != nil {
		logf("%s", strings.TrimSpace(out))
		return log.String(), fmt.Errorf("шаг 1: %w", err)
	}

	if opts.CopyDaemon {
		logf("[2/5] Загрузка cleaner-daemon.js, start.sh, stop.sh (нормализация LF, cat >)...")
		files := []struct {
			remote string
			data   []byte
			text   bool
			exec   bool
		}{
			{daemonRemotePath, p.Daemon, true, false},
			{startRemotePath, p.StartScript, true, true},
			{stopRemotePath, p.StopScript, true, true},
		}
		for _, f := range files {
			data := f.data
			if f.text {
				data = normalizeText(data)
			}
			if err := uploadBytes(ctx, client, f.remote, data, 45*time.Second); err != nil {
				return log.String(), fmt.Errorf("шаг 2: %w", err)
			}
			size, err := remoteSize(ctx, client, f.remote)
			if err != nil || size != int64(len(data)) {
				return log.String(), fmt.Errorf("шаг 2: размер %s на ТВ не совпал (ожидалось %d, получено %d)", f.remote, len(data), size)
			}
			logf("  загружено: %s (%d байт)", f.remote, size)
		}
		if _, err := runScript(ctx, client, "set -e\nchmod +x "+startRemotePath+" "+stopRemotePath, 20*time.Second); err != nil {
			return log.String(), fmt.Errorf("шаг 2: chmod: %w", err)
		}
		logf("  права на запуск установлены")
	} else {
		logf("[2/5] Копирование файлов демона пропущено.")
	}

	if opts.SetupAutostart {
		logf("[3/5] Настройка автозапуска /var/lib/webosbrew/init.d/70-cleanerdaemon...")
		script := `set -e
ln -sf /var/lib/webosbrew/cleaner/start.sh /var/lib/webosbrew/init.d/70-cleanerdaemon
if run-parts --test /var/lib/webosbrew/init.d | grep -q "/70-cleanerdaemon$"; then
  echo "run-parts: OK"
else
  echo "run-parts: NOT FOUND" >&2
  exit 1
fi`
		out, err := runScript(ctx, client, script, 20*time.Second)
		logf("%s", strings.TrimSpace(out))
		if err != nil {
			return log.String(), fmt.Errorf("шаг 3: %w", err)
		}
	} else {
		logf("[3/5] Настройка автозапуска пропущена.")
	}

	if opts.StartDaemon {
		logf("[4/5] Перезапуск демона...")
		script := startRemotePath + " >/dev/null 2>&1 || true\n" +
			stopRemotePath + " >/dev/null 2>&1 || true\n" +
			startRemotePath + " >/dev/null 2>&1\n" +
			pingCheckScript
		out, err := runScript(ctx, client, script, 30*time.Second)
		logf("%s", strings.TrimSpace(out))
		if err != nil {
			return log.String(), fmt.Errorf("шаг 4: %w", err)
		}
	} else {
		logf("[4/5] Запуск демона пропущен.")
	}

	if opts.InstallIpk {
		remoteIpk := remoteTempDir + "/" + p.IpkName
		logf("[5/5] Загрузка и установка %s...", p.IpkName)
		if err := uploadBytes(ctx, client, remoteIpk, p.Ipk, 90*time.Second); err != nil {
			return log.String(), fmt.Errorf("шаг 5: %w", err)
		}
		size, err := remoteSize(ctx, client, remoteIpk)
		if err != nil || size != int64(len(p.Ipk)) {
			return log.String(), fmt.Errorf("шаг 5: размер .ipk на ТВ не совпал (ожидалось %d, получено %d)", len(p.Ipk), size)
		}
		logf("  загружено: %s (%d байт)", remoteIpk, size)
		out, err := runScript(ctx, client, ipkInstallScript(remoteIpk), 150*time.Second)
		logf("%s", strings.TrimSpace(out))
		if err != nil {
			return log.String(), fmt.Errorf("шаг 5: установка luna-send: %w", err)
		}
		if opts.LaunchApp {
			launch := `luna-send -n 1 luna://com.webos.applicationManager/launch '{"id":"` + appID + `"}' 2>&1 || true`
			if out, err := runScript(ctx, client, launch, 20*time.Second); err != nil {
				logf("  приложение установлено, но запуск не удался: %s", strings.TrimSpace(out))
			} else {
				logf("  приложение запущено")
			}
		}
	} else {
		logf("[5/5] Установка .ipk не выбрана.")
	}

	logf("DONE")
	return log.String(), nil
}

func ipkInstallScript(remoteIpk string) string {
	var b bytes.Buffer
	b.WriteString("IPK=")
	b.WriteString(shellQuote(remoteIpk))
	b.WriteString(`
rm -f /tmp/cleaner_inst.fifo && mkfifo /tmp/cleaner_inst.fifo
( luna-send -i luna://com.webos.appInstallService/dev/install '{"id":"` + appID + `","ipkUrl":"'"$IPK"'","subscribe":true}' > /tmp/cleaner_inst.fifo 2>&1 & LPID=$!
  FOUND=0
  while IFS= read -r line; do
    case "$line" in
      *'"state":"installed"'*) echo "$line"; FOUND=1; break ;;
      *errorCode*|*FAILED*) echo "$line"; break ;;
      *) echo "$line" ;;
    esac
  done < /tmp/cleaner_inst.fifo
  kill "$LPID" 2>/dev/null || true
  wait "$LPID" 2>/dev/null || true
  rm -f /tmp/cleaner_inst.fifo
  [ "$FOUND" = "1" ] || exit 1
)`)
	return b.String()
}

func runDaemonControl(ctx context.Context, client *ssh.Client, action string) (string, error) {
	var script string
	switch action {
	case "start":
		script = startRemotePath + "\n" + pingCheckScript
	case "stop":
		script = stopRemotePath + " && echo \"Демон остановлен.\""
	case "restart":
		script = "(" + startRemotePath + " || true)\n(" + stopRemotePath + " || true)\n" + startRemotePath + "\n" + pingCheckScript
	case "uninstall":
		script = `( ` + stopRemotePath + ` || true )
rm -f /var/lib/webosbrew/init.d/70-cleanerdaemon
rm -rf /var/lib/webosbrew/cleaner
luna-send -n 1 luna://com.webos.appInstallService/dev/remove '{"id":"` + appID + `"}' 2>&1 || true
echo "Удаление завершено."`
	default:
		return "", fmt.Errorf("неизвестное действие: %s", action)
	}
	timeout := 40 * time.Second
	if action == "uninstall" {
		timeout = 60 * time.Second
	}
	return runScript(ctx, client, script, timeout)
}
