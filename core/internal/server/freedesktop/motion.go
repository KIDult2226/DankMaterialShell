package freedesktop

import (
	"errors"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/log"

	"github.com/duxlabs-dev/dux-go/dbusutil"
	"github.com/duxlabs-dev/dux-shell/core/internal/utils"
	"github.com/godbus/dbus/v5"
)

// Two portal backends serving one namespace each emit SettingChanged, so a
// write echoes more than once. Their echoes can also lag the write by seconds,
// which is why the matugen pulse gets a longer window of its own.
const (
	motionSettleWindow = 2 * time.Second
	motionPulseWindow  = 6 * time.Second
	motionConfirmDelay = 400 * time.Millisecond
)

type motionPulseState struct {
	id    uint64
	until time.Time
	last  *bool
}

// Observed under their gsettings schema names, which the gtk and gnome backends both
// serve; org.freedesktop.appearance reduced-motion exists only with the gnome one.
type motionSource struct {
	namespace string
	key       string
	reduces   func(dbus.Variant) (reduce bool, ok bool)
	write     func(reduce bool) error
}

var motionSources = []motionSource{
	{
		namespace: gnomeA11yInterfaceSchema,
		key:       gnomeReducedMotionKey,
		reduces: func(variant dbus.Variant) (bool, bool) {
			preference, ok := dbusutil.As[string](variant)
			return preference == "reduce", ok
		},
		write: func(reduce bool) error {
			preference := "no-preference"
			if reduce {
				preference = "reduce"
			}
			return utils.GsettingsSet(gnomeA11yInterfaceSchema, gnomeReducedMotionKey, preference)
		},
	},
	{
		namespace: gnomeInterfaceSchema,
		key:       gnomeAnimationsKey,
		reduces: func(variant dbus.Variant) (bool, bool) {
			animate, ok := dbusutil.As[bool](variant)
			return !animate, ok
		},
		write: func(reduce bool) error {
			return utils.GsettingsSetBool(gnomeInterfaceSchema, gnomeAnimationsKey, !reduce)
		},
	},
}

func (s motionSource) id() string {
	return s.namespace + "/" + s.key
}

func findMotionSource(namespace, key string) (motionSource, bool) {
	for _, source := range motionSources {
		if source.namespace == namespace && source.key == key {
			return source, true
		}
	}
	return motionSource{}, false
}

func (m *Manager) readSystemMotion() {
	seen := make(map[string]motionSourceState, len(motionSources))
	reduce := false
	for _, source := range motionSources {
		variant, err := m.readSetting(dbusPortalDest, source.namespace, source.key)
		if err != nil {
			continue
		}
		reduces, ok := source.reduces(variant)
		if !ok {
			continue
		}
		seen[source.id()] = motionSourceState{reduce: reduces}
		reduce = reduce || reduces
	}

	m.motionMu.Lock()
	m.motionSeen = seen
	m.motionMu.Unlock()

	m.stateMutex.Lock()
	m.state.Settings.ReducedMotion = reduce
	m.stateMutex.Unlock()
}

// BeginThemeMotionWindow masks reduced-motion pulses for a whole theme run.
// Companion theme-sync helpers can pulse the same key before matugen's own
// pulse, so the window opens when the run starts and the pulse extends it.
func (m *Manager) BeginThemeMotionWindow() {
	now := time.Now()
	m.motionMu.Lock()
	m.cancelMotionConfirmLocked()
	if pulse := m.motionPulse; pulse == nil || !now.Before(pulse.until) {
		m.motionPulseSeq++
		id := m.motionPulseSeq
		m.motionPulse = &motionPulseState{id: id, until: now.Add(motionPulseWindow)}
		time.AfterFunc(motionPulseWindow, func() { m.settleMotionPulse(id) })
	}
	m.motionMu.Unlock()
}

// ExpectReducedMotionPulse marks matugen's reduced-motion round trip as ours.
// The portal can echo the write seconds later, so the round trip is masked for
// a full pulse window and reconciled against the system value at the end
// instead of being trusted as an outside change.
func (m *Manager) ExpectReducedMotionPulse(currentReduce bool) {
	now := time.Now()

	m.motionMu.Lock()
	m.cancelMotionConfirmLocked()
	m.motionPulseSeq++
	id := m.motionPulseSeq
	m.motionPulse = &motionPulseState{id: id, until: now.Add(motionPulseWindow)}
	for _, source := range motionSources {
		if !isReducedMotionSource(source) {
			continue
		}
		known, seen := m.motionSeen[source.id()]
		if !seen {
			known.reduce = currentReduce
		}
		known.settlesAt = now.Add(motionSettleWindow)
		known.settlingSignal = nil
		m.motionSeen[source.id()] = known
	}
	m.motionMu.Unlock()

	time.AfterFunc(motionPulseWindow, func() { m.settleMotionPulse(id) })
}

// settleMotionPulse closes the window once the echoes had time to land. The
// pulse restored the shell's value, so if the system disagrees at this point it
// is written back instead of followed: following the echo tail is what flipped
// SettingsData in the first place.
func (m *Manager) settleMotionPulse(id uint64) {
	m.motionMu.Lock()
	pulse := m.motionPulse
	if pulse == nil || pulse.id != id {
		m.motionMu.Unlock()
		return
	}
	m.motionPulse = nil
	last := pulse.last
	m.motionMu.Unlock()

	source := reducedMotionSource()
	system := last
	if variant, err := m.readSetting(dbusPortalDest, source.namespace, source.key); err == nil {
		if value, ok := source.reduces(variant); ok {
			system = &value
		}
	}

	m.motionMu.Lock()
	if system != nil {
		m.motionSeen[source.id()] = motionSourceState{reduce: *system}
	}
	known := m.motionSeen[source.id()]
	m.motionMu.Unlock()

	state := m.GetState().Settings.ReducedMotion
	if known.reduce == state {
		return
	}
	if err := m.writeMotionValue(source, state); err != nil {
		log.Warnf("Failed to reassert reduced motion after the theme refresh: %v", err)
		return
	}
	m.motionMu.Lock()
	m.motionSeen[source.id()] = motionSourceState{reduce: state}
	m.motionMu.Unlock()
}

