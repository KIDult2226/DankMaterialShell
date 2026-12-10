// Package virtualkeyboard exposes the compositor's virtual keyboard to the
// shell over IPC, so the on-screen keyboard can type without ydotool.
package virtualkeyboard

import (
	"fmt"

	"github.com/duxlabs-dev/dux-go/ipc"
	vk "github.com/duxlabs-dev/dux-shell/core/internal/wayland/virtualkeyboard"
)

// Capability reports whether the compositor supports the protocol.
func Capability() bool {
	return vk.Available()
}

// HandleRequest serves the virtualKeyboard.* methods.
func HandleRequest(conn *ipc.ConnWriter, req ipc.Request) {
	result, err := dispatch(req)
	if err != nil {
		conn.RespondError(req.ID, err.Error())
		return
	}
	conn.Respond(req.ID, result)
}

func dispatch(req ipc.Request) (any, error) {
	switch req.Method {
	case "virtualKeyboard.supported":
		return map[string]any{"supported": vk.Available()}, nil
	case "virtualKeyboard.key":
		code, ok := req.Get[float64]("keycode")
		if !ok || code <= 0 {
			return nil, fmt.Errorf("keycode is required and must be positive")
		}
		action, _ := req.Get[string]("action")
		if action == "" {
			action = string(vk.Tap)
		}
		service, err := vk.Shared()
		if err != nil {
			return nil, err
		}
		if err := service.Key(uint32(code), vk.KeyAction(action)); err != nil {
			return nil, err
		}
		return map[string]any{"ok": true}, nil
	case "virtualKeyboard.releaseAll":
		service, err := vk.Shared()
		if err != nil {
			return nil, err
		}
		if err := service.ReleaseAll(); err != nil {
			return nil, err
		}
		return map[string]any{"ok": true}, nil
	default:
		return nil, fmt.Errorf("unknown method: %s", req.Method)
	}
}
