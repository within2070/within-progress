// Package overlay implements the desktop panel used by the Windows and Linux
// launchers. Geometry, hit-testing and premultiplied BGRA drawing are shared.
// Only native text shaping and window operations depend on the desktop.
package overlay

import (
	"image"
	"math"
)

type Rect = image.Rectangle
type Point = image.Point

var box = image.Rect
var pt = image.Pt

func center(p Point, w, h int) Rect { return box(p.X-w/2, p.Y-h/2, p.X-w/2+w, p.Y-h/2+h) }
func clamp(v, lo, hi int) int       { return max(lo, min(hi, v)) }
func distance(a, b Point) float64   { return math.Hypot(float64(a.X-b.X), float64(a.Y-b.Y)) }
func inside(r, area Rect) Rect {
	return r.Add(pt(clamp(r.Min.X, area.Min.X, area.Max.X-r.Dx())-r.Min.X,
		clamp(r.Min.Y, area.Min.Y, area.Max.Y-r.Dy())-r.Min.Y))
}
func middle(r Rect) Point { return r.Min.Add(r.Size().Div(2)) }

type Color uint32
type Text struct {
	R          Rect
	S          string
	Size       int
	C          Color
	Bold, Left bool
}
type hit struct {
	r      Rect
	action int
	round  bool
}
type Frame struct {
	Bounds Rect
	Pix    []byte
	Labels []Text
	hits   []hit
}

func newFrame(r Rect) *Frame {
	if r.Empty() || r.Dx() > 16384 || r.Dy() > 16384 || r.Dx()*r.Dy() > 32<<20 {
		r = box(0, 0, 120, 120)
	}
	return &Frame{Bounds: r, Pix: make([]byte, 4*r.Dx()*r.Dy())}
}
func (f *Frame) target(r Rect, action int, round bool) {
	f.hits = append(f.hits, hit{r, action, round})
}
func (f *Frame) at(p Point) int {
	for i := len(f.hits) - 1; i >= 0; i-- {
		h := f.hits[i]
		if p.In(h.r) && (!h.round || distance(p, middle(h.r)) <= float64(h.r.Dx())/2+1) {
			return h.action
		}
	}
	return none
}
func (f *Frame) blend(x, y int, c Color, a float64) {
	if a <= 0 {
		return
	}
	i := ((y-f.Bounds.Min.Y)*f.Bounds.Dx() + x - f.Bounds.Min.X) * 4
	p := f.Pix[i : i+4]
	alpha := int(min(1.0, a)*255 + .5)
	for k := 0; k < 3; k++ {
		p[k] = byte((int(byte(c>>(8*k)))*alpha + int(p[k])*(255-alpha) + 127) / 255)
	}
	p[3] = byte(alpha + (int(p[3])*(255-alpha)+127)/255)
}
func (f *Frame) rounded(r Rect, radius int, c Color, a float64) {
	region := r.Intersect(f.Bounds)
	radius = min(radius, r.Dx()/2, r.Dy()/2)
	for y := region.Min.Y; y < region.Max.Y; y++ {
		dy := float64(max(0, r.Min.Y+radius-y, y-r.Max.Y+radius+1)) - .5
		for x := region.Min.X; x < region.Max.X; x++ {
			dx := float64(max(0, r.Min.X+radius-x, x-r.Max.X+radius+1)) - .5
			aa := a
			if dx > 0 && dy > 0 {
				aa *= min(1., float64(radius)+.5-math.Sqrt(dx*dx+dy*dy))
			}
			f.blend(x, y, c, aa)
		}
	}
}
func (f *Frame) shape(r Rect, radius int, c Color) { f.rounded(r, radius, c, 1) }
func (f *Frame) shade(r Rect, radius int, bg Color) {
	for n := 5; n > 0; n-- {
		f.rounded(r.Inset(-n).Add(pt(0, 2)), radius+n, 0x092F28, .021)
	}
	f.shape(r, radius, bg)
}
func (f *Frame) ring(r Rect, stroke int, p float64, c Color) {
	if p <= 0 {
		return
	}
	region := r.Intersect(f.Bounds)
	radius := float64(r.Dx()) / 2
	rad := radius - float64(stroke)/2
	theta := 2 * math.Pi * min(1., p)
	ex, ey := rad*math.Sin(theta), -rad*math.Cos(theta)
	for y := region.Min.Y; y < region.Max.Y; y++ {
		dy := float64(y-r.Min.Y) + .5 - radius
		for x := region.Min.X; x < region.Max.X; x++ {
			dx := float64(x-r.Min.X) + .5 - radius
			d := math.Abs(math.Sqrt(dx*dx+dy*dy) - rad)
			if d > float64(stroke)/2+.5 {
				continue
			}
			if p < 1 {
				t := math.Atan2(dx, -dy)
				if t < 0 {
					t += math.Pi * 2
				}
				if t > theta {
					d = min(math.Hypot(dx, dy+rad), math.Hypot(dx-ex, dy-ey))
				}
			}
			f.blend(x, y, c, float64(stroke)/2+.5-d)
		}
	}
}
func (f *Frame) text(r Rect, s string, size int, c Color, bold, left bool) {
	if r.Empty() || s == "" || !r.Overlaps(f.Bounds) {
		return
	}
	f.Labels = append(f.Labels, Text{r.Sub(f.Bounds.Min), s, size, c, bold, left})
}

