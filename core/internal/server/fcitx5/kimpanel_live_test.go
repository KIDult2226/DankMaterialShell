package fcitx5

import (
	"os"
	"os/exec"
	"strings"
	"testing"
	"time"

	"github.com/godbus/dbus/v5"

	vkwayland "github.com/duxlabs-dev/dux-shell/core/internal/wayland/virtualkeyboard"
)

// Live check against the running fcitx5. It claims the panel name, types pinyin
// through zwp_virtual_keyboard_v1 (preedit only, cancelled with Escape) and
// asserts that fcitx pushes a real candidate table to the panel. Opt-in because
// it injects keystrokes into the focused window.
func TestKimpanelLiveCandidates(t *testing.T) {
	if os.Getenv("DMS_TEST_FCITX_KIMPANEL") != "1" {
		t.Skip("set DMS_TEST_FCITX_KIMPANEL=1 to drive the live fcitx5")
	}
	if os.Getenv("WAYLAND_DISPLAY") == "" {
		t.Skip("no Wayland session")
	}
	// Only type when a Chinese IM is active; otherwise letters would be
	// committed into the focused window instead of staying in preedit.
	conn, err := dbus.SessionBus()
	if err != nil {
		t.Skipf("session bus: %v", err)
	}
	var im string
	if err := conn.Object("org.fcitx.Fcitx5", "/controller").
		Call("org.fcitx.Fcitx.Controller1.CurrentInputMethod", 0).Store(&im); err != nil {
		t.Skipf("current IM: %v", err)
	}
	if im == "" || im == "keyboard" {
		t.Skipf("active input method %q would commit plain text", im)
	}

	// fcitx only resumes its kimpanel / virtualkeyboard UI when that UI is the
	// selected one; with classicui the addon is loaded but never owns its name,
	// so there is no candidate stream to receive.
	var ui string
	if err := conn.Object("org.fcitx.Fcitx5", "/controller").
		Call("org.fcitx.Fcitx.Controller1.CurrentUI", 0).Store(&ui); err != nil {
		t.Skipf("current UI: %v", err)
	}
	if ui != "kimpanel" && ui != "virtualkeyboard" {
		t.Skipf("fcitx UI is %q; kimpanel/virtualkeyboard must be selected for live candidates", ui)
	}

	resetVKForTest()
	kimDeactivateLocked()
	if err := SetVKActive(true); err != nil {
		t.Fatalf("activate: %v", err)
	}
	active := true
	defer func() {
		if active {
			_ = SetVKActive(false)
		}
	}()

	deadline := time.Now().Add(2 * time.Second)
	for time.Now().Before(deadline) {
		if owner, err := nameOwner(conn, kimName); err == nil && owner != "" {
			break
		}
		time.Sleep(50 * time.Millisecond)
	}
	if owner, err := nameOwner(conn, kimName); err != nil || owner == "" {
		t.Fatalf("panel name not claimed: %v (owner %q)", err, owner)
	}

	svc, err := vkwayland.Shared()
	if err != nil {
		t.Fatalf("wayland keyboard: %v", err)
	}
	typeKeys := func() {
		// n i h a o — pinyin stays in preedit until a candidate is chosen.
		for _, code := range []uint32{49, 23, 35, 30, 24} {
			if err := svc.Key(code, vkwayland.Tap); err != nil {
				t.Fatalf("type key %d: %v", code, err)
			}
			time.Sleep(60 * time.Millisecond)
		}
	}

	typeKeys()
	waitFor := func() (VKState, bool) {
		until := time.Now().Add(3 * time.Second)
		for time.Now().Before(until) {
			if s := VKSnapshot(); len(s.Candidates) > 0 {
				return s, true
			}
			time.Sleep(50 * time.Millisecond)
		}
		return VKSnapshot(), false
	}

	state, ok := waitFor()
	if !ok {
		// Focus may not be an input field: bring up a terminal for the probe.
		term := ""
		for _, candidate := range []string{"foot", "alacritty", "kitty", "wezterm"} {
			if path, err := exec.LookPath(candidate); err == nil {
				term = path
				break
			}
		}
		if term == "" {
			t.Fatalf("no candidates and no terminal to focus: %+v", state)
		}
		if err := exec.Command("niri", "msg", "action", "spawn", "--", term).Run(); err != nil {
			t.Fatalf("spawn terminal: %v (no candidates on the focused window: %+v)", err, state)
		}
		time.Sleep(2 * time.Second)
		typeKeys()
		state, ok = waitFor()
		if ok {
			// The spawned terminal is focused; close it so the probe leaves no
			// window behind.
			_ = svc.Key(1, vkwayland.Tap)
			_ = exec.Command("niri", "msg", "action", "close-window").Run()
		}
	}

	// Escape cancels the preedit so nothing is committed.
	_ = svc.Key(1, vkwayland.Tap)
	_ = svc.ReleaseAll()

	if !ok {
		t.Fatalf("fcitx pushed no candidates; state=%+v preedit=%q", state, state.Preedit)
	}
	t.Logf("live candidates: im=%q preedit=%q cursor=%d prev=%v next=%v candidates=%v",
		state.IM, state.Preedit, state.Cursor, state.HasPrev, state.HasNext, state.Candidates)
	if state.Preedit == "" && len(state.Candidates) == 0 {
		t.Fatal("state empty")
	}

	if err := SetVKActive(false); err != nil {
		t.Fatalf("deactivate: %v", err)
	}
	active = false
	if owner, err := nameOwner(conn, kimName); err == nil && strings.TrimSpace(owner) != "" {
		t.Fatalf("panel name still owned after release: %s", owner)
	}
}
