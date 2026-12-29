package dgop

import (
	"encoding/json"
	"strings"
	"testing"

	"github.com/duxlabs-dev/dux-go/desktop"
	"github.com/duxlabs-dev/dux-gop/models"
	"github.com/stretchr/testify/require"
)

func tp[T any](v T) *T { return &v }

func testEntries() []*desktop.Entry {
	return []*desktop.Entry{
		{ID: "firefox.desktop", Name: "Firefox", Exec: "/usr/lib/firefox/firefox %u"},
		{ID: "gedit.desktop", Name: "Gedit", Exec: "/usr/bin/gedit %U"},
		{ID: "helper.desktop", Name: "Helper", Exec: "/usr/bin/helper", NoDisplay: true},
		{ID: "org.example.Bar.desktop", Name: "Bar", Exec: "/usr/bin/bar"},
	}
}

func info(pid, ppid int32, user, command, exe string, cpu float64) *models.ProcessInfo {
	return &models.ProcessInfo{
		PID: pid, PPID: ppid, Username: user, Command: command,
		FullCommand: exe, ExecutablePath: exe, CPU: cpu,
		MemoryKB: uint64(pid), MemoryPercent: float32(cpu), RSSKB: uint64(pid * 2),
		Threads: 1, PTicks: cpu * 10,
	}
}

func TestProcessListGroupsAppHelpersAndAggregates(t *testing.T) {
	firefox := info(100, 1, "alice", "firefox", "/usr/lib/firefox/firefox", 10)
	firefox.MemoryKB = 100
	firefox.MemoryPercent = 5
	firefox.RSSKB = 200
	firefox.Threads = 4
	firefox.GPU = tp(60.0)
	firefox.GPUVideo = tp(70.0)
	firefox.VRAMKB = tp(uint64(1000))
	firefox.DiskRead = tp(10.0)
	firefox.DiskWrite = tp(5.0)
	firefox.Connections = tp(2)
	firefox.LocalConnections = tp(1)
	firefox.NetRx = tp(100.0)
	firefox.NetTx = tp(50.0)
	firefox.Remotes = []models.NetConnection{{Protocol: "tcp", Remote: "1.2.3.4:443"}, {Protocol: "tcp", Remote: "5.6.7.8:443"}}

	helper := info(101, 100, "alice", "firefox-content", "/usr/lib/firefox/firefox", 5)
	helper.MemoryKB = 50
	helper.MemoryPercent = 2.5
	helper.RSSKB = 100
	helper.Threads = 2
	helper.GPU = tp(50.0)
	helper.GPUVideo = tp(40.0)
	helper.VRAMKB = tp(uint64(500))
	helper.DiskRead = tp(5.0)
	helper.Connections = tp(1)
	helper.NetRx = tp(20.0)
	helper.NetTx = tp(10.0)
	helper.NetPartial = true
	helper.NetAbsent = "unreadable"
	helper.Remotes = []models.NetConnection{{Protocol: "tcp", Remote: "9.9.9.9:443"}}

	hidden := info(102, 100, "alice", "helper", "/usr/bin/helper", 1)
	hidden.MemoryKB = 0
	hidden.MemoryPercent = 0
	hidden.RSSKB = 0
	hidden.Threads = 0
	hidden.GPU = tp(0.0)
	hidden.GPUVideo = tp(0.0)
	hidden.VRAMKB = tp(uint64(0))
	hidden.DiskRead = tp(0.0)
	hidden.Connections = tp(0)
	hidden.NetRx = tp(0.0)
	hidden.NetTx = tp(0.0)

	gedit := info(103, 1, "alice", "gedit", "/usr/bin/gedit", 1)

	session := info(104, 100, "alice", "systemd", "/usr/lib/systemd/systemd", 0.5)
	otherUser := info(105, 100, "root", "firefox", "/usr/lib/firefox/firefox", 0.1)

	got := queryProcesses([]*models.ProcessInfo{firefox, helper, hidden, gedit, session, otherUser}, ProcessQuery{Sort: "cpu", Group: true}, testEntries(), 7)
	require.Equal(t, int64(7), got.Revision)
	require.True(t, got.HasSample)
	require.Len(t, got.Processes, 4) // firefox group, gedit, systemd, root's firefox

	group := got.Processes[0]
	require.Equal(t, int32(100), group.PID)
	require.Equal(t, "Firefox", group.AppName)
	require.Equal(t, float64(16), group.CPU)
	require.Equal(t, uint64(150), group.MemoryKB)
	require.InDelta(t, 7.5, group.MemoryPercent, 0.001)
	require.Equal(t, uint64(300), group.RSSKB)
	require.Equal(t, tp(6), group.Threads)
	require.Equal(t, tp(100.0), group.GPU)
	require.Equal(t, tp(100.0), group.GPUVideo)
	require.Equal(t, tp(uint64(1500)), group.VRAMKB)
	require.Equal(t, tp(15.0), group.DiskRead)
	require.Nil(t, group.DiskWrite, "unknown member value makes a merged sum unknown")
	require.Equal(t, tp(3), group.Connections)
	require.Nil(t, group.LocalConnections)
	require.Equal(t, tp(120.0), group.NetRx)
	require.Equal(t, tp(60.0), group.NetTx)
	require.True(t, group.NetPartial)
	require.Equal(t, "unreadable", group.NetAbsent)
	require.Len(t, group.Remotes, 3)
	require.Equal(t, 2, group.ChildCount)
	require.Len(t, group.Children, 3)
	keys := []string{group.Children[0].Key, group.Children[1].Key, group.Children[2].Key}
	require.Equal(t, []string{"100/100", "100/101", "100/102"}, keys)
	for _, child := range group.Children {
		require.NotNil(t, child.MemberOf)
		require.Equal(t, int32(100), *child.MemberOf)
	}
	require.Equal(t, "Gedit", got.Processes[1].AppName)
	require.Equal(t, int32(104), got.Processes[2].PID)
	require.Equal(t, int32(105), got.Processes[3].PID)
}

