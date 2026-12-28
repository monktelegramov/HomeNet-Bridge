package main

import (
	"crypto/rand"
	"crypto/sha256"
	"database/sql"
	"encoding/base64"
	"errors"
	"fmt"
	_ "modernc.org/sqlite"
	"sync"
	"time"
)

var denied = errors.New("access denied")

type Device struct {
	ID                   int
	Name, Key, Address   string
	Last, Received, Sent int64
}
type Inventory struct {
	db     *sql.DB
	limit  int
	mu     sync.Mutex
	apply  func([]Device) error
	prefix string
}

func inventory(path string, limit int, prefix string, apply func([]Device) error) (*Inventory, error) {
	db, err := sql.Open("sqlite", path)
	if err != nil {
		return nil, err
	}
	db.SetMaxOpenConns(1)
	_, err = db.Exec(`PRAGMA busy_timeout=5000;
 CREATE TABLE IF NOT EXISTS invitations(hash BLOB PRIMARY KEY, expires INTEGER NOT NULL);
 CREATE TABLE IF NOT EXISTS devices(id INTEGER PRIMARY KEY AUTOINCREMENT,slot INTEGER UNIQUE NOT NULL, name TEXT NOT NULL, pub TEXT UNIQUE NOT NULL, last INTEGER NOT NULL DEFAULT 0);`)
	if err != nil {
		db.Close()
		return nil, err
	}
	return &Inventory{db: db, limit: limit, prefix: prefix, apply: apply}, nil
}
func secret() string {
	var b [32]byte
	rand.Read(b[:])
	return base64.RawURLEncoding.EncodeToString(b[:])
}
func (s *Inventory) issue() (string, error) {
	token := secret()
	h := sha256.Sum256([]byte(token))
	now := time.Now().Unix()
	if _, err := s.db.Exec("DELETE FROM invitations WHERE expires<=?", now); err != nil {
		return "", err
	}
	_, err := s.db.Exec("INSERT INTO invitations VALUES(?,?)", h[:], now+300)
	return token, err
}

type queryer interface {
	Query(string, ...any) (*sql.Rows, error)
}

func (s *Inventory) list(q queryer) ([]Device, error) {
	rows, err := q.Query("SELECT id,slot,name,pub,last FROM devices ORDER BY id")
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	list := []Device{}
	for rows.Next() {
		var d Device
		var slot int
		if err = rows.Scan(&d.ID, &slot, &d.Name, &d.Key, &d.Last); err != nil {
			return nil, err
		}
		d.Address = s.address(slot)
		list = append(list, d)
	}
	return list, rows.Err()
}
func (s *Inventory) address(n int) string {
	return fmt.Sprintf("10.71.0.%d/32,%s%x/128", n, s.prefix, n)
}

// Serialize the DB snapshot with WireGuard changes. Restore the committed set on failure.
func (s *Inventory) change(fn func(*sql.Tx) error) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	before, err := s.list(s.db)
	if err != nil {
		return err
	}
	tx, err := s.db.Begin()
	if err != nil {
		return err
	}
	defer tx.Rollback()
	if err = fn(tx); err != nil {
		return err
	}
	after, err := s.list(tx)
	if err != nil {
		return err
	}
	if err = s.apply(after); err == nil {
		err = tx.Commit()
	}
	if err != nil {
		return errors.Join(err, s.apply(before))
	}
	return nil
}
func (s *Inventory) register(token, name, key string) (string, error) {
	slot := 2
	err := s.change(func(tx *sql.Tx) error {
		h := sha256.Sum256([]byte(token))
		res, err := tx.Exec("DELETE FROM invitations WHERE hash=? AND expires>?", h[:], time.Now().Unix())
		if err != nil {
			return err
		}
		if n, _ := res.RowsAffected(); n != 1 {
			return denied
		}
		rows, err := tx.Query("SELECT slot FROM devices ORDER BY slot")
		if err != nil {
			return err
		}
		used := map[int]bool{}
		for rows.Next() {
			var n int
			if err = rows.Scan(&n); err != nil {
				rows.Close()
				return err
			}
			used[n] = true
		}
		if err = rows.Err(); err != nil {
			return err
		}
		rows.Close()
		if len(used) >= s.limit {
			return denied
		}
		for used[slot] {
			slot++
		}
		if slot > 254 {
			return denied
		}
		_, err = tx.Exec("INSERT INTO devices(slot,name,pub) VALUES(?,?,?)", slot, name, key)
		return err
	})
	if err != nil {
		return "", err
	}
	return s.address(slot), nil
}
func (s *Inventory) revoke(id int) error {
	return s.change(func(tx *sql.Tx) error {
		r, err := tx.Exec("DELETE FROM devices WHERE id=?", id)
		if err != nil {
			return err
		}
		if n, _ := r.RowsAffected(); n == 0 {
			return denied
		}
		return nil
	})
}
