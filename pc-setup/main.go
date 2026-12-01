package main

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"errors"
	"flag"
	"fmt"
	"log"
	"net"
	"net/http"
	"os"
	"os/exec"
	"os/signal"
	"runtime"
	"sync"
	"syscall"
	"time"
)

const clientVersion = "1.0.0"

func main() {
	var (
		port   = flag.Int("port", 0, "локальный HTTP-порт (0 — выбрать свободный)")
		noOpen = flag.Bool("no-open", false, "не открывать браузер автоматически")
	)
	flag.Parse()

	store, err := NewPayloadStore()
	if err != nil {
		log.Fatalf("Не удалось подготовить ассеты: %v", err)
	}
	token, err := newToken()
	if err != nil {
		log.Fatalf("Не удалось создать токен сессии: %v", err)
	}
	api, err := newAPIServer(token, store)
	if err != nil {
		log.Fatalf("Не удалось подготовить веб-интерфейс: %v", err)
	}

	addr := "127.0.0.1:0"
	if *port > 0 {
		addr = fmt.Sprintf("127.0.0.1:%d", *port)
	}
	ln, err := net.Listen("tcp", addr)
	if err != nil {
		log.Fatalf("Не удалось запустить локальный сервер: %v", err)
	}

	srv := &http.Server{
		Handler:           api.routes(),
		ReadHeaderTimeout: 10 * time.Second,
	}

	var shutdownOnce sync.Once
	shutdown := func() {
		shutdownOnce.Do(func() {
			ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
			defer cancel()
			_ = srv.Shutdown(ctx)
		})
	}
	api.closeFn = shutdown

	go api.watchdog(2*time.Second, 15*time.Second)

	targetURL := fmt.Sprintf("http://%s/", ln.Addr().String())
	fmt.Printf("Очистка ТВ — локальный пульт запущен: %s\n", targetURL)
	if !*noOpen {
		openBrowser(targetURL)
	}

	sigCh := make(chan os.Signal, 1)
	signal.Notify(sigCh, os.Interrupt, syscall.SIGTERM)
	go func() {
		<-sigCh
		shutdown()
	}()

	if err := srv.Serve(ln); err != nil && !errors.Is(err, http.ErrServerClosed) {
		log.Fatalf("Ошибка веб-сервера: %v", err)
	}
}

func newToken() (string, error) {
	buf := make([]byte, 24)
	if _, err := rand.Read(buf); err != nil {
		return "", err
	}
	return hex.EncodeToString(buf), nil
}

func openBrowser(target string) {
	var cmd *exec.Cmd
	switch runtime.GOOS {
	case "windows":
		cmd = exec.Command("rundll32", "url.dll,FileProtocolHandler", target)
	case "darwin":
		cmd = exec.Command("open", target)
	default:
		cmd = exec.Command("xdg-open", target)
	}
	if err := cmd.Start(); err != nil {
		fmt.Printf("Не удалось открыть браузер автоматически: %v\nОткройте вручную: %s\n", err, target)
		return
	}
	go func() { _ = cmd.Wait() }()
}
