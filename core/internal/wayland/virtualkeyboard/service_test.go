package virtualkeyboard

import (
	"os"
	"testing"
)

func TestAvailable(t *testing.T) {
	if os.Getenv("WAYLAND_DISPLAY") == "" {
		t.Skip("no Wayland session")
	}
	Reset()
	if !Available() {
		t.Fatal("niri should expose zwp_virtual_keyboard_manager_v1")
	}
}

func TestRejectsInvalidKey(t *testing.T) {
	if os.Getenv("WAYLAND_DISPLAY") == "" {
		t.Skip("no Wayland session")
	}
	Reset()
	service, err := Shared()
	if err != nil {
		t.Fatalf("open: %v", err)
	}
	defer func() {
		service.Close()
		Reset()
	}()

	if err := service.Key(0, Tap); err == nil {
		t.Fatal("keycode 0 must be rejected before touching the compositor")
	}
	if err := service.Key(30, KeyAction("presss")); err == nil {
		t.Fatal("unknown action must be rejected")
	}
	// ReleaseAll with nothing held is a no-op.
	if err := service.ReleaseAll(); err != nil {
		t.Fatalf("releaseAll: %v", err)
	}
}
