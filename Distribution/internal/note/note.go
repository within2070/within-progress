// Package note supplies a single, local progress reader shared by the three platforms.
package note

import (
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"time"
	"unicode/utf8"
)

const Limit = 2 << 20

var (
	ErrEmpty   = errors.New("便签中没有可统计的复选框")
	ErrInvalid = errors.New("便签必须是普通的 UTF-8 文件，大小不超过 2 MiB")
	heading    = regexp.MustCompile(`^(#{2,6})\s+(.+)$`)
	mark       = regexp.MustCompile(`^(?:[-*+]|\d+[.)])\s+\[([ xX])\]\s+(.+)$`)
	identifier = regexp.MustCompile(`^((?:[A-Za-z]+)?\d+(?:\.\d+)*)(?:\s+|[：:]\s*)(.+)$`)
	state      = regexp.MustCompile(`^(执行中|进行中|已暂停|暂停|阻塞|受阻|待确认|待开始|已完成|等待中|已停止|未开始)\s*[·｜:：—-]\s*(.+)$`)
	stamp      = regexp.MustCompile(`\d{4}-\d\d-\d\d(?:[ T]\d\d:\d\d)?`)
	link       = regexp.MustCompile(`!?\[([^\]]*)\]\([^)]*\)`)
	colon      = regexp.MustCompile(`^([^:：]{1,18})[:：]\s*(.+)$`)
	workID     = regexp.MustCompile(`\bP\d+\s+[A-C]\d+`)
	fields     = map[string]string{"当前任务": "task", "当前目标": "task", "当前小目标": "task", "当前工作": "task", "current task": "task", "current goal": "task", "阻塞原因": "blocker", "blocker": "blocker", "下一步": "next", "next": "next", "next step": "next"}
)

type Item struct {
	ID    string `json:"id"`
	Label string `json:"label"`
	Done  bool   `json:"done"`
}
type Group struct {
	Name  string `json:"name"`
	Items []Item `json:"items"`
}
type Data struct {
	Total   int     `json:"total"`
	Done    int     `json:"done"`
	Groups  []Group `json:"groups"`
	Stamp   string  `json:"stamp"`
	State   string  `json:"state"`
	Task    string  `json:"task"`
	Goal    string  `json:"goal"`
	Next    string  `json:"next"`
	Blocker string  `json:"blocker"`
	Project string  `json:"projectName,omitempty"`
}

func (d Data) Summary() map[string]any {
	return map[string]any{"total": d.Total, "done": d.Done, "stamp": d.Stamp, "state": d.State, "goal": d.Goal}
}
func clean(s string) string {
	s = link.ReplaceAllString(s, "$1")
	return strings.Join(strings.Fields(strings.NewReplacer("**", "", "\x60", "").Replace(s)), " ")
}

type section struct {
	pos, level int
	title      string
}

