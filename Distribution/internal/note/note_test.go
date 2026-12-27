package note

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"strings"
	"sync"
	"testing"
	"time"
)

func TestExistingReader(t *testing.T) {
	root := "../../.."
	fixtures, err := filepath.Glob(root + "/Tests/Progress/fixtures/*.md")
	if err != nil || len(fixtures) != 3 {
		t.Fatal("fixtures missing")
	}
	reference := root + "/plugins/within-progress/progress.py"
	for _, f := range fixtures {
		raw, err := os.ReadFile(f)
		if err != nil {
			t.Fatal(err)
		}
		got, err := Parse(raw)
		if err != nil {
			t.Fatal(err)
		}
		b, err := exec.Command("/usr/bin/python3", "-I", "-B", "-c", `import sys,json,runpy;from pathlib import Path;print(json.dumps(runpy.run_path(sys.argv[1])['parse'](Path(sys.argv[2]).read_text(),general=True)))`, reference, f).Output()
		if err != nil {
			t.Fatal(err)
		}
		var want Data
		if err = json.Unmarshal(b, &want); err != nil || !reflect.DeepEqual(got, want) {
			t.Fatalf("parser disagreement on %s, got %d/%d, expected %d/%d", f, got.Done, got.Total, want.Done, want.Total)
		}
		t.Logf("%s identical %d/%d", filepath.Base(f), got.Done, got.Total)
	}
}
func TestFirstWork(t *testing.T) {
	dir := t.TempDir()
	p := filepath.Join(dir, "PROGRESS.md")
	if _, e := Load(dir); !os.IsNotExist(e) {
		t.Fatal(e)
	}
	var group sync.WaitGroup
	made := make(chan bool, 16)
	for i := 0; i < 16; i++ {
		group.Add(1)
		go func() {
			defer group.Done()
			created, e := Init(dir, time.Unix(0, 0))
			if e != nil {
				t.Error(e)
			}
			made <- created
		}()
	}
	group.Wait()
	close(made)
	n := 0
	for ok := range made {
		if ok {
			n++
		}
	}
	d, e := Load(dir)
	if n != 1 || e != nil || d.Total != 1 || d.Done != 0 || d.Stamp != "1970-01-01 08:00" {
		t.Fatal(n, e, d)
	}
	if err := os.WriteFile(p, []byte("- [x] 私有记录\n"), 0600); err != nil {
		t.Fatal(err)
	}
	old, _ := os.Stat(p)
	if ok, e := Init(dir, time.Now()); ok || e != nil {
		t.Fatal(ok, e)
	}
	after, _ := os.Stat(p)
	contents, _ := os.ReadFile(p)
	if !os.SameFile(old, after) || after.ModTime() != old.ModTime() || string(contents) != "- [x] 私有记录\n" {
		t.Fatal("overwritten")
	}
	linkRoot := t.TempDir()
	if e = os.Symlink(p, filepath.Join(linkRoot, "PROGRESS.md")); e != nil {
		t.Fatal(e)
	}
	if _, e = Init(linkRoot, time.Now()); e == nil {
		t.Fatal("followed link")
	}
	if _, e = Load(linkRoot); !errors.Is(e, ErrInvalid) {
		t.Fatal(e)
	}
}
func TestFormats(t *testing.T) {
	var b strings.Builder
	b.WriteString("\ufeff## 目标\n| 当前任务 | 进行中 · 核对记录。更长的说明 |\n<!--\n- [x] hidden\n-->\n~~~md\n- [x] hidden\n~~~\n")
	for i := 0; i < 100; i++ {
		if i%25 == 0 {
			fmt.Fprintln(&b, "### 同名阶段")
		}
		if i%2 == 0 {
			fmt.Fprintf(&b, "* [X] A%d [目标](local) **一**\n", i)
		} else {
			fmt.Fprintf(&b, "%d. [ ] 未完成\n", i)
		}
	}
	d, e := Parse([]byte(b.String()))
	if e != nil || d.Done != 50 || d.Total != 100 || len(d.Groups) != 4 || d.Groups[0].Items[0].Label != "目标 一" || d.Goal != "核对记录" {
		t.Fatal(e)
	}
	for _, bad := range [][]byte{nil, []byte("unstructured"), {0xff}, make([]byte, Limit+1)} {
		if _, e := Parse(bad); e == nil {
			t.Error("invalid input accepted")
		}
	}
}
