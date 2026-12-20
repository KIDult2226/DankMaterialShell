package freedesktop

import (
	"testing"
	"time"

	"github.com/godbus/dbus/v5"
	"github.com/stretchr/testify/assert"
)

func newMotionTestManager(reduce bool) (*Manager, motionSource) {
	manager := &Manager{state: &FreedeskState{}, motionSeen: map[string]motionSourceState{}}
	manager.readPortal = func(string, string, string) (dbus.Variant, dbus.Sequence, error) {
		return dbus.MakeVariant("reduce"), 1, nil
	}
	source := motionSources[0]
	manager.motionSeen[source.id()] = motionSourceState{reduce: reduce}
	manager.state.Settings.ReducedMotion = reduce
	return manager, source
}

// expireMotionSettle moves the short settle deadline into the past so settleMotion runs now.
func expireMotionSettle(manager *Manager, source motionSource) {
	manager.motionMu.Lock()
	defer manager.motionMu.Unlock()
	known := manager.motionSeen[source.id()]
	known.settlesAt = time.Now().Add(-time.Second)
	manager.motionSeen[source.id()] = known
}

func disarmPulse(manager *Manager) {
	manager.motionMu.Lock()
	pulse := manager.motionPulse
	manager.motionMu.Unlock()
	if pulse != nil {
		manager.settleMotionPulse(pulse.id)
	}
}

func TestManager_ReducedMotionPulse_StaysOutOfSubscribers(t *testing.T) {
	manager, source := newMotionTestManager(true)
	updates := manager.Subscribe("test")
	defer manager.Unsubscribe("test", updates)

	manager.ExpectReducedMotionPulse(true)
	manager.handleMotionChange(source, dbus.MakeVariant("no-preference"))
	manager.handleMotionChange(source, dbus.MakeVariant("reduce"))
	expireMotionSettle(manager, source)
	manager.settleMotion()

	assert.True(t, manager.GetState().Settings.ReducedMotion)
	assert.Equal(t, uint64(0), manager.GetState().Settings.ReducedMotionRevision)
	select {
	case <-updates:
		t.Fatal("the pulse round trip was pushed as an outside change")
	default:
	}
	disarmPulse(manager)
}

func TestManager_ReducedMotionPulse_LateEchoStaysOut(t *testing.T) {
	manager, source := newMotionTestManager(true)
	updates := manager.Subscribe("test")
	defer manager.Unsubscribe("test", updates)

	manager.ExpectReducedMotionPulse(true)
	// The short settle window expired but the pulse window still covers the echo.
	expireMotionSettle(manager, source)
	manager.handleMotionChange(source, dbus.MakeVariant("no-preference"))
	manager.handleMotionChange(source, dbus.MakeVariant("reduce"))

	assert.True(t, manager.GetState().Settings.ReducedMotion)
	assert.Equal(t, uint64(0), manager.GetState().Settings.ReducedMotionRevision)
	select {
	case <-updates:
		t.Fatal("a late pulse echo was pushed as an outside change")
	default:
	}
	disarmPulse(manager)
}

func TestManager_ReducedMotionPulse_ReassertsShellValue(t *testing.T) {
	manager, source := newMotionTestManager(true)
	updates := manager.Subscribe("test")
	defer manager.Unsubscribe("test", updates)
	var wrote []bool
	manager.writeMotion = func(_ motionSource, reduce bool) error {
		wrote = append(wrote, reduce)
		return nil
	}
	// A pulse whose restore never landed leaves the system on the flipped value.
	manager.readPortal = func(string, string, string) (dbus.Variant, dbus.Sequence, error) {
		return dbus.MakeVariant("no-preference"), 1, nil
	}

	manager.ExpectReducedMotionPulse(true)
	manager.handleMotionChange(source, dbus.MakeVariant("no-preference"))

	manager.motionMu.Lock()
	id := manager.motionPulse.id
	manager.motionMu.Unlock()
	manager.settleMotionPulse(id)

	assert.True(t, manager.GetState().Settings.ReducedMotion)
	assert.Equal(t, uint64(0), manager.GetState().Settings.ReducedMotionRevision)
	assert.Equal(t, []bool{true}, wrote)
	select {
	case <-updates:
		t.Fatal("the echo tail was pushed into the shell")
	default:
	}
}