func Parse(data []byte) (Data, error) {
	var d Data
	if len(data) > Limit || !utf8.Valid(data) {
		return d, ErrInvalid
	}
	raw := strings.TrimPrefix(string(data), "\ufeff")
	title, fence, pending := "验收清单", "", ""
	comment, newGroup := false, true
	values := make(map[string]string)
	var heads []section
	for _, line := range strings.Split(strings.ReplaceAll(raw, "\r", "\n"), "\n") {
		line = strings.TrimSpace(line)
		if fence != "" {
			if strings.HasPrefix(line, fence) && strings.Trim(line, fence[:1]) == "" {
				fence = ""
			}
			continue
		}
		if comment || strings.HasPrefix(line, "<!--") {
			comment = !strings.Contains(line, "-->")
			continue
		}
		if strings.HasPrefix(line, "~~~") || strings.HasPrefix(line, "\x60\x60\x60") {
			fence = line[:len(line)-len(strings.TrimLeft(line, line[:1]))]
			continue
		}
		if d.Stamp == "" && (strings.Contains(line, "最后更新") || strings.Contains(line, "更新时间") || strings.Contains(strings.ToLower(line), "last updated")) {
			d.Stamp = stamp.FindString(line)
		}
		if strings.HasPrefix(line, "|") {
			k, v, ok := strings.Cut(strings.Trim(line, "|"), "|")
			if key := fields[strings.ToLower(clean(k))]; ok && key != "" {
				values[key] = clean(strings.ReplaceAll(v, `\|`, "|"))
			}
			continue
		}
		if line == "" {
			continue
		}
		m := mark.FindStringSubmatch(line)
		if m == nil {
			text := clean(strings.TrimLeft(line, "#-*+ "))
			key := fields[strings.ToLower(strings.TrimRight(text, "：: "))]
			if strings.HasPrefix(line, "#") && key != "" {
				pending = key
			} else {
				if parts := colon.FindStringSubmatch(text); parts != nil && fields[strings.ToLower(parts[1])] != "" {
					key = fields[strings.ToLower(parts[1])]
					if _, set := values[key]; !set {
						values[key] = parts[2]
					}
				} else if pending != "" && !strings.HasPrefix(line, "#") {
					if _, set := values[pending]; !set {
						values[pending] = text
					}
				}
				pending = ""
			}
			if h := heading.FindStringSubmatch(line); h != nil {
				name := clean(strings.ReplaceAll(h[2], "\u3000", " · "))
				heads = append(heads, section{d.Total, len(h[1]), name})
				if len(h[1]) == 2 {
					title, newGroup = name, true
				}
			}
			continue
		}
		pending = ""
		label := clean(m[2])
		if label == "" {
			continue
		}
		entry := Item{Label: label, Done: m[1] != " "}
		if id := identifier.FindStringSubmatch(label); id != nil {
			entry.ID, entry.Label = id[1], id[2]
		}
		if newGroup {
			d.Groups = append(d.Groups, Group{Name: title})
			newGroup = false
		}
		group := &d.Groups[len(d.Groups)-1]
		group.Items = append(group.Items, entry)
		d.Total++
		if entry.Done {
			d.Done++
		}
	}
	if d.Total == 0 {
		return Data{}, ErrEmpty
	}
	if d.Total > 20 && len(d.Groups) == 1 {
		// Descend into subheadings only if there is just one outer section.
		for depth := 3; depth <= 6; depth++ {
			breaks := []section{{0, 2, d.Groups[0].Name}}
			for _, h := range heads {
				if h.level > depth || h.pos >= d.Total {
					continue
				}
				if breaks[len(breaks)-1].pos == h.pos {
					breaks[len(breaks)-1] = h
				} else {
					breaks = append(breaks, h)
				}
			}
			if len(breaks) == 1 {
				continue
			}
			items := d.Groups[0].Items
			d.Groups = nil
			for i, h := range breaks {
				end := len(items)
				if i+1 < len(breaks) {
					end = breaks[i+1].pos
				}
				d.Groups = append(d.Groups, Group{h.title, items[h.pos:end]})
			}
			break
		}
	}
	d.Task, d.Next, d.Blocker = values["task"], values["next"], values["blocker"]
	if s := state.FindStringSubmatch(d.Task); s != nil {
		d.State, d.Goal = s[1], s[2]
	} else if d.Task == "" {
		if d.Done == d.Total {
			d.State, d.Goal = "已完成", "全部验收项均已勾选"
		} else {
			d.State, d.Goal = "待确认", "便签尚未填写当前任务"
		}
	} else {
		d.State, d.Goal = "当前目标", d.Task
		if strings.Contains(d.Task, "已停止") || strings.Contains(d.Task, "已暂停") || strings.Contains(d.Task, "已中止") || strings.Contains(d.Task, "暂停中") {
			d.State = "已暂停"
		}
		if first, more, _ := strings.Cut(d.Task, "。"); more != "" && workID.MatchString(first) {
			d.Goal, _, _ = strings.Cut(more, "。")
			if pre, _, ok := strings.Cut(d.Goal, "，待"); ok {
				d.Goal = pre
			}
		}
	}
	if s, _, _ := strings.Cut(d.Goal, "。"); s != "" {
		d.Goal = s
	}
	return d, nil
}

