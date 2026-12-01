package main

import (
	"context"
	"encoding/json"
	"encoding/xml"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"sync"
	"time"
)

type Preset struct {
	Host    string `json:"host"`
	Port    int    `json:"port"`
	User    string `json:"user"`
	KeyPath string `json:"keyPath"`
}

type DiscoveredTV struct {
	IP       string `json:"ip"`
	Name     string `json:"name"`
	Model    string `json:"model"`
	Location string `json:"location"`
}

func discoverPreset() Preset {
	preset := Preset{Port: 22, User: "root"}
	candidates := []string{}
	if appData := os.Getenv("APPDATA"); appData != "" {
		candidates = append(candidates, filepath.Join(appData, ".webos", "tv", "novacom-devices.json"))
	}
	if home, err := os.UserHomeDir(); err == nil {
		candidates = append(candidates, filepath.Join(home, ".webos", "tv", "novacom-devices.json"))
	}
	for _, file := range candidates {
		raw, err := os.ReadFile(file)
		if err != nil {
			continue
		}
		var devices []struct {
			Name     string `json:"name"`
			Host     string `json:"host"`
			Port     int    `json:"port"`
			Username string `json:"username"`
			Private  struct {
				OpenSSH string `json:"openSsh"`
			} `json:"privateKey"`
		}
		if err := json.Unmarshal(raw, &devices); err != nil {
			continue
		}
		var picked int = -1
		for i, d := range devices {
			if d.Name == "tv" && d.Host != "" {
				picked = i
				break
			}
		}
		if picked < 0 {
			for i, d := range devices {
				if d.Host != "" && d.Host != "127.0.0.1" {
					picked = i
					break
				}
			}
		}
		if picked < 0 {
			continue
		}
		d := devices[picked]
		preset.Host = d.Host
		if d.Port > 0 {
			preset.Port = d.Port
		}
		if d.Username != "" {
			preset.User = d.Username
		}
		if d.Private.OpenSSH != "" {
			key := d.Private.OpenSSH
			if !filepath.IsAbs(key) {
				if home, err := os.UserHomeDir(); err == nil {
					key = filepath.Join(home, ".ssh", key)
				}
			}
			if _, err := os.Stat(key); err == nil {
				preset.KeyPath = key
			}
		}
		break
	}
	if preset.KeyPath == "" {
		if keys := discoverSSHKeys(); len(keys) > 0 {
			preset.KeyPath = keys[0]
		}
	}
	return preset
}

func discoverSSHKeys() []string {
	home, err := os.UserHomeDir()
	if err != nil {
		return nil
	}
	dir := filepath.Join(home, ".ssh")
	entries, err := os.ReadDir(dir)
	if err != nil {
		return nil
	}
	skip := map[string]bool{
		"config": true, "known_hosts": true, "known_hosts.old": true,
		"authorized_keys": true, "environment": true,
	}
	var out []string
	for _, e := range entries {
		name := e.Name()
		if e.IsDir() || skip[name] {
			continue
		}
		lower := strings.ToLower(name)
		if strings.HasSuffix(lower, ".pub") || strings.HasSuffix(lower, ".ppk") ||
			strings.HasSuffix(lower, ".old") || strings.HasSuffix(lower, ".bak") {
			continue
		}
		full := filepath.Join(dir, name)
		info, err := e.Info()
		if err != nil || info.Size() == 0 || info.Size() > 64<<10 {
			continue
		}
		head := make([]byte, 64)
		f, err := os.Open(full)
		if err != nil {
			continue
		}
		n, _ := f.Read(head)
		f.Close()
		if strings.Contains(string(head[:n]), "PRIVATE KEY") {
			out = append(out, full)
		}
	}
	sort.Strings(out)
	return out
}

type upnpDescription struct {
	Device struct {
		DeviceType   string `xml:"deviceType"`
		FriendlyName string `xml:"friendlyName"`
		ModelName    string `xml:"modelName"`
		ModelNumber  string `xml:"modelNumber"`
		UDN          string `xml:"UDN"`
	} `xml:"device"`
}

func discoverTVs(ctx context.Context) ([]DiscoveredTV, error) {
	conn, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4zero, Port: 0})
	if err != nil {
		return nil, fmt.Errorf("не удалось открыть UDP-сокет: %w", err)
	}
	defer conn.Close()

	deadline := time.Now().Add(4 * time.Second)
	if d, ok := ctx.Deadline(); ok && d.Before(deadline) {
		deadline = d
	}
	_ = conn.SetReadDeadline(deadline)

	searches := []string{
		"urn:lge-com:service:webos-second-screen:1",
		"urn:schemas-upnp-org:device:MediaRenderer:1",
		"ssdp:all",
	}
	addr := &net.UDPAddr{IP: net.ParseIP("239.255.255.250"), Port: 1900}
	for _, st := range searches {
		msg := "M-SEARCH * HTTP/1.1\r\n" +
			"HOST: 239.255.255.250:1900\r\n" +
			"MAN: \"ssdp:discover\"\r\n" +
			"MX: 3\r\n" +
			"ST: " + st + "\r\n\r\n"
		_, _ = conn.WriteToUDP([]byte(msg), addr)
	}

	locations := map[string]string{}
	buf := make([]byte, 4096)
	for {
		n, remote, err := conn.ReadFromUDP(buf)
		if err != nil {
			break
		}
		headers := parseSSDPHeaders(string(buf[:n]))
		loc := headers["location"]
		if loc == "" {
			continue
		}
		ip := remote.IP.String()
		if u, err := url.Parse(loc); err == nil && u.Hostname() != "" {
			ip = u.Hostname()
		}
		if _, seen := locations[ip]; !seen {
			locations[ip] = loc
		}
	}

	if len(locations) == 0 {
		return []DiscoveredTV{}, nil
	}

	client := &http.Client{Timeout: 3 * time.Second}
	var (
		mu    sync.Mutex
		wg    sync.WaitGroup
		found []DiscoveredTV
	)
	limit := 0
	for ip, loc := range locations {
		if limit >= 12 {
			break
		}
		limit++
		wg.Add(1)
		go func(ip, loc string) {
			defer wg.Done()
			dev := DiscoveredTV{IP: ip, Location: loc, Name: ip}
			req, err := http.NewRequestWithContext(ctx, http.MethodGet, loc, nil)
			if err == nil {
				if resp, err := client.Do(req); err == nil {
					body, _ := io.ReadAll(io.LimitReader(resp.Body, 256<<10))
					resp.Body.Close()
					var desc upnpDescription
					if err := xml.Unmarshal(body, &desc); err == nil {
						if desc.Device.FriendlyName != "" {
							dev.Name = desc.Device.FriendlyName
						}
						dev.Model = strings.TrimSpace(desc.Device.ModelName + " " + desc.Device.ModelNumber)
					}
				}
			}
			mu.Lock()
			found = append(found, dev)
			mu.Unlock()
		}(ip, loc)
	}
	wg.Wait()

	sort.Slice(found, func(i, j int) bool {
		return found[i].IP < found[j].IP
	})
	return found, nil
}

func parseSSDPHeaders(raw string) map[string]string {
	out := map[string]string{}
	for _, line := range strings.Split(strings.ReplaceAll(raw, "\r\n", "\n"), "\n") {
		idx := strings.Index(line, ":")
		if idx <= 0 {
			continue
		}
		out[strings.ToLower(strings.TrimSpace(line[:idx]))] = strings.TrimSpace(line[idx+1:])
	}
	return out
}
