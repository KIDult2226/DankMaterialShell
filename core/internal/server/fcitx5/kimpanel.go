package fcitx5

import (
	"strings"

	"github.com/godbus/dbus/v5"

	"github.com/duxlabs-dev/dux-shell/core/internal/log"
)

// Fcitx emits status and preedit signals on /kimpanel and calls SetLookupTable
// on the panel. Selection and paging are signals from the panel, not RPCs.
const (
	kimName      = "org.kde.impanel"
	kimPath      = "/org/kde/impanel"
	kimIface     = "org.kde.impanel"
	kimIface2    = "org.kde.impanel2"
	kimFcitxName = "org.kde.kimpanel.inputmethod"
	kimFcitxPath = "/kimpanel"
)

// One connection per open panel. Closing it drops the name, match rule and
// exports together; late deliveries must not overwrite a newly opened panel.
var activeKim *kimPanel // guarded by vkMu

type kimPanel struct {
	conn   *dbus.Conn
	offset int32
}

func (p *kimPanel) signal(sig *dbus.Signal) {
	if sig.Path != kimFcitxPath || len(sig.Body) == 0 {
		return
	}
	vkMu.Lock()
	defer vkMu.Unlock()
	if activeKim != p {
		return
	}
	switch sig.Name {
	case kimFcitxName + ".UpdateProperty":
		property, _ := sig.Body[0].(string)
		status, ok := strings.CutPrefix(property, "/Fcitx/im:")
		if !ok {
			return
		}
		name, _, _ := strings.Cut(status, ":")
		if _, label, found := strings.Cut(status, ":menu,label="); found && label != "" {
			name = label
		}
		if vkState.IM == name {
			return
		}
		vkState.IM = name
	case kimFcitxName + ".UpdatePreeditText":
		text, ok := sig.Body[0].(string)
		if !ok || vkState.Preedit == text {
			return
		}
		vkState.Preedit = text
	case kimFcitxName + ".UpdatePreeditCaret":
		caret, ok := sig.Body[0].(int32)
		if !ok || vkState.Caret == caret {
			return
		}
		vkState.Caret = caret
	case kimFcitxName + ".ShowPreedit":
		if sig.Body[0] != false || (vkState.Preedit == "" && vkState.Caret == 0) {
			return
		}
		vkState.Preedit, vkState.Caret = "", 0
	case kimFcitxName + ".ShowLookupTable":
		// Focus loss can hide the table without sending an empty replacement.
		if sig.Body[0] != false || len(vkState.Candidates) == 0 {
			return
		}
		p.setTable(nil, nil, false, false, 0)
	default:
		return
	}
	vkState.Visible = vkState.Preedit != "" || len(vkState.Candidates) != 0
	publishVK()
}

func (p *kimPanel) setTable(labels, texts []string, prev, next bool, cursor int32) {
	// The optional aux-down header is unnumbered. UpdateAux is a different
	// (aux-up) string. Do not drop the first item of an unlabelled list.
	p.offset = 0
	if len(labels) == len(texts) && len(labels) > 1 && labels[0] == "" && labels[1] != "" {
		texts = texts[1:]
		p.offset = 1
	}
	if texts == nil {
		texts = []string{}
	}
	vkState.Candidates = texts
	vkState.HasPrev, vkState.HasNext = prev, next
	vkState.Cursor = max(0, cursor-p.offset)
}

func (p *kimPanel) SetLookupTable(labels, texts, _ []string, prev, next bool, cursor, _ int32) *dbus.Error {
	vkMu.Lock()
	defer vkMu.Unlock()
	if activeKim == p {
		p.setTable(labels, texts, prev, next, cursor)
		vkState.Visible = vkState.Preedit != "" || len(vkState.Candidates) != 0
		publishVK()
	}
	return nil
}

func (p *kimPanel) SetSpotRect(_, _, _, _ int32) *dbus.Error { return nil }
func (p *kimPanel) SetRelativeSpotRect(_, _, _, _ int32) *dbus.Error {
	return nil
}
func (p *kimPanel) SetRelativeSpotRectV2(_, _, _, _ int32, _ float64) *dbus.Error {
	return nil
}

func kimActivateLocked() {
	conn, err := dbus.ConnectSessionBus(dbus.WithSignalHandler(dbus.NewSequentialSignalHandler()))
	if err != nil {
		log.Warnf("kimpanel: session bus: %v", err)
		return
	}
	p := &kimPanel{conn: conn}
	defer func() {
		if activeKim != p {
			_ = conn.Close()
		}
	}()
	if err := conn.Export(p, kimPath, kimIface2); err != nil {
		log.Warnf("kimpanel: export: %v", err)
		return
	}
	if err := conn.AddMatchSignal(dbus.WithMatchSender(kimFcitxName), dbus.WithMatchObjectPath(kimFcitxPath), dbus.WithMatchInterface(kimFcitxName)); err != nil {
		log.Warnf("kimpanel: subscribe: %v", err)
		return
	}
	signals := make(chan *dbus.Signal, 16)
	conn.Signal(signals)
	reply, err := conn.RequestName(kimName, dbus.NameFlagDoNotQueue)
	if err != nil || reply != dbus.RequestNameReplyPrimaryOwner {
		log.Warnf("kimpanel: request %s: %d, %v", kimName, reply, err)
		return
	}
	activeKim = p
	go func() {
		for sig := range signals {
			p.signal(sig)
		}
	}()
	if err := conn.Emit(kimPath, kimIface+".PanelCreated"); err != nil {
		log.Warnf("kimpanel: announce: %v", err)
	}
	if err := conn.Emit(kimPath, kimIface2+".PanelCreated2"); err != nil {
		log.Warnf("kimpanel: announce v2: %v", err)
	}
}

func kimDeactivateLocked() {
	if activeKim != nil {
		_ = activeKim.conn.Close()
		activeKim = nil
	}
}
