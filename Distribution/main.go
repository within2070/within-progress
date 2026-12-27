package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"runtime"
	"time"
	"withinprogress/internal/installer"
	"withinprogress/internal/note"
	"withinprogress/internal/service"
)

func main() {
	if err := run(os.Args[1:]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
func run(args []string) error {
	if len(args) > 1 {
		return errors.New("该命令不接受路径参数")
	}
	mode := ""
	if len(args) == 1 {
		mode = args[0]
	}
	if mode == "--version" {
		fmt.Println(service.Version, runtime.GOOS, runtime.GOARCH)
		return nil
	}
	if mode == "--overlay-snapshot" {
		dir := os.Getenv("WITHIN_PROGRESS_DIR")
		if !filepath.IsAbs(dir) {
			return errors.New("没有选定项目")
		}
		d, e := note.Load(dir)
		if errors.Is(e, note.ErrEmpty) {
			return json.NewEncoder(os.Stdout).Encode(map[string]string{"error": "noChecklist"})
		}
		if e != nil {
			return e
		}
		return json.NewEncoder(os.Stdout).Encode(d)
	}
	if mode == "--mcp" || mode == "--init" || mode == "--snapshot" || mode == "--window" {
		root, e := os.Getwd()
		if e != nil {
			return e
		}
		switch mode {
		case "--mcp":
			windows := windowManager{root: root}
			defer windows.close()
			return (service.Host{Root: root, Open: windows.open}).Serve(os.Stdin, os.Stdout)
		case "--init":
			created, e := note.Init(root, time.Now())
			if e != nil {
				return e
			}
			if created {
				fmt.Println("已新建 PROGRESS.md，请按本项目实际任务填写。")
			} else {
				fmt.Println("已保留原有 PROGRESS.md。")
			}
			return nil
		case "--window":
			return showWindow(root)
		default:
			d, e := note.Load(root)
			if e != nil {
				return e
			}
			d.Project = filepath.Base(root)
			return json.NewEncoder(os.Stdout).Encode(d)
		}
	}
	target, e := installer.Resolve()
	if e == nil && runtime.GOOS != "windows" && os.Geteuid() == 0 {
		e = errors.New("请用当前普通用户运行，无需管理员或 sudo 权限。")
	}
	if mode == "" {
		return setup(target, e)
	}
	if e != nil {
		return e
	}
	switch mode {
	case "--install":
		if e = target.Apply(); e != nil {
			return e
		}
		fmt.Println("安装成功。请重新打开 Codex 并在本机项目开始新对话。")
	case "--check":
		if e = target.Check(); e != nil {
			return e
		}
		fmt.Println("进度服务、程序文件与全局规则检查通过。")
	case "--uninstall":
		if e = target.Remove(); e != nil {
			return e
		}
		fmt.Println("已移除程序与全局进度规则，现有项目便签已保留。")
	default:
		return errors.New("可用选项 --install、--check、--uninstall、--version、--init、--snapshot 或 --mcp")
	}
	return nil
}
