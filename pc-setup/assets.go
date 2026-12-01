package main

import (
	"context"
	"embed"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"path"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"sync"
	"time"
)

//go:embed payload
var embeddedPayload embed.FS

const (
	repoOwner = "sanchousmutant"
	repoName  = "cleaner_webos"

	daemonRemotePath = "/var/lib/webosbrew/cleaner/cleaner-daemon.js"
	startRemotePath  = "/var/lib/webosbrew/cleaner/start.sh"
	stopRemotePath   = "/var/lib/webosbrew/cleaner/stop.sh"
	remoteTempDir    = "/media/developer/temp"
	appID            = "com.sancho.cleaner"
)

type Payload struct {
	Daemon      []byte
	StartScript []byte
	StopScript  []byte
	Ipk         []byte
	IpkName     string
	Source      string
	UpdatedAt   time.Time
}

type AssetInfo struct {
	DaemonVersion string `json:"daemonVersion"`
	IpkName       string `json:"ipkName"`
	Source        string `json:"source"`
	UpdatedAt     string `json:"updatedAt,omitempty"`
	CacheDir      string `json:"cacheDir,omitempty"`
}

type cacheMeta struct {
	UpdatedAt time.Time `json:"updatedAt"`
	Source    string    `json:"source"`
	IpkName   string    `json:"ipkName"`
}

type PayloadStore struct {
	mu       sync.RWMutex
	payload  Payload
	cacheDir string
	client   *http.Client
}

func NewPayloadStore() (*PayloadStore, error) {
	base, err := loadEmbeddedPayload()
	if err != nil {
		return nil, err
	}
	s := &PayloadStore{
		payload: base,
		client:  &http.Client{Timeout: 30 * time.Second},
	}
	if dir, err := os.UserCacheDir(); err == nil {
		s.cacheDir = filepath.Join(dir, "cleaner-webos", "payload")
		if cached, ok := loadCachedPayload(s.cacheDir); ok {
			s.payload = cached
		}
	}
	return s, nil
}

func loadEmbeddedPayload() (Payload, error) {
	daemon, err := embeddedPayload.ReadFile("payload/cleaner-daemon.js")
	if err != nil {
		return Payload{}, fmt.Errorf("embedded daemon: %w", err)
	}
	start, err := embeddedPayload.ReadFile("payload/start.sh")
	if err != nil {
		return Payload{}, fmt.Errorf("embedded start.sh: %w", err)
	}
	stop, err := embeddedPayload.ReadFile("payload/stop.sh")
	if err != nil {
		return Payload{}, fmt.Errorf("embedded stop.sh: %w", err)
	}
	entries, err := embeddedPayload.ReadDir("payload")
	if err != nil {
		return Payload{}, err
	}
	var ipkNames []string
	for _, e := range entries {
		if !e.IsDir() && strings.EqualFold(path.Ext(e.Name()), ".ipk") {
			ipkNames = append(ipkNames, e.Name())
		}
	}
	if len(ipkNames) == 0 {
		return Payload{}, errors.New("в встроенных ассетах не найден .ipk")
	}
	sort.Strings(ipkNames)
	ipkName := ipkNames[len(ipkNames)-1]
	ipk, err := embeddedPayload.ReadFile("payload/" + ipkName)
	if err != nil {
		return Payload{}, err
	}
	return Payload{
		Daemon:      daemon,
		StartScript: start,
		StopScript:  stop,
		Ipk:         ipk,
		IpkName:     ipkName,
		Source:      "bundled",
		UpdatedAt:   time.Time{},
	}, nil
}

func loadCachedPayload(dir string) (Payload, bool) {
	if dir == "" {
		return Payload{}, false
	}
	rawMeta, err := os.ReadFile(filepath.Join(dir, "meta.json"))
	if err != nil {
		return Payload{}, false
	}
	var meta cacheMeta
	if err := json.Unmarshal(rawMeta, &meta); err != nil || meta.IpkName == "" {
		return Payload{}, false
	}
	daemon, err1 := os.ReadFile(filepath.Join(dir, "cleaner-daemon.js"))
	start, err2 := os.ReadFile(filepath.Join(dir, "start.sh"))
	stop, err3 := os.ReadFile(filepath.Join(dir, "stop.sh"))
	ipk, err4 := os.ReadFile(filepath.Join(dir, meta.IpkName))
	if err1 != nil || err2 != nil || err3 != nil || err4 != nil {
		return Payload{}, false
	}
	if len(daemon) == 0 || len(start) == 0 || len(stop) == 0 || len(ipk) == 0 {
		return Payload{}, false
	}
	source := meta.Source
	if source == "" {
		source = "github-cache"
	}
	return Payload{
		Daemon:      daemon,
		StartScript: start,
		StopScript:  stop,
		Ipk:         ipk,
		IpkName:     meta.IpkName,
		Source:      source,
		UpdatedAt:   meta.UpdatedAt,
	}, true
}

