package fcitx5

import "testing"

func resetKimForTest() {
	vkMu.Lock()
	defer vkMu.Unlock()
	vkState = VKState{}
	kimPreeditShown = false
	kimLookupShown = false
	kimAuxVisible = false
	kimAuxText = ""
	kimCandidateOffset = 0
}

func TestKimSetLookupTablePlain(t *testing.T) {
	resetKimForTest()
	p := &kimPanelV2{}
	if err := p.SetLookupTable(
		[]string{"1.", "2."}, []string{"你好", "拟好"}, []string{"", ""},
		true, false, 1, 0,
	); err != nil {
		t.Fatal(err)
	}
	s := VKSnapshot()
	if len(s.Candidates) != 2 || s.Candidates[0] != "你好" {
		t.Fatalf("candidates: %+v", s)
	}
	if s.Cursor != 1 || !s.HasPrev || s.HasNext {
		t.Fatalf("paging flags: %+v", s)
	}
	if !s.Visible {
		t.Fatal("candidate table must make the panel visible")
	}
}

func TestKimSetLookupTableStripsAuxRow(t *testing.T) {
	resetKimForTest()
	v1 := &kimPanelV1{}
	_ = v1.UpdateAux("拼", "")
	_ = v1.ShowAux(true)

	p := &kimPanelV2{}
	// fcitx prepends the aux row and offsets the cursor by one.
	if err := p.SetLookupTable(
		[]string{"", "1.", "2."}, []string{"拼", "你好", "拟好"}, []string{"", "", ""},
		false, true, 2, 0,
	); err != nil {
		t.Fatal(err)
	}
	s := VKSnapshot()
	if len(s.Candidates) != 2 || s.Candidates[0] != "你好" {
		t.Fatalf("aux row not stripped: %+v", s.Candidates)
	}
	if s.Cursor != 1 {
		t.Fatalf("cursor not rebased: %d", s.Cursor)
	}
	if kimCandidateOffset != 1 {
		t.Fatalf("offset not recorded")
	}
}

func TestKimPreeditAndVisibility(t *testing.T) {
	resetKimForTest()
	p := &kimPanelV1{}
	if err := p.UpdatePreeditText("ni", ""); err != nil {
		t.Fatal(err)
	}
	if s := VKSnapshot(); s.Preedit != "ni" || !s.Visible {
		t.Fatalf("preedit state: %+v", s)
	}
	if err := p.ShowLookupTable(true); err != nil {
		t.Fatal(err)
	}
	if err := p.UpdatePreeditCaret(2); err != nil {
		t.Fatal(err)
	}
	if s := VKSnapshot(); s.Caret != 2 || !s.Visible {
		t.Fatalf("caret state: %+v", s)
	}
	if err := p.ShowPreedit(false); err != nil {
		t.Fatal(err)
	}
	if err := p.ShowLookupTable(false); err != nil {
		t.Fatal(err)
	}
	if s := VKSnapshot(); s.Visible {
		t.Fatalf("panel still visible after both areas hid: %+v", s)
	}
}

func TestKimUpdatePropertyParsesIM(t *testing.T) {
	resetKimForTest()
	p := &kimPanelV1{}
	if err := p.UpdateProperty("/Fcitx/im:rime:中州韵::"); err != nil {
		t.Fatal(err)
	}
	if s := VKSnapshot(); s.IM != "rime" {
		t.Fatalf("im not parsed: %q", s.IM)
	}
}
