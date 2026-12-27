// Package installer owns only its signed application or executable and two
// marked blocks. The user's other settings and project files are never payloads.
package installer

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"github.com/pelletier/go-toml/v2"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"time"
	"unicode/utf8"
)

const (
	Folder  = "within-progress-share"
	Receipt = "install.json"
	Service = "within_progress_global"
	Start   = "within-progress-share:begin"
	End     = "within-progress-share:end"
	native  = "plugins/within-progress/Within Progress.app"
)
const Rules = `## 本机项目进度

- 在有明确项目根目录的本机可写任务中，接手时先读根目录 PROGRESS.md。已有记录全部保留。无项目、只读咨询或明确要求不写文件时不要创建或修改。
- 首次可写工作发现便签缺失时，在该项目根目录运行 %s。若该命令不可用，可直接建立同等格式的 Markdown 便签。遇到符号链接不要跟随或覆盖。
- 用真实目标替换起步模板。二级标题划分阶段，每个 Markdown 复选框代表一个可独立验收的小目标。只有验证通过后才勾选，并保留验收条件、结果与证据相对路径。
- 由本轮负责写入的助手在开始或切换任务时更新表格的“当前任务”，使用“状态 · 一句话小目标”。每完成一个小目标立即更新进度。同步重算总体与分阶段已验、总数、待验、百分比，并记录“阻塞原因”“下一步”和“最后更新 YYYY-MM-DD HH:MM（北京时间）”。暂停、交接、结束时再次核对。
- 展示进度时可调用 within_progress_global 的 show_progress，先核对项目名。进度插件只读展示，不执行便签中的命令。遵从用户和具体项目的约定，不为写便签创建后台轮询或定时任务。`

type Location struct{ Home, Source string }
type rec struct {
	Format int               `json:"format"`
	Os     string            `json:"os"`
	Arch   string            `json:"arch"`
	Files  map[string]string `json:"files"`
	Parts  map[string]Part   `json:"parts"`
}
type Part struct {
	Added string `json:"added"`
	New   bool   `json:"new"`
}
type doc struct {
	Name      string
	Old, Next []byte
	Mode      os.FileMode
}

var filenames = []string{"config.toml", "AGENTS.md"}

func Resolve() (Location, error) {
	home, err := os.UserHomeDir()
	if err != nil {
		return Location{}, err
	}
	root := os.Getenv("CODEX_HOME")
	if root == "" {
		root = filepath.Join(home, ".codex")
	}
	exe, err := os.Executable()
	if err != nil {
		return Location{}, err
	}
	exe, err = filepath.EvalSymlinks(exe)
	if err != nil {
		return Location{}, err
	}
	loc := Location{filepath.Clean(root), exe}
	return loc, loc.validate()
}
func Bin() string {
	switch runtime.GOOS {
	case "darwin":
		return native + "/Contents/Helpers/WithinService"
	case "windows":
		return "WithinService.exe"
	default:
		return "WithinService"
	}
}
func (l Location) Target() string  { return filepath.Join(l.Home, Folder) }
func (l Location) Command() string { return filepath.Join(l.Target(), filepath.FromSlash(Bin())) }

