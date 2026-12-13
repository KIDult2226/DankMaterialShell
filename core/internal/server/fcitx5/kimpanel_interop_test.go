package fcitx5

import (
	"os"
	"slices"
	"testing"
	"time"

	"github.com/godbus/dbus/v5"
)

// Use a separate bus peer. Fcitx does not export selection or paging methods.
func TestKimpanelBidirectionalContract(t *testing.T) {
	if os.Getenv("DBUS_SESSION_BUS_ADDRESS") == "" {
		t.Skip("no session bus")
	}
	conn, err := dbus.ConnectSessionBus(dbus.WithSignalHandler(dbus.NewSequentialSignalHandler()))
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close()
	for _, name := range []string{busName, kimFcitxName, kimName, vkPanelName} {
		if owner, err := nameOwner(conn, name); err == nil && owner != "" {
			t.Skipf("%s already owned; run under dbus-run-session", name)
		}
	}
	if reply, err := conn.RequestName(kimFcitxName, dbus.NameFlagDoNotQueue); err != nil || reply != dbus.RequestNameReplyPrimaryOwner {
		t.Fatalf("request Kimpanel input method: %v (%d)", err, reply)
	}
	if err := conn.AddMatchSignal(dbus.WithMatchSender(kimName), dbus.WithMatchObjectPath(kimPath)); err != nil {
		t.Fatal(err)
	}
	signals := make(chan *dbus.Signal, 8)
	conn.Signal(signals)
	expect := func(name string, args ...any) {
		t.Helper()
		deadline := time.After(2 * time.Second)
		for {
			select {
			case sig := <-signals:
				if sig.Path != kimPath {
					continue
				}
				if sig.Name != name || !slices.Equal(sig.Body, args) {
					t.Fatalf("want %s %v, got %s %v", name, args, sig.Name, sig.Body)
				}
				return
			case <-deadline:
				t.Fatalf("did not receive signal %s", name)
			}
		}
	}
	resetVKForTest()
	if err := SetVKActive(true); err != nil {
		t.Fatal(err)
	}
	defer SetVKActive(false)
	expect(kimIface + ".PanelCreated")
	expect(kimIface2 + ".PanelCreated2")

	updates := VKSubscribe(t.Name())
	defer VKUnsubscribe(t.Name(), updates)
	if err := conn.Emit(kimFcitxPath, kimFcitxName+".UpdatePreeditText", "pin", ""); err != nil {
		t.Fatal(err)
	}
	select {
	case state := <-updates:
		if state.Preedit != "pin" || !state.Visible {
			t.Fatalf("preedit not received: %+v", state)
		}
	case <-time.After(2 * time.Second):
		t.Fatal("missing preedit signal")
	}
	panel := conn.Object(kimName, kimPath)
	if err := panel.Call(kimIface2+".SetLookupTable", 0,
		[]string{"", "1.", "2."}, []string{"注", "拼", "品"}, []string{"", "", ""},
		false, true, int32(2), int32(0)).Err; err != nil {
		t.Fatal(err)
	}
	if state := VKSnapshot(); !slices.Equal(state.Candidates, []string{"拼", "品"}) || state.Cursor != 1 {
		t.Fatalf("candidate offset: %+v", state)
	}
	if err := VKSelectCandidate(0); err != nil {
		t.Fatal(err)
	}
	expect(kimIface+".SelectCandidate", int32(1))
	if err := VKNextPage(); err != nil {
		t.Fatal(err)
	}
	expect(kimIface + ".LookupTablePageDown")
	if err := VKPrevPage(); err != nil {
		t.Fatal(err)
	}
	expect(kimIface + ".LookupTablePageUp")
	if err := SetVKActive(false); err != nil {
		t.Fatal(err)
	}
	if owner, err := nameOwner(conn, kimName); err == nil && owner != "" {
		t.Fatalf("classicui still blocked by %s", owner)
	}
	if err := VKSelectCandidate(0); err == nil {
		t.Fatal("a stale tap after close must not select a word")
	}
}
