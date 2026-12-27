//go:build windows

package overlay

import (
	"errors"
	"runtime"
	"strings"
	"sync"
	"sync/atomic"
	"unsafe"

	"golang.org/x/sys/windows"
)

var (
	user         = windows.NewLazySystemDLL("user32.dll")
	kernel       = windows.NewLazySystemDLL("kernel32.dll")
	gdi          = windows.NewLazySystemDLL("gdi32.dll")
	msgBox       = user.NewProc("MessageBoxW")
	module       = kernel.NewProc("GetModuleHandleW")
	register     = user.NewProc("RegisterClassExW")
	createWindow = user.NewProc("CreateWindowExW")
	defWindow    = user.NewProc("DefWindowProcW")
	destroy      = user.NewProc("DestroyWindow")
	cursor       = user.NewProc("LoadCursorW")
	mousePos     = user.NewProc("GetCursorPos")
	monitor      = user.NewProc("MonitorFromPoint")
	monitorInfo  = user.NewProc("GetMonitorInfoW")
	getMessage   = user.NewProc("GetMessageW")
	translate    = user.NewProc("TranslateMessage")
	dispatch     = user.NewProc("DispatchMessageW")
	post         = user.NewProc("PostMessageW")
	quit         = user.NewProc("PostQuitMessage")
	track        = user.NewProc("TrackMouseEvent")
	capture      = user.NewProc("SetCapture")
	release      = user.NewProc("ReleaseCapture")
	timer        = user.NewProc("SetTimer")
	cancelTimer  = user.NewProc("KillTimer")
	validateRect = user.NewProc("ValidateRect")
	show         = user.NewProc("ShowWindow")
	getDC        = user.NewProc("GetDC")
	releaseDC    = user.NewProc("ReleaseDC")
	update       = user.NewProc("UpdateLayeredWindow")
	messageText  = user.NewProc("DrawTextW")
	makeDC       = gdi.NewProc("CreateCompatibleDC")
	delDC        = gdi.NewProc("DeleteDC")
	makeBitmap   = gdi.NewProc("CreateDIBSection")
	selectObj    = gdi.NewProc("SelectObject")
	delObj       = gdi.NewProc("DeleteObject")
	makeFont     = gdi.NewProc("CreateFontW")
	glyphs       = gdi.NewProc("GetGlyphIndicesW")
	textColor    = gdi.NewProc("SetTextColor")
	bkMode       = gdi.NewProc("SetBkMode")
	flush        = gdi.NewProc("GdiFlush")
)

// Font availability depends on the installed language packs. Check actual
// glyphs, since CreateFontW can silently substitute an unrelated face.
var displayFont = sync.OnceValue(func() string {
	dc, _, _ := makeDC.Call(0)
	if dc == 0 {
		return "Segoe UI"
	}
	defer delDC.Call(dc)
	sample := wide("项目进度")
	for _, family := range []string{"Microsoft YaHei UI", "Microsoft YaHei", "DengXian", "SimHei", "SimSun", "Noto Sans CJK SC", "Noto Sans SC", "Source Han Sans SC", "WenQuanYi Micro Hei", "Arial Unicode MS", "Microsoft JhengHei UI"} {
		face := wide(family)
		font, _, _ := makeFont.Call(16, 0, 0, 0, 400, 0, 0, 0, 1, 0, 0, 4, 0, uintptr(unsafe.Pointer(face)))
		runtime.KeepAlive(face)
		if font == 0 {
			continue
		}
		old, _, _ := selectObj.Call(dc, font)
		var ids [4]uint16
		count, _, _ := glyphs.Call(dc, uintptr(unsafe.Pointer(sample)), 4, uintptr(unsafe.Pointer(&ids[0])), 1)
		runtime.KeepAlive(sample)
		selectObj.Call(dc, old)
		delObj.Call(font)
		good := count == 4
		for _, id := range ids {
			if id == 0 || id == 0xffff {
				good = false
			}
		}
		if good {
			return family
		}
	}
	return "Segoe UI"
})

