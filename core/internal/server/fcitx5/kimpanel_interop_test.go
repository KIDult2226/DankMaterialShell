package fcitx5

import (
	"os"
	"sync"
	"testing"
	"time"

	"github.com/godbus/dbus/v5"
)

// fakeFcitx plays the fcitx side of the kimpanel protocol: it owns
// org.kde.kimpanel.inputmethod, answers nothing, and records the methods the
// panel sends. This pins the wire contract in both directions without touching
// the user's running fcitx.
type fakeFcitx struct {
	mu       sync.Mutex
	created  bool
	created2 bool
	selected []int32
	pageUp   int
	pageDown int
}

func (f *fakeFcitx) PanelCreated() *dbus.Error {
	f.mu.Lock()
	f.created = true
	f.mu.Unlock()
	return nil
}

func (f *fakeFcitx) PanelCreated2() *dbus.Error {
	f.mu.Lock()
	f.created2 = true
	f.mu.Unlock()
	return nil
}

func (f *fakeFcitx) SelectCandidate(index int32) *dbus.Error {
	f.mu.Lock()
	f.selected = append(f.selected, index)
	f.mu.Unlock()
	return nil
}

func (f *fakeFcitx) LookupTablePageUp() *dbus.Error {
	f.mu.Lock()
	f.pageUp++
	f.mu.Unlock()
	return nil
}

func (f *fakeFcitx) LookupTablePageDown() *dbus.Error {
	f.mu.Lock()
	f.pageDown++
	f.mu.Unlock()
	return nil
}

func TestKimpanelBidirectionalContract(t *testing.T) {
	if os.Getenv("DBUS_SESSION_BUS_ADDRESS") == "" {
		t.Skip("no session bus")
	}
	conn, err := dbus.SessionBus()
	if err != nil {
		t.Skipf("session bus: %v", err)
	}
	if owner, err := nameOwner(conn, kimFcitxName); err == nil && owner != "" {
		t.Skipf("%s is really owned; not starting a fake fcitx", kimFcitxName)
	}
	if owner, err := nameOwner(conn, kimName); err == nil && owner != "" {
		t.Skipf("%s already owned", kimName)
	}

	fake := &fakeFcitx{}
	if err := conn.Export(fake, dbus.ObjectPath(kimFcitxPath), kimIface); err != nil {
		t.Fatalf("export fake: %v", err)
	}
	if err := conn.Export(fake, dbus.ObjectPath(kimFcitxPath), kimIface2); err != nil {
		t.Fatalf("export fake v2: %v", err)
	}
	if reply, err := conn.RequestName(kimFcitxName, dbus.NameFlagDoNotQueue); err != nil || reply != dbus.RequestNameReplyPrimaryOwner {
		t.Fatalf("fake fcitx name: %v (%d)", err, reply)
	}
	defer func() {
		_, _ = conn.ReleaseName(kimFcitxName)
	}()

	resetVKForTest()
	kimDeactivateLocked()
	if err := SetVKActive(true); err != nil {
		t.Fatalf("activate: %v", err)
	}
	activated := true
	defer func() {
		if activated {
			_ = SetVKActive(false)
		}
	}()

	// Wait for the asynchronous PanelCreated announcements.
	deadline := time.Now().Add(2 * time.Second)
	for time.Now().Before(deadline) {
		fake.mu.Lock()
		ready := fake.created && fake.created2
		fake.mu.Unlock()
		if ready {
			break
		}
		conn.BusObject().Call("org.freedesktop.DBus.Peer.Ping", 0)
		time.Sleep(20 * time.Millisecond)
	}
	fake.mu.Lock()
	if !fake.created || !fake.created2 {
		created, created2 := fake.created, fake.created2
		fake.mu.Unlock()
		t.Fatalf("panel did not announce itself: v1=%v v2=%v", created, created2)
	}
	fake.mu.Unlock()

	// fcitx -> panel: aux row first, then the candidate table and preedit, as
	// fcitx's updateInputPanel does.
	panel1 := conn.Object(kimName, dbus.ObjectPath(kimPath))
	if call := panel1.Call(kimIface+".UpdateAux", 0, "拼", ""); call.Err != nil {
		t.Fatalf("UpdateAux: %v", call.Err)
	}
	if call := panel1.Call(kimIface+".ShowAux", 0, true); call.Err != nil {
		t.Fatalf("ShowAux: %v", call.Err)
	}
	panel2 := conn.Object(kimName, dbus.ObjectPath(kimPath))
	if call := panel2.Call(kimIface2+".SetLookupTable", 0,
		[]string{"", "1.", "2."}, []string{"拼", "你好", "拟好"}, []string{"", "", ""},
		false, true, int32(2), int32(0)); call.Err != nil {
		t.Fatalf("SetLookupTable: %v", call.Err)
	}
	if call := panel1.Call(kimIface+".UpdatePreeditText", 0, "pin", ""); call.Err != nil {
		t.Fatalf("UpdatePreeditText: %v", call.Err)
	}
	if call := panel1.Call(kimIface+".ShowPreedit", 0, true); call.Err != nil {
		t.Fatalf("ShowPreedit: %v", call.Err)
	}

	state := VKSnapshot()
	if state.Preedit != "pin" || !state.Visible {
		t.Fatalf("state after panel calls: %+v", state)
	}
	if len(state.Candidates) != 2 || state.Cursor != 1 {
		t.Fatalf("candidates not decoded with aux offset: %+v", state)
	}

	// panel -> fcitx: selection index must carry the aux offset back.
	if err := VKSelectCandidate(0); err != nil {
		t.Fatalf("select: %v", err)
	}
	if err := VKPrevPage(); err != nil {
		t.Fatalf("prev: %v", err)
	}
	if err := VKNextPage(); err != nil {
		t.Fatalf("next: %v", err)
	}

	deadline = time.Now().Add(2 * time.Second)
	for time.Now().Before(deadline) {
		fake.mu.Lock()
		done := len(fake.selected) > 0 && fake.pageUp > 0 && fake.pageDown > 0
		fake.mu.Unlock()
		if done {
			break
		}
		conn.BusObject().Call("org.freedesktop.DBus.Peer.Ping", 0)
		time.Sleep(20 * time.Millisecond)
	}

	fake.mu.Lock()
	selected := append([]int32(nil), fake.selected...)
	pageUp, pageDown := fake.pageUp, fake.pageDown
	fake.mu.Unlock()
	if len(selected) == 0 || selected[0] != 1 {
		t.Fatalf("SelectCandidate did not carry the aux offset: %v", selected)
	}
	if pageUp == 0 || pageDown == 0 {
		t.Fatalf("paging calls missing: up=%d down=%d", pageUp, pageDown)
	}

	// Deactivation releases the panel name so classicui gets candidates back.
	if err := SetVKActive(false); err != nil {
		t.Fatalf("deactivate: %v", err)
	}
	activated = false
	if owner, err := nameOwner(conn, kimName); err == nil && owner != "" {
		t.Fatalf("panel name still owned after release: %s", owner)
	}
}
