package installer

import (
	"bytes"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func fixture(t *testing.T) Location {
	t.Helper()
	return Location{Home: filepath.Join(t.TempDir(), "新账户 O'Connor & settings", ".codex")}
}
func docFile(t *testing.T, l Location, name string, value string) {
	t.Helper()
	if err := os.MkdirAll(l.Home, 0700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(l.Home, name), []byte(value), 0600); err != nil {
		t.Fatal(err)
	}
}
func TestPreserveAndRevert(t *testing.T) {
	for _, crlf := range []bool{false, true} {
		l := fixture(t)
		nl := "\n"
		if crlf {
			nl = "\r\n"
		}
		cfg := "# my config" + nl + "[mcp_servers.other]" + nl + "command = 'demo'" + nl
		rule := "# 我的设置" + nl + "keep me"
		docFile(t, l, filenames[0], cfg)
		docFile(t, l, filenames[1], rule)
		r := rec{Parts: map[string]Part{}}
		files, e := l.docs(&r, false)
		if e != nil {
			t.Fatal(e)
		}
		if e = l.transaction(files, func() error { return nil }); e != nil {
			t.Fatal(e)
		}
		for i, d := range files {
			path := filepath.Join(l.Home, d.Name)
			b, e := os.ReadFile(path)
			if e != nil || !bytes.HasPrefix(b, d.Old) || bytes.Count(b, []byte(Start)) != 1 {
				t.Fatal(i, string(b))
			}
			if e = os.WriteFile(path, append(b, []byte("# New edits"+nl)...), 0600); e != nil {
				t.Fatal(e)
			}
		}
		undo, e := l.docs(&r, true)
		if e != nil {
			t.Fatal(e)
		}
		if e = l.transaction(undo, func() error { return nil }); e != nil {
			t.Fatal(e)
		}
		for _, d := range files {
			after, _ := os.ReadFile(filepath.Join(l.Home, d.Name))
			prefix := string(d.Old)
			if !strings.HasSuffix(prefix, "\n") {
				prefix += nl
			}
			if string(after) != prefix+"# New edits"+nl {
				t.Fatal("new edits were not preserved")
			}
		}
		before, _ := filepath.Glob(filepath.Join(l.Home, "within-progress-backup-*"))
		if len(before) != 2 {
			t.Fatal("expected backups")
		}
	}
}
func TestConflicts(t *testing.T) {
	for _, s := range []string{
		"[mcp_servers.within_progress_global]\ncommand='other'",
		"[mcp_servers.'within_progress_global']\nenabled=false",
		"mcp_servers = {legacy = {command='abc'}}",
		"abc = ", "# within-progress-global:begin", "# " + Start,
	} {
		l := fixture(t)
		docFile(t, l, "config.toml", s)
		if e := l.Apply(); e == nil {
			t.Errorf("accepted %s", s)
		}
		data, _ := os.ReadFile(filepath.Join(l.Home, "config.toml"))
		refs, _ := os.ReadDir(l.Home)
		if string(data) != s || len(refs) != 1 {
			t.Fatal("wrote during conflict")
		}
	}
	l := fixture(t)
	docFile(t, l, "external", "unchanged")
	if e := os.Symlink("external", filepath.Join(l.Home, "AGENTS.md")); e != nil {
		t.Fatal(e)
	}
	if e := l.Apply(); e == nil {
		t.Fatal("followed symlink")
	}
	original, _ := os.ReadFile(filepath.Join(l.Home, "external"))
	if string(original) != "unchanged" {
		t.Fatal("external file modified")
	}
}
func TestTransactionRollback(t *testing.T) {
	l := fixture(t)
	docFile(t, l, "AGENTS.md", "original")
	r := rec{Parts: map[string]Part{}}
	files, e := l.docs(&r, false)
	if e != nil {
		t.Fatal(e)
	}
	expected := errors.New("synthetic failure")
	e = l.transaction(files, func() error { return expected })
	if !errors.Is(e, expected) {
		t.Fatal(e)
	}
	if _, e = os.Lstat(filepath.Join(l.Home, "config.toml")); !os.IsNotExist(e) {
		t.Fatal("unexpected config left")
	}
	before, e := os.ReadFile(filepath.Join(l.Home, "AGENTS.md"))
	if e != nil || string(before) != "original" {
		t.Fatal("failed to roll back existing file")
	}
	docFile(t, l, "AGENTS.md", "concurrent change")
	if e = l.transaction(files, func() error { return nil }); e == nil {
		t.Fatal("race ignored")
	}
	after, _ := os.ReadFile(filepath.Join(l.Home, "AGENTS.md"))
	if string(after) != "concurrent change" {
		t.Fatal("lost edits")
	}
	if _, e = os.Lstat(filepath.Join(l.Home, "config.toml")); !os.IsNotExist(e) {
		t.Fatal("partial config left")
	}
}
func TestNewRules(t *testing.T) {
	l := fixture(t)
	r := rec{Parts: map[string]Part{}}
	docs, e := l.docs(&r, false)
	if e != nil {
		t.Fatal(e)
	}
	for _, d := range docs {
		if !r.Parts[d.Name].New || !strings.Contains(string(d.Next), Start) {
			t.Fatal("bad receipt")
		}
	}
	if !strings.Contains(string(docs[1].Next), "--init") || !strings.Contains(string(docs[1].Next), "每完成一个小目标") {
		t.Fatal("incomplete instructions")
	}
}
