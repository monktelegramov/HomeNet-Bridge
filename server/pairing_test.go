package main

import (
	"crypto/tls"
	"encoding/json"
	"fmt"
	"golang.zx2c4.com/wireguard/wgctrl/wgtypes"
	"homenet.bridge/coordinator"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestPairing(t *testing.T) {
	s, e := inventory(":memory:", 3, "fd71::", func([]Device) error { return nil })
	if e != nil {
		t.Fatal(e)
	}
	defer s.db.Close()
	k, _ := wgtypes.GeneratePrivateKey()
	c, _ := wgtypes.GeneratePrivateKey()
	cert, e := coordinator.Certificate()
	if e != nil {
		t.Fatal(e)
	}
	cfg := coordinator.Settings{Host: "127.0.0.1", Name: "Test", DNS: "1.1.1.1", UDP: 51820, PublicKey: k.PublicKey().String()}
	h := httptest.NewUnstartedServer(cfg.Public(s.register))
	h.TLS = &tls.Config{Certificates: []tls.Certificate{cert}, MinVersion: tls.VersionTLS13}
	h.StartTLS()
	defer h.Close()
	q, _ := s.issue()
	body := fmt.Sprintf(`{"token":"%s","name":"mobile","key":"%s"}`, q, c.PublicKey())
	client := h.Client()
	// Certificate intentionally has no matching SAN. The test trusts only this leaf.
	client.Transport.(*http.Transport).TLSClientConfig.ServerName = "bridge.invalid"
	for _, tc := range []struct {
		path, body string
		status     int
	}{{"/devices", "", 404}, {"/invite", "", 404}, {"/v1/enroll", "{}", 400}, {"/v1/enroll", body + "{}", 400}, {"/v1/enroll", body, 200}, {"/v1/enroll", body, 403}} {
		r, e := client.Post(h.URL+tc.path, "application/json", strings.NewReader(tc.body))
		if e != nil {
			t.Fatal(e)
		}
		b, _ := io.ReadAll(r.Body)
		r.Body.Close()
		if r.StatusCode != tc.status || strings.Contains(string(b), q) || strings.Contains(string(b), k.String()) {
			t.Fatal(tc.path, r.StatusCode)
		}
	}
	if dir := os.Getenv("BRIDGE_INTEROP"); dir != "" {
		fmt.Sscanf(h.URL, "https://127.0.0.1:%d", &cfg.Port)
		q, _ = s.issue()
		b, _ := json.Marshal(cfg.Invite(cert, q))
		if e = os.WriteFile(filepath.Join(dir, "pair.json"), b, 0600); e != nil {
			t.Fatal(e)
		}
		for range 600 {
			if ds, _ := s.list(s.db); len(ds) == 2 {
				return
			}
			time.Sleep(100 * time.Millisecond)
		}
		t.Fatal("Dart timeout")
	}
}
