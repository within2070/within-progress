// Package service exposes a fixed, local MCP interface. A tool cannot select a path.
package service

import (
	"bufio"
	"bytes"
	_ "embed"
	"encoding/json"
	"io"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"withinprogress/internal/note"
)

const Version = "0.6.1"
const UI = "ui://within-progress/strip-v3.html"
const mime = "text/html;profile=mcp-app"

//go:embed panel.html
var panel string

type Object = map[string]any
type Host struct {
	Root string
	Open func() error
}

func resource() Object {
	return Object{"uri": UI, "name": "项目进度", "mimeType": mime, "_meta": Object{"ui": Object{"prefersBorder": false, "csp": Object{"resourceDomains": []string{}, "connectDomains": []string{}}}}}
}
func PanelFor(os string) string {
	if os == "darwin" {
		return panel
	}
	s := strings.ReplaceAll(panel, "浮窗跟随对话 · 可从菜单栏圆圈对勾图标找回", "在桌面显示这个项目 · 点击按钮可切换项目")
	s = strings.ReplaceAll(s, "已请求显示 · 点菜单栏圆圈对勾可移回屏幕上方", "已请求显示 · 右键主圈可打开设置")
	return strings.ReplaceAll(s, "启动未确认。可从个人应用程序里的「项目进度」打开。", "启动未确认。请检查桌面会话及安装说明。")
}
func tool(name, title string) Object {
	visibility := []string{"app"}
	if name == "show_progress" {
		visibility = []string{"model", "app"}
	}
	ui := Object{"visibility": visibility}
	meta := Object{"ui": ui}
	if name == "show_progress" {
		ui["resourceUri"] = UI
		meta["openai/ui"] = Object{"entrypoints": []string{"thread"}}
	} else {
		meta["openai/widgetAccessible"] = true
	}
	desc := "只读当前项目的 PROGRESS.md，显示验收进度与小目标。不会执行便签内容。"
	if name == "open_progress_window" {
		desc = "按用户点击请求显示本机的项目进度悬浮窗。"
	}
	return Object{"name": name, "title": title, "description": desc, "inputSchema": Object{"type": "object", "properties": Object{}, "additionalProperties": false},
		"_meta": meta, "annotations": Object{"readOnlyHint": name != "open_progress_window", "destructiveHint": false, "idempotentHint": true, "openWorldHint": false}}
}
func message(s string) Object { return Object{"content": []Object{{"type": "text", "text": s}}} }
func problem(s string) Object { m := message(s); m["isError"] = true; return m }
func (h Host) call(name string) Object {
	if name == "open_progress_window" {
		if h.Open == nil || h.Open() != nil {
			return problem("悬浮窗未能启动，侧栏仍可用。请检查桌面环境和安装说明。")
		}
		m := message("已请求显示悬浮窗。")
		m["structuredContent"] = Object{"requested": true}
		return m
	}
	data, e := note.Load(h.Root)
	if e != nil {
		return problem("暂时无法读取本项目 PROGRESS.md。请确认便签包含可统计的复选框。")
	}
	data.Project = filepath.Base(h.Root)
	m := message(summary(data))
	m["structuredContent"] = data.Summary()
	m["_meta"] = Object{"withinProgress": data}
	return m
}
func summary(d note.Data) string {
	return "项目进度 · " + strconv.Itoa(d.Done) + "/" + strconv.Itoa(d.Total) + "　" + d.State + " · " + d.Goal
}
func (h Host) Handle(line []byte) Object {
	var req map[string]json.RawMessage
	var id json.RawMessage
	failure := func(code int, msg string) Object {
		return Object{"jsonrpc": "2.0", "id": id, "error": Object{"code": code, "message": msg}}
	}
	if !json.Valid(line) {
		return failure(-32700, "Parse error")
	}
	if json.Unmarshal(line, &req) != nil || string(req["jsonrpc"]) != `"2.0"` {
		return failure(-32600, "Invalid request")
	}
	id = req["id"]
	if id == nil {
		return nil
	}
	var method string
	if json.Unmarshal(req["method"], &method) != nil {
		return failure(-32600, "Invalid method")
	}
	params := Object{}
	if p := req["params"]; p != nil && (json.Unmarshal(p, &params) != nil || params == nil) {
		return failure(-32602, "Invalid parameters")
	}
	var value any
	switch method {
	case "initialize":
		protocol, _ := params["protocolVersion"].(string)
		switch protocol {
		case "2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05":
		default:
			protocol = "2025-11-25"
		}
		value = Object{"protocolVersion": protocol, "capabilities": Object{"tools": Object{}, "resources": Object{}}, "serverInfo": Object{"name": "within-progress", "version": Version}}
	case "ping":
		value = Object{}
	case "tools/list":
		value = Object{"tools": []Object{tool("show_progress", "项目进度"), tool("refresh_progress", "刷新进度"), tool("open_progress_window", "显示悬浮窗")}}
	case "resources/list":
		value = Object{"resources": []Object{resource()}}
	case "resources/templates/list":
		value = Object{"resourceTemplates": []any{}}
	case "resources/read":
		uri, _ := params["uri"].(string)
		switch uri {
		case UI, "ui://within-progress/strip-v1.html", "ui://within-progress/strip-v2.html":
		default:
			return failure(-32602, "Unsupported resource")
		}
		r := resource()
		r["uri"], r["text"] = uri, PanelFor(runtime.GOOS)
		value = Object{"contents": []Object{r}}
	case "tools/call":
		name, _ := params["name"].(string)
		if a, ok := params["arguments"]; ok {
			if args, isMap := a.(Object); !isMap || len(args) != 0 {
				return failure(-32602, "Tool takes no arguments")
			}
		}
		switch name {
		case "show_progress", "refresh_progress", "open_progress_window":
			value = h.call(name)
		default:
			return failure(-32602, "Unsupported tool")
		}
	default:
		return failure(-32601, "Method not found")
	}
	return Object{"jsonrpc": "2.0", "id": id, "result": value}
}
func (h Host) Serve(in io.Reader, out io.Writer) error {
	sc := bufio.NewScanner(in)
	sc.Buffer(make([]byte, 65536), 4<<20)
	encoder := json.NewEncoder(out)
	for sc.Scan() {
		line := bytes.TrimSpace(sc.Bytes())
		if len(line) == 0 {
			continue
		}
		if res := h.Handle(line); res != nil {
			if err := encoder.Encode(res); err != nil {
				return err
			}
		}
	}
	return sc.Err()
}