func TestProcessListFlattensMergedChildrenOfGroupMembers(t *testing.T) {
	rootSelf := info(50, 1, "alice", "app", "/usr/bin/app", 1)
	rootChild := info(51, 50, "alice", "app", "/usr/bin/app", 0)
	root := info(50, 1, "alice", "app", "/usr/bin/app", 1)
	root.ChildCount = 1
	root.Children = []*models.ProcessInfo{rootSelf, rootChild}

	memberSelf := info(60, 50, "alice", "app", "/usr/bin/app", 2)
	memberChild := info(61, 60, "alice", "app", "/usr/bin/app", 0)
	member := info(60, 50, "alice", "app", "/usr/bin/app", 2)
	member.ChildCount = 1
	member.Children = []*models.ProcessInfo{memberSelf, memberChild}

	entries := []*desktop.Entry{{ID: "app.desktop", Name: "App", Exec: "/usr/bin/app"}}
	got := queryProcesses([]*models.ProcessInfo{root, member}, ProcessQuery{Sort: "cpu", Group: true}, entries, 1)
	require.Len(t, got.Processes, 1)
	row := got.Processes[0]
	require.Equal(t, 3, row.ChildCount)
	require.Len(t, row.Children, 4)
	keys := make([]string, 0, 4)
	for _, child := range row.Children {
		keys = append(keys, child.Key)
		require.Equal(t, int32(50), *child.MemberOf)
	}
	require.Equal(t, []string{"50/50", "50/51", "50/60", "50/61"}, keys)
}

func TestProcessListWindowAppHintResolvesEntry(t *testing.T) {
	row := info(42, 1, "alice", "foo", "/usr/bin/foo", 1)
	entries := []*desktop.Entry{
		{ID: "org.example.Foo.desktop", Name: "Foo", Exec: "/usr/bin/foo"},
		{ID: "org.example.Bar.desktop", Name: "Bar", Exec: "/usr/bin/bar"},
	}
	got := queryProcesses([]*models.ProcessInfo{row}, ProcessQuery{Sort: "cpu", Group: true, WindowApps: map[string]string{"42": "org.example.Bar"}}, entries, 1)
	require.Len(t, got.Processes, 1)
	require.Equal(t, "Bar", got.Processes[0].AppName)
	require.Equal(t, "org.example.Bar.desktop", got.Processes[0].AppID)
}

