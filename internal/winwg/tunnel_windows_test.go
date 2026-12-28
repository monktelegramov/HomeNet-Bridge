package winwg

import (
	"bytes"
	"golang.zx2c4.com/wireguard/wgctrl/wgtypes"
	"testing"
)

func TestProtect(t *testing.T) {
	for _, machine := range []bool{false, true} {
		raw := []byte("unit-test-local-secret")
		enc, e := Protect(raw, "HomeNet", machine)
		if e != nil || bytes.Contains(enc, raw) {
			t.Fatal(e)
		}
		if _, e = Open(enc, "Other"); e == nil {
			t.Fatal("wrong name")
		}
		b, e := Open(enc, "HomeNet")
		if e != nil || !bytes.Equal(b, raw) {
			t.Fatal(e)
		}
		enc[len(enc)-1] ^= 1
		if _, e = Open(enc, "HomeNet"); e == nil {
			t.Fatal("tampered")
		}
	}
}
func TestPeers(t *testing.T) {
	k, _ := wgtypes.GeneratePrivateKey()
	p, e := Peer(k.PublicKey().String(), "10.71.0.2/32,fd71::2/128")
	if e != nil || len(p.AllowedIPs) != 2 || p.AllowedIPs[1].String() != "fd71::2/128" {
		t.Fatal(e, p)
	}
}
