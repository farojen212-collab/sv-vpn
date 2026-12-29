// lanternproxy: Lantern's own client backend (github.com/getlantern/radiance,
// built with the `novpn` tag) wrapped as SV VPN's Lantern core, liblantern.so.
//
// The core runs as a child process and exposes Radiance's mixed SOCKS5/HTTP
// inbound on -socks. It keeps its server list, account and device id in
// -configdir; Radiance creates a free instant account by itself when no user
// exists (config/fetcher.go ensureUser), so no login is needed.
//
// stdout contract (one event per line, prefix "[lantern] "):
//
//	listening                     the mixed proxy is listening
//	config cached|fetched servers=N
//	proxy ok                      a TLS handshake through the proxy succeeded
//	exit City|Country|Code        the server auto-select is using
//	exhausted                     every server on the list failed
//	error <message>               fatal or notable error
//
// stdin commands (when -control is set, EOF on stdin exits the core):
//
//	fetch                         force an immediate config refresh
//	quit                          exit cleanly
//	via HOST:PORT | via direct    accepted for compatibility; unsupported by
//	                              Radiance's config fetcher, ignored
//
// Radiance's novpn build resolves DNS itself (DoH pool), so -sysdns and
// -localdns are accepted for command-line compatibility and not needed.
//
// Original Lantern code: github.com/getlantern/radiance (GPL-3.0).
// Original developer (app integration reference): mlmvpn
package main

import (
	"bufio"
	"context"
	"crypto/rand"
	"crypto/tls"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"log/slog"
	"net"
	"os"
	"os/signal"
	"path/filepath"
	"strings"
	"sync"
	"sync/atomic"
	"syscall"
	"time"

	"github.com/getlantern/radiance/backend"
	"github.com/getlantern/radiance/common/settings"
	"github.com/getlantern/radiance/config"
	"github.com/getlantern/radiance/events"
	"github.com/getlantern/radiance/vpn"
)

var outMu sync.Mutex

// emit writes one line of the stdout contract the app reads.
func emit(format string, args ...any) {
	outMu.Lock()
	defer outMu.Unlock()
	fmt.Fprintf(os.Stdout, "[lantern] "+format+"\n", args...)
}

func fail(message string) {
	emit("error %s", message)
	os.Exit(1)
}