func stopConfirmTimer(manager *Manager) {
	manager.motionMu.Lock()
	manager.cancelMotionConfirmLocked()
	manager.motionMu.Unlock()
}

func TestManager_ReducedMotionChange_AfterWindowConfirmed(t *testing.T) {
	manager, source := newMotionTestManager(true)
	updates := manager.Subscribe("test")
	defer manager.Unsubscribe("test", updates)
	manager.readPortal = func(string, string, string) (dbus.Variant, dbus.Sequence, error) {
		return dbus.MakeVariant("no-preference"), 2, nil
	}

	manager.ExpectReducedMotionPulse(true)
	disarmPulse(manager)

	manager.handleMotionChange(source, dbus.MakeVariant("no-preference"))
	assert.True(t, manager.GetState().Settings.ReducedMotion, "a lone portal signal must wait for confirmation")
	stopConfirmTimer(manager)
	manager.confirmMotionChange(source)

	assert.False(t, manager.GetState().Settings.ReducedMotion)
	assert.Equal(t, uint64(1), manager.GetState().Settings.ReducedMotionRevision)
	select {
	case state := <-updates:
		assert.False(t, state.Settings.ReducedMotion)
	default:
		t.Fatal("a confirmed outside change was not pushed")
	}
}

func TestManager_ReducedMotionChange_TransientPulseIgnored(t *testing.T) {
	manager, source := newMotionTestManager(true)
	updates := manager.Subscribe("test")
	defer manager.Unsubscribe("test", updates)

	manager.ExpectReducedMotionPulse(true)
	disarmPulse(manager)

	manager.handleMotionChange(source, dbus.MakeVariant("no-preference"))
	stopConfirmTimer(manager)
	// The helper's 100ms pulse already restored the key before the re-read.
	manager.confirmMotionChange(source)

	assert.True(t, manager.GetState().Settings.ReducedMotion)
	assert.Equal(t, uint64(0), manager.GetState().Settings.ReducedMotionRevision)
	select {
	case <-updates:
		t.Fatal("a self-restoring pulse was pushed as an outside change")
	default:
	}
}

func TestManager_ThemeMotionWindowMasksEarlyPulse(t *testing.T) {
	manager, source := newMotionTestManager(true)
	updates := manager.Subscribe("test")
	defer manager.Unsubscribe("test", updates)
	var wrote []bool
	manager.writeMotion = func(_ motionSource, reduce bool) error {
		wrote = append(wrote, reduce)
		return nil
	}
	// The companion pulse and matugen's pulse interleave and leave the key flipped.
	manager.readPortal = func(string, string, string) (dbus.Variant, dbus.Sequence, error) {
		return dbus.MakeVariant("no-preference"), 1, nil
	}

	manager.BeginThemeMotionWindow()
	manager.handleMotionChange(source, dbus.MakeVariant("no-preference"))

	assert.True(t, manager.GetState().Settings.ReducedMotion)
	assert.Equal(t, uint64(0), manager.GetState().Settings.ReducedMotionRevision)

	manager.motionMu.Lock()
	id := manager.motionPulse.id
	manager.motionMu.Unlock()
	manager.settleMotionPulse(id)

	assert.True(t, manager.GetState().Settings.ReducedMotion)
	assert.Equal(t, uint64(0), manager.GetState().Settings.ReducedMotionRevision)
	assert.Equal(t, []bool{true}, wrote)
	select {
	case <-updates:
		t.Fatal("an early pulse during theme generation reached the shell")
	default:
	}
}