func localizedDialog(title, message string) (string, string) {
	lang, _, _ := kernel.NewProc("GetUserDefaultUILanguage").Call()
	if lang&0x3ff == 4 && displayFont() != "Segoe UI" {
		return title, message
	}
	switch title {
	case "安装项目进度":
		lines := strings.Split(message, "\n")
		dir := ""
		if len(lines) > 3 {
			dir = lines[3]
		}
		return "Install", "Enable the progress panel, desktop widget and progress notes for all local Codex projects in this account?\n\n" + dir + "\n\nExisting configuration will be backed up. Existing project notes will be preserved."
	case "安装完成":
		return "Installed", "Reopen Codex in a local project. Start a writable task, then ask Codex to show project progress. Open the widget from the progress panel."
	case "项目进度已安装":
		return "Already installed", "Your progress service is ready. Close Codex before uninstalling. Would you like to uninstall Within Progress?"
	case "确认卸载":
		return "Confirm removal", "Remove this app and its settings blocks? Project notes and unrelated settings will be kept."
	case "已卸载":
		return "Uninstalled", "The app and its global rules have been removed. Existing project notes were kept."
	default:
		return "Setup stopped", "Check that Codex is closed and your user configuration is writable. Check for a conflicting progress service, symbolic links or custom edits.\n\n" + message
	}
}

func wide(s string) *uint16 {
	p, _ := windows.UTF16PtrFromString(strings.ReplaceAll(s, "\x00", ""))
	return p
}
func Dialog(title, message, yes, no string) (bool, error) {
	flags := uintptr(0x40 | 0x10000)
	if no != "" {
		flags |= 4
		if strings.HasPrefix(yes, "卸载") {
			flags = 0x10000 | 0x100 | 4 | 0x30
			if yes != "卸载" {
				message += "\n\n确认要卸载吗？"
			}
		} else {
			message += "\n\n是否现在安装？"
		}
	}
	title, message = localizedDialog(title, message)
	text, header := wide(message), wide("Within Progress · "+title)
	result, _, e := msgBox.Call(0, uintptr(unsafe.Pointer(text)), uintptr(unsafe.Pointer(header)), flags)
	runtime.KeepAlive(text)
	runtime.KeepAlive(header)
	if result == 0 {
		return false, e
	}
	return result == 1 || result == 6, nil
}

type wp struct{ X, Y int32 }
type wr struct{ Left, Top, Right, Bottom int32 }
type wc struct {
	Size, Style                   uint32
	Proc                          uintptr
	ClassExtra, WindowExtra       int32
	Instance, Icon, Cursor, Brush uintptr
	Menu, Name                    *uint16
	SmallIcon                     uintptr
}
type winMsg struct {
	H       uintptr
	ID      uint32
	W, L    uintptr
	Time    uint32
	Pt      wp
	Private uint32
}
type monitorData struct {
	Size          uint32
	Monitor, Work wr
	Flags         uint32
}
type trackData struct {
	Size, Flags uint32
	Window      uintptr
	Time        uint32
}
type bmi struct {
	Size                   uint32
	W, H                   int32
	Planes, BitCount       uint16
	Compression, ByteCount uint32
	X, Y                   int32
	Used, Important        uint32
}

func mouse() Point {
	var v wp
	mousePos.Call(uintptr(unsafe.Pointer(&v)))
	return pt(int(v.X), int(v.Y))
}
func workArea(p Point) Rect {
	xy := uintptr(uint64(uint32(p.X)) | (uint64(uint32(p.Y)) << 32))
	mon, _, _ := monitor.Call(xy, 2)
	var m monitorData
	m.Size = uint32(unsafe.Sizeof(m))
	if ok, _, _ := monitorInfo.Call(mon, uintptr(unsafe.Pointer(&m))); ok != 0 {
		return box(int(m.Work.Left), int(m.Work.Top), int(m.Work.Right), int(m.Work.Bottom))
	}
	return box(0, 0, 1280, 720)
}

// Draw text into an opaque grayscale mask; GDI does not set the alpha channel.
// Compositing the mask ourselves keeps glyphs sharp in the layered window.
type bitmap struct {
	dc, handle, old uintptr
	pix             []byte
}

