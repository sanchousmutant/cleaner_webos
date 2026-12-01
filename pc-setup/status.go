package main

import (
	"context"
	"encoding/json"
	"fmt"
	"strconv"
	"strings"
	"time"

	"golang.org/x/crypto/ssh"
)

type PingInfo struct {
	OK        bool   `json:"ok"`
	Version   string `json:"version"`
	PID       int    `json:"pid"`
	UptimeSec int    `json:"uptimeSec"`
}

type TVStatus struct {
	Uname        string    `json:"uname"`
	Model        string    `json:"model"`
	SDKVersion   string    `json:"sdkVersion"`
	Firmware     string    `json:"firmware"`
	UptimeSec    int       `json:"uptimeSec"`
	WebOSBrew    bool      `json:"webosbrew"`
	DaemonFiles  bool      `json:"daemonFiles"`
	Autostart    bool      `json:"autostart"`
	AutostartTo  string    `json:"autostartLink"`
	RunPartsOK   bool      `json:"runPartsOk"`
	Ping         *PingInfo `json:"ping"`
	LogPing      *PingInfo `json:"logPing"`
	AppInstalled bool      `json:"appInstalled"`
	AppVersion   string    `json:"appVersion"`
}

const statusScript = `echo "STATUS_BEGIN"
echo "UNAME=$(uname -a 2>/dev/null)"
echo "UPTIME=$(cut -d' ' -f1 /proc/uptime 2>/dev/null)"
SYS=$(luna-send -n 1 luna://com.webos.service.tv.systemproperty/getSystemInfo '{"keys":["modelName","sdkVersion","firmwareVersion"]}' 2>/dev/null)
MODEL=$(echo "$SYS" | sed -n 's/.*"modelName"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
SDK=$(echo "$SYS" | sed -n 's/.*"sdkVersion"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
FW=$(echo "$SYS" | sed -n 's/.*"firmwareVersion"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
echo "MODEL=$MODEL"
echo "SDK=$SDK"
echo "FIRMWARE=$FW"
if [ -d /var/lib/webosbrew ]; then echo "WEBOSBREW=1"; else echo "WEBOSBREW=0"; fi
if [ -f /var/lib/webosbrew/cleaner/cleaner-daemon.js ]; then echo "DAEMON_FILES=1"; else echo "DAEMON_FILES=0"; fi
if [ -L /var/lib/webosbrew/init.d/70-cleanerdaemon ]; then echo "AUTOSTART_LINK=$(readlink /var/lib/webosbrew/init.d/70-cleanerdaemon)"; else echo "AUTOSTART_LINK="; fi
if run-parts --test /var/lib/webosbrew/init.d 2>/dev/null | grep -q "/70-cleanerdaemon$"; then echo "RUN_PARTS=1"; else echo "RUN_PARTS=0"; fi
PING=$(curl -s --connect-timeout 2 http://127.0.0.1:9988/ping 2>/dev/null || wget -q -O - -T 2 http://127.0.0.1:9988/ping 2>/dev/null)
echo "PING=$PING"
LOG_PING=$(curl -s --connect-timeout 2 http://127.0.0.1:9989/ping 2>/dev/null || wget -q -O - -T 2 http://127.0.0.1:9989/ping 2>/dev/null)
echo "LOG_PING=$LOG_PING"
APPINFO=/media/developer/apps/usr/palm/applications/com.sancho.cleaner/appinfo.json
if [ ! -f "$APPINFO" ]; then APPINFO=/media/cryptofs/apps/usr/palm/applications/com.sancho.cleaner/appinfo.json; fi
if [ -f "$APPINFO" ]; then echo "APP_INSTALLED=1"; else echo "APP_INSTALLED=0"; fi
APP_VER=$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$APPINFO" 2>/dev/null | head -n 1)
echo "APP_VERSION=$APP_VER"
echo "STATUS_END"
`

func fetchStatus(ctx context.Context, client *ssh.Client) (TVStatus, string, error) {
	out, err := runScript(ctx, client, statusScript, 25*time.Second)
	if err != nil {
		return TVStatus{}, out, err
	}
	return parseStatus(out), out, nil
}

func parseStatus(out string) TVStatus {
	info := map[string]string{}
	for _, line := range strings.Split(strings.ReplaceAll(out, "\r\n", "\n"), "\n") {
		idx := strings.Index(line, "=")
		if idx <= 0 {
			continue
		}
		info[line[:idx]] = line[idx+1:]
	}
	st := TVStatus{
		Uname:        info["UNAME"],
		Model:        info["MODEL"],
		SDKVersion:   info["SDK"],
		Firmware:     info["FIRMWARE"],
		WebOSBrew:    info["WEBOSBREW"] == "1",
		DaemonFiles:  info["DAEMON_FILES"] == "1",
		AutostartTo:  info["AUTOSTART_LINK"],
		RunPartsOK:   info["RUN_PARTS"] == "1",
		AppInstalled: info["APP_INSTALLED"] == "1",
		AppVersion:   info["APP_VERSION"],
	}
	st.Autostart = st.RunPartsOK
	if v, err := strconv.ParseFloat(strings.TrimSpace(info["UPTIME"]), 64); err == nil {
		st.UptimeSec = int(v)
	}
	st.Ping = parsePing(info["PING"])
	st.LogPing = parsePing(info["LOG_PING"])
	return st
}

func parsePing(raw string) *PingInfo {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return nil
	}
	var p PingInfo
	if err := json.Unmarshal([]byte(raw), &p); err != nil {
		return nil
	}
	if !p.OK {
		return nil
	}
	return &p
}

func formatStatus(st TVStatus) string {
	var b strings.Builder
	add := func(label, value string) {
		fmt.Fprintf(&b, "%s: %s\n", label, value)
	}
	model := st.Model
	if model == "" {
		model = "не определена"
	}
	add("Модель", model)
	if st.SDKVersion != "" || st.Firmware != "" {
		add("webOS SDK / прошивка", strings.TrimSpace(st.SDKVersion+" / "+st.Firmware))
	}
	add("Система", st.Uname)
	add("Uptime ТВ", fmt.Sprintf("%d с", st.UptimeSec))
	add("webosbrew", yesNo(st.WebOSBrew))
	add("Файлы демона", installedWord(st.DaemonFiles))
	if st.Ping != nil {
		add("Демон (:9988)", fmt.Sprintf("v%s, PID %d, uptime %d с", st.Ping.Version, st.Ping.PID, st.Ping.UptimeSec))
	} else {
		add("Демон (:9988)", "не запущен")
	}
	add("Веб-логи (:9989)", availableWord(st.LogPing != nil))
	if st.RunPartsOK {
		add("Автозапуск", "активен (70-cleanerdaemon -> "+st.AutostartTo+")")
	} else {
		add("Автозапуск", "не настроен")
	}
	if st.AppInstalled {
		add("Приложение (.ipk)", "установлено "+st.AppVersion)
	} else {
		add("Приложение (.ipk)", "не установлено")
	}
	return strings.TrimRight(b.String(), "\n")
}

func yesNo(v bool) string {
	if v {
		return "да"
	}
	return "нет"
}

func installedWord(v bool) string {
	if v {
		return "установлены"
	}
	return "отсутствуют"
}

func availableWord(v bool) string {
	if v {
		return "доступны"
	}
	return "недоступны"
}
