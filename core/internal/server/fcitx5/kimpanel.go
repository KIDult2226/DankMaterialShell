package fcitx5

import (
	"strings"

	"github.com/godbus/dbus/v5"

	"github.com/duxlabs-dev/dux-shell/core/internal/log"
)

// Kimpanel panel side of fcitx5 (src/ui/kimpanel/kimpanel.cpp, 5.1.24).
//
// fcitx owns org.kde.kimpanel.inputmethod and calls the panel's methods at
// org.kde.impanel /org/kde/impanel while a panel owns that name. Holding the
// name makes fcitx treat us as its candidate UI, which is what lets the
// on-screen keyboard render candidates without touching the user's fcitx
// configuration: releasing the name hands everything back to classicui.
const (
	kimName      = "org.kde.impanel"
	kimPath      = "/org/kde/impanel"
	kimIface     = "org.kde.impanel"
	kimIface2    = "org.kde.impanel2"
	kimFcitxName = "org.kde.kimpanel.inputmethod"
	kimFcitxPath = "/kimpanel"
)

var (
	kimOwned        bool
	kimPreeditShown bool
	kimLookupShown  bool
	kimAuxVisible   bool
	kimAuxText      string
	// kimCandidateOffset is 1 while the candidate table's first row is the aux
	// (preedit) row, which fcitx adds when the aux area is non-empty.
	kimCandidateOffset int32
)

// kimPanelV1 is the legacy interface; fcitx addresses every Update*/Show*
// method here as an ordinary method call.
type kimPanelV1 struct{}

func (p *kimPanelV1) UpdatePreeditText(text string, _ string) *dbus.Error {
	vkMu.Lock()
	defer vkMu.Unlock()
	kimPreeditShown = text != ""
	vkState.Preedit = text
	vkState.Visible = kimPreeditShown || kimLookupShown
	publishVK()
	return nil
}

func (p *kimPanelV1) UpdatePreeditCaret(caret int32) *dbus.Error {
	vkMu.Lock()
	defer vkMu.Unlock()
	vkState.Caret = caret
	publishVK()
	return nil
}

func (p *kimPanelV1) ShowPreedit(visible bool) *dbus.Error {
	vkMu.Lock()
	defer vkMu.Unlock()
	kimPreeditShown = visible
	vkState.Visible = kimPreeditShown || kimLookupShown
	publishVK()
	return nil
}

func (p *kimPanelV1) ShowLookupTable(visible bool) *dbus.Error {
	vkMu.Lock()
	defer vkMu.Unlock()
	kimLookupShown = visible
	vkState.Visible = kimPreeditShown || kimLookupShown
	publishVK()
	return nil
}

func (p *kimPanelV1) UpdateLookupTableCursor(cursor int32) *dbus.Error {
	vkMu.Lock()
	defer vkMu.Unlock()
	vkState.Cursor = cursor - kimCandidateOffset
	if vkState.Cursor < 0 {
		vkState.Cursor = 0
	}
	publishVK()
	return nil
}

func (p *kimPanelV1) ShowAux(visible bool) *dbus.Error {
	vkMu.Lock()
	defer vkMu.Unlock()
	kimAuxVisible = visible
	vkState.Visible = kimPreeditShown || kimLookupShown || visible
	publishVK()
	return nil
}

func (p *kimPanelV1) UpdateAux(text string, _ string) *dbus.Error {
	vkMu.Lock()
	defer vkMu.Unlock()
	kimAuxText = text
	publishVK()
	return nil
}

func (p *kimPanelV1) Enable(active bool) *dbus.Error {
	vkMu.Lock()
	defer vkMu.Unlock()
	if !active {
		vkState.IM = ""
	}
	publishVK()
	return nil
}

// UpdateProperty carries status entries like "/Fcitx/im:pinyin:Pinyin::".
func (p *kimPanelV1) UpdateProperty(property string) *dbus.Error {
	vkMu.Lock()
	defer vkMu.Unlock()
	const prefix = "/Fcitx/im:"
	if strings.HasPrefix(property, prefix) {
		rest := property[len(prefix):]
		if idx := strings.IndexByte(rest, ':'); idx > 0 {
			vkState.IM = rest[:idx]
		}
	}
	publishVK()
	return nil
}

func (p *kimPanelV1) RegisterProperties(_ []string) *dbus.Error { return nil }
func (p *kimPanelV1) RemoveProperty(_ string) *dbus.Error       { return nil }
func (p *kimPanelV1) ExecDialog(_ string) *dbus.Error           { return nil }
func (p *kimPanelV1) ExecMenu(_ []string) *dbus.Error           { return nil }
func (p *kimPanelV1) UpdateSpotLocation(_, _ int32) *dbus.Error { return nil }
func (p *kimPanelV1) UpdateScreen(_ int32) *dbus.Error          { return nil }