func main() {
	socksAddr := flag.String("socks", "127.0.0.1:1080", "mixed SOCKS5/HTTP listen address")
	httpAddr := flag.String("http", "", "accepted for compatibility; HTTP is served on -socks")
	configDir := flag.String("configdir", "", "data directory (kept config, account and device id)")
	control := flag.Bool("control", false, "exit when stdin closes")
	smart := flag.Bool("smart", false, "enable smart routing")
	clientIP := flag.String("clientip", "", "accepted for compatibility; Radiance detects the public IP itself")
	fetchVia := flag.String("fetchvia", "", "accepted for compatibility; not supported, ignored")
	country := flag.String("country", "", "accepted for compatibility; ignored")
	sysDNS := flag.String("sysdns", "", "accepted for compatibility; Radiance resolves DNS itself")
	localDNS := flag.String("localdns", "", "accepted for compatibility; Radiance resolves DNS itself")
	locale := flag.String("locale", "", "locale for config/resolvers (e.g. fa-IR); empty detects")
	logLevel := flag.String("loglevel", "info", "Radiance log level (debug|info|warn|error)")
	flag.Parse()

	if *configDir == "" {
		fail("missing -configdir")
	}
	if *httpAddr != "" && *httpAddr != *socksAddr {
		slog.Info("lanternproxy: -http is served on the same mixed inbound as -socks; separate HTTP address ignored", "http", *httpAddr, "socks", *socksAddr)
	}
	if *clientIP != "" || *fetchVia != "" || *country != "" || *sysDNS != "" || *localDNS != "" {
		slog.Info("lanternproxy: compatibility flags accepted without effect",
			"clientip", *clientIP, "fetchvia", *fetchVia, "country", *country, "sysdns", *sysDNS, "localdns", *localDNS)
	}
	_ = country

	dir, err := filepath.Abs(*configDir)
	if err != nil {
		fail("configdir: " + err.Error())
	}
	if err := os.MkdirAll(dir, 0700); err != nil {
		fail("configdir: " + err.Error())
	}
	logDir := filepath.Join(dir, "logs")
	if err := os.MkdirAll(logDir, 0700); err != nil {
		fail("logdir: " + err.Error())
	}
	deviceID, err := loadOrCreateDeviceID(dir)
	if err != nil {
		fail("device id: " + err.Error())
	}

	// Kill the two Radiance knobs that could redirect data/logs away from our
	// flags, and pin production (the default when unset, made explicit).
	_ = os.Unsetenv("RADIANCE_DATA_PATH")
	_ = os.Unsetenv("RADIANCE_LOG_PATH")
	_ = os.Unsetenv("RADIANCE_LOG_TO_STDOUT")
	_ = os.Setenv("RADIANCE_ENV", "prod")
	_ = os.Setenv("RADIANCE_SOCKS_ADDRESS", *socksAddr)

	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()

	sigCh := make(chan os.Signal, 2)
	signal.Notify(sigCh, os.Interrupt, syscall.SIGTERM)
	go func() {
		<-sigCh
		cancel()
	}()

	be, err := backend.NewLocalBackend(ctx, backend.Options{
		DataDir:          dir,
		LogDir:           logDir,
		LogLevel:         *logLevel,
		Locale:           *locale,
		DeviceID:         deviceID,
		TelemetryConsent: false,
	})
	if err != nil {
		fail("init: " + err.Error())
	}
	defer be.Close()

	// Smart routing as requested; telemetry stays off (no consent collected).
	if err := be.PatchSettings(settings.Settings{
		settings.SmartRoutingKey: *smart,
		settings.TelemetryKey:    false,
	}); err != nil {
		slog.Warn("lanternproxy: patch settings", "error", err)
	}

	var freshSeq atomic.Uint64
	reportCh := make(chan struct{}, 1)
	scheduleReport := func() {
		select {
		case reportCh <- struct{}{}:
		default:
		}
	}

	events.SubscribeContext(ctx, func(backend.ConfigAppliedEvent) { scheduleReport() })
	events.SubscribeContext(ctx, func(config.NewConfigEvent) {
		freshSeq.Add(1)
		scheduleReport()
	})
	events.SubscribeContext(ctx, func(vpn.ExhaustionEvent) {
		emit("exhausted")
	})
	events.SubscribeContext(ctx, func(evt vpn.StatusUpdateEvent) {
		slog.Info("lanternproxy: vpn status", "status", evt.Status, "error", evt.Error)
	})

	be.Start()
	go reportConfigs(ctx, be, reportCh, &freshSeq)
	go runProxy(ctx, be, *socksAddr)
	go readControl(ctx, cancel, be, *control)

	<-ctx.Done()
	// be.Close() runs in the deferred call above (disconnects the tunnel).
	// Give the OS a moment to flush stdout before exiting.
	outMu.Lock()
	os.Stdout.Sync()
	outMu.Unlock()
}

// loadOrCreateDeviceID keeps a stable device id in the profile directory, the
// same file name MLM's profile uses. On Android Radiance does not generate one
// itself and warns "No device ID was found" without it.
func loadOrCreateDeviceID(dir string) (string, error) {
	path := filepath.Join(dir, ".lanternsecrets", ".deviceid")
	if b, err := os.ReadFile(path); err == nil {
		if id := strings.TrimSpace(string(b)); id != "" {
			return id, nil
		}
	}
	var buf [16]byte
	if _, err := rand.Read(buf[:]); err != nil {
		return "", err
	}
	id := hex.EncodeToString(buf[:])
	if err := os.MkdirAll(filepath.Dir(path), 0700); err != nil {
		return "", err
	}
	if err := os.WriteFile(path, []byte(id+"\n"), 0600); err != nil {
		return "", err
	}
	return id, nil
}

// reportConfigs turns config apply/fetch events into `config cached|fetched
// servers=N` lines. Both events can fire for one config (and from separate
// delivery goroutines), so reports are debounced.
func reportConfigs(ctx context.Context, be *backend.LocalBackend, ch <-chan struct{}, freshSeq *atomic.Uint64) {
	var lastFreshSeq uint64
	lastReported := -1
	for {
		select {
		case <-ctx.Done():
			return
		case <-ch:
		}
		// Debounce: wait until the burst (NewConfigEvent + ConfigAppliedEvent)
		// has settled.
		timer := time.NewTimer(200 * time.Millisecond)
		select {
		case <-ctx.Done():
			timer.Stop()
			return
		case <-timer.C:
		}
		n := len(be.AllServers())
		seq := freshSeq.Load()
		fresh := seq > lastFreshSeq
		if fresh {
			lastFreshSeq = seq
		}
		switch {
		case fresh:
			emit("config fetched servers=%d", n)
			lastReported = n
		case n > 0 && n != lastReported:
			emit("config cached servers=%d", n)
			lastReported = n
		}
	}
}

