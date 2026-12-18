// Package virtualkeyboard drives the compositor's zwp_virtual_keyboard_v1
// protocol, giving the shell an on-screen keyboard without ydotool or any
// input-device access.
package virtualkeyboard

import (
	"fmt"
	"sync"

	wlclient "github.com/duxlabs-dev/dux-go/wayland/client"
	"github.com/duxlabs-dev/dux-shell/core/internal/proto/virtual_keyboard"
	"github.com/duxlabs-dev/dux-shell/core/internal/wayland/keymap"
)

// KeyAction is what to do with one key code.
type KeyAction string

const (
	Press   KeyAction = "press"
	Release KeyAction = "release"
	Tap     KeyAction = "tap"

	// xkb state codes used by vk.Key.
	stateReleased = 0
	statePressed  = 1
)

// Service owns a persistent virtual-keyboard object so that a key can be held
// across calls (Shift, Ctrl, multi-touch rollover) and released later.
type Service struct {
	mu      sync.Mutex
	display *wlclient.Display
	vk      *virtual_keyboard.ZwpVirtualKeyboardV1
	pressed map[uint32]struct{}
	time    uint32
	closed  bool
}

var (
	globalMu  sync.Mutex
	global    *Service
	globalErr error
	probed    bool
	available bool
)

// Available reports whether the compositor exposes
// zwp_virtual_keyboard_manager_v1. It probes once; the probe does not keep a
// connection.
func Available() bool {
	globalMu.Lock()
	defer globalMu.Unlock()
	if probed {
		return available
	}
	probed = true

	display, err := wlclient.Connect("")
	if err != nil {
		return false
	}
	defer display.Destroy()

	registry, err := display.GetRegistry()
	if err != nil {
		return false
	}
	found := false
	registry.SetGlobalHandler(func(e wlclient.RegistryGlobalEvent) {
		if e.Interface == virtual_keyboard.ZwpVirtualKeyboardManagerV1InterfaceName {
			found = true
		}
	})
	if err := display.Roundtrip(); err != nil {
		return false
	}
	available = found
	return available
}

// Shared returns the process-wide keyboard service, opening it on first use.
func Shared() (*Service, error) {
	globalMu.Lock()
	defer globalMu.Unlock()
	if global != nil && !global.closed {
		return global, nil
	}
	if globalErr != nil && global == nil {
		// Retry after a compositor restart only when the previous attempt failed
		// before the service existed.
		globalErr = nil
	}
	s, err := open()
	if err != nil {
		globalErr = err
		return nil, err
	}
	global = s
	return s, nil
}

func open() (*Service, error) {
	display, err := wlclient.Connect("")
	if err != nil {
		return nil, fmt.Errorf("wayland connect: %w", err)
	}

	s := &Service{display: display, pressed: map[uint32]struct{}{}}
	ctx := display.Context()

	registry, err := display.GetRegistry()
	if err != nil {
		display.Destroy()
		return nil, fmt.Errorf("get registry: %w", err)
	}

	var (
		manager *virtual_keyboard.ZwpVirtualKeyboardManagerV1
		seat    *wlclient.Seat
		bindErr error
	)
	bind := func(name uint32, iface string, version uint32, proxy wlclient.Proxy) {
		if err := registry.Bind(name, iface, version, proxy); err != nil && bindErr == nil {
			bindErr = fmt.Errorf("bind %s: %w", iface, err)
		}
	}
	registry.SetGlobalHandler(func(e wlclient.RegistryGlobalEvent) {
		switch e.Interface {
		case virtual_keyboard.ZwpVirtualKeyboardManagerV1InterfaceName:
			manager = virtual_keyboard.NewZwpVirtualKeyboardManagerV1(ctx)
			bind(e.Name, e.Interface, e.Version, manager)
		case "wl_seat":
			if seat != nil {
				return
			}
			seat = wlclient.NewSeat(ctx)
			bind(e.Name, e.Interface, e.Version, seat)
		}
	})

	if err := display.Roundtrip(); err != nil {
		display.Destroy()
		return nil, fmt.Errorf("registry roundtrip: %w", err)
	}
	if bindErr != nil {
		display.Destroy()
		return nil, bindErr
	}
	if manager == nil {
		display.Destroy()
		return nil, fmt.Errorf("compositor does not support zwp_virtual_keyboard_manager_v1")
	}
	if seat == nil {
		display.Destroy()
		return nil, fmt.Errorf("no seat available")
	}

	keyboard, err := seat.GetKeyboard()
	if err != nil {
		display.Destroy()
		return nil, fmt.Errorf("get keyboard: %w", err)
	}
	defer keyboard.Release()

	var seatKeymap *wlclient.KeyboardKeymapEvent
	keyboard.SetKeymapHandler(func(e wlclient.KeyboardKeymapEvent) {
		if seatKeymap == nil {
			seatKeymap = &e
		}
	})
	if err := display.Roundtrip(); err != nil {
		display.Destroy()
		return nil, fmt.Errorf("keymap roundtrip: %w", err)
	}
	if seatKeymap == nil || seatKeymap.Format != keymap.FormatXkbV1 {
		display.Destroy()
		return nil, fmt.Errorf("no xkb keymap from seat")
	}

	vk, err := manager.CreateVirtualKeyboard(seat)
	if err != nil {
		display.Destroy()
		return nil, fmt.Errorf("create virtual keyboard: %w", err)
	}
	if err := vk.Keymap(keymap.FormatXkbV1, seatKeymap.Fd, seatKeymap.Size); err != nil {
		display.Destroy()
		return nil, fmt.Errorf("set keymap: %w", err)
	}
	s.vk = vk
	if err := display.Roundtrip(); err != nil {
		display.Destroy()
		return nil, fmt.Errorf("vk roundtrip: %w", err)
	}
	return s, nil
}

