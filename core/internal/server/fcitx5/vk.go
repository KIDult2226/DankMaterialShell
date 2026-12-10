package fcitx5

import (
	"fmt"
	"sync"

	"github.com/godbus/dbus/v5"

	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/duxlabs-dev/dux-shell/core/internal/server/pubsub"
)

// The interfaces below are taken from fcitx5 5.1.24
// src/ui/virtualkeyboard/virtualkeyboard.cpp: the panel owns
// org.fcitx.Fcitx5.VirtualKeyboard and fcitx calls the Update*/Notify* methods
// on it, while the panel calls the backend object for keys and candidates.
const (
	vkPanelName    = "org.fcitx.Fcitx5.VirtualKeyboard"
	vkPanelPath    = "/org/fcitx/virtualkeyboard/impanel"
	vkPanelIface   = "org.fcitx.Fcitx5.VirtualKeyboard1"
	vkBackendName  = "org.fcitx.Fcitx5.VirtualKeyboardBackend"
	vkBackendPath  = "/virtualkeyboard"
	vkBackendIface = "org.fcitx.Fcitx5.VirtualKeyboardBackend1"
)

// VKState is what the shell renders above the on-screen keyboard.
type VKState struct {
	Active     bool     `json:"active"`
	Visible    bool     `json:"visible"`
	Preedit    string   `json:"preedit"`
	Caret      int32    `json:"caret"`
	Candidates []string `json:"candidates"`
	Cursor     int32    `json:"cursor"`
	HasPrev    bool     `json:"hasPrev"`
	HasNext    bool     `json:"hasNext"`
	IM         string   `json:"im"`
}

var (
	vkMu       sync.Mutex
	vkBroker   pubsub.Broker[VKState]
	vkConn     *dbus.Conn
	vkExported bool
	vkActive   bool
	vkState    VKState
	vkMode     uint32
)

// VirtualKeyboardAvailable reports whether fcitx5 is running; the panel name is
// only claimed while the shell's keyboard is open.
func VirtualKeyboardAvailable() bool {
	return Running()
}

// VKSubscribe returns a channel of state snapshots for one subscriber.
func VKSubscribe(id string) <-chan VKState {
	return vkBroker.Subscribe(id)
}

// VKUnsubscribe removes a subscriber.
func VKUnsubscribe(id string, ch <-chan VKState) {
	vkBroker.Unsubscribe(id, ch)
}

// VKSnapshot returns the current state.
func VKSnapshot() VKState {
	vkMu.Lock()
	defer vkMu.Unlock()
	return vkState
}

func publishVK() {
	// Caller holds vkMu.
	vkBroker.Publish(vkState)
}

type vkPanel struct{}

// UpdatePreeditArea is called by fcitx with the current preedit text.
func (p *vkPanel) UpdatePreeditArea(text string) *dbus.Error {
	vkMu.Lock()
	vkState.Preedit = text
	publishVK()
	vkMu.Unlock()
	return nil
}

// UpdatePreeditCaret is called with the caret position in the preedit.
func (p *vkPanel) UpdatePreeditCaret(caret int32) *dbus.Error {
	vkMu.Lock()
	vkState.Caret = caret
	publishVK()
	vkMu.Unlock()
	return nil
}

// UpdateCandidateArea carries the candidate page, its paging flags and the
// global cursor index into the candidate list.
func (p *vkPanel) UpdateCandidateArea(candidates []string, hasPrev bool, hasNext bool, pageIndex int32, cursor int32) *dbus.Error {
	vkMu.Lock()
	vkState.Candidates = candidates
	vkState.HasPrev = hasPrev
	vkState.HasNext = hasNext
	vkState.Cursor = cursor
	publishVK()
	vkMu.Unlock()
	return nil
}

// NotifyIMActivated tells the panel which input method became active.
func (p *vkPanel) NotifyIMActivated(name string) *dbus.Error {
	vkMu.Lock()
	vkState.IM = name
	publishVK()
	vkMu.Unlock()
	return nil
}

// NotifyIMDeactivated clears the active input method.
func (p *vkPanel) NotifyIMDeactivated(name string) *dbus.Error {
	vkMu.Lock()
	if vkState.IM == name {
		vkState.IM = ""
	}
	publishVK()
	vkMu.Unlock()
	return nil
}

// NotifyIMListChanged is a no-op hint; the list itself is not sent by fcitx.
func (p *vkPanel) NotifyIMListChanged() *dbus.Error {
	return nil
}

// ShowVirtualKeyboard is fcitx asking the panel to show itself.
func (p *vkPanel) ShowVirtualKeyboard() *dbus.Error {
	vkMu.Lock()
	vkState.Visible = true
	publishVK()
	vkMu.Unlock()
	return nil
}

// HideVirtualKeyboard is fcitx asking the panel to hide itself.
func (p *vkPanel) HideVirtualKeyboard() *dbus.Error {
	vkMu.Lock()
	vkState.Visible = false
	publishVK()
	vkMu.Unlock()
	return nil
}

// SetVKActive claims or releases the panel bus name. The name is only owned
// while the on-screen keyboard is open, so a physical keyboard keeps fcitx's
// normal candidate window untouched.
func SetVKActive(open bool) error {
	vkMu.Lock()
	defer vkMu.Unlock()

	if open == vkActive {
		return nil
	}
	if open {
		return vkActivateLocked()
	}
	vkDeactivateLocked()
	return nil
}

