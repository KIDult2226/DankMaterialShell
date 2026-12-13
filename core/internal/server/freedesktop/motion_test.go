package freedesktop

import (
	"testing"
	"time"

	"github.com/godbus/dbus/v5"
	"github.com/stretchr/testify/assert"
)

func newMotionTestManager(reduce bool) (*Manager, motionSource) {
	manager := &Manager{state: &FreedeskState{}, motionSeen: map[string]motionSourceState{}}
	source := motionSources[0]
	manager.motionSeen[source.id()] = motionSourceState{reduce: reduce}
	manager.state.Settings.ReducedMotion = reduce
	return manager, source
}

// expireMotionSettle moves the settle deadline into the past so settleMotion runs now.
func expireMotionSettle(manager *Manager, source motionSource) {
	manager.motionMu.Lock()
	defer manager.motionMu.Unlock()
	known := manager.motionSeen[source.id()]
	known.settlesAt = time.Now().Add(-time.Second)
	manager.motionSeen[source.id()] = known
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
}

func TestManager_ReducedMotionPulse_LostRestoreFollowsSystem(t *testing.T) {
	manager, source := newMotionTestManager(true)
	updates := manager.Subscribe("test")
	defer manager.Unsubscribe("test", updates)

	// A pulse whose restore never lands leaves the system on the flipped value,
	// which must still reach the shell.
	manager.ExpectReducedMotionPulse(true)
	manager.handleMotionChange(source, dbus.MakeVariant("no-preference"))
	expireMotionSettle(manager, source)
	manager.settleMotion()

	assert.False(t, manager.GetState().Settings.ReducedMotion)
	assert.Equal(t, uint64(1), manager.GetState().Settings.ReducedMotionRevision)
	select {
	case state := <-updates:
		assert.False(t, state.Settings.ReducedMotion)
	default:
		t.Fatal("a lost restore was not pushed")
	}
}
