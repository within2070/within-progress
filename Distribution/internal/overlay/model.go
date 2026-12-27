package overlay

import (
	"fmt"
	"image"
	"math"
	"path/filepath"
	"strings"
	"withinprogress/internal/note"
)

const (
	none = -1 - iota
	move
	closeView
	settings
	back
	previous
	next
	circle
	strip
	goal
	smaller
	greater
	thinner
	taller
	shrink
	grow
	locked
	theme
	save
	reset
)
const (
	compact = iota
	details
	options
)

type Prefs struct {
	Style                         int
	Hub, Diameter, Height, Length int
	Locked, Dark                  bool
	X, Y                          int
	Positioned                    bool
}

func Default() Prefs { return Prefs{Hub: 124, Diameter: 20, Height: 46, Length: 468} }
func (p *Prefs) validate() {
	p.Style = clamp(p.Style, 0, 2)
	p.Hub = clamp(p.Hub, 96, 200)
	p.Length = clamp(p.Length, 280, 1920)
	p.Diameter = clamp(p.Diameter, 10, 48)
	p.Height = clamp(p.Height, max(32, p.Diameter+8), 120)
}

type Model struct {
	Area                                Rect
	Name                                string
	Note                                note.Data
	Items                               []note.Item
	Problem                             string
	Prefs, edit                         Prefs
	Persist                             func(Prefs) error
	page, top, selected, hover, pressed int
	Expanded, dragged, Quit             bool
	pointer, origin                     Point
	Frame                               *Frame
	changed                             string
	orbit                               []Rect
	orbitHub, orbitArea                 Rect
}