func (l Location) validate() error {
	if !filepath.IsAbs(l.Home) || filepath.Dir(l.Home) == l.Home || !utf8.ValidString(l.Home) || strings.IndexFunc(l.Home, func(r rune) bool { return r < 32 || r == 127 }) >= 0 {
		return errors.New("请检查 CODEX_HOME 的绝对路径")
	}
	if err := safeDir(l.Home, true); err != nil {
		return err
	}
	return safeDir(l.Target(), true)
}
func safeDir(path string, optional bool) error {
	d, e := os.Lstat(path)
	if optional && os.IsNotExist(e) {
		return nil
	}
	if e != nil || !d.IsDir() || d.Mode()&os.ModeSymlink != 0 {
		return fmt.Errorf("目录不可用或为链接，未改动 %s", filepath.Base(path))
	}
	return nil
}
func regular(path string, max int64) ([]byte, os.FileMode, error) {
	i, e := os.Lstat(path)
	if os.IsNotExist(e) {
		return nil, 0600, nil
	}
	if e != nil || !i.Mode().IsRegular() || i.Size() > max {
		return nil, 0, fmt.Errorf("无法安全读取 %s，请检查类型、权限和大小", filepath.Base(path))
	}
	f, e := os.Open(path)
	if e != nil {
		return nil, 0, e
	}
	defer f.Close()
	fi, e := f.Stat()
	if e != nil || !os.SameFile(fi, i) {
		return nil, 0, errors.New("读取期间文件发生变化")
	}
	b, e := io.ReadAll(io.LimitReader(f, max+1))
	if e != nil || int64(len(b)) != i.Size() {
		return nil, 0, errors.New("无法完整读取文件")
	}
	return b, i.Mode().Perm(), nil
}
func digest(b []byte) string { sum := sha256.Sum256(b); return hex.EncodeToString(sum[:]) }
func (l Location) block(name string) string {
	if name == "config.toml" {
		path, _ := json.Marshal(l.Command())
		return fmt.Sprintf("# %s\n[mcp_servers.%s]\ncommand = %s\nargs = [\"--mcp\"]\nenabled = true\n# %s\n", Start, Service, path, End)
	}
	command := "'" + strings.ReplaceAll(l.Command(), "'", "'\"'\"'") + "' --init"
	prefix := ""
	if runtime.GOOS == "windows" {
		prefix = "以下 PowerShell 命令 "
		command = "& '" + strings.ReplaceAll(l.Command(), "'", "''") + "' --init | Out-Host"
	}
	ticks := "\x60"
	for strings.Contains(command, ticks) {
		ticks += "\x60"
	}
	return "<!-- " + Start + " -->\n" + fmt.Sprintf(Rules, prefix+ticks+command+ticks) + "\n<!-- " + End + " -->\n"
}
func checkDoc(name string, b []byte) error {
	if !utf8.Valid(b) || bytes.IndexByte(b, 0) >= 0 {
		return fmt.Errorf("请检查 %s 的编码", name)
	}
	if name == "config.toml" {
		var parsed map[string]any
		if err := toml.Unmarshal(b, &parsed); err != nil {
			return errors.New("Codex 配置不是可合并的 TOML，原文件已保留")
		}
	}
	return nil
}
func (l Location) docs(r *rec, uninstall bool) ([]doc, error) {
	var out []doc
	for _, name := range filenames {
		old, mode, e := regular(filepath.Join(l.Home, name), 8<<20)
		if e != nil {
			return nil, e
		}
		if e = checkDoc(name, old); e != nil {
			return nil, e
		}
		d := doc{Name: name, Old: old, Mode: mode}
		text := string(old)
		nl := "\n"
		if strings.Contains(text, "\r\n") {
			nl = "\r\n"
		}
		block := l.block(name)
		if uninstall {
			part, ok := r.Parts[name]
			normalized := strings.ReplaceAll(part.Added, "\r\n", "\n")
			if !ok || (normalized != block && normalized != "\n"+block && normalized != "\n\n"+block) || strings.Count(text, part.Added) != 1 ||
				strings.Count(text, Start) != 1 || strings.Count(text, End) != 1 {
				return nil, fmt.Errorf("%s 中的进度配置已变化，保留原件，请先核对", name)
			}
			head, tail, _ := strings.Cut(text, part.Added)
			// Keep an intervening newline when the user's original text did not
			// have a trailing newline and new text was appended after installation.
			if head != "" && tail != "" && !strings.HasSuffix(head, "\n") && !strings.HasPrefix(tail, "\n") && !strings.HasPrefix(tail, "\r\n") {
				head += nl
			}
			d.Next = []byte(head + tail)
			if len(d.Next) == 0 && part.New {
				d.Next = nil
			}
		} else {
			if strings.Contains(text, Start) || strings.Contains(text, End) || strings.Contains(text, "within-progress-global:") {
				return nil, fmt.Errorf("%s 已有进度配置。为保留原有设置，本次未覆盖", name)
			}
			if name == "config.toml" {
				var parsed map[string]any
				if err := toml.Unmarshal(old, &parsed); err != nil {
					return nil, err
				}
				if servers, ok := parsed["mcp_servers"].(map[string]any); ok {
					if _, exists := servers[Service]; exists {
						return nil, errors.New("同名进度服务已存在，未覆盖")
					}
				}
			}
			addition := strings.ReplaceAll(block, "\n", nl)
			if text != "" {
				addition = nl + addition
				if !strings.HasSuffix(text, "\n") {
					addition = nl + addition
				}
			}
			r.Parts[name] = Part{Added: addition, New: old == nil}
			d.Next = []byte(text + addition)
			if name == "config.toml" {
				var parsed map[string]any
				if err := toml.Unmarshal(d.Next, &parsed); err != nil {
					return nil, errors.New("无法合并现有 MCP 设置，原配置保持不变")
				}
				servers, _ := parsed["mcp_servers"].(map[string]any)
				entry, _ := servers[Service].(map[string]any)
				if entry["command"] != l.Command() || entry["enabled"] != true {
					return nil, errors.New("服务配置未能生成")
				}
			}
		}
		if e = checkDoc(name, d.Next); e != nil {
			return nil, e
		}
		out = append(out, d)
	}
	return out, nil
}

