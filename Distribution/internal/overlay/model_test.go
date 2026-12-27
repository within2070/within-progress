package overlay

import (
	"fmt"
	"image"
	"io"
	"math"
	"os"
	"path/filepath"
	"sync/atomic"
	"testing"
	"time"
	"withinprogress/internal/note"
)

func book(n int) note.Data {
	d := note.Data{Total: n, Goal: "用示例验证布局。", Groups: []note.Group{{Name: "测试"}}}
	for i := 0; i < n; i++ {
		if i > 0 && i%15 == 0 {
			d.Groups = append(d.Groups, note.Group{Name: "阶段"})
		}
		g := &d.Groups[len(d.Groups)-1]
		g.Items = append(g.Items, note.Item{Label: fmt.Sprintf("任务 %d", i), Done: i%3 == 0})
		if i%3 == 0 {
			d.Done++
		}
	}
	return d
}
func TestEverySlot(t *testing.T) {
	cases, count := 0, 0
	for _, area := range []Rect{box(0, 0, 1366, 738), box(-1680, -100, 0, 900), box(0, 0, 640, 430)} {
		for _, size := range []int{96, 124, 200} {
			for _, x := range []int{area.Min.X + 8, middle(area).X, area.Max.X - 8} {
				for _, y := range []int{area.Min.Y + 8, middle(area).Y, area.Max.Y - 8} {
					hub := inside(center(pt(x, y), size, size), area.Inset(8))
					for _, n := range []int{1, 2, 6, 19, 20, 21, 35, 120, 411, 800} {
						slots := Orbit(hub, area, n)
						if len(slots) != n {
							t.Fatal("lost item", hub, area, n, len(slots))
						}
						cells := map[Point][]Point{}
						d := slots[0].Dx()
						for _, r := range slots {
							if !r.In(area) || r.Dx() != d || r.Dy() != d || distance(middle(hub), middle(r)) < float64(size+d)/2-1 {
								t.Fatal("overlap or clipped", hub, area, r)
							}
							p := middle(r)
							b := pt(int(math.Floor(float64(p.X)/float64(d))), int(math.Floor(float64(p.Y)/float64(d))))
							for i := -1; i <= 1; i++ {
								for j := -1; j <= 1; j++ {
									for _, q := range cells[b.Add(pt(i, j))] {
										if distance(p, q) < float64(d) {
											t.Fatal("overlapping slots", p, q, d)
										}
									}
								}
							}
							cells[b] = append(cells[b], p)
						}
						cases++
						count += n
					}
				}
			}
		}
	}
	t.Log("validated", cases, "layouts and", count, "secondary circles")
}
func TestInteraction(t *testing.T) {
	area := image.Rect(0, 0, 1440, 900)
	m := New("example", area, Default())
	m.Set(book(120), "")
	p := pt(m.Prefs.X, m.Prefs.Y)
	if !m.Hover(p) || len(m.orbit) != 120 || !m.Expanded || !m.Frame.Bounds.In(area) {
		t.Fatal("hover")
	}
	for i, q := range m.orbit {
		if m.Frame.at(middle(q)) != i {
			t.Fatal("wrong target", i)
		}
	}
	q := middle(m.orbit[87])
	m.Hover(q)
	m.Down(q)
	m.Up(q)
	if m.page != details || m.selected != 87 || m.top > 87 || m.top+m.visible() <= 87 {
		t.Fatal("selection")
	}
	m.Back()
	m.Down(p)
	m.Hover(pt(-100, -80))
	m.Up(pt(0, 0))
	if !m.Frame.Bounds.In(area) || m.Prefs.Hub != 124 {
		t.Fatal("edge drag")
	}
	m.Settings()
	m.do(greater)
	m.do(locked)
	m.do(save)
	if !m.Prefs.Locked || m.Prefs.Hub != 128 {
		t.Fatal("settings")
	}
	before := m.Prefs
	m.Down(pt(m.Prefs.X, m.Prefs.Y))
	m.Hover(p)
	m.Up(p)
	if m.Prefs != before {
		t.Fatal("locked drag")
	}
	m.Settings()
	m.do(greater)
	m.do(back)
	if m.Prefs != before {
		t.Fatal("cancel")
	}
	m.Settings()
	m.do(strip)
	m.do(save)
	m.Set(book(3000), "")
	w, h := m.compactSize()
	if w < area.Dx() || h != m.Prefs.Height || m.count() != 200 {
		t.Fatal("strip")
	}
	m.Settings()
	m.do(goal)
	m.do(save)
	if w, _ := m.compactSize(); w != Default().Length {
		t.Fatal(w)
	}
	m.Settings()
	m.do(reset)
	m.do(save)
	if m.Prefs.Style != 0 || m.Prefs.Dark {
		t.Fatal("defaults")
	}
}
func TestFileAndLifetime(t *testing.T) {
	shared := t.TempDir()
	root := t.TempDir()
	input, writer := io.Pipe()
	a, e := NewSession(root, shared, input)
	if e != nil {
		t.Fatal(e)
	}
	defer a.Close()
	var refresh atomic.Int32
	quit := make(chan bool, 2)
	if e = a.Listen(func() { refresh.Add(1) }, func() { quit <- true }); e != nil {
		t.Fatal(e)
	}
	if e = os.WriteFile(filepath.Join(root, "PROGRESS.md"), []byte("- [ ] example\n"), 0600); e != nil {
		t.Fatal(e)
	}
	end := time.Now().Add(3 * time.Second)
	for refresh.Load() == 0 && time.Now().Before(end) {
		time.Sleep(10 * time.Millisecond)
	}
	if refresh.Load() == 0 {
		t.Fatal("no refresh")
	}
	b, e := NewSession(t.TempDir(), shared, nil)
	if e != nil {
		t.Fatal(e)
	}
	defer b.Close()
	if e = b.Listen(func() {}, func() {}); e != nil {
		t.Fatal(e)
	}
	select {
	case <-quit:
	case <-time.After(4 * time.Second):
		t.Fatal("previous overlay survived project switch")
	}
	writer.Close()
	input2, writer2 := io.Pipe()
	c, e := NewSession(t.TempDir(), shared, input2)
	if e != nil {
		t.Fatal(e)
	}
	defer c.Close()
	if e = c.Listen(func() {}, func() { quit <- true }); e != nil {
		t.Fatal(e)
	}
	writer2.Close()
	select {
	case <-quit:
	case <-time.After(4 * time.Second):
		t.Fatal("overlay survived session termination")
	}
}