func Load(root string) (Data, error) {
	name := filepath.Join(root, "PROGRESS.md")
	before, err := os.Lstat(name)
	if err != nil {
		return Data{}, err
	}
	if !before.Mode().IsRegular() || before.Size() > Limit {
		return Data{}, ErrInvalid
	}
	file, err := os.Open(name)
	if err != nil {
		return Data{}, err
	}
	defer file.Close()
	info, err := file.Stat()
	if err != nil || !os.SameFile(before, info) || !info.Mode().IsRegular() || info.Size() > Limit {
		return Data{}, ErrInvalid
	}
	raw, err := io.ReadAll(io.LimitReader(file, Limit+1))
	if err != nil {
		return Data{}, err
	}
	after, err := os.Lstat(name)
	if err != nil || !after.Mode().IsRegular() || !os.SameFile(after, info) || !after.ModTime().Equal(info.ModTime()) || int64(len(raw)) != info.Size() {
		return Data{}, ErrInvalid
	}
	return Parse(raw)
}

// Init only creates missing notes. The reader never calls this function.
func Init(root string, now time.Time) (bool, error) {
	dir, err := filepath.Abs(root)
	if err != nil {
		return false, err
	}
	resolved, err := filepath.EvalSymlinks(dir)
	if err != nil {
		return false, err
	}
	if filepath.Dir(resolved) == resolved {
		return false, errors.New("请在具体项目目录执行")
	}
	if home, e := os.UserHomeDir(); e == nil {
		for _, sub := range []string{"", ".codex", "Documents", "Desktop", "Downloads", "Documents/Codex Projects"} {
			if strings.EqualFold(filepath.Join(home, sub), resolved) {
				return false, errors.New("请在具体项目目录执行")
			}
		}
	}
	path := filepath.Join(resolved, "PROGRESS.md")
	if info, e := os.Lstat(path); e == nil {
		if info.Mode().IsRegular() {
			return false, nil
		}
		return false, errors.New("便签路径已被占用或为链接，已保留原件")
	} else if !os.IsNotExist(e) {
		return false, e
	}
	t := now.In(time.FixedZone("CST", 8*3600)).Format("2006-01-02 15:04")
	text := fmt.Sprintf(`# 项目进度

**总体完成 0%%（0 / 1 项）**　·　待验 1 项　·　最后更新 %s（北京时间）

**总目标**　根据本项目的实际任务和交付要求填写。

| 当前关注 | 状态 |
|---|---|
| 当前任务 | 待确认 · 梳理目标和验收条件。 |
| 阻塞原因 | 暂无。 |
| 下一步 | 对照项目资料，填写独立的验收项。 |

## 分阶段进度

| 阶段 | 已验 / 总数 | 待验 | 完成率 |
|---|---:|---:|---:|
| 01 · 准备 | 0 / 1 | 1 | 0%% |

## 01　准备

- [ ] A01 明确交付范围、验收方法和所需证据。
`, t)
	f, err := os.CreateTemp(resolved, ".progress-*")
	if err != nil {
		return false, err
	}
	defer os.Remove(f.Name())
	if _, err = f.WriteString(text); err == nil {
		err = f.Sync()
	}
	closeErr := f.Close()
	if err != nil {
		return false, err
	}
	if closeErr != nil {
		return false, closeErr
	}
	if err = os.Link(f.Name(), path); err != nil {
		if info, e := os.Lstat(path); e == nil && info.Mode().IsRegular() {
			return false, nil
		}
		return false, err
	}
	return true, nil
}