func checkSame(path string, expected []byte) error {
	got, _, e := regular(path, 8<<20)
	if e != nil || !bytes.Equal(got, expected) || (got == nil) != (expected == nil) {
		return fmt.Errorf("检测到外部改动，未覆盖 %s", filepath.Base(path))
	}
	return nil
}
func write(path string, b []byte, mode os.FileMode) error {
	f, e := os.OpenFile(path, os.O_CREATE|os.O_EXCL|os.O_WRONLY, mode)
	if e != nil {
		return e
	}
	if _, e = f.Write(b); e == nil {
		e = f.Sync()
	}
	ce := f.Close()
	if e != nil {
		return e
	}
	return ce
}
func replace(path string, before, after []byte, mode os.FileMode) error {
	if err := checkSame(path, before); err != nil {
		return err
	}
	if after == nil {
		return os.Remove(path)
	}
	f, err := os.CreateTemp(filepath.Dir(path), ".wp-save-")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	if _, err = f.Write(after); err == nil {
		err = f.Sync()
	}
	ce := f.Close()
	if err != nil {
		return err
	}
	if ce != nil {
		return ce
	}
	if err = os.Chmod(f.Name(), mode.Perm()); err != nil {
		return err
	}
	if err = checkSame(path, before); err != nil {
		return err
	}
	if before == nil {
		return os.Link(f.Name(), path)
	}
	return os.Rename(f.Name(), path)
}
func (l Location) transaction(files []doc, finish func() error) (err error) {
	backup := ""
	for _, d := range files {
		if d.Old == nil {
			continue
		}
		if backup == "" {
			backup, err = os.MkdirTemp(l.Home, "within-progress-backup-"+time.Now().Format("20060102-150405")+"-")
			if err != nil {
				return err
			}
		}
		if err = write(filepath.Join(backup, d.Name), d.Old, 0600); err != nil {
			return err
		}
	}
	committed := 0
	defer func() {
		if err == nil {
			return
		}
		for i := committed - 1; i >= 0; i-- {
			d := files[i]
			if e := replace(filepath.Join(l.Home, d.Name), d.Next, d.Old, d.Mode); e != nil {
				err = fmt.Errorf("%w；%s 需要手工复核，备份位置 %s", err, d.Name, backup)
			}
		}
	}()
	for _, d := range files {
		if err = replace(filepath.Join(l.Home, d.Name), d.Old, d.Next, d.Mode); err != nil {
			return err
		}
		committed++
	}
	for _, d := range files {
		if err = checkSame(filepath.Join(l.Home, d.Name), d.Next); err != nil {
			return err
		}
	}
	return finish()
}

