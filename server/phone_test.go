package main

import (
	"bytes"
	"encoding/json"
	"github.com/makiuchi-d/gozxing"
	reader "github.com/makiuchi-d/gozxing/qrcode"
	"golang.zx2c4.com/wireguard/wgctrl/wgtypes"
	"homenet.bridge/coordinator"
	"image/png"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestPhone(t *testing.T) {
	k, _ := wgtypes.GeneratePrivateKey()
	server, _ := wgtypes.GeneratePrivateKey()
	var peers []Device
	s, e := inventory(":memory:", 1, "fd71::", func(ds []Device) error { peers = ds; return nil })
	if e != nil {
		t.Fatal(e)
	}
	defer s.db.Close()
	cfg := coordinator.Settings{PublicKey: server.PublicKey().String(), Host: "home.example.org", UDP: 51820, DNS: "1.1.1.1"}
	token := secret()
	h := admin(token, nil, nil, nil, phoneHandler(s, cfg))
	request := func(api http.Handler, auth, key string) *httptest.ResponseRecorder {
		w := httptest.NewRecorder()
		r := httptest.NewRequest("POST", "/wireguard", strings.NewReader(key))
		r.Header.Set("Authorization", "Bearer "+auth)
		api.ServeHTTP(w, r)
		return w
	}
	pub := k.PublicKey().String()
	if request(h, "", pub).Code != 401 || request(h, token, "bad").Code != 400 || request(cfg.Public(s.register), token, pub).Code != 404 || len(peers) != 0 {
		t.Fatal("untrusted request accepted")
	}
	w := request(h, token, pub)
	if w.Code != 200 || strings.Contains(w.Body.String(), k.String()) || len(peers) != 1 || peers[0].Key != pub {
		t.Fatal("invalid registration")
	}
	var profile phoneProfile
	if json.NewDecoder(w.Body).Decode(&profile) != nil {
		t.Fatal("invalid profile")
	}
	img, e := profile.qr(k)
	if e != nil {
		t.Fatal(e)
	}
	decoded, e := png.Decode(bytes.NewReader(img))
	if e != nil {
		t.Fatal(e)
	}
	bitmap, e := gozxing.NewBinaryBitmapFromImage(decoded)
	if e != nil {
		t.Fatal(e)
	}
	got, e := reader.NewQRCodeReader().Decode(bitmap, nil)
	if e != nil {
		t.Fatal(e)
	}
	expected := "[Interface]\nPrivateKey = " + k.String() + "\nAddress = 10.71.0.2/32, fd71::2/128\nDNS = 1.1.1.1\n\n[Peer]\nPublicKey = " + cfg.PublicKey + "\nAllowedIPs = 0.0.0.0/0, ::/0\nEndpoint = home.example.org:51820\nPersistentKeepalive = 25\n"
	if got.GetText() != expected {
		t.Fatal("QR did not round trip")
	}
	profile.Endpoint += "\nPostUp = bad"
	if _, e = profile.qr(k); e == nil {
		t.Fatal("directive injection")
	}
	if request(h, token, pub).Code != 409 {
		t.Fatal("device limit")
	}
	if e = s.revoke(peers[0].ID); e != nil || len(peers) != 0 {
		t.Fatal("revoke failed")
	}
}