func TestProcessListFiltersAndSearch(t *testing.T) {
	rows := []*models.ProcessInfo{
		func() *models.ProcessInfo {
			p := info(10, 1, "alice", "firefox", "/usr/lib/firefox/firefox", 1)
			p.Connections = tp(2)
			return p
		}(),
		func() *models.ProcessInfo {
			p := info(11, 1, "root", "kworker", "", 1)
			p.FullCommand = "kworker/0:1-events"
			return p
		}(),
		func() *models.ProcessInfo { p := info(12, 1, "alice", "gedit", "/usr/bin/gedit", 1); return p }(),
	}
	entries := testEntries()

	user := queryProcesses(rows, ProcessQuery{Sort: "pid", Filters: []string{"user"}, User: "alice"}, entries, 1)
	require.Len(t, user.Processes, 2)
	for _, row := range user.Processes {
		require.Equal(t, "alice", row.Username)
	}
	system := queryProcesses(rows, ProcessQuery{Sort: "pid", Filters: []string{"system"}, User: "alice"}, entries, 1)
	require.Len(t, system.Processes, 1)
	require.Equal(t, int32(11), system.Processes[0].PID)
	both := queryProcesses(rows, ProcessQuery{Sort: "pid", Filters: []string{"user", "system"}, User: "alice"}, entries, 1)
	require.Len(t, both.Processes, 3)
	online := queryProcesses(rows, ProcessQuery{Sort: "pid", Online: true}, entries, 1)
	require.Len(t, online.Processes, 1)
	require.Equal(t, int32(10), online.Processes[0].PID)

	byPID := queryProcesses(rows, ProcessQuery{Sort: "pid", Search: "12", Group: false, User: "alice"}, entries, 1)
	require.Len(t, byPID.Processes, 1)
	require.Equal(t, int32(12), byPID.Processes[0].PID)
	byFullCmd := queryProcesses(rows, ProcessQuery{Sort: "pid", Search: "events", Group: false, User: "alice"}, entries, 1)
	require.Len(t, byFullCmd.Processes, 1)
	require.Equal(t, int32(11), byFullCmd.Processes[0].PID)
	byApp := queryProcesses(rows, ProcessQuery{Sort: "pid", Search: "gedit", Group: false, User: "alice"}, entries, 1)
	require.Len(t, byApp.Processes, 1)
	require.Equal(t, int32(12), byApp.Processes[0].PID)
	noMatch := queryProcesses(rows, ProcessQuery{Sort: "pid", Search: "nothing-here", Group: false, User: "alice"}, entries, 1)
	require.Empty(t, noMatch.Processes)
}

