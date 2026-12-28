package main

import (
	"crypto/subtle"
	"encoding/json"
	"net/http"
	"strconv"
)

func admin(token string, invitation func() (any, error), devices func() ([]Device, error), revoke func(int) error, phone http.HandlerFunc) http.Handler {
	mux := http.NewServeMux()
	if phone != nil {
		mux.HandleFunc("POST /wireguard", phone)
	}
	mux.HandleFunc("POST /invite", func(w http.ResponseWriter, r *http.Request) {
		q, err := invitation()
		if err != nil {
			w.WriteHeader(503)
			return
		}
		json.NewEncoder(w).Encode(q)
	})
	mux.HandleFunc("GET /devices", func(w http.ResponseWriter, r *http.Request) {
		ds, err := devices()
		if err != nil {
			w.WriteHeader(503)
			return
		}
		json.NewEncoder(w).Encode(ds)
	})
	mux.HandleFunc("DELETE /devices/{id}", func(w http.ResponseWriter, r *http.Request) {
		id, err := strconv.Atoi(r.PathValue("id"))
		if err != nil || id < 1 {
			w.WriteHeader(400)
			return
		}
		if revoke(id) != nil {
			w.WriteHeader(503)
			return
		}
		w.WriteHeader(204)
	})
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Cache-Control", "no-store")
		w.Header().Set("Content-Type", "application/json")
		if r.Header.Get("Origin") != "" || len(token) < 43 || subtle.ConstantTimeCompare([]byte(r.Header.Get("Authorization")), []byte("Bearer "+token)) != 1 {
			w.WriteHeader(401)
			return
		}
		mux.ServeHTTP(w, r)
	})
}
