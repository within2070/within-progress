package overlay

import (
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"github.com/fsnotify/fsnotify"
	"io"
	"os"
	"path/filepath"
	"strings"
	"sync/atomic"
	"withinprogress/internal/note"
)

type Session struct {
	Root, dir, token string
	Input            io.Reader
	watcher          *fsnotify.Watcher
	stopped          atomic.Bool
}

func NewSession(root, home string, input io.Reader) (*Session, error) {
	dir := filepath.Join(home, ".within-progress-ui")
	if err := os.MkdirAll(dir, 0700); err != nil {
		return nil, err
	}
	if d, e := os.Lstat(dir); e != nil || !d.IsDir() || d.Mode()&os.ModeSymlink != 0 {
		return nil, errors.New("显示设置目录不可用")
	}
	w, err := fsnotify.NewWatcher()
	if err != nil {
		return nil, err
	}
	for _, folder := range []string{root, dir} {
		if err = w.Add(folder); err != nil {
			w.Close()
			return nil, err
		}
	}
	salt := make([]byte, 16)
	if _, e := rand.Read(salt); e != nil {
		w.Close()
		return nil, e
	}
	return &Session{Root: root, dir: dir, Input: input, token: hex.EncodeToString(salt), watcher: w}, nil
}
func (s *Session) Close() { s.stopped.Store(true); _ = s.watcher.Close() }
func (s *Session) read(name string) []byte {
	path := filepath.Join(s.dir, name)
	f, e := os.Lstat(path)
	if e != nil || !f.Mode().IsRegular() || f.Size() > 4096 {
		return nil
	}
	b, _ := os.ReadFile(path)
	return b
}
func (s *Session) write(name string, b []byte) error {
	path := filepath.Join(s.dir, name)
	if fi, e := os.Lstat(path); e == nil && !fi.Mode().IsRegular() {
		return errors.New("偏好路径不是普通文件")
	}
	f, e := os.CreateTemp(s.dir, ".save-")
	if e != nil {
		return e
	}
	defer os.Remove(f.Name())
	if _, e = f.Write(b); e == nil {
		e = f.Sync()
	}
	closeErr := f.Close()
	if e != nil {
		return e
	}
	if closeErr != nil {
		return closeErr
	}
	return os.Rename(f.Name(), path)
}
func (s *Session) Model(area Rect) *Model {
	p := Default()
	if b := s.read("display.json"); len(b) > 0 {
		if json.Unmarshal(b, &p) != nil {
			p = Default()
		}
	}
	m := New(s.Root, area, p)
	m.Persist = func(p Prefs) error {
		b, e := json.Marshal(p)
		if e != nil {
			return e
		}
		return s.write("display.json", b)
	}
	s.Reload(m)
	return m
}
func (s *Session) Reload(m *Model) {
	d, e := note.Load(s.Root)
	msg := ""
	if e != nil {
		switch {
		case os.IsNotExist(e):
			msg = "尚无 PROGRESS.md"
		case errors.Is(e, note.ErrEmpty):
			msg = "请为进度便签添加复选框"
		default:
			msg = "无法读取项目便签"
		}
	}
	m.Set(d, msg)
}

// The parent closes stdin on session teardown. Only directory events cause a reread.
// A random token lets the latest explicitly requested project own the overlay.
// The token contains no project name, path or note content.
func (s *Session) Listen(refresh, quit func()) error {
	if err := s.write("active", []byte(s.token)); err != nil {
		return err
	}
	stop := func() {
		if !s.stopped.Swap(true) {
			quit()
		}
	}
	go func() {
		if s.Input != nil {
			_, _ = io.Copy(io.Discard, s.Input)
			stop()
		}
	}()
	go func() {
		for {
			select {
			case event, ok := <-s.watcher.Events:
				if !ok {
					return
				}
				if s.stopped.Load() {
					return
				}
				if event.Name == filepath.Join(s.dir, "active") {
					if v := s.read("active"); len(v) != 0 && string(v) != s.token {
						stop()
						return
					}
				} else if strings.EqualFold(filepath.Base(event.Name), "PROGRESS.md") {
					refresh()
				} else if event.Name == s.Root && event.Has(fsnotify.Remove|fsnotify.Rename) {
					stop()
					return
				}
			case _, ok := <-s.watcher.Errors:
				if !ok {
					return
				}
				if !s.stopped.Load() {
					refresh()
				}
			}
		}
	}()
	return nil
}
