//go:build !darwin

package installer

import (
	"errors"
	"os"
)

func verifySource(path string) error {
	stat, err := os.Lstat(path)
	if err != nil || !stat.Mode().IsRegular() || stat.Size() == 0 {
		return errors.New("无法核对程序文件")
	}
	return nil
}