// readControl reads stdin commands. With -control, EOF exits the core so a
// killed app can never leave a core holding its port.
func readControl(ctx context.Context, cancel context.CancelFunc, be *backend.LocalBackend, control bool) {
	reader := bufio.NewReader(os.Stdin)
	for {
		line, err := reader.ReadString('\n')
		if line != "" {
			cmd := strings.TrimSpace(line)
			switch {
			case cmd == "fetch":
				go func() {
					if err := be.UpdateConfig(); err != nil {
						slog.Warn("lanternproxy: config fetch", "error", err)
					}
				}()
			case cmd == "quit" || cmd == "exit":
				cancel()
				return
			case strings.HasPrefix(cmd, "via "):
				// Radiance has no support for carrying the config fetch
				// through another proxy; accepted and ignored.
				slog.Info("lanternproxy: via command ignored", "command", cmd)
			case cmd == "":
			default:
				slog.Info("lanternproxy: unknown stdin command", "command", cmd)
			}
		}
		if err != nil {
			if control && (errors.Is(err, io.EOF) || errors.Is(err, os.ErrClosed)) {
				cancel()
				return
			}
			if !errors.Is(err, io.EOF) {
				slog.Warn("lanternproxy: stdin", "error", err)
			}
			// Without -control, keep running; stop reading when stdin is closed.
			if errors.Is(err, io.EOF) {
				select {
				case <-ctx.Done():
				case <-time.After(24 * time.Hour):
				}
				return
			}
			return
		}
	}
}

func sleepCtx(ctx context.Context, d time.Duration) bool {
	t := time.NewTimer(d)
	defer t.Stop()
	select {
	case <-ctx.Done():
		return false
	case <-t.C:
		return true
	}
}

// runProxy waits for a server list, connects the auto-select group and then
// probes the local proxy periodically, emitting the contract lines.
func runProxy(ctx context.Context, be *backend.LocalBackend, socksAddr string) {
	// Wait for the first config (cached applies immediately in Start; a cold
	// start waits for the background fetch, which retries by itself).
	for ctx.Err() == nil && len(be.AllServers()) == 0 {
		sleepCtx(ctx, 500*time.Millisecond)
	}
	if ctx.Err() != nil {
		return
	}

	connected := false
	listening := false
	proxyOK := false
	lastExit := ""
	nextProbe := time.Now()

	for ctx.Err() == nil {
		status := be.VPNStatus()

		if status == vpn.Disconnected || status == vpn.ErrorStatus || !connected {
			if status == vpn.Connecting || status == vpn.Restarting {
				sleepCtx(ctx, 300*time.Millisecond)
				continue
			}
			// Reset per-connection facts before (re)connecting.
			connected = false
			listening = false
			proxyOK = false
			lastExit = ""
			if len(be.AllServers()) == 0 {
				sleepCtx(ctx, 500*time.Millisecond)
				continue
			}
			if err := be.ConnectVPN(ctx, vpn.AutoSelectTag); err != nil {
				if ctx.Err() != nil {
					return
				}
				if !errors.Is(err, backend.ErrConnectInProgress) {
					slog.Warn("lanternproxy: connect", "error", err)
				}
				sleepCtx(ctx, time.Second)
				continue
			}
			nextProbe = time.Now()
			continue
		}

		if status != vpn.Connected {
			sleepCtx(ctx, 300*time.Millisecond)
			continue
		}

		connected = true
		if !listening {
			if !waitPort(ctx, socksAddr, 15*time.Second) {
				if ctx.Err() != nil {
					return
				}
				slog.Warn("lanternproxy: tunnel connected but proxy port is not listening; reconnecting")
				_ = be.DisconnectVPN()
				connected = false
				listening = false
				sleepCtx(ctx, time.Second)
				continue
			}
			listening = true
			emit("listening")
			nextProbe = time.Now()
		}

		now := time.Now()
		if !now.Before(nextProbe) {
			if probeProxy(socksAddr) {
				if !proxyOK {
					proxyOK = true
					emit("proxy ok")
				}
				if city, country, code := selectedExit(be); city != "" || country != "" || code != "" {
					line := city + "|" + country + "|" + code
					if line != lastExit {
						lastExit = line
						emit("exit %s", line)
					}
				}
				if lastExit == "" {
					nextProbe = now.Add(2 * time.Second)
				} else {
					nextProbe = now.Add(15 * time.Second)
				}
			} else {
				proxyOK = false
				nextProbe = now.Add(2 * time.Second)
			}
		}
		sleepCtx(ctx, 400*time.Millisecond)
	}
}