func TestProcessListSortDirectionsAndUnknowns(t *testing.T) {
	a := info(20, 1, "alice", "zeta", "/usr/bin/gedit", 5)
	a.Nice = tp(5)
	a.Nice = tp(5)
	a.GPU = nil
	b := info(10, 1, "alice", "alpha", "/usr/lib/firefox/firefox", 10)
	b.Nice = tp(-2)
	b.GPU = tp(30.0)
	c := info(30, 1, "alice", "middle", "/usr/bin/bar", 10)
	c.Nice = tp(0)
	c.GPU = tp(60.0)
	rows := []*models.ProcessInfo{a, b, c}
	entries := testEntries()

	byCPU := queryProcesses(rows, ProcessQuery{Sort: "cpu"}, entries, 1)
	require.Equal(t, []int32{10, 30, 20}, pids(byCPU.Processes), "descending CPU, ties by PID")
	byCPUAsc := queryProcesses(rows, ProcessQuery{Sort: "cpu", Ascending: true}, entries, 1)
	require.Equal(t, []int32{20, 10, 30}, pids(byCPUAsc.Processes))

	byName := queryProcesses(rows, ProcessQuery{Sort: "name"}, entries, 1)
	require.Equal(t, []int32{30, 10, 20}, pids(byName.Processes), "name sorts by resolved app name, ascending by default")
	byNameDesc := queryProcesses(rows, ProcessQuery{Sort: "name", Ascending: true}, entries, 1)
	require.Equal(t, []int32{20, 10, 30}, pids(byNameDesc.Processes))

	byPID := queryProcesses(rows, ProcessQuery{Sort: "pid"}, entries, 1)
	require.Equal(t, []int32{10, 20, 30}, pids(byPID.Processes), "pid defaults ascending")
	byPIDDesc := queryProcesses(rows, ProcessQuery{Sort: "pid", Ascending: true}, entries, 1)
	require.Equal(t, []int32{30, 20, 10}, pids(byPIDDesc.Processes))

	byNice := queryProcesses(rows, ProcessQuery{Sort: "nice"}, entries, 1)
	require.Equal(t, []int32{10, 30, 20}, pids(byNice.Processes), "nice defaults ascending")
	byNiceDesc := queryProcesses(rows, ProcessQuery{Sort: "nice", Ascending: true}, entries, 1)
	require.Equal(t, []int32{20, 30, 10}, pids(byNiceDesc.Processes))

	byGPU := queryProcesses(rows, ProcessQuery{Sort: "gpu"}, entries, 1)
	require.Equal(t, []int32{30, 10, 20}, pids(byGPU.Processes), "absent GPU sorts last")
	byGPUAsc := queryProcesses(rows, ProcessQuery{Sort: "gpu", Ascending: true}, entries, 1)
	require.Equal(t, []int32{10, 30, 20}, pids(byGPUAsc.Processes), "absent GPU still sorts last")

	unknown := queryProcesses(rows, ProcessQuery{Sort: "bogus"}, entries, 1)
	require.Equal(t, []int32{10, 20, 30}, pids(unknown.Processes))
}

func TestProcessListPagination(t *testing.T) {
	rows := make([]*models.ProcessInfo, 0, 5)
	for i := int32(1); i <= 5; i++ {
		rows = append(rows, info(i, 1, "alice", "p", "", float64(i)))
	}
	page := queryProcesses(rows, ProcessQuery{Sort: "pid", Offset: 1, Limit: 2}, testEntries(), 1)
	require.Equal(t, 5, page.Total)
	require.Equal(t, []int32{2, 3}, pids(page.Processes))
	require.True(t, page.HasMore)
	last := queryProcesses(rows, ProcessQuery{Sort: "pid", Offset: 4, Limit: 2}, testEntries(), 1)
	require.Equal(t, []int32{5}, pids(last.Processes))
	require.False(t, last.HasMore)
	beyond := queryProcesses(rows, ProcessQuery{Sort: "pid", Offset: 99, Limit: 2}, testEntries(), 1)
	require.Empty(t, beyond.Processes)
	require.False(t, beyond.HasMore)
	all := queryProcesses(rows, ProcessQuery{Sort: "pid", Limit: 0}, testEntries(), 1)
	require.Len(t, all.Processes, 5)
	negative := queryProcesses(rows, ProcessQuery{Sort: "pid", Offset: -3, Limit: -1}, testEntries(), 1)
	require.Len(t, negative.Processes, 5)
}

func TestProcessQueryFromParams(t *testing.T) {
	q := processQueryFromParams(map[string]any{
		"sort":       "name",
		"ascending":  true,
		"search":     "fire",
		"filters":    []any{"user"},
		"online":     true,
		"user":       "alice",
		"group":      false,
		"windowApps": map[string]any{"42": "org.example.Bar"},
		"offset":     float64(10),
		"limit":      float64(25),
		"queryToken": float64(7),
	})
	require.Equal(t, ProcessQuery{
		Sort: "name", Ascending: true, Search: "fire", Filters: []string{"user"}, Online: true,
		User: "alice", Group: false, WindowApps: map[string]string{"42": "org.example.Bar"},
		Offset: 10, Limit: 25, QueryToken: 7,
	}, q)
	defaults := processQueryFromParams(map[string]any{})
	require.Equal(t, "cpu", defaults.Sort)
	require.True(t, defaults.Group)
	require.Equal(t, 0, defaults.Offset)
	require.Equal(t, 0, defaults.Limit)
	require.Equal(t, 0, processQueryFromParams(map[string]any{"offset": float64(-1), "limit": float64(-2)}).Offset)
}