// Key sends one key event. keycode is the Linux evdev code (as in
// /usr/include/linux/input-event-codes.h), matching what the key layouts use.
func (s *Service) Key(keycode uint32, action KeyAction) error {
	if keycode == 0 {
		return fmt.Errorf("invalid keycode 0")
	}
	if action == "" {
		action = Tap
	}

	s.mu.Lock()
	defer s.mu.Unlock()
	if s.closed || s.vk == nil {
		return fmt.Errorf("virtual keyboard is not open")
	}

	switch action {
	case Press:
		return s.pressLocked(keycode)
	case Release:
		return s.releaseLocked(keycode)
	case Tap:
		if err := s.pressLocked(keycode); err != nil {
			return err
		}
		return s.releaseLocked(keycode)
	default:
		return fmt.Errorf("unknown action %q", action)
	}
}

func (s *Service) pressLocked(keycode uint32) error {
	s.time++
	if err := s.vk.Key(s.time, keycode, statePressed); err != nil {
		return fmt.Errorf("press %d: %w", keycode, err)
	}
	s.pressed[keycode] = struct{}{}
	return s.display.Roundtrip()
}

func (s *Service) releaseLocked(keycode uint32) error {
	s.time++
	if err := s.vk.Key(s.time, keycode, stateReleased); err != nil {
		return fmt.Errorf("release %d: %w", keycode, err)
	}
	delete(s.pressed, keycode)
	return s.display.Roundtrip()
}

// ReleaseAll releases every key still held, newest first.
func (s *Service) ReleaseAll() error {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.releaseAllLocked()
}

func (s *Service) releaseAllLocked() error {
	if s.closed || s.vk == nil {
		return nil
	}
	var firstErr error
	keys := make([]uint32, 0, len(s.pressed))
	for k := range s.pressed {
		keys = append(keys, k)
	}
	for i := len(keys) - 1; i >= 0; i-- {
		if err := s.releaseLocked(keys[i]); err != nil && firstErr == nil {
			firstErr = err
		}
	}
	return firstErr
}

// Close releases all keys and tears the connection down.
func (s *Service) Close() {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.closed {
		return
	}
	_ = s.releaseAllLocked()
	s.closed = true
	if s.vk != nil {
		_ = s.vk.Destroy()
	}
	if s.display != nil {
		_ = s.display.Destroy()
	}
}

// Reset drops the cached shared service so a compositor restart is picked up.
func Reset() {
	globalMu.Lock()
	defer globalMu.Unlock()
	if global != nil {
		global.Close()
	}
	global = nil
	globalErr = nil
	probed = false
	available = false
}