type palette struct{ bg, ink, muted, accent, soft, border, row, white Color }

func colors(dark bool) palette {
	if dark {
		return palette{0x172321, 0xf1f7f5, 0xaabfb9, 0x63d7b0, 0x244e42, 0x364c46, 0x23312e, 0x0a3125}
	}
	return palette{0xffffff, 0x182723, 0x556761, 0x087E60, 0xe0f3eb, 0xd7e4df, 0xf1f5f3, 0xffffff}
}

// Orbit places consecutive items on full rings or on usable arcs at edges.
// Diameters are reduced as a group until every item has its own slot.
func Orbit(hub Rect, area Rect, n int) []Rect {
	if n <= 0 {
		return nil
	}
	c := middle(hub)
	maxRad := 0.
	for _, p := range []Point{area.Min, area.Max, pt(area.Min.X, area.Max.Y), pt(area.Max.X, area.Min.Y)} {
		maxRad = max(maxRad, distance(p, c))
	}
	for d := min(44, hub.Dx()/3); d >= 1; d -= max(1, d/8) {
		gap := max(2, d/6)
		pitch := d + gap + 1
		far := float64(hub.Dx()/2 + max(6, d/4) + d/2)
		avail := area.Inset(min(6, d/2+1))
		var slots []Rect
		for rad := far; rad < maxRad; rad += float64(pitch) {
			capacity := max(1, int(math.Pi/math.Asin(min(1., float64(pitch)/(2*rad)))))
			left := n - len(slots)
			distribute := func(count int) []Rect {
				usable := make([]Rect, 0, count)
				for j := 0; j < count; j++ {
					a := 2 * math.Pi * float64(j) / float64(count)
					q := pt(c.X+int(math.Round(rad*math.Sin(a))), c.Y-int(math.Round(rad*math.Cos(a))))
					rect := center(q, d, d)
					if rect.In(avail) {
						usable = append(usable, rect)
					}
				}
				return usable
			}
			if left <= capacity {
				if ring := distribute(left); len(ring) == left {
					return append(slots, ring...)
				}
			}
			ring := distribute(capacity)
			if len(ring) >= left {
				for i := 0; i < left; i++ {
					slots = append(slots, ring[i*len(ring)/left])
				}
				return slots
			}
			slots = append(slots, ring...)
		}
	}
	// One-pixel markers keep extremely large checklists countable on small screens.
	out := make([]Rect, 0, min(n, area.Dx()*area.Dy()))
	for y := area.Min.Y; y < area.Max.Y; y++ {
		for x := area.Min.X; x < area.Max.X; x++ {
			if pt(x, y).In(hub.Inset(-1)) {
				continue
			}
			out = append(out, box(x, y, x+1, y+1))
			if len(out) == n {
				return out
			}
		}
	}
	return out
}