// kimPanelV2 carries the structured candidate table.
type kimPanelV2 struct{}

// SetLookupTable receives three parallel arrays (labels, texts, attributes),
// paging flags, the cursor index and the layout hint.
func (p *kimPanelV2) SetLookupTable(labels []string, texts []string, attrs []string, hasPrev bool, hasNext bool, cursor int32, layout int32) *dbus.Error {
	_ = labels
	_ = attrs
	_ = layout

	vkMu.Lock()
	defer vkMu.Unlock()

	candidates := texts
	offset := int32(0)
	// fcitx prepends the aux (preedit) row when it is non-empty and offsets the
	// cursor accordingly; strip it so indexes match what the UI shows.
	if kimAuxText != "" && len(texts) > 0 && texts[0] == kimAuxText {
		candidates = texts[1:]
		offset = 1
	}
	kimCandidateOffset = offset

	copied := append([]string(nil), candidates...)
	vkState.Candidates = copied
	vkState.HasPrev = hasPrev
	vkState.HasNext = hasNext
	vkState.Cursor = cursor - offset
	if vkState.Cursor < 0 {
		vkState.Cursor = 0
	}
	vkState.Visible = kimPreeditShown || kimLookupShown || len(copied) > 0
	publishVK()
	return nil
}

func (p *kimPanelV2) SetSpotRect(_, _, _, _ int32) *dbus.Error { return nil }
func (p *kimPanelV2) SetRelativeSpotRect(_, _, _, _ int32) *dbus.Error {
	return nil
}
func (p *kimPanelV2) SetRelativeSpotRectV2(_, _, _, _ int32, _ float64) *dbus.Error {
	return nil
}

var (
	kimV1 = &kimPanelV1{}
	kimV2 = &kimPanelV2{}
)

// kimActivateLocked claims the panel name and announces the panel. Caller
// holds vkMu.
func kimActivateLocked() {
	if vkConn == nil || kimOwned {
		return
	}
	if err := vkConn.Export(kimV1, dbus.ObjectPath(kimPath), kimIface); err != nil {
		log.Warnf("kimpanel: export v1: %v", err)
		return
	}
	if err := vkConn.Export(kimV2, dbus.ObjectPath(kimPath), kimIface2); err != nil {
		log.Warnf("kimpanel: export v2: %v", err)
		return
	}

	reply, err := vkConn.RequestName(kimName, dbus.NameFlagDoNotQueue)
	if err != nil {
		log.Warnf("kimpanel: request %s: %v", kimName, err)
		return
	}
	if reply != dbus.RequestNameReplyPrimaryOwner && reply != dbus.RequestNameReplyAlreadyOwner {
		log.Warnf("kimpanel: %s owned by another process (%d)", kimName, reply)
		return
	}
	kimOwned = true

	// Announce the panel so fcitx registers properties and starts pushing UI
	// updates. Failures are harmless (older fcitx builds).
	_ = kimSend("PanelCreated")
	_ = kimSend2("PanelCreated2")
}

// kimDeactivateLocked releases the name; classicui takes the candidates back
// immediately. Caller holds vkMu.
func kimDeactivateLocked() {
	kimPreeditShown = false
	kimLookupShown = false
	kimAuxVisible = false
	kimAuxText = ""
	kimCandidateOffset = 0

	if vkConn != nil && kimOwned {
		_, _ = vkConn.ReleaseName(kimName)
	}
	kimOwned = false
}

func kimObject() dbus.BusObject {
	return vkConn.Object(kimFcitxName, dbus.ObjectPath(kimFcitxPath))
}

func kimSend(member string, args ...any) error {
	if vkConn == nil {
		return nil
	}
	return kimObject().Call(kimIface+"."+member, 0, args...).Err
}

func kimSend2(member string, args ...any) error {
	if vkConn == nil {
		return nil
	}
	return kimObject().Call(kimIface2+"."+member, 0, args...).Err
}

// kimSelectCandidate selects by UI index; fcitx expects the aux offset added
// back.
func kimSelectCandidate(index int32) error {
	vkMu.Lock()
	offset := kimCandidateOffset
	vkMu.Unlock()
	return kimSend("SelectCandidate", index+offset)
}

func kimPrevPage() error { return kimSend("LookupTablePageUp") }

func kimNextPage() error { return kimSend("LookupTablePageDown") }
