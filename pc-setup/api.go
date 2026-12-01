package main

import (
	"context"
	"crypto/subtle"
	"embed"
	"encoding/json"
	"fmt"
	"io"
	"io/fs"
	"net"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"golang.org/x/crypto/ssh"
)

//go:embed web
var webFS embed.FS

type apiServer struct {
	token   string
	store   *PayloadStore
	preset  Preset
	keys    []string
	html    []byte
	webSub  fs.FS
	started time.Time

	uiSeen   atomic.Bool
	lastSeen atomic.Int64

	closeOnce sync.Once
	closeFn   func()
}

func newAPIServer(token string, store *PayloadStore) (*apiServer, error) {
	rawHTML, err := webFS.ReadFile("web/index.html")
	if err != nil {
		return nil, err
	}
	webSub, err := fs.Sub(webFS, "web")
	if err != nil {
		return nil, err
	}
	keys := discoverSSHKeys()
	if keys == nil {
		keys = []string{}
	}
	return &apiServer{
		token:   token,
		store:   store,
		preset:  discoverPreset(),
		keys:    keys,
		html:    []byte(strings.ReplaceAll(string(rawHTML), "__SESSION_TOKEN__", token)),
		webSub:  webSub,
		started: time.Now(),
	}, nil
}

func (s *apiServer) routes() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("/", s.handleIndex)
	mux.HandleFunc("/static/", s.handleStatic)
	mux.HandleFunc("/api/bootstrap", s.handleBootstrap)
	mux.HandleFunc("/api/heartbeat", s.handleHeartbeat)
	mux.HandleFunc("/api/close", s.handleClose)
	mux.HandleFunc("/api/discover", s.handleDiscover)
	mux.HandleFunc("/api/status", s.handleStatus)
	mux.HandleFunc("/api/install", s.handleInstall)
	mux.HandleFunc("/api/control", s.handleControl)
	mux.HandleFunc("/api/scan", s.handleScan)
	mux.HandleFunc("/api/clean", s.handleClean)
	mux.HandleFunc("/api/logs", s.handleLogs)
	mux.HandleFunc("/api/assets", s.handleAssets)
	mux.HandleFunc("/api/assets/update", s.handleAssetsUpdate)
	mux.HandleFunc("/api/assets/check", s.handleAssetsCheck)
	return s.localOnly(mux)
}

func (s *apiServer) localOnly(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		host := r.Host
		if h, _, err := net.SplitHostPort(host); err == nil {
			host = h
		}
		host = strings.Trim(host, "[]")
		if host != "127.0.0.1" && host != "localhost" && host != "::1" {
			http.Error(w, "forbidden host", http.StatusForbidden)
			return
		}
		w.Header().Set("X-Content-Type-Options", "nosniff")
		w.Header().Set("Referrer-Policy", "no-referrer")
		next.ServeHTTP(w, r)
	})
}

func (s *apiServer) handleIndex(w http.ResponseWriter, r *http.Request) {
	if r.URL.Path != "/" {
		http.NotFound(w, r)
		return
	}
	if r.Method != http.MethodGet {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	s.uiSeen.Store(true)
	s.lastSeen.Store(time.Now().UnixNano())
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("Content-Security-Policy", "default-src 'self'; img-src 'self' data:; style-src 'self'; script-src 'self'")
	_, _ = w.Write(s.html)
}

func (s *apiServer) handleStatic(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	w.Header().Set("Cache-Control", "no-cache")
	http.StripPrefix("/static/", http.FileServer(http.FS(s.webSub))).ServeHTTP(w, r)
}

func writeJSON(w http.ResponseWriter, code int, v any) {
	body, err := json.Marshal(v)
	if err != nil {
		http.Error(w, "internal error", http.StatusInternalServerError)
		return
	}
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(code)
	_, _ = w.Write(body)
}

func readJSON(r *http.Request, dst any) error {
	body, err := io.ReadAll(io.LimitReader(r.Body, 2<<20))
	if err != nil {
		return err
	}
	if len(body) == 0 {
		return fmt.Errorf("пустой запрос")
	}
	if err := json.Unmarshal(body, dst); err != nil {
		return fmt.Errorf("некорректный JSON: %w", err)
	}
	return nil
}

func (s *apiServer) requirePost(w http.ResponseWriter, r *http.Request) bool {
	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"ok": false, "error": "Требуется POST"})
		return false
	}
	return true
}

func (s *apiServer) requireToken(w http.ResponseWriter, r *http.Request) bool {
	got := r.Header.Get("X-Setup-Token")
	if subtle.ConstantTimeCompare([]byte(got), []byte(s.token)) != 1 {
		writeJSON(w, http.StatusForbidden, map[string]any{"ok": false, "error": "Недействительный токен сессии."})
		return false
	}
	return true
}

