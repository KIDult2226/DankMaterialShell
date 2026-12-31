package fcitx5

import (
	"slices"
	"testing"

	"github.com/godbus/dbus/v5"
)

func openTestPanel(t *testing.T) *kimPanel {
	t.Helper()
	p := &kimPanel{}
	vkMu.Lock()
	activeKim, vkState = p, VKState{Active: true, Visible: true}
	vkMu.Unlock()
	t.Cleanup(func() {
		vkMu.Lock()
		activeKim, vkState = nil, VKState{}
		vkMu.Unlock()
	})
	return p
}

func (p *kimPanel) receive(name string, args ...any) {
	p.signal(&dbus.Signal{Path: kimFcitxPath, Name: kimFcitxName + "." + name, Body: args})
}

func TestKimSetLookupTable(t *testing.T) {
	p := openTestPanel(t)
	p.receive("UpdateAux", "你好", "")
	for _, tc := range []struct {
		labels []string
		texts  []string
		offset int32
	}{
		{[]string{"", "1.", "2."}, []string{"注", "你好", "拟好"}, 1},
		{[]string{"1.", "2."}, []string{"你好", "拟好"}, 0},
		{[]string{"", ""}, []string{"你好", "拟好"}, 0},
	} {
		if err := p.SetLookupTable(tc.labels, tc.texts, nil, true, false, 1+tc.offset, 0); err != nil {
			t.Fatal(err)
		}
		s := VKSnapshot()
		if !slices.Equal(s.Candidates, []string{"你好", "拟好"}) || !s.Visible || !s.HasPrev || s.HasNext || s.Cursor != 1 || p.offset != tc.offset {
			t.Fatalf("labels %q: %+v, offset %d", tc.labels, s, p.offset)
		}
	}
}

func TestKimPreeditAndVisibility(t *testing.T) {
	p := openTestPanel(t)
	p.receive("UpdatePreeditText", "ni", "")
	p.receive("UpdatePreeditCaret", int32(2))
	if s := VKSnapshot(); s.Preedit != "ni" || s.Caret != 2 || !s.Visible {
		t.Fatalf("preedit state: %+v", s)
	}
	_ = p.SetLookupTable([]string{"1."}, []string{"你"}, nil, false, true, 0, 0)
	p.receive("ShowPreedit", false)
	if s := VKSnapshot(); s.Preedit != "" || s.Caret != 0 || !s.Visible {
		t.Fatalf("table should outlive preedit: %+v", s)
	}
	p.receive("ShowLookupTable", false)
	if s := VKSnapshot(); !s.Visible || s.HasNext || len(s.Candidates) != 0 {
		t.Fatalf("candidate updates hid the keyboard or left candidates: %+v", s)
	}
	if err := (&vkPanel{}).HideVirtualKeyboard(); err != nil {
		t.Fatal(err)
	}
	p.receive("UpdatePreeditText", "x", "")
	if s := VKSnapshot(); s.Visible || s.Preedit != "x" {
		t.Fatalf("candidate updates overrode explicit hide: %+v", s)
	}
}

func TestKimInputModeAndReopen(t *testing.T) {
	p := openTestPanel(t)
	p.receive("UpdateProperty", "/Fcitx/im:rime:中州韵::")
	if s := VKSnapshot(); s.IM != "rime" {
		t.Fatalf("input method: %q", s.IM)
	}
	next := openTestPanel(t)
	next.receive("UpdateProperty", "/Fcitx/im:WeTypeX:fcitx5-wetypex-zh:中文:menu,label=中")
	p.receive("UpdateProperty", "/Fcitx/im:WeTypeX:fcitx5-wetypex-en:English:menu,label=a")
	_ = p.SetLookupTable([]string{"1."}, []string{"old"}, nil, false, false, 0, 0)
	if s := VKSnapshot(); s.IM != "中" || len(s.Candidates) != 0 {
		t.Fatalf("stale panel overwrote new input: %+v", s)
	}
}