func New(root string, area Rect, p Prefs) *Model {
	p.validate()
	m := &Model{Area: area, Name: filepath.Base(root), Prefs: p, hover: none, pressed: none, selected: none}
	if !p.Positioned {
		m.Prefs.X = area.Max.X - p.Hub/2 - 34
		m.Prefs.Y = area.Min.Y + p.Hub/2 + 30
	}
	m.normalize()
	return m
}
func (m *Model) Set(n note.Data, problem string) {
	m.Note, m.Problem = n, problem
	m.Items = nil
	for _, g := range n.Groups {
		m.Items = append(m.Items, g.Items...)
	}
	m.orbit = nil
	if m.hover >= len(m.Items) {
		m.hover = none
	}
	if m.selected >= len(m.Items) {
		m.selected = none
	}
	m.normalize()
	m.Draw()
}
func (m *Model) count() int {
	if m.Note.Total > 20 {
		return len(m.Note.Groups)
	}
	return len(m.Items)
}
func (m *Model) compactSize() (int, int) {
	p := m.Prefs
	switch p.Style {
	case 1:
		return max(172, 121+m.count()*(p.Diameter+6)), p.Height
	case 2:
		return min(p.Length, m.Area.Dx()-16), p.Height
	}
	d := min(p.Hub, m.Area.Dx()-16, m.Area.Dy()-16)
	return d, d
}
func (m *Model) normalize() {
	w, h := m.compactSize()
	a := m.Area.Inset(8)
	c := center(pt(m.Prefs.X, m.Prefs.Y), w, h)
	if w > a.Dx() {
		m.Prefs.X = clamp(m.Prefs.X, a.Max.X-w/2, a.Min.X+w/2)
		m.Prefs.Y = clamp(m.Prefs.Y, a.Min.Y+h/2, a.Max.Y-(h+1)/2)
	} else {
		q := middle(inside(c, a))
		m.Prefs.X, m.Prefs.Y = q.X, q.Y
	}
	m.top = clamp(m.top, 0, max(0, len(m.Items)-m.visible()))
}
func (m *Model) visible() int {
	return clamp((m.Area.Dy()-150)/36, 1, clamp(len(m.Items), 1, 9))
}
func pct(done, total int) string {
	if total <= 0 {
		return "—"
	}
	v := float64(done) * 100 / float64(total)
	if done > 0 && v < .1 {
		return "<0.1%"
	}
	if done < total && v > 99.9 {
		return ">99.9%"
	}
	return strings.TrimSuffix(fmt.Sprintf("%.1f", v), ".0") + "%"
}
func (m *Model) Draw() {
	p := m.Prefs
	if m.page == options {
		p = m.edit
	}
	theme := colors(p.Dark)
	if m.page != compact {
		m.drawPanel(theme)
		return
	}
	w, h := m.compactSize()
	hub := center(pt(p.X, p.Y), w, h)
	var satellites []Rect
	area := hub
	if m.Expanded && p.Style == 0 && m.pressed != move {
		if m.orbit == nil || m.orbitArea != m.Area || m.orbitHub != hub {
			m.orbit = Orbit(hub, m.Area, len(m.Items))
			m.orbitArea, m.orbitHub = m.Area, hub
		}
		satellites = m.orbit
		for _, r := range satellites {
			area = area.Union(r)
		}
	}
	m.Frame = newFrame(area.Inset(-7).Intersect(m.Area))
	f, t := m.Frame, theme
	f.target(hub, move, p.Style == 0)
	ratio := float64(m.Note.Done) / float64(max(1, m.Note.Total))
	if p.Style == 0 {
		for i, r := range satellites {
			d := r.Dx()
			entry := m.Items[i]
			f.target(r, i, true)
			bg, ink, edge := t.bg, t.ink, t.border
			if entry.Done {
				bg, ink, edge = t.accent, t.white, t.accent
			}
			if m.hover == i {
				f.shape(r.Inset(-2), d/2+2, t.accent)
				if !entry.Done {
					bg = t.soft
				}
			}
			if d < 8 {
				f.shape(r, max(1, d/2), edge)
				continue
			}
			f.shape(r, d/2, edge)
			f.shape(r.Inset(1), max(1, d/2-1), bg)
			if d >= 17 {
				f.text(r, fmt.Sprint(i+1), clamp(d*34/100, 9, 14), ink, true, false)
			}
		}
		f.shade(hub, w/2, t.bg)
		f.ring(hub.Inset(3), max(4, w/20), 1, t.border)
		f.ring(hub.Inset(3), max(4, w/20), ratio, t.accent)
		a := hub.Inset(w / 8)
		y := middle(hub).Y
		label := func(s string, at, size int, c Color, b bool) {
			f.text(center(pt(middle(hub).X, at), a.Dx(), size+7), s, size, c, b, false)
		}
		label(m.Name, y-w*19/100, clamp(w/10, 10, 16), t.ink, true)
		if m.hover >= 0 && m.hover < len(m.Items) {
			item := m.Items[m.hover]
			v := "待验收"
			if item.Done {
				v = "已完成"
			}
			label(item.Label, y, clamp(w/9, 11, 17), t.ink, true)
			label(fmt.Sprintf("%d · %s", m.hover+1, v), y+w*18/100, clamp(w/11, 10, 15), t.accent, true)
		} else {
			label(pct(m.Note.Done, m.Note.Total), y, clamp(w*18/100, 16, 32), t.accent, true)
			count := fmt.Sprintf("%d / %d", m.Note.Done, m.Note.Total)
			if m.Problem != "" {
				count = "便签待检查"
			}
			label(count, y+w*18/100, clamp(w/11, 10, 15), t.muted, false)
		}
	} else {
		f.shade(hub, min(20, h/2), t.bg)
		x, y := hub.Min.X, middle(hub).Y
		f.text(center(pt(x+34, y), 62, h), pct(m.Note.Done, m.Note.Total), 14, t.accent, true, false)
		if p.Style == 2 || m.Problem != "" {
			s := m.Note.Goal
			if m.Problem != "" {
				s = m.Problem
			}
			f.text(box(x+70, hub.Min.Y, hub.Max.X-42, hub.Max.Y), s, 14, t.ink, true, true)
		} else {
			offset := 0
			for i := 0; i < m.count(); i++ {
				r := center(pt(x+73+i*(p.Diameter+6)+p.Diameter/2, y), p.Diameter, p.Diameter)
				v := 0.
				action := offset
				if m.Note.Total > 20 {
					entries := m.Note.Groups[i].Items
					for _, e := range entries {
						if e.Done {
							v++
						}
					}
					v /= float64(len(entries))
					offset += len(entries)
				} else {
					if m.Items[i].Done {
						v = 1
					}
					offset++
				}
				f.target(r, action, true)
				if !r.Overlaps(f.Bounds) {
					continue
				}
				f.ring(r, max(2, p.Diameter/7), 1, t.border)
				if v == 1 {
					f.shape(r, p.Diameter/2, t.accent)
					if p.Diameter >= 14 {
						f.text(r, "✓", min(16, p.Diameter-2), t.white, true, false)
					}
				} else {
					f.ring(r, max(2, p.Diameter/7), v, t.accent)
				}
			}
		}
		more := box(hub.Max.X-40, hub.Min.Y, hub.Max.X-3, hub.Max.Y)
		f.target(more, settings, false)
		f.text(more, "•••", 13, t.muted, true, false)
	}
}
func (m *Model) drawPanel(t palette) {
	count := m.visible()
	h := 128 + 36*count
	bottom := 236
	if m.page == options {
		if m.edit.Style == 0 {
			bottom = 195
		}
		h = bottom + 142
	}
	w := min(390, m.Area.Dx()-20)
	area := inside(center(pt(m.Prefs.X, m.Prefs.Y), w, min(m.Area.Dy()-20, h)), m.Area.Inset(10))
	f := newFrame(area.Inset(-7))
	m.Frame = f
	f.shade(area, 17, t.bg)
	x, y := area.Min.X, area.Min.Y
	w = area.Dx()
	button := func(r Rect, id int, s string, active bool) {
		bg, ink := t.row, t.ink
		if active {
			bg, ink = t.accent, t.white
		}
		if m.hover == id && !active {
			bg = t.soft
			ink = t.accent
		}
		f.shape(r, 8, bg)
		f.target(r, id, false)
		f.text(r, s, 13, ink, true, false)
	}
	if m.page == details {
		f.text(box(x+18, y+9, x+w-100, y+36), m.Name, 17, t.ink, true, true)
		f.text(box(x+w-96, y+9, x+w-14, y+36), pct(m.Note.Done, m.Note.Total), 15, t.accent, true, false)
		f.text(box(x+18, y+36, x+w-17, y+62), m.Note.Goal, 13, t.muted, false, true)
		if m.Problem != "" {
			f.text(area.Inset(18), m.Problem, 14, t.muted, false, false)
		}
		for i := m.top; i < min(len(m.Items), m.top+count); i++ {
			entry := m.Items[i]
			yy := y + 69 + 36*(i-m.top)
			r := box(x+11, yy, x+w-11, yy+34)
			if i == m.selected || i == m.hover {
				f.shape(r, 7, t.soft)
			}
			dots := center(pt(x+30, yy+17), 16, 16)
			if entry.Done {
				f.shape(dots, 8, t.accent)
				f.text(dots, "✓", 11, t.white, true, false)
			} else {
				f.ring(dots, 2, 1, t.border)
			}
			f.target(r, i, false)
			n := entry.ID
			if n == "" {
				n = fmt.Sprint(i + 1)
			}
			f.text(box(x+47, yy, x+w-22, yy+34), n+"  "+entry.Label, 13, t.ink, i == m.selected, true)
		}
		foot := area.Max.Y - 46
		button(box(x+14, foot, x+53, foot+32), previous, "↑", false)
		button(box(x+59, foot, x+98, foot+32), next, "↓", false)
		f.text(box(x+99, foot, x+w-155, foot+32), fmt.Sprintf("%d / %d", m.Note.Done, m.Note.Total), 12, t.muted, false, false)
		button(box(x+w-151, foot, x+w-85, foot+32), settings, "设置", false)
		button(box(x+w-79, foot, x+w-14, foot+32), back, "收起", true)
		return
	}
	f.text(box(x+18, y+9, x+w-95, y+46), "悬浮窗设置", 18, t.ink, true, true)
	button(box(x+w-89, y+13, x+w-14, y+42), closeView, "关闭浮窗", false)
	third := (w - 40) / 3
	for i, s := range []string{"圆形进度", "长条进度", "当前目标"} {
		left := x + 14 + i*(third+6)
		button(box(left, y+57, left+third, y+91), circle-i, s, m.edit.Style == i)
	}
	row := func(dy int, s string, n, a, b int) {
		yy := y + dy
		f.text(box(x+18, yy, x+w-160, yy+31), s, 14, t.ink, false, true)
		button(box(x+w-156, yy, x+w-120, yy+31), a, "−", false)
		f.text(box(x+w-119, yy, x+w-53, yy+31), fmt.Sprint(n), 14, t.ink, true, false)
		button(box(x+w-51, yy, x+w-15, yy+31), b, "+", false)
	}
	if m.edit.Style == 0 {
		row(110, "主圈直径", m.edit.Hub, smaller, greater)
		f.text(box(x+18, y+149, x+w-10, y+180), "悬停展开小目标，点击可定位到清单。", 13, t.muted, false, true)
	} else {
		row(110, "长条高度", m.edit.Height, thinner, taller)
		row(151, "圆圈直径", m.edit.Diameter, shrink, grow)
		if m.edit.Style == 2 {
			row(192, "目标文字条长度", m.edit.Length, smaller, greater)
		} else {
			f.text(box(x+18, y+192, x+w-12, y+220), "长度按圆圈数量自动调整，拖动可平移。", 13, t.muted, false, true)
		}
	}
	button(box(x+15, y+bottom, x+w/2-4, y+bottom+34), locked, "锁定位置", m.edit.Locked)
	button(box(x+w/2+4, y+bottom, x+w-15, y+bottom+34), theme, "深色外观", m.edit.Dark)
	help := m.changed
	if help == "" {
		help = "仅应用于本机。关闭项目会话后随之退出。"
	}
	f.text(box(x+17, y+bottom+40, x+w-12, y+bottom+72), help, 12, t.muted, false, true)
	foot := area.Max.Y - 50
	button(box(x+15, foot, x+103, foot+34), reset, "恢复默认", false)
	button(box(x+w-175, foot, x+w-100, foot+34), back, "取消", false)
	button(box(x+w-93, foot, x+w-15, foot+34), save, "保存", true)
}
func (m *Model) Hover(pos Point) bool {
	if m.Frame == nil {
		return false
	}
	if m.pressed != none {
		delta := pos.Sub(m.pointer)
		if m.page != compact || m.Prefs.Locked || (!m.dragged && math.Abs(float64(delta.X))+math.Abs(float64(delta.Y)) < 5) {
			return false
		}
		m.dragged = true
		m.Prefs.X, m.Prefs.Y = m.origin.X+delta.X, m.origin.Y+delta.Y
		m.Expanded = false
		m.hover = none
		m.normalize()
		m.Draw()
		return true
	}
	cur := m.Frame.at(pos)
	start := !m.Expanded && m.page == compact && m.Prefs.Style == 0 && cur == move
	if !start && cur == m.hover {
		return false
	}
	if start {
		m.Expanded = true
	}
	m.hover = cur
	m.Draw()
	return true
}
func (m *Model) Leave() bool {
	if m.pressed != none || (!m.Expanded && m.hover == none) {
		return false
	}
	m.hover = none
	m.Expanded = false
	m.Draw()
	return true
}
func (m *Model) Down(pos Point) {
	m.pressed = m.Frame.at(pos)
	m.dragged = false
	m.pointer = pos
	m.origin = pt(m.Prefs.X, m.Prefs.Y)
}
func (m *Model) Up(pos Point) {
	action := m.pressed
	m.pressed = none
	if m.dragged {
		m.dragged = false
		m.Prefs.Positioned = true
		if m.Persist != nil {
			_ = m.Persist(m.Prefs)
		}
		m.Draw()
	} else if action != none && m.Frame.at(pos) == action {
		m.do(action)
	}
}
func (m *Model) Settings() {
	if m.page == options {
		m.do(back)
	} else {
		m.do(settings)
	}
}
func (m *Model) Back() {
	if m.page == compact {
		m.Leave()
	} else {
		m.do(back)
	}
}
func (m *Model) Scroll(n int) {
	if m.page == details {
		m.top += n
		m.normalize()
		m.Draw()
	}
}
func (m *Model) do(a int) {
	m.Expanded = false
	m.pressed = none
	m.hover = none
	switch a {
	case closeView:
		m.Quit = true
	case move:
		m.page = details
		m.top = 0
		m.selected = none
	case previous:
		m.top -= m.visible()
	case next:
		m.top += m.visible()
	case settings:
		m.page = options
		m.edit = m.Prefs
		m.changed = ""
	case back:
		m.page = compact
	case circle, strip, goal:
		m.edit.Style = circle - a
	case smaller, greater:
		inc := 1
		if a == smaller {
			inc = -1
		}
		if m.edit.Style == 0 {
			m.edit.Hub += inc * 4
		} else {
			m.edit.Length += inc * 16
		}
	case thinner:
		m.edit.Height -= 2
	case taller:
		m.edit.Height += 2
	case shrink:
		m.edit.Diameter -= 2
	case grow:
		m.edit.Diameter += 2
	case locked:
		m.edit.Locked = !m.edit.Locked
	case theme:
		m.edit.Dark = !m.edit.Dark
	case reset:
		m.edit = Default()
		m.edit.X = m.Prefs.X
		m.edit.Y = m.Prefs.Y
		m.edit.Positioned = m.Prefs.Positioned
	case save:
		m.edit.validate()
		saved := m.Prefs
		m.Prefs = m.edit
		m.normalize()
		if m.Persist != nil && m.Persist(m.Prefs) != nil {
			m.changed = "偏好未能保存。请检查用户目录写入权限。"
			m.Prefs = saved
		} else {
			m.page = compact
		}
	default:
		if a < 0 || a >= len(m.Items) {
			return
		}
		if m.page == compact {
			m.page = details
			m.selected = a
			m.top = a - m.visible()/2
		} else {
			m.selected = a
		}
	}
	m.edit.validate()
	m.normalize()
	m.Draw()
}

// SetArea reflows around the same physical hub when the usable monitor changes.
func (m *Model) SetArea(area image.Rectangle) {
	if area.Dx() < 240 || area.Dy() < 260 || area == m.Area {
		return
	}
	m.Area = area
	m.normalize()
	m.Draw()
}