func vkActivateLocked() error {
	if vkConn == nil {
		conn, err := dbus.SessionBus()
		if err != nil {
			return fmt.Errorf("session bus unavailable: %w", err)
		}
		vkConn = conn
	}

	if !vkExported {
		if err := vkConn.Export(&vkPanel{}, dbus.ObjectPath(vkPanelPath), vkPanelIface); err != nil {
			return fmt.Errorf("export panel: %w", err)
		}
		vkExported = true
	}

	reply, err := vkConn.RequestName(vkPanelName, dbus.NameFlagDoNotQueue)
	if err != nil {
		return fmt.Errorf("request %s: %w", vkPanelName, err)
	}
	switch reply {
	case dbus.RequestNameReplyPrimaryOwner, dbus.RequestNameReplyAlreadyOwner:
	default:
		return fmt.Errorf("%s is owned by another process (%d)", vkPanelName, reply)
	}

	vkActive = true
	vkState = VKState{Active: true, Visible: true, Candidates: []string{}}
	publishVK()

	// Tell fcitx the OSK is visible and switch it into limited virtual-keyboard
	// mode; unknown enum values are rejected, so probe and keep the first that
	// works (Limited is preferred, Full is the fallback).
	if vkBackendPresentLocked() {
		vkMode = chooseVKModeLocked()
		_ = vkBackendCallLocked("ProcessVisibilityEvent", true)
	}

	// The kimpanel panel is what makes candidates flow in a classicui session;
	// claim it alongside the VirtualKeyboard panel name.
	kimActivateLocked()
	return nil
}

func chooseVKModeLocked() uint32 {
	for _, mode := range []uint32{1, 0, 2} {
		if err := vkBackendCallLocked("SetVirtualKeyboardFunctionMode", mode); err == nil {
			return mode
		}
	}
	log.Warnf("fcitx5 virtual keyboard backend rejected every function mode")
	return 0
}

func vkDeactivateLocked() {
	kimDeactivateLocked()
	if vkConn != nil {
		_, _ = vkConn.ReleaseName(vkPanelName)
		if vkBackendPresentLocked() {
			_ = vkBackendCallLocked("ProcessVisibilityEvent", false)
		}
	}
	vkActive = false
	vkState = VKState{Candidates: []string{}}
	publishVK()
}

// vkBackendPresentLocked reports whether fcitx5's VirtualKeyboard UI is
// resumed. With classicui it is not, and calling the backend would only log
// errors; the panel name is still owned so a UI switch picks it up.
func vkBackendPresentLocked() bool {
	if vkConn == nil {
		return false
	}
	var owner string
	err := vkConn.BusObject().Call("org.freedesktop.DBus.GetNameOwner", 0, vkBackendName).Store(&owner)
	return err == nil && owner != ""
}

func vkBackendCallLocked(method string, args ...any) error {
	if vkConn == nil {
		return fmt.Errorf("no session bus")
	}
	obj := vkConn.Object(vkBackendName, dbus.ObjectPath(vkBackendPath))
	call := obj.Call(vkBackendIface+"."+method, 0, args...)
	if call.Err != nil {
		return call.Err
	}
	return nil
}

// VKSelectCandidate selects the candidate at a global index. Kimpanel is
// preferred because it works with any fcitx UI; the VirtualKeyboard backend is
// the fallback for a session that runs that UI.
func VKSelectCandidate(index int32) error {
	vkMu.Lock()
	active := vkActive
	kim := kimOwned
	vkMu.Unlock()
	if !active {
		return fmt.Errorf("virtual keyboard is not active")
	}
	if kim {
		return kimSelectCandidate(index)
	}
	vkMu.Lock()
	defer vkMu.Unlock()
	return vkBackendCallLocked("SelectCandidate", index)
}

// VKPrevPage pages the candidate list back.
func VKPrevPage() error {
	vkMu.Lock()
	active := vkActive
	kim := kimOwned
	vkMu.Unlock()
	if !active {
		return fmt.Errorf("virtual keyboard is not active")
	}
	if kim {
		return kimPrevPage()
	}
	vkMu.Lock()
	defer vkMu.Unlock()
	return vkBackendCallLocked("PrevPage")
}

// VKNextPage pages the candidate list forward.
func VKNextPage() error {
	vkMu.Lock()
	active := vkActive
	kim := kimOwned
	vkMu.Unlock()
	if !active {
		return fmt.Errorf("virtual keyboard is not active")
	}
	if kim {
		return kimNextPage()
	}
	vkMu.Lock()
	defer vkMu.Unlock()
	return vkBackendCallLocked("NextPage")
}

// VKProcessKey forwards one key event to fcitx's own virtual-keyboard backend.
// It is only meaningful when that UI is active; with kimpanel the shell types
// through zwp_virtual_keyboard_v1 instead, so a missing backend is not an error.
func VKProcessKey(keyval, keycode, state uint32, isRelease bool) error {
	vkMu.Lock()
	defer vkMu.Unlock()
	if !vkActive {
		return fmt.Errorf("virtual keyboard is not active")
	}
	if !vkBackendPresentLocked() {
		return nil
	}
	return vkBackendCallLocked("ProcessKeyEvent", keyval, keycode, state, isRelease, uint32(0))
}
