package main

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"regexp"
	"strings"
	"time"

	"golang.org/x/crypto/ssh"
)

type CleanRequest struct {
	Targets    []string `json:"targets"`
	Orphans    []string `json:"orphans"`
	CloseApps  []string `json:"closeApps"`
	RemoveApps []string `json:"removeApps"`
	Services   []string `json:"services"`
	DropCaches bool     `json:"dropCaches"`
}

var cleanIDRe = regexp.MustCompile(`^[a-zA-Z0-9._:@-]+$`)

func (r CleanRequest) validate() error {
	if len(r.Targets)+len(r.Orphans)+len(r.CloseApps)+len(r.RemoveApps)+len(r.Services) == 0 && !r.DropCaches {
		return errors.New("не выбрано ни одного действия очистки")
	}
	groups := [][]string{r.Targets, r.Orphans, r.CloseApps, r.RemoveApps, r.Services}
	for _, g := range groups {
		if len(g) > 200 {
			return errors.New("слишком много элементов в запросе очистки")
		}
		for _, id := range g {
			if id == "" || len(id) > 200 || !cleanIDRe.MatchString(id) {
				return fmt.Errorf("некорректный идентификатор: %q", id)
			}
		}
	}
	return nil
}

const localGetScan = `( curl -s --connect-timeout 3 http://127.0.0.1:9988/scan 2>/dev/null || wget -q -O - -T 20 http://127.0.0.1:9988/scan 2>/dev/null || /usr/bin/node -e 'var h=require("http");var q=h.get("http://127.0.0.1:9988/scan",function(r){var d="";r.on("data",function(c){d+=c});r.on("end",function(){process.stdout.write(d)})});q.on("error",function(e){process.stdout.write(JSON.stringify({ok:false,error:e.message}))});' )`

func remoteScan(ctx context.Context, client *ssh.Client) (json.RawMessage, error) {
	out, err := runScript(ctx, client, localGetScan, 120*time.Second)
	if err != nil {
		return nil, err
	}
	return extractJSON(out)
}

func remoteClean(ctx context.Context, client *ssh.Client, req CleanRequest) (json.RawMessage, error) {
	if err := req.validate(); err != nil {
		return nil, err
	}
	raw, err := json.Marshal(req)
	if err != nil {
		return nil, err
	}
	b64 := base64.StdEncoding.EncodeToString(raw)
	js := `var h=require("http"),b=new Buffer("` + b64 + `","base64");var r=h.request({host:"127.0.0.1",port:9988,path:"/clean",method:"POST",headers:{"Content-Type":"application/json","Content-Length":b.length}},function(s){var d="";s.on("data",function(c){d+=c});s.on("end",function(){process.stdout.write(d)})});r.on("error",function(e){process.stdout.write(JSON.stringify({ok:false,error:e.message}))});r.end(b);`
	script := `/usr/bin/node -e '` + js + `' || node -e '` + js + `'`
	out, err := runScript(ctx, client, script, 180*time.Second)
	if err != nil {
		return nil, err
	}
	return extractJSON(out)
}

func remoteLogs(ctx context.Context, client *ssh.Client) (string, error) {
	script := `echo "===== tail -n 150 /tmp/cleaner-daemon.log ====="
tail -n 150 /tmp/cleaner-daemon.log 2>/dev/null || echo "(лог недоступен)"
echo ""
echo "===== last-result.json ====="
cat /var/lib/webosbrew/cleaner/last-result.json 2>/dev/null || echo "(отчётов пока нет)"`
	return runScript(ctx, client, script, 30*time.Second)
}

func extractJSON(raw string) (json.RawMessage, error) {
	start := strings.Index(raw, "{")
	end := strings.LastIndex(raw, "}")
	if start < 0 || end <= start {
		msg := strings.TrimSpace(raw)
		if msg == "" {
			msg = "пустой ответ демона"
		}
		return nil, fmt.Errorf("демон вернул некорректный ответ: %s", msg)
	}
	chunk := []byte(raw[start : end+1])
	if !json.Valid(chunk) {
		return nil, errors.New("демон вернул повреждённый JSON")
	}
	return json.RawMessage(chunk), nil
}