func (s *apiServer) handleBootstrap(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":            true,
		"token":         s.token,
		"preset":        s.preset,
		"keys":          s.keys,
		"assets":        s.store.Info(),
		"appId":         appID,
		"clientVersion": clientVersion,
	})
}

func (s *apiServer) handleHeartbeat(w http.ResponseWriter, r *http.Request) {
	s.lastSeen.Store(time.Now().UnixNano())
	w.WriteHeader(http.StatusNoContent)
}

func (s *apiServer) handleClose(w http.ResponseWriter, r *http.Request) {
	if !s.requirePost(w, r) {
		return
	}
	got := r.Header.Get("X-Setup-Token")
	if got == "" {
		got = r.URL.Query().Get("token")
	}
	if subtle.ConstantTimeCompare([]byte(got), []byte(s.token)) != 1 {
		writeJSON(w, http.StatusForbidden, map[string]any{"ok": false, "error": "Недействительный токен сессии."})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true})
	requestedAt := time.Now().UnixNano()
	go func() {
		time.Sleep(4 * time.Second)
		if s.lastSeen.Load() <= requestedAt {
			s.requestShutdown()
		}
	}()
}

func (s *apiServer) requestShutdown() {
	s.closeOnce.Do(func() {
		if s.closeFn != nil {
			s.closeFn()
		}
	})
}

type connBody struct {
	Conn ConnParams `json:"conn"`
}

type installBody struct {
	Conn    ConnParams     `json:"conn"`
	Options InstallOptions `json:"options"`
}

type controlBody struct {
	Conn   ConnParams `json:"conn"`
	Action string     `json:"action"`
}

type cleanBody struct {
	Conn    ConnParams   `json:"conn"`
	Request CleanRequest `json:"request"`
}

func (s *apiServer) dial(ctx context.Context, raw ConnParams) (*ssh.Client, ConnParams, error) {
	conn, err := validateConn(raw)
	if err != nil {
		return nil, conn, err
	}
	client, err := dialSSH(ctx, conn)
	if err != nil {
		return nil, conn, err
	}
	return client, conn, nil
}

func (s *apiServer) handleDiscover(w http.ResponseWriter, r *http.Request) {
	if !s.requirePost(w, r) || !s.requireToken(w, r) {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 8*time.Second)
	defer cancel()
	devices, err := discoverTVs(ctx)
	if err != nil {
		writeJSON(w, http.StatusOK, map[string]any{"ok": false, "error": err.Error()})
		return
	}
	if devices == nil {
		devices = []DiscoveredTV{}
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true, "devices": devices})
}

func (s *apiServer) handleStatus(w http.ResponseWriter, r *http.Request) {
	if !s.requirePost(w, r) || !s.requireToken(w, r) {
		return
	}
	var body connBody
	if err := readJSON(r, &body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"ok": false, "error": err.Error()})
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 40*time.Second)
	defer cancel()
	client, _, err := s.dial(ctx, body.Conn)
	if err != nil {
		writeJSON(w, http.StatusOK, map[string]any{"ok": false, "error": err.Error()})
		return
	}
	defer client.Close()

	st, out, err := fetchStatus(ctx, client)
	if err != nil {
		writeJSON(w, http.StatusOK, map[string]any{"ok": false, "error": err.Error(), "output": strings.TrimSpace(out)})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":     true,
		"status": st,
		"output": formatStatus(st),
	})
}

func (s *apiServer) handleInstall(w http.ResponseWriter, r *http.Request) {
	if !s.requirePost(w, r) || !s.requireToken(w, r) {
		return
	}
	var body installBody
	if err := readJSON(r, &body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"ok": false, "error": err.Error()})
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 300*time.Second)
	defer cancel()
	client, _, err := s.dial(ctx, body.Conn)
	if err != nil {
		writeJSON(w, http.StatusOK, map[string]any{"ok": false, "error": err.Error()})
		return
	}
	defer client.Close()

	payload := s.store.Snapshot()
	out, installErr := installOnTV(ctx, client, payload, body.Options)
	st, _, statusErr := fetchStatus(ctx, client)
	if statusErr == nil {
		out = strings.TrimSpace(out) + "\n\n" + formatStatus(st)
	}
	if installErr != nil {
		writeJSON(w, http.StatusOK, map[string]any{
			"ok":     false,
			"error":  installErr.Error(),
			"output": strings.TrimSpace(out),
		})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":     true,
		"status": st,
		"output": strings.TrimSpace(out),
	})
}

