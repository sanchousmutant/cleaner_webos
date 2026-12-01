package main

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"io"
	"net"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"sync"
	"time"

	"golang.org/x/crypto/ssh"
	"golang.org/x/crypto/ssh/agent"
)

const (
	defaultSSHPort  = 22
	defaultSSHUser  = "root"
	defaultPassword = "alpine"
	dialTimeout     = 10 * time.Second
)

type ConnParams struct {
	Host     string `json:"host"`
	Port     int    `json:"port"`
	User     string `json:"user"`
	AuthMode string `json:"authMode"`
	KeyPath  string `json:"keyPath"`
	KeyPEM   string `json:"keyPem"`
	Password string `json:"password"`
}

var (
	hostRe = regexp.MustCompile(`^[a-zA-Z0-9._:-]+$`)
	userRe = regexp.MustCompile(`^[a-zA-Z0-9._-]+$`)
)

func validateConn(p ConnParams) (ConnParams, error) {
	p.Host = strings.TrimSpace(p.Host)
	p.User = strings.TrimSpace(p.User)
	p.KeyPath = strings.TrimSpace(p.KeyPath)
	if p.User == "" {
		p.User = defaultSSHUser
	}
	if p.Port == 0 {
		p.Port = defaultSSHPort
	}
	if p.AuthMode == "" {
		p.AuthMode = "auto"
	}
	if p.Host == "" || !hostRe.MatchString(p.Host) {
		return p, errors.New("Укажите корректный IP-адрес или hostname ТВ.")
	}
	if !userRe.MatchString(p.User) {
		return p, errors.New("Укажите корректное имя пользователя SSH (обычно root).")
	}
	if p.Port < 1 || p.Port > 65535 {
		return p, errors.New("Порт SSH должен быть в диапазоне 1–65535.")
	}
	switch p.AuthMode {
	case "key":
		if p.KeyPEM == "" {
			if p.KeyPath == "" {
				return p, errors.New("Укажите путь к приватному SSH-ключу.")
			}
			if _, err := os.Stat(expandHome(p.KeyPath)); err != nil {
				return p, fmt.Errorf("Файл SSH-ключа не найден: %s", p.KeyPath)
			}
		}
	case "password":
		if p.Password == "" {
			return p, errors.New("Введите пароль SSH.")
		}
	case "auto":
	default:
		return p, errors.New("Неизвестный способ авторизации.")
	}
	return p, nil
}