func waitPort(ctx context.Context, addr string, timeout time.Duration) bool {
	deadline := time.Now().Add(timeout)
	for time.Now().Before(deadline) {
		if ctx.Err() != nil {
			return false
		}
		conn, err := net.DialTimeout("tcp", addr, 500*time.Millisecond)
		if err == nil {
			conn.Close()
			return true
		}
		sleepCtx(ctx, 200*time.Millisecond)
	}
	return false
}

// selectedExit reads the server the auto-select group is using.
func selectedExit(be *backend.LocalBackend) (city, country, code string) {
	srv, found, err := be.SelectedServer()
	if err != nil || !found || srv == nil {
		return "", "", ""
	}
	return srv.Location.City, srv.Location.Country, srv.Location.CountryCode
}

var probeHosts = []string{"www.youtube.com", "www.instagram.com", "www.cloudflare.com"}

// probeProxy completes a TLS handshake to a known host through the local
// SOCKS5 proxy. Any one host answering proves the data path works.
func probeProxy(socksAddr string) bool {
	for _, host := range probeHosts {
		if tlsHandshakeViaSOCKS(socksAddr, host, 7*time.Second) {
			return true
		}
	}
	return false
}

func tlsHandshakeViaSOCKS(socksAddr, host string, timeout time.Duration) bool {
	deadline := time.Now().Add(timeout)
	conn, err := net.DialTimeout("tcp", socksAddr, 3*time.Second)
	if err != nil {
		return false
	}
	defer conn.Close()
	_ = conn.SetDeadline(deadline)
	if !socksConnect(conn, host, 443) {
		return false
	}
	tlsConn := tls.Client(conn, &tls.Config{
		ServerName:         host,
		InsecureSkipVerify: true, // reachability probe only; no data is sent
		MinVersion:         tls.VersionTLS12,
	})
	defer tlsConn.Close()
	if err := tlsConn.Handshake(); err != nil {
		return false
	}
	return true
}

// socksConnect performs a SOCKS5 no-auth CONNECT to host:port over conn.
func socksConnect(conn net.Conn, host string, port uint16) bool {
	if _, err := conn.Write([]byte{5, 1, 0}); err != nil {
		return false
	}
	reply := make([]byte, 2)
	if _, err := io.ReadFull(conn, reply); err != nil || reply[0] != 5 || reply[1] != 0 {
		return false
	}
	if len(host) > 255 {
		return false
	}
	req := make([]byte, 0, 7+len(host))
	req = append(req, 5, 1, 0, 3, byte(len(host)))
	req = append(req, host...)
	req = binary.BigEndian.AppendUint16(req, port)
	if _, err := conn.Write(req); err != nil {
		return false
	}
	head := make([]byte, 4)
	if _, err := io.ReadFull(conn, head); err != nil || head[0] != 5 || head[1] != 0 {
		return false
	}
	var skip int
	switch head[3] {
	case 1:
		skip = 4
	case 4:
		skip = 16
	case 3:
		l := make([]byte, 1)
		if _, err := io.ReadFull(conn, l); err != nil {
			return false
		}
		skip = int(l[0])
	default:
		return false
	}
	tail := make([]byte, skip+2)
	_, err := io.ReadFull(conn, tail)
	return err == nil
}

// cachedServerCount is used only for diagnostics; the backend's AllServers is
// the authoritative count.
func cachedServerCount(dir string) int {
	b, err := os.ReadFile(filepath.Join(dir, "config.json"))
	if err != nil {
		return 0
	}
	var doc struct {
		Options struct {
			Outbounds []struct {
				Tag     string `json:"tag"`
				Server  string `json:"server"`
				Peers   []struct {
					Address string `json:"address"`
				} `json:"peers"`
			} `json:"outbounds"`
		} `json:"options"`
	}
	if err := json.Unmarshal(b, &doc); err != nil {
		return 0
	}
	n := 0
	for _, o := range doc.Options.Outbounds {
		if o.Tag == "" {
			continue
		}
		if o.Server != "" {
			n++
			continue
		}
		for _, p := range o.Peers {
			if p.Address != "" {
				n++
				break
			}
		}
	}
	return n
}
