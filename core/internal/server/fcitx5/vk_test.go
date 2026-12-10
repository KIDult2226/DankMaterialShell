package fcitx5

import (
	"os"
	"testing"
	"time"

	"github.com/godbus/dbus/v5"
)

func resetVKForTest() {
	vkMu.Lock()
	defer vkMu.Unlock()
	vkState = VKState{}
	vkActive = false
}

func TestVKPanelStateTransitions(t *testing.T) {
	resetVKForTest()
	p := &vkPanel{}

	if err := p.UpdatePreeditArea("nihao"); err != nil {
		t.Fatalf("preedit: %v", err)
	}
	if err := p.UpdatePreeditCaret(3); err != nil {
		t.Fatalf("caret: %v", err)
	}
	if err := p.UpdateCandidateArea([]string{"你好", "拟好"}, true, false, 0, 1); err != nil {
		t.Fatalf("candidates: %v", err)
	}
	if err := p.NotifyIMActivated("pinyin"); err != nil {
		t.Fatalf("im: %v", err)
	}
	if err := p.ShowVirtualKeyboard(); err != nil {
		t.Fatalf("show: %v", err)
	}

	state := VKSnapshot()
	if state.Preedit != "nihao" || state.Caret != 3 {
		t.Fatalf("preedit state wrong: %+v", state)
	}
	if len(state.Candidates) != 2 || state.Cursor != 1 || !state.HasPrev || state.HasNext {
		t.Fatalf("candidate state wrong: %+v", state)
	}
	if state.IM != "pinyin" || !state.Visible {
		t.Fatalf("im/visibility wrong: %+v", state)
	}

	if err := p.NotifyIMDeactivated("other"); err != nil {
		t.Fatalf("deactivate other: %v", err)
	}
	if VKSnapshot().IM != "pinyin" {
		t.Fatalf("deactivating another IM must keep the active one")
	}
	if err := p.NotifyIMDeactivated("pinyin"); err != nil {
		t.Fatalf("deactivate: %v", err)
	}
	if VKSnapshot().IM != "" {
		t.Fatalf("active IM was not cleared")
	}
	if err := p.HideVirtualKeyboard(); err != nil {
		t.Fatalf("hide: %v", err)
	}
	if VKSnapshot().Visible {
		t.Fatalf("hide did not update visibility")
	}
}

func TestVKPanelPublishesSnapshots(t *testing.T) {
	resetVKForTest()
	id := "test-vk"
	ch := VKSubscribe(id)
	defer VKUnsubscribe(id, ch)

	p := &vkPanel{}
	if err := p.UpdatePreeditArea("a"); err != nil {
		t.Fatal(err)
	}
	select {
	case state := <-ch:
		if state.Preedit != "a" {
			t.Fatalf("unexpected state: %+v", state)
		}
	case <-time.After(time.Second):
		t.Fatal("no snapshot published")
	}
}

func nameOwner(conn *dbus.Conn, name string) (string, error) {
	var owner string
	err := conn.BusObject().Call("org.freedesktop.DBus.GetNameOwner", 0, name).Store(&owner)
	return owner, err
}

// Requires a live session bus; the panel owns the name only while active.
func TestVKNameClaimedOnlyWhileActive(t *testing.T) {
	if os.Getenv("DBUS_SESSION_BUS_ADDRESS") == "" {
		t.Skip("no session bus")
	}
	conn, err := dbus.SessionBus()
	if err != nil {
		t.Skipf("session bus: %v", err)
	}
	if owner, err := nameOwner(conn, vkPanelName); err == nil && owner != "" {
		t.Skipf("%s already owned by %s", vkPanelName, owner)
	}

	resetVKForTest()
	if err := SetVKActive(true); err != nil {
		t.Fatalf("activate: %v", err)
	}
	owner, err := nameOwner(conn, vkPanelName)
	if err != nil || owner == "" {
		t.Fatalf("panel name not claimed: %v (owner %q)", err, owner)
	}

	// fcitx calls these on the panel object; verify the exported signatures.
	call := conn.Object(vkPanelName, dbus.ObjectPath(vkPanelPath)).Call(
		vkPanelIface+".UpdatePreeditArea", 0, "ceshi")
	if call.Err != nil {
		t.Fatalf("dcall UpdatePreeditArea: %v", call.Err)
	}
	if VKSnapshot().Preedit != "ceshi" {
		t.Fatalf("exported method did not update state")
	}

	// Exercise the exact wire signatures fcitx uses: as, b, b, i, i for the
	// candidate page and i for the caret.
	panel := conn.Object(vkPanelName, dbus.ObjectPath(vkPanelPath))
	if call := panel.Call(vkPanelIface+".UpdateCandidateArea", 0,
		[]string{"候选一", "候选二"}, true, false, int32(0), int32(1)); call.Err != nil {
		t.Fatalf("UpdateCandidateArea signature rejected: %v", call.Err)
	}
	if call := panel.Call(vkPanelIface+".UpdatePreeditCaret", 0, int32(2)); call.Err != nil {
		t.Fatalf("UpdatePreeditCaret signature rejected: %v", call.Err)
	}
	if call := panel.Call(vkPanelIface+".ShowVirtualKeyboard", 0); call.Err != nil {
		t.Fatalf("ShowVirtualKeyboard rejected: %v", call.Err)
	}
	state := VKSnapshot()
	if len(state.Candidates) != 2 || state.Cursor != 1 || !state.HasPrev || !state.Visible {
		t.Fatalf("candidate/visibility state wrong: %+v", state)
	}

	if err := SetVKActive(false); err != nil {
		t.Fatalf("deactivate: %v", err)
	}
	if owner, err := nameOwner(conn, vkPanelName); err == nil && owner != "" {
		t.Fatalf("panel name still owned after release: %s", owner)
	}
}