func (s *PayloadStore) Snapshot() Payload {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.payload
}

var daemonVersionRe = regexp.MustCompile(`VERSION\s*=\s*'([^']+)'`)

func (s *PayloadStore) Info() AssetInfo {
	p := s.Snapshot()
	info := AssetInfo{
		IpkName:  p.IpkName,
		Source:   p.Source,
		CacheDir: s.cacheDir,
	}
	if m := daemonVersionRe.FindSubmatch(p.Daemon); len(m) == 2 {
		info.DaemonVersion = string(m[1])
	}
	if !p.UpdatedAt.IsZero() {
		info.UpdatedAt = p.UpdatedAt.Local().Format("2006-01-02 15:04")
	}
	return info
}

type ghContent struct {
	Name        string `json:"name"`
	Path        string `json:"path"`
	Type        string `json:"type"`
	DownloadURL string `json:"download_url"`
	Size        int64  `json:"size"`
}

func (s *PayloadStore) apiRequest(ctx context.Context, target string) (*http.Response, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, target, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("Accept", "application/vnd.github+json")
	req.Header.Set("User-Agent", "cleaner-webos-pc-setup")
	if token := os.Getenv("GITHUB_TOKEN"); token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	return s.client.Do(req)
}

func (s *PayloadStore) fetchContents(ctx context.Context, dir string) ([]ghContent, error) {
	target := fmt.Sprintf("https://api.github.com/repos/%s/%s/contents/%s", repoOwner, repoName, dir)
	resp, err := s.apiRequest(ctx, target)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	body, _ := io.ReadAll(io.LimitReader(resp.Body, 2<<20))
	if resp.StatusCode != http.StatusOK {
		hint := ""
		if resp.StatusCode == http.StatusForbidden {
			hint = " (возможно, исчерпан лимит GitHub API — повторите позже или задайте GITHUB_TOKEN)"
		}
		return nil, fmt.Errorf("GitHub API %s: HTTP %d%s", dir, resp.StatusCode, hint)
	}
	var list []ghContent
	if err := json.Unmarshal(body, &list); err != nil {
		return nil, fmt.Errorf("GitHub API %s: некорректный JSON: %w", dir, err)
	}
	return list, nil
}

func (s *PayloadStore) download(ctx context.Context, item ghContent) ([]byte, error) {
	target := item.DownloadURL
	if target == "" {
		segs := strings.Split(item.Path, "/")
		for i := range segs {
			segs[i] = url.PathEscape(segs[i])
		}
		target = fmt.Sprintf("https://raw.githubusercontent.com/%s/%s/HEAD/%s", repoOwner, repoName, strings.Join(segs, "/"))
	}
	resp, err := s.apiRequest(ctx, target)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("HTTP %d при загрузке %s", resp.StatusCode, item.Path)
	}
	data, err := io.ReadAll(io.LimitReader(resp.Body, 64<<20))
	if err != nil {
		return nil, err
	}
	if len(data) == 0 {
		return nil, fmt.Errorf("пустой файл %s", item.Path)
	}
	return data, nil
}

func findContent(list []ghContent, name string) (ghContent, bool) {
	for _, item := range list {
		if item.Name == name && item.Type != "dir" {
			return item, true
		}
	}
	return ghContent{}, false
}

