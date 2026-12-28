package main

import (
	"context"
	"crypto/tls"
	"crypto/x509"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"golang.org/x/sys/windows/svc"
	"golang.zx2c4.com/wireguard/wgctrl/wgtypes"
	"homenet.bridge/coordinator"
	"homenet.bridge/internal/winwg"
	"net"
	"net/http"
	"net/netip"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"time"
)

const tunnel = "HomeNet"
const local = "127.0.0.1:51822"

type Config struct {
	Host, Name, DNS, IPv6, Bind string
	Port, UDP, Limit            int
}
type identity struct {
	Private   string
	Cert, DER []byte
}

func loadKeys(dir string) (wgtypes.Key, tls.Certificate, error) {
	var zero wgtypes.Key
	var empty tls.Certificate
	path := filepath.Join(dir, "identity.dpapi")
	raw, e := os.ReadFile(path)
	var keys identity
	if errors.Is(e, os.ErrNotExist) {
		key, e := wgtypes.GeneratePrivateKey()
		if e != nil {
			return zero, empty, e
		}
		cert, e := coordinator.Certificate()
		if e != nil {
			return zero, empty, e
		}
		der, e := x509.MarshalPKCS8PrivateKey(cert.PrivateKey)
		if e != nil {
			return zero, empty, e
		}
		keys = identity{key.String(), cert.Certificate[0], der}
		b, _ := json.Marshal(keys)
		enc, e := winwg.Protect(b, tunnel, false)
		if e != nil {
			return zero, empty, e
		}
		if e = winwg.Write(path, enc); e != nil {
			return zero, empty, e
		}
	} else if e != nil {
		return zero, empty, e
	} else {
		b, e := winwg.Open(raw, tunnel)
		if e != nil {
			return zero, empty, e
		}
		if e = json.Unmarshal(b, &keys); e != nil {
			return zero, empty, e
		}
	}
	k, e := wgtypes.ParseKey(keys.Private)
	if e != nil {
		return zero, empty, e
	}
	secretKey, e := x509.ParsePKCS8PrivateKey(keys.DER)
	if e != nil {
		return zero, empty, e
	}
	return k, tls.Certificate{Certificate: [][]byte{keys.Cert}, PrivateKey: secretKey}, nil
}
func reconcile(ds []Device) error {
	var ps []wgtypes.PeerConfig
	for _, d := range ds {
		p, e := winwg.Peer(d.Key, d.Address)
		if e != nil {
			return e
		}
		ps = append(ps, p)
	}
	return winwg.Sync(tunnel, ps)
}
func (s *Inventory) status() ([]Device, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	ds, e := s.list(s.db)
	if e != nil {
		return nil, e
	}
	dev, e := winwg.Device(tunnel)
	if e != nil {
		return nil, e
	}
	for _, p := range dev.Peers {
		for i, d := range ds {
			if d.Key != p.PublicKey.String() {
				continue
			}
			ds[i].Received = p.ReceiveBytes
			ds[i].Sent = p.TransmitBytes
			if last := p.LastHandshakeTime.Unix(); last > d.Last {
				if _, e = s.db.Exec("UPDATE devices SET last=? WHERE id=?", last, d.ID); e != nil {
					return nil, e
				}
				ds[i].Last = last
			}
		}
	}
	return ds, nil
}
func config(dir string) (Config, string, error) {
	var c Config
	raw, e := os.ReadFile(filepath.Join(dir, "config.json"))
	if e != nil {
		return c, "", e
	}
	if e = json.Unmarshal(raw, &c); e != nil {
		return c, "", e
	}
	prefix, e := netip.ParsePrefix(c.IPv6)
	dns, _ := netip.ParseAddr(c.DNS)
	if e != nil || !prefix.Addr().Is6() || prefix.Bits() != 64 || prefix != prefix.Masked() || !dns.Is4() || !regexp.MustCompile("^[a-zA-Z0-9.:-]{1,253}$").MatchString(c.Host) || net.ParseIP(c.Bind) == nil || c.Limit < 1 || c.Limit > 253 || c.Port < 1 || c.Port > 65535 || c.UDP < 1 || c.UDP > 65535 {
		return c, "", errors.New("invalid config")
	}
	return c, strings.TrimSuffix(prefix.Addr().String(), "::") + "::", nil
}
func serve(ctx context.Context, dir string) error {
	c, prefix, e := config(dir)
	if e != nil {
		return e
	}
	key, cert, e := loadKeys(dir)
	if e != nil {
		return e
	}
	api := coordinator.Settings{Host: c.Host, Name: c.Name, DNS: c.DNS, PublicKey: key.PublicKey().String(), Port: c.Port, UDP: c.UDP}
	s, e := inventory(filepath.Join(dir, "home.db"), c.Limit, prefix, reconcile)
	if e != nil {
		return e
	}
	defer s.db.Close()
	conf := fmt.Sprintf("[Interface]\nPrivateKey = %s\nAddress = 10.71.0.1/24, %s1/64\nListenPort = %d\n", key.String(), prefix, c.UDP)
	defer winwg.Stop(tunnel)
	if e = winwg.Start(dir, tunnel, conf, false); e != nil {
		return e
	}
	if e = s.change(func(*sql.Tx) error { return nil }); e != nil {
		return e
	}
	token := secret()
	if e = winwg.Write(filepath.Join(dir, "admin.token"), []byte(token)); e != nil {
		return e
	}
	h := admin(token, func() (any, error) { q, e := s.issue(); return api.Invite(cert, q), e }, s.status, s.revoke, phoneHandler(s, api))
	const timeout = 10 * time.Second
	a := &http.Server{Addr: local, Handler: h, ReadTimeout: timeout, WriteTimeout: timeout, IdleTimeout: timeout}
	b := &http.Server{Addr: net.JoinHostPort(c.Bind, fmt.Sprint(c.Port)), Handler: api.Public(s.register), ReadTimeout: timeout, WriteTimeout: timeout, IdleTimeout: timeout, MaxHeaderBytes: 8192, TLSConfig: &tls.Config{MinVersion: tls.VersionTLS13, Certificates: []tls.Certificate{cert}}}
	ch := make(chan error, 2)
	go func() { ch <- a.ListenAndServe() }()
	go func() { ch <- b.ListenAndServeTLS("", "") }()
	defer a.Close()
	defer b.Close()
	timer := time.NewTicker(20 * time.Second)
	defer timer.Stop()
	for {
		select {
		case <-ctx.Done():
			return nil
		case e = <-ch:
			return e
		case <-timer.C:
			if _, e = s.status(); e != nil {
				return e
			}
			if e = s.change(func(*sql.Tx) error { return nil }); e != nil {
				return e
			}
		}
	}
}

type service struct{ dir string }

func (s service) Execute(args []string, requests <-chan svc.ChangeRequest, changes chan<- svc.Status) (bool, uint32) {
	changes <- svc.Status{State: svc.StartPending}
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	done := make(chan error, 1)
	go func() { done <- serve(ctx, s.dir) }()
	changes <- svc.Status{State: svc.Running, Accepts: svc.AcceptStop | svc.AcceptShutdown}
	for {
		select {
		case e := <-done:
			if e != nil {
				os.WriteFile(filepath.Join(s.dir, "failure.log"), []byte(time.Now().Format(time.RFC3339)+" "+e.Error()), 0600)
				return false, 1
			}
			return false, 0
		case req := <-requests:
			switch req.Cmd {
			case svc.Stop, svc.Shutdown:
				changes <- svc.Status{State: svc.StopPending, WaitHint: 30000}
				cancel()
			case svc.Interrogate:
				changes <- req.CurrentStatus
			}
		}
	}
}
