package winwg

import (
	"context"
	"errors"
	"fmt"
	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/svc"
	"golang.org/x/sys/windows/svc/mgr"
	"golang.zx2c4.com/wireguard/wgctrl"
	"golang.zx2c4.com/wireguard/wgctrl/wgtypes"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"
	"unsafe"
)

func Protect(raw []byte, name string, machine bool) ([]byte, error) {
	if len(raw) == 0 {
		return nil, errors.New("empty secret")
	}
	in := windows.DataBlob{Size: uint32(len(raw)), Data: &raw[0]}
	var out windows.DataBlob
	label, err := windows.UTF16PtrFromString(name)
	if err != nil {
		return nil, err
	}
	flags := uint32(windows.CRYPTPROTECT_UI_FORBIDDEN)
	if machine {
		flags |= windows.CRYPTPROTECT_LOCAL_MACHINE
	}
	if err = windows.CryptProtectData(&in, label, nil, 0, nil, flags, &out); err != nil {
		return nil, err
	}
	defer windows.LocalFree(windows.Handle(unsafe.Pointer(out.Data)))
	return append([]byte(nil), unsafe.Slice(out.Data, out.Size)...), nil
}
func Open(raw []byte, name string) ([]byte, error) {
	if len(raw) == 0 {
		return nil, errors.New("empty DPAPI file")
	}
	in := windows.DataBlob{Size: uint32(len(raw)), Data: &raw[0]}
	var out windows.DataBlob
	var label *uint16
	if err := windows.CryptUnprotectData(&in, &label, nil, 0, nil, windows.CRYPTPROTECT_UI_FORBIDDEN, &out); err != nil {
		return nil, err
	}
	defer windows.LocalFree(windows.Handle(unsafe.Pointer(out.Data)))
	defer windows.LocalFree(windows.Handle(unsafe.Pointer(label)))
	if label == nil || windows.UTF16PtrToString(label) != name {
		return nil, errors.New("wrong DPAPI label")
	}
	return append([]byte(nil), unsafe.Slice(out.Data, out.Size)...), nil
}
func Write(path string, b []byte) error {
	f, e := os.CreateTemp(filepath.Dir(path), ".bridge-*")
	if e != nil {
		return e
	}
	defer os.Remove(f.Name())
	_, e = f.Write(b)
	if err := f.Close(); err != nil {
		return err
	}
	if e != nil {
		return e
	}
	return os.Rename(f.Name(), path)
}
func ProgramDir() (string, error) { return windows.KnownFolderPath(windows.FOLDERID_ProgramFiles, 0) }
func command(args ...string) error {
	dir, err := ProgramDir()
	if err != nil {
		return err
	}
	ctx, cancel := context.WithTimeout(context.Background(), 22*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, filepath.Join(dir, "WireGuard", "wireguard.exe"), args...)
	cmd.SysProcAttr = &windows.SysProcAttr{HideWindow: true}
	return cmd.Run()
}
func Device(name string) (*wgtypes.Device, error) {
	c, e := wgctrl.New()
	if e != nil {
		return nil, e
	}
	defer c.Close()
	return c.Device(name)
}
func Service(name string) (bool, bool, error) {
	m, e := mgr.Connect()
	if e != nil {
		return false, false, e
	}
	defer m.Disconnect()
	s, e := m.OpenService("WireGuardTunnel$" + name)
	if errors.Is(e, windows.ERROR_SERVICE_DOES_NOT_EXIST) {
		return false, false, nil
	}
	if e != nil {
		return false, false, e
	}
	defer s.Close()
	st, e := s.Query()
	return true, st.State == svc.Running, e
}
func Stop(name string) error {
	exists, _, e := Service(name)
	if e != nil || !exists {
		return e
	}
	return command("/uninstalltunnelservice", name)
}

// Directory must have a protected ACL granting only SYSTEM and Administrators.
func Start(dir, name, conf string, machine bool) error {
	if err := Stop(name); err != nil {
		return err
	}
	path := filepath.Join(dir, name+".conf.dpapi")
	encrypted, e := Protect([]byte(conf), name, machine)
	if e != nil {
		return e
	}
	if e = Write(path, encrypted); e != nil {
		return e
	}
	if e = command("/installtunnelservice", path); e != nil {
		return e
	}
	for range 40 {
		if _, e = Device(name); e == nil {
			return nil
		}
		time.Sleep(200 * time.Millisecond)
	}
	return fmt.Errorf("adapter %s: %w", name, e)
}
func Peer(key, addresses string) (wgtypes.PeerConfig, error) {
	k, e := wgtypes.ParseKey(key)
	if e != nil {
		return wgtypes.PeerConfig{}, e
	}
	p := wgtypes.PeerConfig{PublicKey: k, ReplaceAllowedIPs: true}
	for _, addr := range strings.Split(addresses, ",") {
		_, ip, e := net.ParseCIDR(addr)
		if e != nil {
			return p, e
		}
		p.AllowedIPs = append(p.AllowedIPs, *ip)
	}
	return p, nil
}
func Sync(name string, peers []wgtypes.PeerConfig) error {
	c, e := wgctrl.New()
	if e != nil {
		return e
	}
	defer c.Close()
	d, e := c.Device(name)
	if e != nil {
		return e
	}
	current := map[wgtypes.Key]wgtypes.Peer{}
	for _, p := range d.Peers {
		current[p.PublicKey] = p
	}
	cfg := wgtypes.Config{}
	for _, p := range peers {
		old, ok := current[p.PublicKey]
		delete(current, p.PublicKey)
		if !ok || fmt.Sprint(old.AllowedIPs) != fmt.Sprint(p.AllowedIPs) {
			cfg.Peers = append(cfg.Peers, p)
		}
	}
	for k := range current {
		cfg.Peers = append(cfg.Peers, wgtypes.PeerConfig{PublicKey: k, Remove: true})
	}
	if len(cfg.Peers) == 0 {
		return nil
	}
	return c.ConfigureDevice(name, cfg)
}
