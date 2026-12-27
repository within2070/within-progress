package installer

import (
	"errors"
	"os/exec"
	"path/filepath"
)

func verifySource(exe string) error {
	app := filepath.Dir(filepath.Dir(filepath.Dir(exe)))
	if filepath.Base(app) != "Within Progress.app" || filepath.Base(exe) != "WithinService" {
		return errors.New("请从完整的安装应用运行")
	}
	if err := exec.Command("/usr/bin/codesign", "--verify", "--strict", app).Run(); err != nil {
		return errors.New("应用签名验证失败，请重新获取完整安装包")
	}
	return nil
}