func TestCallProcessListUsesCachedSample(t *testing.T) {
	old := processCache
	processCache = &processCacheState{}
	defer func() { processCache = old }()

	result, err := call("dgop.processList", map[string]any{"sort": "pid"})
	require.NoError(t, err)
	empty, ok := result.(*ProcessListResult)
	require.True(t, ok)
	require.False(t, empty.HasSample)
	require.Empty(t, empty.Processes)

	processCache.store([]*models.ProcessInfo{
		info(2, 1, "alice", "two", "", 1),
		info(1, 1, "alice", "one", "", 1),
	})
	result, err = call("dgop.processList", map[string]any{"sort": "pid", "limit": float64(1), "offset": float64(1)})
	require.NoError(t, err)
	page := result.(*ProcessListResult)
	require.True(t, page.HasSample)
	require.Equal(t, int64(1), page.Revision)
	require.Equal(t, 2, page.Total)
	require.Equal(t, []int32{2}, pids(page.Processes))
	require.False(t, page.HasMore)
}

func TestProcessListSearchMatchesLowercaseAppAndCommand(t *testing.T) {
	row := info(7, 1, "alice", "FIREFOX", "", 1)
	row.FullCommand = "/usr/lib/firefox/firefox --new-window"
	got := queryProcesses([]*models.ProcessInfo{row}, ProcessQuery{Sort: "pid", Search: "firefox", Group: false}, testEntries(), 1)
	require.Len(t, got.Processes, 1)
	require.True(t, strings.EqualFold(got.Processes[0].Command, "firefox"))
}

func TestProcessListEchoesQueryToken(t *testing.T) {
	got := queryProcesses([]*models.ProcessInfo{info(1, 0, "alice", "one", "", 1)}, ProcessQuery{Sort: "pid", QueryToken: 42}, nil, 3)
	require.Equal(t, 42, got.QueryToken)
	require.Equal(t, int64(3), got.Revision)
}

func TestProcessQueryFromMetaParams(t *testing.T) {
	q, ok := processQueryFromMetaParams(map[string]any{
		"processQuery": map[string]any{
			"sort":       "name",
			"ascending":  true,
			"search":     "fire",
			"filters":    []any{"user"},
			"online":     true,
			"user":       "alice",
			"group":      false,
			"windowApps": map[string]any{"42": "org.example.Bar"},
			"offset":     float64(10),
			"limit":      float64(25),
			"queryToken": float64(7),
		},
	})
	require.True(t, ok)
	require.Equal(t, ProcessQuery{
		Sort: "name", Ascending: true, Search: "fire", Filters: []string{"user"}, Online: true,
		User: "alice", Group: false, WindowApps: map[string]string{"42": "org.example.Bar"},
		Offset: 10, Limit: 25, QueryToken: 7,
	}, q)
	_, ok = processQueryFromMetaParams(map[string]any{"processQuery": map[string]any{}})
	require.False(t, ok)
	_, ok = processQueryFromMetaParams(map[string]any{})
	require.False(t, ok)
}

func TestMetaResultMarshalsMetaFieldsAndProcessList(t *testing.T) {
	meta := &models.MetaInfo{Cursor: "cursor-1", Processes: []*models.ProcessInfo{info(5, 1, "alice", "five", "", 2)}}
	raw, err := json.Marshal(&metaResult{
		MetaInfo:    meta,
		ProcessList: &ProcessListResult{Processes: []*ProcessRow{}, HasSample: true, QueryToken: 4, Total: 0},
	})
	require.NoError(t, err)
	var decoded map[string]any
	require.NoError(t, json.Unmarshal(raw, &decoded))
	require.Equal(t, "cursor-1", decoded["cursor"])
	require.NotNil(t, decoded["processes"], "meta fields stay at the top level")
	list, ok := decoded["processList"].(map[string]any)
	require.True(t, ok)
	require.Equal(t, float64(4), list["queryToken"])
	require.Equal(t, true, list["hasSample"])
}

func pids(rows []*ProcessRow) []int32 {
	out := make([]int32, 0, len(rows))
	for _, row := range rows {
		out = append(out, row.PID)
	}
	return out
}
