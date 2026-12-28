package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"github.com/skip2/go-qrcode"
	"golang.zx2c4.com/wireguard/wgctrl/wgtypes"
	"homenet.bridge/coordinator"
	"io"
	"net"
	"net/http"
	"net/netip"
	"regexp"
	"strconv"
	"strings"
)

// Only the authenticated loopback API can register stock WireGuard clients.
// The QR encoder is a separate short-lived process. The service receives only a public key.
type phoneProfile struct{ Address, DNS, ServerKey, Endpoint string }

func phoneHandler(s *Inventory, cfg coordinator.Settings) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		raw, err := io.ReadAll(http.MaxBytesReader(w, r.Body, 44))
		key, e := wgtypes.ParseKey(string(raw))
		if err != nil || e != nil || key == (wgtypes.Key{}) || key.String() != string(raw) || string(raw) == cfg.PublicKey {
			w.WriteHeader(400)
			return
		}
		token, e := s.issue()
		if e != nil {
			w.WriteHeader(503)
			return
		}
		addr, e := s.register(token, "iPhone-"+fmt.Sprintf("%x", key[:3]), key.String())
		if e != nil {
			w.WriteHeader(409)
			return
		}
		json.NewEncoder(w).Encode(phoneProfile{addr, cfg.DNS, cfg.PublicKey, net.JoinHostPort(cfg.Host, strconv.Itoa(cfg.UDP))})
	}
}
func (p phoneProfile) qr(k wgtypes.Key) ([]byte, error) {
	invalid := errors.New("invalid WireGuard profile")
	host, port, e := net.SplitHostPort(p.Endpoint)
	n, err := strconv.ParseUint(port, 10, 16)
	if e != nil || err != nil || n == 0 || !regexp.MustCompile("^[a-zA-Z0-9.:-]{1,253}$").MatchString(host) {
		return nil, invalid
	}
	if strings.Contains(host, ":") {
		if addr, e := netip.ParseAddr(host); e != nil || !addr.Is6() {
			return nil, invalid
		}
	}
	pub, e := wgtypes.ParseKey(p.ServerKey)
	if e != nil || pub == (wgtypes.Key{}) || pub.String() != p.ServerKey || pub == k.PublicKey() {
		return nil, invalid
	}
	dns, e := netip.ParseAddr(p.DNS)
	if e != nil || !dns.Is4() {
		return nil, invalid
	}
	addrs := strings.Split(p.Address, ",")
	if len(addrs) != 2 {
		return nil, invalid
	}
	for i, s := range addrs {
		prefix, e := netip.ParsePrefix(s)
		if e != nil || prefix.Bits() != []int{32, 128}[i] || prefix.Addr().BitLen() != prefix.Bits() {
			return nil, invalid
		}
	}
	conf := fmt.Sprintf("[Interface]\nPrivateKey = %s\nAddress = %s\nDNS = %s\n\n[Peer]\nPublicKey = %s\nAllowedIPs = 0.0.0.0/0, ::/0\nEndpoint = %s\nPersistentKeepalive = 25\n", k.String(), strings.Join(addrs, ", "), p.DNS, p.ServerKey, p.Endpoint)
	return qrcode.Encode(conf, qrcode.Medium, 640)
}