func dib(screen uintptr, w, h int) (*bitmap, error) {
	dc, _, e := makeDC.Call(screen)
	if dc == 0 {
		return nil, e
	}
	info := bmi{W: int32(w), H: -int32(h), Planes: 1, BitCount: 32}
	info.Size = uint32(unsafe.Sizeof(info))
	var ptr unsafe.Pointer
	handle, _, e := makeBitmap.Call(screen, uintptr(unsafe.Pointer(&info)), 0, uintptr(unsafe.Pointer(&ptr)), 0, 0)
	if handle == 0 || ptr == nil {
		delDC.Call(dc)
		return nil, e
	}
	old, _, _ := selectObj.Call(dc, handle)
	return &bitmap{dc, handle, old, unsafe.Slice((*byte)(ptr), w*h*4)}, nil
}
func (b *bitmap) free() {
	selectObj.Call(b.dc, b.old)
	delObj.Call(b.handle)
	delDC.Call(b.dc)
}
func (f *Frame) writeLabels(screen uintptr) {
	if len(f.Labels) == 0 {
		return
	}
	w, h := f.Bounds.Dx(), f.Bounds.Dy()
	mask, err := dib(screen, w, h)
	if err != nil {
		return
	}
	defer mask.free()
	clear(mask.pix)
	textColor.Call(mask.dc, 0xffffff)
	bkMode.Call(mask.dc, 1)
	fonts := map[[2]int]uintptr{}
	defer func() {
		for _, v := range fonts {
			if v != 0 {
				delObj.Call(v)
			}
		}
	}()
	face := wide(displayFont())
	for _, label := range f.Labels {
		r := label.R
		q := r.Intersect(box(0, 0, w, h))
		if q.Empty() {
			continue
		}
		weight := 400
		if label.Bold {
			weight = 600
		}
		key := [2]int{label.Size, weight}
		font, ok := fonts[key]
		if !ok {
			font, _, _ = makeFont.Call(uintptr(-label.Size), 0, 0, 0, uintptr(weight), 0, 0, 0, 1, 0, 0, 4, 0, uintptr(unsafe.Pointer(face)))
			fonts[key] = font
		}
		old, _, _ := selectObj.Call(mask.dc, font)
		text := label.S
		if displayFont() == "Segoe UI" {
			if en, ok := fallbackStrings[text]; ok {
				text = en
			}
		}
		s := wide(text)
		bounds := wr{int32(r.Min.X), int32(r.Min.Y), int32(r.Max.X), int32(r.Max.Y)}
		flags := uintptr(4 | 0x20 | 0x800 | 0x8000)
		if !label.Left {
			flags |= 1
		}
		messageText.Call(mask.dc, uintptr(unsafe.Pointer(s)), ^uintptr(0), uintptr(unsafe.Pointer(&bounds)), flags)
		runtime.KeepAlive(s)
		selectObj.Call(mask.dc, old)
		flush.Call()
		for y := q.Min.Y; y < q.Max.Y; y++ {
			for x := q.Min.X; x < q.Max.X; x++ {
				index := 4 * (y*w + x)
				v := mask.pix[index+1]
				if v > 0 {
					f.blend(x+f.Bounds.Min.X, y+f.Bounds.Min.Y, label.C, float64(v)/255)
				}
				clear(mask.pix[index : index+4])
			}
		}
	}
	runtime.KeepAlive(face)
}
func (f *Frame) native(hwnd uintptr) error {
	w, h := f.Bounds.Dx(), f.Bounds.Dy()
	screen, _, e := getDC.Call(0)
	if screen == 0 {
		return e
	}
	defer releaseDC.Call(0, screen)
	src, e := dib(screen, w, h)
	if e != nil {
		return e
	}
	defer src.free()
	f.writeLabels(screen)
	copy(src.pix, f.Pix)
	origin := wp{int32(f.Bounds.Min.X), int32(f.Bounds.Min.Y)}
	size := wp{int32(w), int32(h)}
	zero := wp{}
	blend := [4]byte{0, 0, 255, 1}
	ok, _, e := update.Call(hwnd, screen, uintptr(unsafe.Pointer(&origin)), uintptr(unsafe.Pointer(&size)), src.dc, uintptr(unsafe.Pointer(&zero)), 0, uintptr(unsafe.Pointer(&blend)), 2)
	if ok == 0 {
		return e
	}
	return nil
}
func Display(s *Session, ready func()) error {
	m := s.Model(workArea(mouse()))
	m.SetArea(workArea(pt(m.Prefs.X, m.Prefs.Y)))
	const reload = 0x8001
	var hwnd uintptr
	var shown *Frame
	var queued atomic.Bool
	render := func() error {
		if m.Quit {
			destroy.Call(hwnd)
			return nil
		}
		if shown != m.Frame {
			shown = m.Frame
			return m.Frame.native(hwnd)
		}
		return nil
	}
	proc := windows.NewCallback(func(h uintptr, msg uint32, w, l uintptr) uintptr {
		if hwnd != 0 {
			switch msg {
			case 0x0002:
				quit.Call(0)
				return 0
			case 0x0010:
				destroy.Call(h)
				return 0
			case 0x000f:
				validateRect.Call(h, 0)
				return 0
			case 0x0014:
				return 1
			case 0x0200:
				cancelTimer.Call(h, 1)
				tr := trackData{Flags: 2, Window: h}
				tr.Size = uint32(unsafe.Sizeof(tr))
				track.Call(uintptr(unsafe.Pointer(&tr)))
				p := mouse()
				if m.pressed != none {
					m.SetArea(workArea(p))
				}
				if m.Hover(p) {
					_ = render()
				}
				return 0
			case 0x02a3:
				timer.Call(h, 1, 190, 0)
				return 0
			case 0x0113:
				cancelTimer.Call(h, 1)
				if m.Leave() {
					_ = render()
				}
				return 0
			case 0x0201:
				capture.Call(h)
				m.Down(mouse())
				return 0
			case 0x0202:
				release.Call()
				m.Up(mouse())
				_ = render()
				return 0
			case 0x0205:
				m.Settings()
				_ = render()
				return 0
			case 0x020a:
				if int16(w>>16) > 0 {
					m.Scroll(-2)
				} else {
					m.Scroll(2)
				}
				_ = render()
				return 0
			case 0x0100:
				switch w {
				case 27:
					m.Back()
				case 38:
					m.Scroll(-1)
				case 40:
					m.Scroll(1)
				}
				_ = render()
				return 0
			case 0x007e, 0x001a:
				m.SetArea(workArea(pt(m.Prefs.X, m.Prefs.Y)))
				_ = render()
				return 0
			case reload:
				queued.Store(false)
				s.Reload(m)
				_ = render()
				return 0
			}
		}
		val, _, _ := defWindow.Call(h, uintptr(msg), w, l)
		return val
	})
	inst, _, _ := module.Call(0)
	arrow, _, _ := cursor.Call(0, 32512)
	name := wide("WithinProgressOverlay")
	class := wc{Instance: inst, Proc: proc, Name: name, Cursor: arrow}
	class.Size = uint32(unsafe.Sizeof(class))
	if ok, _, e := register.Call(uintptr(unsafe.Pointer(&class))); ok == 0 {
		return e
	}
	title := wide("Within Progress")
	h, _, e := createWindow.Call(0x80000|0x80|8, uintptr(unsafe.Pointer(name)), uintptr(unsafe.Pointer(title)), 0x80000000, 0, 0, 1, 1, 0, 0, inst, 0)
	runtime.KeepAlive(name)
	runtime.KeepAlive(title)
	if h == 0 {
		return e
	}
	hwnd = h
	if e = render(); e != nil {
		return e
	}
	if e = s.Listen(func() {
		if !queued.Swap(true) {
			post.Call(hwnd, reload, 0, 0)
		}
	}, func() { post.Call(hwnd, 0x10, 0, 0) }); e != nil {
		return e
	}
	show.Call(hwnd, 4)
	ready()
	var msg winMsg
	for {
		v, _, _ := getMessage.Call(uintptr(unsafe.Pointer(&msg)), 0, 0, 0)
		if int32(v) == -1 {
			return errors.New("无法接收窗口事件")
		}
		if v == 0 {
			return nil
		}
		translate.Call(uintptr(unsafe.Pointer(&msg)))
		dispatch.Call(uintptr(unsafe.Pointer(&msg)))
	}
}

var fallbackStrings = map[string]string{
	"悬浮窗设置": "Widget settings", "关闭浮窗": "Close", "锁定位置": "Lock position", "深色外观": "Dark mode",
	"圆形进度": "Circle", "长条进度": "Bar", "当前目标": "Current task", "主圈直径": "Main diameter",
	"长条高度": "Bar height", "圆圈直径": "Step diameter", "目标文字条长度": "Text bar width",
	"恢复默认": "Reset", "取消": "Cancel", "保存": "Save", "设置": "Settings", "收起": "Back",
	"待验收": "Pending", "已完成": "Done", "便签待检查": "Check note",
	"仅应用于本机。关闭项目会话后随之退出。": "The widget closes with the Codex session.",
	"悬停展开小目标，点击可定位到清单。":   "Hover to show steps. Click to open the list.",
	"长度按圆圈数量自动调整，拖动可平移。":  "Bar width follows its contents. Drag to move.",
	"便签尚未填写当前任务":          "No current task", "全部验收项均已勾选": "All steps are complete.",
	"尚无 PROGRESS.md": "No PROGRESS.md", "请为进度便签添加复选框": "Add checkboxes to the note.",
	"无法读取项目便签": "Cannot read PROGRESS.md",
}
