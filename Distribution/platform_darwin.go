package main

import (
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"withinprogress/internal/installer"
)

type windowManager struct{ root string }

func (w *windowManager) close() {}
func (w *windowManager) open() error {
	exe, e := os.Executable()
	if e != nil {
		return e
	}
	app := filepath.Dir(filepath.Dir(filepath.Dir(exe)))
	if filepath.Base(app) != "Within Progress.app" {
		return errors.New("安装路径无效")
	}
	if e = exec.Command("/usr/bin/codesign", "--verify", "--strict", app).Run(); e != nil {
		return e
	}
	return exec.Command("/usr/bin/open", "-g", app).Run()
}
func setup(_ installer.Location, _ error) error {
	return errors.New("请双击“安装项目进度.app”")
}
func showWindow(root string) error { return (&windowManager{root: root}).open() }
