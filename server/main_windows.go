package main

import (
	"encoding/json"
	"fmt"
	"github.com/skip2/go-qrcode"
	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/svc"
	"golang.zx2c4.com/wireguard/wgctrl/wgtypes"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"
)

func main() {
	if e := execute(); e != nil {
		fmt.Fprintln(os.Stderr, e)
		os.Exit(1)
	}
}
func execute() error {
	path, e := os.Executable()
	if e != nil {
		return e
	}
	dir := filepath.Dir(path)
	usage := fmt.Errorf("home-server service | devices | invite | revoke ID")
	if len(os.Args) < 2 {
		return usage
	}
	method, route := "GET", "/devices"
	var body io.Reader
	var phoneKey wgtypes.Key
	switch os.Args[1] {
	case "wireguard-qr":
		if typ, err := windows.GetFileType(windows.Handle(os.Stdout.Fd())); err != nil || typ != windows.FILE_TYPE_PIPE {
			return fmt.Errorf("Use HomeNet.exe to display this sensitive QR")
		}
		phoneKey, e = wgtypes.GeneratePrivateKey()
		if e != nil {
			return e
		}
		defer clear(phoneKey[:])
		body = strings.NewReader(phoneKey.PublicKey().String())
		method, route = "POST", "/wireguard"
	case "service":
		return svc.Run("HomeNetBridge", service{dir})
	case "devices":
	case "invite":
		method = "POST"
		route = "/invite"
	case "revoke":
		if len(os.Args) != 3 {
			return usage
		}
		n, e := strconv.Atoi(os.Args[2])
		if e != nil || n < 1 {
			return usage
		}
		method = "DELETE"
		route += "/" + strconv.Itoa(n)
	default:
		return usage
	}
	token, e := os.ReadFile(filepath.Join(dir, "admin.token"))
	if e != nil {
		return e
	}
	r, e := http.NewRequest(method, "http://"+local+route, body)
	if e != nil {
		return e
	}
	r.Header.Set("Authorization", "Bearer "+string(token))
	client := http.Client{Timeout: 12 * time.Second, Transport: &http.Transport{}, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	res, e := client.Do(r)
	if e != nil {
		return e
	}
	defer res.Body.Close()
	if res.StatusCode >= 300 {
		return fmt.Errorf("local API: %s", res.Status)
	}
	switch route {
	case "/wireguard":
		var profile phoneProfile
		if e = json.NewDecoder(io.LimitReader(res.Body, 4096)).Decode(&profile); e != nil {
			return e
		}
		png, e := profile.qr(phoneKey)
		if e != nil {
			return e
		}
		defer clear(png)
		_, e = os.Stdout.Write(png)
		return e
	case "/invite":
		b, e := io.ReadAll(res.Body)
		if e != nil {
			return e
		}
		file := filepath.Join(dir, "invite.png")
		png, e := qrcode.Encode(string(b), qrcode.Medium, 512)
		if e != nil {
			return e
		}
		if e = os.WriteFile(file, png, 0600); e != nil {
			return e
		}
		fmt.Printf("%s\n%s", file, b)
	case "/devices":
		var ds []Device
		if e = json.NewDecoder(res.Body).Decode(&ds); e != nil {
			return e
		}
		fmt.Println("HomeNet online | ID Device Address Last-handshake RX TX")
		for _, d := range ds {
			last := "never"
			if d.Last > 0 {
				last = time.Unix(d.Last, 0).Format(time.RFC3339)
			}
			fmt.Printf("%d %q %s %s %d %d\n", d.ID, d.Name, d.Address, last, d.Received, d.Sent)
		}
	default:
		fmt.Println("Revoked")
	}
	return nil
}
