package main

import (
	"encoding/json"
	"errors"
	"golang.zx2c4.com/wireguard/wgctrl/wgtypes"
	"homenet.bridge/internal/winwg"
	"io"
	"net"
	"net/netip"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
)

const tunnel = "HomeNetClient"

type Request struct{ Op, ID, Config string }

var invalid = errors.New("invalid request")

func validate(conf string) bool {
	lines := strings.Split(conf, "\n")
	if len(lines) != 10 || lines[0] != "[Interface]" || lines[3] != "" || lines[4] != "[Peer]" || lines[8] != "PersistentKeepalive = 25" || lines[9] != "" {
		return false
	}
	for i, prefix := range map[int]string{1: "Address = ", 2: "DNS = ", 5: "PublicKey = ", 6: "Endpoint = ", 7: "AllowedIPs = "} {
		v, ok := strings.CutPrefix(lines[i], prefix)
		if !ok {
			return false
		}
		switch i {
		case 1, 7:
			for _, s := range strings.Split(v, ", ") {
				if _, e := netip.ParsePrefix(s); e != nil {
					return false
				}
			}
		case 2:
			if ip, e := netip.ParseAddr(v); e != nil || !ip.Is4() {
				return false
			}
		case 5:
			if k, e := wgtypes.ParseKey(v); e != nil || k == (wgtypes.Key{}) {
				return false
			}
		case 6:
			h, p, e := net.SplitHostPort(v)
			n, err := strconv.Atoi(p)
			if e != nil || err != nil || n < 1 || n > 65535 || !regexp.MustCompile("^[a-zA-Z0-9.:-]{1,253}$").MatchString(h) {
				return false
			}
		}
	}
	return true
}
func operation(r Request) (map[string]any, error) {
	if !regexp.MustCompile("^[a-f0-9]{32}$").MatchString(r.ID) {
		return nil, invalid
	}
	dir, e := winwg.ProgramDir()
	if e != nil {
		return nil, e
	}
	dir = filepath.Join(dir, "HomeNetBridgeClient", "vault")
	if _, e = os.Stat(dir); e != nil {
		return nil, e
	}
	path := filepath.Join(dir, r.ID+".dpapi")
	conf := filepath.Join(dir, tunnel+".conf.dpapi")
	reply := map[string]any{}
	switch r.Op {
	case "status":
		_, up, e := winwg.Service(tunnel)
		if e != nil {
			return nil, e
		}
		reply["up"] = up
		if up {
			dev, e := winwg.Device(tunnel)
			if e != nil {
				return nil, e
			}
			for _, p := range dev.Peers {
				reply["rx"] = p.ReceiveBytes
				reply["tx"] = p.TransmitBytes
				reply["handshake"] = max(int64(0), p.LastHandshakeTime.Unix())
			}
		}
	case "create":
		if _, e = os.Stat(path); !errors.Is(e, os.ErrNotExist) {
			return nil, invalid
		}
		k, e := wgtypes.GeneratePrivateKey()
		if e != nil {
			return nil, e
		}
		enc, e := winwg.Protect([]byte(k.String()), r.ID, false)
		if e != nil {
			return nil, e
		}
		if e = winwg.Write(path, enc); e != nil {
			return nil, e
		}
		reply["key"] = k.PublicKey().String()
	case "start":
		if !validate(r.Config) {
			return nil, invalid
		}
		enc, e := os.ReadFile(path)
		if e != nil {
			return nil, e
		}
		raw, e := winwg.Open(enc, r.ID)
		if e != nil {
			return nil, e
		}
		key, e := wgtypes.ParseKey(string(raw))
		if e != nil {
			return nil, e
		}
		config := strings.Replace(r.Config, "[Interface]", "[Interface]\nPrivateKey = "+key.String(), 1)
		if e = winwg.Start(dir, tunnel, config, true); e != nil {
			return nil, e
		}
	case "stop":
		if e = winwg.Stop(tunnel); e != nil {
			return nil, e
		}
		if e = os.Remove(conf); e != nil && !errors.Is(e, os.ErrNotExist) {
			return nil, e
		}
	case "delete":
		if exists, _, e := winwg.Service(tunnel); e != nil || exists {
			return nil, invalid
		}
		if e = os.Remove(path); e != nil && !errors.Is(e, os.ErrNotExist) {
			return nil, e
		}
	default:
		return nil, invalid
	}
	return reply, nil
}
func main() {
	var r Request
	if json.NewDecoder(io.LimitReader(os.Stdin, 16384)).Decode(&r) != nil {
		os.Exit(1)
	}
	out, e := operation(r)
	if e != nil {
		os.Exit(1)
	}
	json.NewEncoder(os.Stdout).Encode(out)
}