func (s *apiServer) handleControl(w http.ResponseWriter, r *http.Request) {
	if !s.requirePost(w, r) || !s.requireToken(w, r) {
		return
	}
	var body controlBody
	if err := readJSON(r, &body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"ok": false, "error": err.Error()})
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 90*time.Second)
	defer cancel()
	client, _, err := s.dial(ctx, body.Conn)
	if err != nil {
		writeJSON(w, http.StatusOK, map[string]any{"ok": false, "error": err.Error()})
		return
	}
	defer client.Close()

	out, ctrlErr := runDaemonControl(ctx, client, body.Action)
	st, _, statusErr := fetchStatus(ctx, client)
	if statusErr == nil {
		out = strings.TrimSpace(out) + "\n\n" + formatStatus(st)
	}
	if ctrlErr != nil {
		writeJSON(w, http.StatusOK, map[string]any{"ok": false, "error": ctrlErr.Error(), "output": strings.TrimSpace(out)})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true, "status": st, "output": strings.TrimSpace(out)})
}

func (s *apiServer) handleScan(w http.ResponseWriter, r *http.Request) {
	if !s.requirePost(w, r) || !s.requireToken(w, r) {
		return
	}
	var body connBody
	if err := readJSON(r, &body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"ok": false, "error": err.Error()})
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 150*time.Second)
	defer cancel()
	client, _, err := s.dial(ctx, body.Conn)
	if err != nil {
		writeJSON(w, http.StatusOK, map[string]any{"ok": false, "error": err.Error()})
		return
	}
	defer client.Close()

	scan, err := remoteScan(ctx, client)
	if err != nil {
		writeJSON(w, http.StatusOK, map[string]any{"ok": false, "error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true, "scan": scan})
}

func (s *apiServer) handleClean(w http.ResponseWriter, r *http.Request) {
	if !s.requirePost(w, r) || !s.requireToken(w, r) {
		return
	}
	var body cleanBody
	if err := readJSON(r, &body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"ok": false, "error": err.Error()})
		return
	}
	if err := body.Request.validate(); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"ok": false, "error": err.Error()})
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 240*time.Second)
	defer cancel()
	client, _, err := s.dial(ctx, body.Conn)
	if err != nil {
		writeJSON(w, http.StatusOK, map[string]any{"ok": false, "error": err.Error()})
		return
	}
	defer client.Close()

	result, err := remoteClean(ctx, client, body.Request)
	if err != nil {
		writeJSON(w, http.StatusOK, map[string]any{"ok": false, "error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true, "result": result})
}

func (s *apiServer) handleLogs(w http.ResponseWriter, r *http.Request) {
	if !s.requirePost(w, r) || !s.requireToken(w, r) {
		return
	}
	var body connBody
	if err := readJSON(r, &body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"ok": false, "error": err.Error()})
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 45*time.Second)
	defer cancel()
	client, _, err := s.dial(ctx, body.Conn)
	if err != nil {
		writeJSON(w, http.StatusOK, map[string]any{"ok": false, "error": err.Error()})
		return
	}
	defer client.Close()

	logText, err := remoteLogs(ctx, client)
	if err != nil {
		writeJSON(w, http.StatusOK, map[string]any{"ok": false, "error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true, "log": logText})
}

func (s *apiServer) handleAssets(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true, "assets": s.store.Info()})
}

func (s *apiServer) handleAssetsUpdate(w http.ResponseWriter, r *http.Request) {
	if !s.requirePost(w, r) || !s.requireToken(w, r) {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 120*time.Second)
	defer cancel()
	out, err := s.store.Update(ctx)
	if err != nil {
		writeJSON(w, http.StatusOK, map[string]any{
			"ok":     false,
			"error":  err.Error(),
			"output": strings.TrimSpace(out),
			"assets": s.store.Info(),
		})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":     true,
		"output": strings.TrimSpace(out),
		"assets": s.store.Info(),
	})
}

func (s *apiServer) handleAssetsCheck(w http.ResponseWriter, r *http.Request) {
	if !s.requirePost(w, r) || !s.requireToken(w, r) {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 20*time.Second)
	defer cancel()
	tag, err := s.store.LatestTag(ctx)
	if err != nil {
		writeJSON(w, http.StatusOK, map[string]any{"ok": false, "error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true, "tag": tag})
}

func (s *apiServer) watchdog(interval, idle time.Duration) {
	ticker := time.NewTicker(interval)
	defer ticker.Stop()
	for range ticker.C {
		if !s.uiSeen.Load() {
			continue
		}
		last := s.lastSeen.Load()
		if last == 0 {
			continue
		}
		if time.Since(time.Unix(0, last)) > idle {
			s.requestShutdown()
			return
		}
	}
}

func (s *apiServer) portUptime() string {
	return strconv.FormatInt(int64(time.Since(s.started).Seconds()), 10)
}
