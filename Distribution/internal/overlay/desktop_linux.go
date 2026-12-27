//go:build linux

package overlay

import (
	"errors"
	"fmt"
	"os"
	"os/exec"
	"runtime"
	"strings"
	"sync"
	"sync/atomic"
	"time"
	"unsafe"

	"github.com/ebitengine/purego"
)

type gRect struct{ X, Y, W, H int32 }

var gtk struct {
	position                                func(uintptr, int32)
	markup                                  func(uintptr, string)
	style                                   func(uintptr) uintptr
	class                                   func(uintptr, string)
	focus                                   func(uintptr)
	initCheck                               func(uintptr, uintptr) int32
	newDialog                               func() uintptr
	content                                 func(uintptr) uintptr
	button                                  func(uintptr, string, int32) uintptr
	response                                func(uintptr, int32)
	runDialog                               func(uintptr) int32
	label                                   func(string) uintptr
	wrap                                    func(uintptr, int32)
	align                                   func(uintptr, float32)
	labelMax                                func(uintptr, int32)
	pack                                    func(uintptr, uintptr, int32, int32, uint32)
	border                                  func(uintptr, uint32)
	destroy, showAll                        func(uintptr)
	window                                  func(int32) uintptr
	title                                   func(uintptr, string)
	resize, move, request                   func(uintptr, int32, int32)
	fixed, decorate, above, skip, paintable func(uintptr, int32)
	visual                                  func(uintptr, uintptr)
	screen, rgba                            func(uintptr) uintptr
	display                                 func() uintptr
	primary                                 func(uintptr) uintptr
	monitor                                 func(uintptr, int32, int32) uintptr
	work                                    func(uintptr, *gRect)
	addEvents                               func(uintptr, int32)
	connect                                 func(uintptr, string, uintptr, uintptr, uintptr, int32) uint64
	coord                                   func(uintptr, *float64, *float64) int32
	local                                   func(uintptr, *float64, *float64) int32
	eventButton                             func(uintptr, *uint32) int32
	eventTime                               func(uintptr) uint32
	beginMove                               func(uintptr, int32, int32, int32, uint32)
	eventKey                                func(uintptr, *uint32) int32
	eventScroll                             func(uintptr, *int32) int32
	queue                                   func(uintptr)
	quit, main                              func()
	idle                                    func(uintptr, uintptr) uint32
	image                                   func(unsafe.Pointer, int32, int32, int32, int32) uintptr
	source                                  func(uintptr, uintptr, float64, float64)
	operator                                func(uintptr, int32)
	paint, surfaceDestroy                   func(uintptr)
	rgb                                     func(uintptr, float64, float64, float64)
	translate                               func(uintptr, float64, float64)
	layout                                  func(uintptr) uintptr
	render                                  func(uintptr, uintptr)
	text                                    func(uintptr, string, int32)
	width, ellipsis, single                 func(uintptr, int32)
	getSize                                 func(uintptr, *int32, *int32)
	newDesc                                 func() uintptr
	freeDesc, unref                         func(uintptr)
	family                                  func(uintptr, string)
	weight                                  func(uintptr, int32)
	size                                    func(uintptr, float64)
	setFont                                 func(uintptr, uintptr)
	getWin                                  func(uintptr) uintptr
	shape                                   func(uintptr, uintptr, int32, int32)
	shapeFor                                func(uintptr) uintptr
	freeRegion                              func(uintptr)
	composited                              func(uintptr) int32
}

var availability error
var initialize sync.Once

