//go:build !windows

package main

// Chỉ để phát triển và chạy test trên Linux. Bản cho Linux là code/cakiem.sh.

import (
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"syscall"
	"time"

	"golang.org/x/sys/unix"
)

const exeSuffix = ""

func localData() string {
	if d := os.Getenv("LOCALAPPDATA"); d != "" {
		return d
	}
	h, _ := os.UserHomeDir()
	return filepath.Join(h, ".local", "share", "cakiem-win-dev")
}

func enableVT()              {}
func hideWindow(_ *exec.Cmd) {}

func spawnDetached(cmd *exec.Cmd) error {
	cmd.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	if err := cmd.Start(); err != nil {
		return err
	}
	return cmd.Process.Release()
}

func processAlive(pid int) bool { return syscall.Kill(pid, 0) != syscall.ESRCH }

func lockFile(path string) (func(), bool) {
	_ = os.MkdirAll(filepath.Dir(path), 0o700)
	f, err := os.OpenFile(path, os.O_CREATE|os.O_RDWR, 0o600)
	if err != nil {
		return nil, false
	}
	if syscall.Flock(int(f.Fd()), syscall.LOCK_EX|syscall.LOCK_NB) != nil {
		f.Close()
		return nil, false
	}
	return func() { f.Close() }, true
}

func pendingInput(wait time.Duration) bool {
	n, _ := unix.Poll([]unix.PollFd{{Fd: 0, Events: unix.POLLIN}}, int(wait.Milliseconds()))
	return n > 0
}

func toast(title, text, link string) error {
	f, err := os.OpenFile(filepath.Join(home(), "toast.log"), os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0o600)
	if err != nil {
		return err
	}
	defer f.Close()
	_, err = f.WriteString(title + " | " + text + " | " + link + "\n")
	return err
}

var errOnlyWindows = errors.New("chỉ có trên Windows")

func pickFolder() (string, error) { return "", errOnlyWindows }
func register(string) error       { return nil }
func unregister() error           { return nil }
func removeProgram() error        { return os.Remove(installedExe()) }
func installClaude() error        { return errOnlyWindows }
func installGit() error           { return errOnlyWindows }
