package main

import (
	"errors"
	"net/http/httptest"
	"sync"
	"sync/atomic"
	"testing"
)

func TestEnrollment(t *testing.T) {
	fail := false
	var peers []Device
	s, e := inventory(":memory:", 1, "fd71::", func(ds []Device) error {
		if fail && len(ds) > 0 {
			return errors.New("offline")
		}
		peers = ds
		return nil
	})
	if e != nil {
		t.Fatal(e)
	}
	defer s.db.Close()
	q, _ := s.issue()
	fail = true
	if _, e = s.register(q, "a", "a"); e == nil {
		t.Fatal("failed activation committed")
	}
	fail = false
	var wg sync.WaitGroup
	var successes atomic.Int32
	for range 24 {
		wg.Go(func() {
			if _, err := s.register(q, "a", secret()); err == nil {
				successes.Add(1)
			}
		})
	}
	wg.Wait()
	if successes.Load() != 1 || len(peers) != 1 {
		t.Fatal("replay", successes.Load())
	}
	b, _ := s.issue()
	if _, e = s.register(b, "b", "b"); !errors.Is(e, denied) {
		t.Fatal("limit")
	}
	if e = s.revoke(peers[0].ID); e != nil || len(peers) != 0 {
		t.Fatal("revoke", e)
	}
	if _, e = s.register(q, "a", "a"); !errors.Is(e, denied) {
		t.Fatal("used token accepted")
	}
	if addr, e := s.register(b, "b", "b"); e != nil || addr != "10.71.0.2/32,fd71::2/128" {
		t.Fatal(addr, e)
	}
	if err := s.revoke(peers[0].ID); err != nil {
		t.Fatal(err)
	}
	c, _ := s.issue()
	s.db.Exec("UPDATE invitations SET expires=0")
	if _, e = s.register(c, "c", "c"); !errors.Is(e, denied) {
		t.Fatal("expired")
	}
}
func TestLocalOnly(t *testing.T) {
	token := secret()
	h := admin(token, nil, func() ([]Device, error) { return nil, nil }, nil, nil)
	for _, tc := range []struct {
		auth, origin string
		code         int
	}{{"", "", 401}, {secret(), "", 401}, {token, "https://attacker.invalid", 401}, {token, "", 200}} {
		w := httptest.NewRecorder()
		r := httptest.NewRequest("GET", "/devices", nil)
		r.Header.Set("Authorization", "Bearer "+tc.auth)
		r.Header.Set("Origin", tc.origin)
		h.ServeHTTP(w, r)
		if w.Code != tc.code {
			t.Fatal(w.Code)
		}
	}
}
func BenchmarkList(b *testing.B) {
	s, e := inventory(":memory:", 32, "fd71::", func([]Device) error { return nil })
	if e != nil {
		b.Fatal(e)
	}
	defer s.db.Close()
	for range 32 {
		q, _ := s.issue()
		if _, e = s.register(q, "d", secret()); e != nil {
			b.Fatal(e)
		}
	}
	for b.Loop() {
		if _, e := s.list(s.db); e != nil {
			b.Fatal(e)
		}
	}
}