func loadGTK() error {
	initialize.Do(func() {
		defer func() {
			if v := recover(); v != nil {
				availability = fmt.Errorf("读取 GTK 3 组件失败 %v", v)
			}
		}()
		if os.Getenv("DISPLAY") != "" && os.Getenv("WAYLAND_DISPLAY") != "" && os.Getenv("GDK_BACKEND") == "" {
			_ = os.Setenv("GDK_BACKEND", "x11,wayland")
		}
		handle, e := purego.Dlopen("libgtk-3.so.0", purego.RTLD_NOW|purego.RTLD_LOCAL)
		if e != nil {
			availability = errors.New("使用桌面界面需要 GTK 3，可按说明在终端运行 --install")
			return
		}
		for k, f := range map[string]any{
			"gtk_window_set_position": &gtk.position, "gtk_label_set_markup": &gtk.markup,
			"gtk_widget_get_style_context": &gtk.style, "gtk_style_context_add_class": &gtk.class,
			"gtk_widget_grab_focus": &gtk.focus,
			"gtk_init_check":        &gtk.initCheck, "gtk_dialog_new": &gtk.newDialog, "gtk_dialog_get_content_area": &gtk.content,
			"gtk_dialog_add_button": &gtk.button, "gtk_dialog_set_default_response": &gtk.response,
			"gtk_dialog_run": &gtk.runDialog, "gtk_label_new": &gtk.label, "gtk_label_set_line_wrap": &gtk.wrap,
			"gtk_label_set_xalign": &gtk.align, "gtk_label_set_max_width_chars": &gtk.labelMax,
			"gtk_box_pack_start": &gtk.pack, "gtk_container_set_border_width": &gtk.border,
			"gtk_widget_destroy": &gtk.destroy, "gtk_widget_show_all": &gtk.showAll,
			"gtk_window_new": &gtk.window, "gtk_window_set_title": &gtk.title, "gtk_window_resize": &gtk.resize,
			"gtk_window_move": &gtk.move, "gtk_widget_set_size_request": &gtk.request,
			"gtk_window_set_resizable": &gtk.fixed, "gtk_window_set_decorated": &gtk.decorate,
			"gtk_window_set_keep_above": &gtk.above, "gtk_window_set_skip_taskbar_hint": &gtk.skip,
			"gtk_widget_set_app_paintable": &gtk.paintable, "gtk_widget_set_visual": &gtk.visual,
			"gtk_widget_get_screen": &gtk.screen, "gdk_screen_get_rgba_visual": &gtk.rgba,
			"gdk_display_get_default": &gtk.display, "gdk_display_get_primary_monitor": &gtk.primary,
			"gdk_display_get_monitor_at_point": &gtk.monitor, "gdk_monitor_get_workarea": &gtk.work,
			"gtk_widget_add_events": &gtk.addEvents, "g_signal_connect_data": &gtk.connect,
			"gdk_event_get_root_coords": &gtk.coord, "gdk_event_get_coords": &gtk.local,
			"gdk_event_get_button": &gtk.eventButton, "gdk_event_get_time": &gtk.eventTime,
			"gtk_window_begin_move_drag": &gtk.beginMove, "gdk_event_get_keyval": &gtk.eventKey,
			"gdk_event_get_scroll_direction": &gtk.eventScroll, "gtk_widget_queue_draw": &gtk.queue,
			"gtk_main_quit": &gtk.quit, "gtk_main": &gtk.main, "g_idle_add": &gtk.idle,
			"cairo_image_surface_create_for_data": &gtk.image, "cairo_set_source_surface": &gtk.source,
			"cairo_set_operator": &gtk.operator, "cairo_paint": &gtk.paint, "cairo_surface_destroy": &gtk.surfaceDestroy,
			"cairo_set_source_rgb": &gtk.rgb, "cairo_move_to": &gtk.translate,
			"pango_cairo_create_layout": &gtk.layout, "pango_cairo_show_layout": &gtk.render,
			"pango_layout_set_text": &gtk.text, "pango_layout_set_width": &gtk.width,
			"pango_layout_set_ellipsize": &gtk.ellipsis, "pango_layout_set_single_paragraph_mode": &gtk.single,
			"pango_layout_get_pixel_size": &gtk.getSize, "pango_font_description_new": &gtk.newDesc,
			"pango_font_description_free": &gtk.freeDesc, "g_object_unref": &gtk.unref,
			"pango_font_description_set_family": &gtk.family, "pango_font_description_set_weight": &gtk.weight,
			"pango_font_description_set_absolute_size": &gtk.size, "pango_layout_set_font_description": &gtk.setFont,
			"gtk_widget_get_window": &gtk.getWin, "gdk_window_shape_combine_region": &gtk.shape,
			"gdk_cairo_region_create_from_surface": &gtk.shapeFor, "cairo_region_destroy": &gtk.freeRegion,
			"gdk_screen_is_composited": &gtk.composited,
		} {
			purego.RegisterLibFunc(f, handle, k)
		}
		if gtk.initCheck(0, 0) == 0 {
			availability = errors.New("未连接图形桌面，可通过 --install 安装 Codex 进度服务")
		}
	})
	return availability
}
func Dialog(title, message, yes, no string) (bool, error) {
	if e := loadGTK(); e != nil {
		// KDE desktops may have native dialogs without GTK. The Codex service
		// remains usable there even if a floating window cannot be opened.
		if _, err := os.Stat("/usr/bin/kdialog"); err == nil {
			args := []string{"--title", title}
			if no != "" {
				args = append(args, "--yes-label", yes, "--no-label", no, "--yesno", message)
			} else {
				args = append(args, "--msgbox", message)
			}
			err = exec.Command("/usr/bin/kdialog", args...).Run()
			if _, ok := err.(*exec.ExitError); ok {
				return false, nil
			}
			return err == nil, err
		}
		return false, e
	}
	d := gtk.newDialog()
	defer gtk.destroy(d)
	gtk.title(d, "Within Progress · "+title)
	gtk.position(d, 1)
	gtk.fixed(d, 0)
	body := gtk.content(d)
	gtk.border(body, 20)
	header := gtk.label("")
	gtk.markup(header, "<span size='large' weight='bold'>"+title+"</span>")
	gtk.align(header, 0)
	gtk.pack(body, header, 0, 0, 5)
	label := gtk.label(message)
	gtk.wrap(label, 1)
	gtk.labelMax(label, 54)
	gtk.align(label, 0)
	gtk.request(label, 420, -1)
	gtk.pack(body, label, 1, 1, 8)
	if no != "" {
		gtk.button(d, no, -6)
	}
	action := gtk.button(d, yes, -5)
	if strings.HasPrefix(yes, "卸载") {
		gtk.response(d, -6)
	} else {
		gtk.class(gtk.style(action), "suggested-action")
		gtk.response(d, -5)
		gtk.focus(action)
	}
	gtk.showAll(d)
	return gtk.runDialog(d) == -5, nil
}
func workArea(p Point) Rect {
	display := gtk.display()
	mon := gtk.monitor(display, int32(p.X), int32(p.Y))
	if mon == 0 {
		mon = gtk.primary(display)
	}
	if mon == 0 {
		return box(0, 0, 1280, 720)
	}
	var g gRect
	gtk.work(mon, &g)
	if g.W <= 0 || g.H <= 0 {
		return box(0, 0, 1280, 720)
	}
	return box(int(g.X), int(g.Y), int(g.X+g.W), int(g.Y+g.H))
}
func (f *Frame) drawGTK(cr, window uintptr, composited bool) {
	r := f.Bounds
	var pin runtime.Pinner
	pin.Pin(&f.Pix[0])
	defer pin.Unpin()
	surf := gtk.image(unsafe.Pointer(&f.Pix[0]), 0, int32(r.Dx()), int32(r.Dy()), int32(r.Dx()*4))
	if !composited {
		region := gtk.shapeFor(surf)
		gtk.shape(gtk.getWin(window), region, 0, 0)
		gtk.freeRegion(region)
	}
	gtk.operator(cr, 1)
	gtk.source(cr, surf, 0, 0)
	gtk.paint(cr)
	gtk.rgb(cr, 0, 0, 0)
	gtk.surfaceDestroy(surf)
	gtk.operator(cr, 2)
	layout := gtk.layout(cr)
	defer gtk.unref(layout)
	font := gtk.newDesc()
	defer gtk.freeDesc(font)
	gtk.family(font, "sans-serif")
	gtk.ellipsis(layout, 3)
	gtk.single(layout, 1)
	for _, l := range f.Labels {
		weight := int32(400)
		if l.Bold {
			weight = 600
		}
		gtk.weight(font, weight)
		gtk.size(font, float64(l.Size)*1024)
		gtk.setFont(layout, font)
		gtk.width(layout, int32(l.R.Dx()*1024))
		gtk.text(layout, strings.ReplaceAll(l.S, "\x00", ""), -1)
		var w, h int32
		gtk.getSize(layout, &w, &h)
		origin := l.R.Min
		if !l.Left {
			origin.X += (l.R.Dx() - int(w)) / 2
		}
		origin.Y += (l.R.Dy() - int(h)) / 2
		gtk.rgb(cr, float64(byte(l.C>>16))/255, float64(byte(l.C>>8))/255, float64(byte(l.C))/255)
		gtk.translate(cr, float64(origin.X), float64(origin.Y))
		gtk.render(cr, layout)
	}
}
func Display(s *Session, ready func()) error {
	if err := loadGTK(); err != nil {
		return err
	}
	window := gtk.window(0)
	defer gtk.destroy(window)
	gtk.title(window, "Within Progress")
	gtk.decorate(window, 0)
	gtk.skip(window, 1)
	gtk.above(window, 1)
	gtk.fixed(window, 0)
	gtk.paintable(window, 1)
	screen := gtk.screen(window)
	if visual := gtk.rgba(screen); visual != 0 {
		gtk.visual(window, visual)
	}
	composited := gtk.composited(screen) != 0
	wayland := os.Getenv("DISPLAY") == "" || os.Getenv("GDK_BACKEND") == "wayland"
	// Pointer, press, release, enter/leave, keyboard and scroll.
	gtk.addEvents(window, 4|256|512|1024|2048|4096|8192|2097152)
	m := s.Model(workArea(Point{}))
	last := Rect{}
	redraw := func() {
		if m.Quit {
			gtk.quit()
			return
		}
		bounds := m.Frame.Bounds
		if bounds != last {
			width, height := int32(bounds.Dx()), int32(bounds.Dy())
			gtk.request(window, width, height)
			gtk.resize(window, width, height)
			if !wayland {
				gtk.move(window, int32(bounds.Min.X), int32(bounds.Min.Y))
			}
			last = bounds
		}
		gtk.queue(window)
	}
	pos := func(event uintptr) Point {
		var x, y float64
		if wayland {
			gtk.local(event, &x, &y)
			return m.Frame.Bounds.Min.Add(pt(int(x), int(y)))
		}
		gtk.coord(event, &x, &y)
		return pt(int(x), int(y))
	}
	bind := func(name string, handler func(uintptr, uintptr, uintptr) int32) {
		gtk.connect(window, name, purego.NewCallback(handler), 0, 0, 0)
	}
	var pending atomic.Bool
	refresh := purego.NewCallback(func(_ uintptr) int32 { pending.Store(false); s.Reload(m); redraw(); return 0 })
	quit := purego.NewCallback(func(_ uintptr) int32 { gtk.quit(); return 0 })
	if err := s.Listen(func() {
		if !pending.Swap(true) {
			gtk.idle(refresh, 0)
		}
	}, func() { gtk.idle(quit, 0) }); err != nil {
		return err
	}
	var escaped bool
	var leaveTimer *time.Timer
	leave := purego.NewCallback(func(_ uintptr) int32 {
		if escaped && m.Leave() {
			redraw()
		}
		return 0
	})
	bind("draw", func(_ uintptr, cr, _ uintptr) int32 { m.Frame.drawGTK(cr, window, composited); return 1 })
	bind("delete-event", func(_, _, _ uintptr) int32 { gtk.quit(); return 1 })
	hover := func(_ uintptr, event, _ uintptr) int32 {
		escaped = false
		p := pos(event)
		if !wayland && m.pressed != none {
			m.SetArea(workArea(p))
		}
		if m.Hover(p) {
			redraw()
		}
		return 1
	}
	bind("enter-notify-event", hover)
	bind("motion-notify-event", hover)
	bind("leave-notify-event", func(_, _, _ uintptr) int32 {
		escaped = true
		if leaveTimer != nil {
			leaveTimer.Stop()
		}
		leaveTimer = time.AfterFunc(180*time.Millisecond, func() { gtk.idle(leave, 0) })
		return 1
	})
	bind("button-press-event", func(_ uintptr, event, _ uintptr) int32 {
		var b uint32
		gtk.eventButton(event, &b)
		if b == 3 {
			m.Settings()
			redraw()
		} else if b == 1 {
			p := pos(event)
			if wayland && m.page == compact && !m.Prefs.Locked && m.Frame.at(p) == move && p.Y < m.Prefs.Y-m.Prefs.Hub/5 {
				var x, y float64
				gtk.coord(event, &x, &y)
				gtk.beginMove(window, 1, int32(x), int32(y), gtk.eventTime(event))
			} else {
				m.Down(p)
			}
		}
		return 1
	})
	bind("button-release-event", func(_ uintptr, event, _ uintptr) int32 {
		var b uint32
		gtk.eventButton(event, &b)
		if b == 1 {
			m.Up(pos(event))
			redraw()
		}
		return 1
	})
	bind("scroll-event", func(_ uintptr, event, _ uintptr) int32 {
		var dir int32
		if gtk.eventScroll(event, &dir) != 0 {
			if dir == 0 {
				m.Scroll(-2)
			} else {
				m.Scroll(2)
			}
			redraw()
		}
		return 1
	})
	bind("key-press-event", func(_ uintptr, event, _ uintptr) int32 {
		var key uint32
		gtk.eventKey(event, &key)
		switch key {
		case 0xff1b:
			m.Back()
		case 0xff52:
			m.Scroll(-1)
		case 0xff54:
			m.Scroll(1)
		default:
			return 0
		}
		redraw()
		return 1
	})
	redraw()
	gtk.showAll(window)
	ready()
	gtk.main()
	if leaveTimer != nil {
		leaveTimer.Stop()
	}
	return nil
}