func expandHome(p string) string {
	if p == "" {
		return p
	}
	if p == "~" || strings.HasPrefix(p, "~/") || strings.HasPrefix(p, `~\`) {
		home, err := os.UserHomeDir()
		if err == nil {
			return filepath.Join(home, strings.TrimLeft(p[1:], `/\`))
		}
	}
	return p
}

func defaultKeyPaths() []string {
	home, err := os.UserHomeDir()
	if err != nil {
		return nil
	}
	names := []string{"id_ed25519", "id_ecdsa", "id_rsa"}
	out := make([]string, 0, len(names))
	for _, n := range names {
		p := filepath.Join(home, ".ssh", n)
		if _, err := os.Stat(p); err == nil {
			out = append(out, p)
		}
	}
	return out
}

func addPEM(methods *[]ssh.AuthMethod, pem []byte, passphrase string) error {
	signer, err := ssh.ParsePrivateKey(pem)
	if err != nil {
		var missing *ssh.PassphraseMissingError
		if errors.As(err, &missing) {
			if passphrase == "" {
				return errors.New("SSH-ключ зашифрован: укажите пароль-фразу в поле пароля.")
			}
			signer, err = ssh.ParsePrivateKeyWithPassphrase(pem, []byte(passphrase))
		}
		if err != nil {
			return fmt.Errorf("Не удалось прочитать SSH-ключ: %w", err)
		}
	}
	*methods = append(*methods, ssh.PublicKeys(signer))
	return nil
}

func authMethods(p ConnParams) ([]ssh.AuthMethod, error) {
	var methods []ssh.AuthMethod

	addKeyFile := func(path string) error {
		data, err := os.ReadFile(expandHome(path))
		if err != nil {
			return err
		}
		return addPEM(&methods, data, p.Password)
	}

	switch p.AuthMode {
	case "key":
		if p.KeyPEM != "" {
			if err := addPEM(&methods, []byte(p.KeyPEM), p.Password); err != nil {
				return nil, err
			}
		} else if err := addKeyFile(p.KeyPath); err != nil {
			return nil, fmt.Errorf("Не удалось прочитать SSH-ключ: %w", err)
		}
	case "password":
		if p.Password == "" {
			return nil, errors.New("Введите пароль SSH.")
		}
		methods = append(methods,
			ssh.Password(p.Password),
			ssh.KeyboardInteractive(func(_, _ string, questions []string, _ []bool) ([]string, error) {
				answers := make([]string, len(questions))
				for i := range answers {
					answers[i] = p.Password
				}
				return answers, nil
			}),
		)
	default:
		if sock := os.Getenv("SSH_AUTH_SOCK"); sock != "" {
			if conn, err := net.Dial("unix", sock); err == nil {
				ag := agent.NewClient(conn)
				methods = append(methods, ssh.PublicKeysCallback(ag.Signers))
			}
		}
		for _, path := range defaultKeyPaths() {
			_ = addKeyFile(path)
		}
		pass := p.Password
		if pass == "" {
			pass = defaultPassword
		}
		methods = append(methods,
			ssh.Password(pass),
			ssh.KeyboardInteractive(func(_, _ string, questions []string, _ []bool) ([]string, error) {
				answers := make([]string, len(questions))
				for i := range answers {
					answers[i] = pass
				}
				return answers, nil
			}),
		)
	}

	if len(methods) == 0 {
		return nil, errors.New("Не найдено ни одного способа авторизации SSH.")
	}
	return methods, nil
}

func dialSSH(ctx context.Context, p ConnParams) (*ssh.Client, error) {
	methods, err := authMethods(p)
	if err != nil {
		return nil, err
	}
	cfg := &ssh.ClientConfig{
		User:            p.User,
		Auth:            methods,
		HostKeyCallback: ssh.InsecureIgnoreHostKey(),
		Timeout:         dialTimeout,
	}
	addr := net.JoinHostPort(p.Host, fmt.Sprintf("%d", p.Port))
	dialer := net.Dialer{Timeout: dialTimeout}
	nc, err := dialer.DialContext(ctx, "tcp", addr)
	if err != nil {
		return nil, fmt.Errorf("Нет SSH-подключения к %s (включён ли ТВ и SSH в Homebrew Channel?): %w", addr, err)
	}
	_ = nc.SetDeadline(time.Now().Add(dialTimeout))
	cc, chans, reqs, err := ssh.NewClientConn(nc, addr, cfg)
	if err != nil {
		nc.Close()
		return nil, fmt.Errorf("Ошибка SSH-авторизации %s@%s: %w", p.User, p.Host, err)
	}
	_ = nc.SetDeadline(time.Time{})
	return ssh.NewClient(cc, chans, reqs), nil
}

type lockedBuffer struct {
	mu  sync.Mutex
	buf bytes.Buffer
	max int
}

func (b *lockedBuffer) Write(p []byte) (int, error) {
	b.mu.Lock()
	defer b.mu.Unlock()
	room := b.max - b.buf.Len()
	if room <= 0 {
		return len(p), nil
	}
	if len(p) > room {
		p = p[:room]
	}
	return b.buf.Write(p)
}

func (b *lockedBuffer) String() string {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.buf.String()
}

func normalizeText(data []byte) []byte {
	s := strings.ReplaceAll(string(data), "\r\n", "\n")
	s = strings.ReplaceAll(s, "\r", "\n")
	return []byte(s)
}

var safeArgRe = regexp.MustCompile(`^[a-zA-Z0-9._/:@%+=,-]+$`)

func shellQuote(s string) string {
	if safeArgRe.MatchString(s) {
		return s
	}
	return "'" + strings.ReplaceAll(s, "'", `'\''`) + "'"
}

func runSSH(ctx context.Context, client *ssh.Client, command string, stdin io.Reader, timeout time.Duration) (string, error) {
	sess, err := client.NewSession()
	if err != nil {
		return "", fmt.Errorf("Не удалось открыть SSH-сессию: %w", err)
	}
	defer sess.Close()

	out := &lockedBuffer{max: 8 << 20}
	sess.Stdout = out
	sess.Stderr = out
	sess.Stdin = stdin

	if err := sess.Start(command); err != nil {
		return "", fmt.Errorf("Не удалось выполнить SSH-команду: %w", err)
	}

	done := make(chan error, 1)
	go func() { done <- sess.Wait() }()

	timer := time.NewTimer(timeout)
	defer timer.Stop()

	select {
	case <-ctx.Done():
		_ = client.Close()
		select {
		case <-done:
		case <-time.After(3 * time.Second):
		}
		return out.String(), ctx.Err()
	case <-timer.C:
		_ = client.Close()
		select {
		case <-done:
		case <-time.After(3 * time.Second):
		}
		return out.String(), errors.New("Превышено время ожидания SSH-команды.")
	case err := <-done:
		if err != nil {
			msg := strings.TrimSpace(out.String())
			if msg == "" {
				msg = err.Error()
			}
			return out.String(), errors.New(msg)
		}
		return out.String(), nil
	}
}

func runScript(ctx context.Context, client *ssh.Client, script string, timeout time.Duration) (string, error) {
	return runSSH(ctx, client, "/bin/sh -s", bytes.NewReader(normalizeText([]byte(script))), timeout)
}

func uploadBytes(ctx context.Context, client *ssh.Client, remotePath string, data []byte, timeout time.Duration) error {
	_, err := runSSH(ctx, client, "cat > "+shellQuote(remotePath), bytes.NewReader(data), timeout)
	if err != nil {
		return fmt.Errorf("Ошибка загрузки %s: %w", remotePath, err)
	}
	return nil
}

func uploadText(ctx context.Context, client *ssh.Client, remotePath string, data []byte, timeout time.Duration) error {
	return uploadBytes(ctx, client, remotePath, normalizeText(data), timeout)
}

func remoteSize(ctx context.Context, client *ssh.Client, remotePath string) (int64, error) {
	out, err := runScript(ctx, client, "wc -c < "+shellQuote(remotePath)+" 2>/dev/null | tr -d ' '", 15*time.Second)
	if err != nil {
		return 0, err
	}
	var n int64
	if _, err := fmt.Sscanf(strings.TrimSpace(out), "%d", &n); err != nil {
		return 0, fmt.Errorf("не удалось определить размер %s", remotePath)
	}
	return n, nil
}
