package fcitx5

import (
	"testing"

	"github.com/duxlabs-dev/dux-go/ipc"
)

func TestDispatchVKStateAndActivation(t *testing.T) {
	resetVKForTest()

	state, err := dispatch(ipc.Request{Method: "fcitx5.vkState"})
	if err != nil {
		t.Fatalf("vkState: %v", err)
	}
	if _, ok := state.(VKState); !ok {
		t.Fatalf("unexpected state type: %#v", state)
	}

	// Deactivating an already inactive keyboard is a no-op and must not need the
	// fcitx backend object.
	if _, err := dispatch(ipc.Request{Method: "fcitx5.vkSetActive", Params: map[string]any{"open": false}}); err != nil {
		t.Fatalf("vkSetActive(false): %v", err)
	}

	if _, err := dispatch(ipc.Request{Method: "fcitx5.vkSelectCandidate"}); err == nil {
		t.Fatal("missing index must fail")
	}
}
