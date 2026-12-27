package service

import (
	"bytes"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"withinprogress/internal/note"
)

func TestIsolation(t *testing.T) {
	var launches int
	a := Host{Root: t.TempDir(), Open: func() error { launches++; return nil }}
	b := Host{Root: t.TempDir()}
	call := func(h Host, name string) Object {
		s := `{"jsonrpc":"2.0","id":"T","method":"tools/call","params":{"name":"` + name + `","arguments":{}}}`
		return h.Handle([]byte(s))["result"].(Object)
	}
	if call(a, "show_progress")["isError"] != true {
		t.Fatal("missing file")
	}
	if paths, _ := os.ReadDir(a.Root); len(paths) > 0 {
		t.Fatal("read created note")
	}
	for h, content := range map[*Host]string{&a: "- [x] 隔离 A\n", &b: "- [ ] 隔离 B\n- [ ] 下一项\n"} {
		if err := os.WriteFile(filepath.Join(h.Root, "PROGRESS.md"), []byte(content), 0600); err != nil {
			t.Fatal(err)
		}
	}
	for _, h := range []Host{a, b, a} {
		r := call(h, "refresh_progress")
		d := r["_meta"].(Object)["withinProgress"].(note.Data)
		if d.Project != filepath.Base(h.Root) || (h.Root == a.Root && d.Done != 1) || (h.Root == b.Root && d.Total != 2) {
			t.Fatal(d)
		}
		data, _ := json.Marshal(r["structuredContent"])
		if bytes.Contains(data, []byte("隔离")) {
			t.Fatal("task details leaked")
		}
	}
	if launches != 0 {
		t.Fatal("unexpected window")
	}
	if a.Handle([]byte(`{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"open_progress_window","arguments":{"project":".."}}}`))["error"] == nil {
		t.Fatal("accepted path")
	}
	call(a, "open_progress_window")
	if launches != 1 {
		t.Fatal(launches)
	}
	for _, osName := range []string{"linux", "windows", "darwin"} {
		if strings.Contains(PanelFor(osName), "菜单栏圆圈") != (osName == "darwin") {
			t.Fatal(osName)
		}
	}
}
func TestProtocol(t *testing.T) {
	stream := strings.NewReader("{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}\nnot json\n" + `{"jsonrpc":"2.0","id":9007199254740993,"method":"initialize","params":{}}` + "\n")
	var out bytes.Buffer
	if err := (Host{}).Serve(stream, &out); err != nil {
		t.Fatal(err)
	}
	if strings.Count(out.String(), "\n") != 2 || !strings.Contains(out.String(), "9007199254740993") || !strings.Contains(out.String(), "-32700") {
		t.Fatal(out.String())
	}
}
