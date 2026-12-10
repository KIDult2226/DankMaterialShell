package virtualkeyboard

import (
	"testing"

	"github.com/duxlabs-dev/dux-go/ipc"
)

func TestSupportedReportsCompositorCapability(t *testing.T) {
	result, err := dispatch(ipc.Request{Method: "virtualKeyboard.supported"})
	if err != nil {
		t.Fatalf("supported: %v", err)
	}
	if _, ok := result.(map[string]any)["supported"]; !ok {
		t.Fatalf("unexpected result: %#v", result)
	}
}

func TestKeyRequiresKeycode(t *testing.T) {
	if _, err := dispatch(ipc.Request{Method: "virtualKeyboard.key", Params: map[string]any{}}); err == nil {
		t.Fatal("missing keycode must fail before opening a Wayland connection")
	}
	if _, err := dispatch(ipc.Request{Method: "virtualKeyboard.key", Params: map[string]any{"keycode": 0.0}}); err == nil {
		t.Fatal("keycode 0 must fail")
	}
}

func TestUnknownMethod(t *testing.T) {
	if _, err := dispatch(ipc.Request{Method: "virtualKeyboard.nope"}); err == nil {
		t.Fatal("unknown method must fail")
	}
}
