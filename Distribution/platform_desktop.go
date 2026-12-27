//go:build windows || linux

package main

import (
	"bufio"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"runtime"
	"strings"
	"time"
	"withinprogress/internal/installer"
	"withinprogress/internal/overlay"
)

func setup(l installer.Location, err error) error {
	runtime.LockOSThread()
	defer runtime.UnlockOSThread()
	if err != nil {
		_, _ = overlay.Dialog("无法安装", err.Error(), "关闭", "")
		return err
	}
	installed := l.Present()
	if installed {
		if err = l.Check(); err != nil {
			_, _ = overlay.Dialog("原安装已保留", err.Error(), "关闭", "")
			return err
		}
		var confirm bool
		confirm, err = overlay.Dialog("项目进度已安装", "当前账户的 Codex 项目可以使用进度服务。\n\n如需卸载，请先退出 Codex。卸载将移除本工具添加的程序和配置，保留所有项目便签和其他设置。", "卸载…", "完成")
		if err != nil || !confirm {
			return err
		}
		confirm, err = overlay.Dialog("确认卸载", "要移除当前账户的项目进度服务和应用吗？", "卸载", "取消")
		if err != nil || !confirm {
			return err
		}
		err = l.Remove()
	} else {
		text := "为当前账户的本机 Codex 项目安装进度侧栏和悬浮窗。\n\n保存位置\n" + l.Home + "\n\n原有配置会先备份，已有便签会保留。\n首次可写工作时检查便签，完成小目标后更新。"
		confirm, e := overlay.Dialog("安装项目进度", text, "安装", "取消")
		if e != nil || !confirm {
			return e
		}
		err = l.Apply()
	}
	if err != nil {
		_, _ = overlay.Dialog("操作未完成", err.Error(), "关闭", "")
		return err
	}
	if installed {
		_, err = overlay.Dialog("已卸载", "已移除程序与全局规则。原有项目便签已保留。", "完成", "")
	} else {
		_, err = overlay.Dialog("安装完成", "重新打开 Codex，在本机项目开始一项可写任务。\n发送“显示项目进度”，在侧栏点击“显示悬浮窗”。\n\n右键主圈可以调整外观。", "完成", "")
	}
	return err
}

type windowManager struct {
	root string
	pipe io.WriteCloser
}

func (w *windowManager) close() {
	if w.pipe != nil {
		_ = w.pipe.Close()
		w.pipe = nil
	}
}
func (w *windowManager) open() error {
	exe, err := os.Executable()
	if err != nil {
		return err
	}
	child := exec.Command(exe, "--window")
	child.Dir = w.root
	input, err := child.StdinPipe()
	if err != nil {
		return err
	}
	output, err := child.StdoutPipe()
	if err != nil {
		input.Close()
		return err
	}
	if err = child.Start(); err != nil {
		input.Close()
		output.Close()
		return err
	}
	ready := make(chan bool, 1)
	go func() {
		defer output.Close()
		line, _ := bufio.NewReader(output).ReadString('\n')
		ready <- strings.TrimSpace(line) == "READY"
		_, _ = io.Copy(io.Discard, output)
		_ = child.Wait()
	}()
	select {
	case ok := <-ready:
		if ok {
			w.close()
			w.pipe = input
			return nil
		}
	case <-time.After(8 * time.Second):
		_ = child.Process.Kill()
	}
	input.Close()
	return errors.New("无法打开桌面悬浮窗")
}
func showWindow(root string) error {
	runtime.LockOSThread()
	defer runtime.UnlockOSThread()
	l, e := installer.Resolve()
	if e != nil {
		return e
	}
	session, e := overlay.NewSession(root, l.Home, os.Stdin)
	if e != nil {
		return e
	}
	defer session.Close()
	return overlay.Display(session, func() { fmt.Fprintln(os.Stdout, "READY") })
}
