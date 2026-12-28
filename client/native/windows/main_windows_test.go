package main

import (
	"strings"
	"testing"
)

func TestConfig(t *testing.T) {
	c := "[Interface]\nAddress = 10.71.0.2/32, fd71::2/128\nDNS = 1.1.1.1\n\n[Peer]\nPublicKey = BAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=\nEndpoint = example.org:51820\nAllowedIPs = 0.0.0.0/0, ::/0\nPersistentKeepalive = 25\n"
	if !validate(c) {
		t.Fatal("valid config")
	}
	for _, bad := range []string{"1.1.1.1\nPostUp = x", "1.1.1.1\rPostUp = x", "test"} {
		if validate(strings.Replace(c, "1.1.1.1", bad, 1)) {
			t.Fatal("invalid DNS")
		}
	}
	if _, e := operation(Request{ID: "../escape"}); e == nil {
		t.Fatal("invalid id")
	}
}
