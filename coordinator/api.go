// Package coordinator provides the small public pairing surface, embedded at home.
package coordinator

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/sha256"
	"crypto/tls"
	"crypto/x509"
	"encoding/json"
	"fmt"
	"golang.org/x/time/rate"
	"golang.zx2c4.com/wireguard/wgctrl/wgtypes"
	"io"
	"math/big"
	"net"
	"net/http"
	"strings"
	"time"
	"unicode"
)

type Settings struct {
	Host      string
	Port      int
	UDP       int
	Name      string
	DNS       string
	PublicKey string
}

func Certificate() (tls.Certificate, error) {
	k, e := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if e != nil {
		return tls.Certificate{}, e
	}
	tmpl := x509.Certificate{SerialNumber: big.NewInt(1), NotBefore: time.Now().Add(-time.Hour), NotAfter: time.Now().AddDate(3, 0, 0), KeyUsage: x509.KeyUsageDigitalSignature, ExtKeyUsage: []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth}, DNSNames: []string{"bridge.invalid"}}
	b, e := x509.CreateCertificate(rand.Reader, &tmpl, &tmpl, &k.PublicKey, k)
	return tls.Certificate{Certificate: [][]byte{b}, PrivateKey: k}, e
}
func (s Settings) Invite(cert tls.Certificate, token string) any {
	return map[string]any{"v": 1, "host": s.Host, "port": s.Port, "pin": fmt.Sprintf("%x", sha256.Sum256(cert.Certificate[0])), "token": token}
}
func (s Settings) Public(register func(string, string, string) (string, error)) http.Handler {
	mux := http.NewServeMux()
	limiter := rate.NewLimiter(3, 18)
	mux.HandleFunc("GET /health", func(w http.ResponseWriter, r *http.Request) { w.WriteHeader(204) })
	mux.HandleFunc("POST /v1/enroll", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Cache-Control", "no-store")
		if !limiter.Allow() {
			w.WriteHeader(429)
			return
		}
		var p struct{ Token, Name, Key string }
		dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, 2048))
		dec.DisallowUnknownFields()
		if dec.Decode(&p) != nil || dec.Decode(&struct{}{}) != io.EOF {
			w.WriteHeader(400)
			return
		}
		key, e := wgtypes.ParseKey(p.Key)
		p.Name = strings.TrimSpace(p.Name)
		if e != nil || key == (wgtypes.Key{}) || key.String() != p.Key || p.Key == s.PublicKey || len(p.Token) != 43 || len(p.Name) == 0 || len([]rune(p.Name)) > 48 || strings.IndexFunc(p.Name, func(r rune) bool { return !unicode.IsPrint(r) }) >= 0 {
			w.WriteHeader(400)
			return
		}
		address, e := register(p.Token, p.Name, p.Key)
		if e != nil {
			w.WriteHeader(403)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(map[string]any{"name": s.Name, "serverKey": s.PublicKey, "endpoint": net.JoinHostPort(s.Host, fmt.Sprint(s.UDP)), "dns": s.DNS, "address": address, "routes": []string{"0.0.0.0/0", "::/0"}})
	})
	return mux
}