func (m *Manager) writeMotionValue(source motionSource, reduce bool) error {
	if m.writeMotion != nil {
		return m.writeMotion(source, reduce)
	}
	return source.write(reduce)
}

func isReducedMotionSource(source motionSource) bool {
	return source.namespace == gnomeA11yInterfaceSchema && source.key == gnomeReducedMotionKey
}

func reducedMotionSource() motionSource {
	for _, source := range motionSources {
		if isReducedMotionSource(source) {
			return source
		}
	}
	return motionSource{}
}

// SetReducedMotion writes sources the portal does not serve blind, so it works without a portal.
func (m *Manager) SetReducedMotion(reduce bool) (ReducedMotionResult, error) {
	m.motionMu.Lock()
	defer m.motionMu.Unlock()
	m.cancelMotionConfirmLocked()

	var failures []error
	wrote := false
	for _, source := range motionSources {
		known, seen := m.motionSeen[source.id()]
		if seen && known.reduce == reduce {
			continue
		}
		if err := m.writeMotionValue(source, reduce); err != nil {
			failures = append(failures, err)
			continue
		}
		m.motionSeen[source.id()] = motionSourceState{reduce: reduce, settlesAt: time.Now().Add(motionSettleWindow)}
		wrote = true
	}
	if wrote {
		time.AfterFunc(motionSettleWindow, m.settleMotion)
	}

	m.stateMutex.Lock()
	m.state.Settings.ReducedMotion = reduce
	m.state.Settings.ReducedMotionRevision++
	result := ReducedMotionResult{Revision: m.state.Settings.ReducedMotionRevision}
	m.stateMutex.Unlock()

	if len(failures) == len(motionSources) {
		return result, errors.Join(failures...)
	}
	return result, nil
}

func (m *Manager) handleMotionChange(source motionSource, variant dbus.Variant) {
	reduce, ok := source.reduces(variant)
	if !ok {
		return
	}

	m.motionMu.Lock()
	if pulse := m.motionPulse; pulse != nil && time.Now().Before(pulse.until) && isReducedMotionSource(source) {
		pulse.last = &reduce
		known := m.motionSeen[source.id()]
		known.reduce = reduce
		m.motionSeen[source.id()] = known
		m.motionMu.Unlock()
		return
	}
	known := m.motionSeen[source.id()]
	settling := time.Now().Before(known.settlesAt)
	if settling {
		known.settlingSignal = &reduce
		m.motionSeen[source.id()] = known
		m.motionMu.Unlock()
		return
	}
	m.motionMu.Unlock()

	m.scheduleMotionConfirm(source)
}

func (m *Manager) cancelMotionConfirmLocked() {
	if m.motionConfirmTimer != nil {
		m.motionConfirmTimer.Stop()
		m.motionConfirmTimer = nil
	}
}

func (m *Manager) scheduleMotionConfirm(source motionSource) {
	m.motionMu.Lock()
	m.cancelMotionConfirmLocked()
	m.motionConfirmTimer = time.AfterFunc(motionConfirmDelay, func() { m.confirmMotionChange(source) })
	m.motionMu.Unlock()
}

// confirmMotionChange re-reads the setting before treating a portal signal as
// a real outside change. Companion theme helpers pulse the key and restore it
// within ~100ms, so a lone flip is ignored even when its portal echo is late.
func (m *Manager) confirmMotionChange(source motionSource) {
	variant, err := m.readSetting(dbusPortalDest, source.namespace, source.key)
	if err != nil {
		return
	}
	reduce, ok := source.reduces(variant)
	if !ok {
		return
	}

	m.motionMu.Lock()
	if pulse := m.motionPulse; pulse != nil && time.Now().Before(pulse.until) && isReducedMotionSource(source) {
		m.motionMu.Unlock()
		return
	}
	m.motionSeen[source.id()] = motionSourceState{reduce: reduce}
	m.motionMu.Unlock()
	m.followSystemMotion(reduce)
}

func (m *Manager) settleMotion() {
	now := time.Now()
	var external []bool

	m.motionMu.Lock()
	pulseActive := m.motionPulse != nil
	for _, source := range motionSources {
		// A running pulse owns the reduced-motion source until it reconciles.
		if pulseActive && isReducedMotionSource(source) {
			continue
		}
		known, seen := m.motionSeen[source.id()]
		if !seen || known.settlingSignal == nil || now.Before(known.settlesAt) {
			continue
		}
		last := *known.settlingSignal
		if last != known.reduce {
			external = append(external, last)
		}
		m.motionSeen[source.id()] = motionSourceState{reduce: last}
	}
	m.motionMu.Unlock()

	for _, reduce := range external {
		m.followSystemMotion(reduce)
	}
}

func (m *Manager) followSystemMotion(reduce bool) {
	m.stateMutex.Lock()
	changed := m.state.Settings.ReducedMotion != reduce
	if changed {
		m.state.Settings.ReducedMotion = reduce
		m.state.Settings.ReducedMotionRevision++
	}
	m.stateMutex.Unlock()

	if changed {
		m.NotifySubscribers()
	}
}