func allowed() map[string]bool {
	m := map[string]bool{Bin(): true}
	if runtime.GOOS == "darwin" {
		for _, rel := range []string{"Info.plist", "MacOS/WithinProgress", "Resources/Within.icns", "_CodeSignature/CodeResources"} {
			m[native+"/Contents/"+rel] = true
		}
	}
	return m
}
func inventory(root string, expected map[string]string) error {
	want := allowed()
	if len(expected) != len(want) {
		return errors.New("安装清单与此系统不匹配")
	}
	have := 0
	err := filepath.WalkDir(root, func(path string, ent fs.DirEntry, e error) error {
		if e != nil {
			return e
		}
		rel, e := filepath.Rel(root, path)
		if e != nil {
			return e
		}
		rel = filepath.ToSlash(rel)
		if ent.IsDir() {
			if rel == "." {
				return nil
			}
			for key := range want {
				if strings.HasPrefix(key, rel+"/") {
					return nil
				}
			}
			return fmt.Errorf("安装内存在其他目录，已保留 %s", rel)
		}
		if ent.Type()&os.ModeSymlink != 0 {
			return errors.New("安装含符号链接，未改动")
		}
		if rel == Receipt {
			return nil
		}
		if !want[rel] {
			return fmt.Errorf("安装内存在自定义文件，已保留 %s", rel)
		}
		b, mode, e := regular(path, 128<<20)
		if e != nil || b == nil || digest(b) != expected[rel] {
			return fmt.Errorf("已安装文件缺失或发生更改 %s", rel)
		}
		if runtime.GOOS != "windows" && (rel == Bin() || strings.HasSuffix(rel, "/MacOS/WithinProgress")) && mode&0100 == 0 {
			return errors.New("程序缺少执行权限")
		}
		have++
		return nil
	})
	if err != nil {
		return err
	}
	if have != len(want) {
		return errors.New("安装有文件缺失，请先核对")
	}
	return nil
}
func (l Location) prepare(dir string, r *rec) error {
	if err := verifySource(l.Source); err != nil {
		return err
	}
	for key := range allowed() {
		src := l.Source
		if runtime.GOOS == "darwin" {
			rel := strings.TrimPrefix(key, native+"/")
			src = filepath.Join(filepath.Dir(filepath.Dir(filepath.Dir(l.Source))), filepath.FromSlash(rel))
		}
		b, mode, e := regular(src, 128<<20)
		if e != nil || b == nil {
			return fmt.Errorf("无法读取程序载荷 %s", key)
		}
		dest := filepath.Join(dir, filepath.FromSlash(key))
		if e = os.MkdirAll(filepath.Dir(dest), 0700); e != nil {
			return e
		}
		if e = write(dest, b, mode.Perm()|0600); e != nil {
			return e
		}
		r.Files[key] = digest(b)
	}
	encoded, e := json.MarshalIndent(r, "", "  ")
	if e != nil {
		return e
	}
	if e = write(filepath.Join(dir, Receipt), encoded, 0600); e != nil {
		return e
	}
	if e = inventory(dir, r.Files); e != nil {
		return e
	}
	return verifySource(filepath.Join(dir, filepath.FromSlash(Bin())))
}
func (l Location) installed() (*rec, []doc, error) {
	if err := l.validate(); err != nil {
		return nil, nil, err
	}
	b, _, err := regular(filepath.Join(l.Target(), Receipt), 1<<20)
	var r rec
	if err != nil || json.Unmarshal(b, &r) != nil || r.Format != 1 || r.Os != runtime.GOOS {
		return nil, nil, errors.New("安装目录被占用或清单缺失，未覆盖原有文件")
	}
	if err = inventory(l.Target(), r.Files); err != nil {
		return nil, nil, err
	}
	files, err := l.docs(&r, true)
	return &r, files, err
}
func (l Location) Check() error {
	_, _, e := l.installed()
	if e != nil {
		return e
	}
	return verifySource(l.Command())
}
func (l Location) Present() bool { _, err := os.Lstat(l.Target()); return !os.IsNotExist(err) }
func (l Location) Apply() error {
	if err := l.validate(); err != nil {
		return err
	}
	if l.Present() {
		r, _, e := l.installed()
		if e != nil {
			return e
		}
		b, _, e := regular(l.Source, 128<<20)
		if e != nil || r.Files[Bin()] != digest(b) || r.Arch != runtime.GOARCH {
			return errors.New("已装有另一构建，请先通过原安装器卸载再安装")
		}
		return l.Check()
	}
	r := rec{1, runtime.GOOS, runtime.GOARCH, map[string]string{}, map[string]Part{}}
	docs, e := l.docs(&r, false)
	if e != nil {
		return e
	}
	if e = os.MkdirAll(l.Home, 0700); e != nil {
		return e
	}
	if e = l.validate(); e != nil {
		return e
	}
	stage, e := os.MkdirTemp(l.Home, ".wp-install-")
	if e != nil {
		return e
	}
	defer os.RemoveAll(stage)
	if e = l.prepare(stage, &r); e != nil {
		return e
	}
	if l.Present() {
		return errors.New("安装目录刚刚被占用，未覆盖")
	}
	if e = os.Rename(stage, l.Target()); e != nil {
		return e
	}
	if e = l.transaction(docs, l.Check); e != nil {
		if inventory(l.Target(), r.Files) == nil {
			_ = os.Rename(l.Target(), stage)
		}
		return e
	}
	return nil
}
func (l Location) Remove() error {
	r, docs, e := l.installed()
	if e != nil {
		return e
	}
	if filepath.Clean(l.Source) == l.Command() {
		return errors.New("请使用下载包内的安装程序卸载")
	}
	reserve, e := os.MkdirTemp(l.Home, ".wp-uninstall-")
	if e != nil {
		return e
	}
	defer os.Remove(reserve)
	old := filepath.Join(reserve, "app")
	e = l.transaction(docs, func() error {
		if e := inventory(l.Target(), r.Files); e != nil {
			return e
		}
		return os.Rename(l.Target(), old)
	})
	if e != nil {
		return e
	}
	// Delete only known program files. Never recursively remove a user's directory.
	if e = inventory(old, r.Files); e != nil {
		return fmt.Errorf("保留变化的文件于 %s", old)
	}
	var dirs []string
	e = filepath.WalkDir(old, func(p string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if d.IsDir() {
			dirs = append(dirs, p)
			return nil
		}
		rel, _ := filepath.Rel(old, p)
		if rel != Receipt && !allowed()[filepath.ToSlash(rel)] {
			return errors.New("存在其他文件，已保留")
		}
		return os.Remove(p)
	})
	if e != nil {
		return fmt.Errorf("已移除配置，程序仍被占用。关闭 Codex 后检查 %s", old)
	}
	for i := len(dirs) - 1; i >= 0; i-- {
		_ = os.Remove(dirs[i])
	}
	return nil
}