func (s *PayloadStore) Update(ctx context.Context) (string, error) {
	var log strings.Builder

	distList, err := s.fetchContents(ctx, "dist")
	if err != nil {
		return log.String(), err
	}
	daemonList, err := s.fetchContents(ctx, "daemon")
	if err != nil {
		return log.String(), err
	}

	var ipkFiles []ghContent
	for _, item := range distList {
		if item.Type != "dir" && strings.EqualFold(path.Ext(item.Name), ".ipk") {
			ipkFiles = append(ipkFiles, item)
		}
	}
	sort.Slice(ipkFiles, func(i, j int) bool { return ipkFiles[i].Name < ipkFiles[j].Name })
	if len(ipkFiles) == 0 {
		return log.String(), errors.New("в dist/ репозитория не найден .ipk")
	}
	ipkItem := ipkFiles[len(ipkFiles)-1]
	daemonItem, ok := findContent(daemonList, "cleaner-daemon.js")
	if !ok {
		return log.String(), errors.New("в daemon/ репозитория не найден cleaner-daemon.js")
	}
	startItem, ok := findContent(daemonList, "start.sh")
	if !ok {
		return log.String(), errors.New("в daemon/ репозитория не найден start.sh")
	}
	stopItem, ok := findContent(daemonList, "stop.sh")
	if !ok {
		return log.String(), errors.New("в daemon/ репозитория не найден stop.sh")
	}

	downloads := []struct {
		label string
		item  ghContent
	}{
		{"cleaner-daemon.js", daemonItem},
		{"start.sh", startItem},
		{"stop.sh", stopItem},
		{ipkItem.Name, ipkItem},
	}
	results := make([][]byte, len(downloads))
	for i, d := range downloads {
		data, err := s.download(ctx, d.item)
		if err != nil {
			return log.String(), fmt.Errorf("не удалось скачать %s: %w", d.label, err)
		}
		results[i] = data
		fmt.Fprintf(&log, "Скачано: %s (%d байт)\n", d.label, len(data))
	}

	now := time.Now()
	p := Payload{
		Daemon:      results[0],
		StartScript: results[1],
		StopScript:  results[2],
		Ipk:         results[3],
		IpkName:     ipkItem.Name,
		Source:      "github",
		UpdatedAt:   now,
	}

	if err := s.saveCache(p); err != nil {
		return log.String(), fmt.Errorf("не удалось сохранить кэш: %w", err)
	}
	s.mu.Lock()
	s.payload = p
	s.mu.Unlock()

	fmt.Fprintf(&log, "Кэш обновлён: %s\n", s.cacheDir)
	return log.String(), nil
}

func (s *PayloadStore) saveCache(p Payload) error {
	if s.cacheDir == "" {
		return errors.New("не удалось определить каталог кэша")
	}
	if err := os.MkdirAll(s.cacheDir, 0o755); err != nil {
		return err
	}
	old, _ := filepath.Glob(filepath.Join(s.cacheDir, "*.ipk"))
	for _, f := range old {
		_ = os.Remove(f)
	}
	files := map[string][]byte{
		"cleaner-daemon.js": p.Daemon,
		"start.sh":          p.StartScript,
		"stop.sh":           p.StopScript,
		p.IpkName:           p.Ipk,
	}
	for name, data := range files {
		if err := writeFileAtomic(filepath.Join(s.cacheDir, name), data); err != nil {
			return err
		}
	}
	meta := cacheMeta{UpdatedAt: p.UpdatedAt, Source: p.Source, IpkName: p.IpkName}
	raw, err := json.MarshalIndent(meta, "", "  ")
	if err != nil {
		return err
	}
	return writeFileAtomic(filepath.Join(s.cacheDir, "meta.json"), raw)
}

func writeFileAtomic(file string, data []byte) error {
	dir := filepath.Dir(file)
	tmp, err := os.CreateTemp(dir, ".tmp-*")
	if err != nil {
		return err
	}
	name := tmp.Name()
	defer os.Remove(name)
	if _, err := tmp.Write(data); err != nil {
		tmp.Close()
		return err
	}
	if err := tmp.Close(); err != nil {
		return err
	}
	if err := os.Chmod(name, 0o644); err != nil {
		return err
	}
	return os.Rename(name, file)
}

func (s *PayloadStore) LatestTag(ctx context.Context) (string, error) {
	target := fmt.Sprintf("https://api.github.com/repos/%s/%s/releases/latest", repoOwner, repoName)
	resp, err := s.apiRequest(ctx, target)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()
	body, _ := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
	if resp.StatusCode == http.StatusNotFound {
		return "", errors.New("в репозитории пока нет релизов")
	}
	if resp.StatusCode != http.StatusOK {
		return "", fmt.Errorf("GitHub API: HTTP %d", resp.StatusCode)
	}
	var rel struct {
		TagName string `json:"tag_name"`
	}
	if err := json.Unmarshal(body, &rel); err != nil {
		return "", err
	}
	return rel.TagName, nil
}
