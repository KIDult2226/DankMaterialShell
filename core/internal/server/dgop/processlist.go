package dgop

import (
	"cmp"
	"fmt"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/duxlabs-dev/dux-go/desktop"
	"github.com/duxlabs-dev/dux-go/ipc/params"
	"github.com/duxlabs-dev/dux-gop/models"
)

// The GUI asks for a filtered, grouped, sorted page of the last process sample.
// Keeping the sample here means a query costs no extra /proc scan.
type processCacheState struct {
	mu       sync.RWMutex
	rows     []*models.ProcessInfo
	hasRows  bool
	revision int64
}

var processCache = &processCacheState{}

func (c *processCacheState) store(rows []*models.ProcessInfo) int64 {
	c.mu.Lock()
	c.rows = rows
	c.hasRows = true
	c.revision++
	rev := c.revision
	c.mu.Unlock()
	return rev
}

func (c *processCacheState) snapshot() ([]*models.ProcessInfo, bool, int64) {
	c.mu.RLock()
	defer c.mu.RUnlock()
	return c.rows, c.hasRows, c.revision
}

type ProcessQuery struct {
	Sort       string
	Ascending  bool
	Search     string
	Filters    []string
	Online     bool
	User       string
	Group      bool
	WindowApps map[string]string
	Offset     int
	Limit      int
	QueryToken int
}

func processQueryFromParams(p map[string]any) ProcessQuery {
	q := ProcessQuery{
		Sort:       params.StringOpt(p, "sort", "cpu"),
		Ascending:  params.BoolLoose(p, "ascending"),
		Search:     params.StringOpt(p, "search", ""),
		Filters:    params.StringSlice(p, "filters"),
		Online:     params.BoolLoose(p, "online"),
		User:       params.StringOpt(p, "user", ""),
		Group:      true,
		WindowApps: params.StringMapOpt(p, "windowApps"),
		Offset:     params.IntOpt(p, "offset", 0),
		Limit:      params.IntOpt(p, "limit", 0),
		QueryToken: params.IntOpt(p, "queryToken", 0),
	}
	if q.Sort == "" {
		q.Sort = "cpu"
	}
	if v, ok := p["group"]; ok {
		switch b := v.(type) {
		case bool:
			q.Group = b
		case string:
			q.Group = b != "false" && b != "0"
		}
	}
	if q.Offset < 0 {
		q.Offset = 0
	}
	if q.Limit < 0 {
		q.Limit = 0
	}
	return q
}

type ProcessRow struct {
	PID              int32                  `json:"pid"`
	PPID             int32                  `json:"ppid"`
	CPU              float64                `json:"cpu"`
	PTicks           float64                `json:"pticks"`
	MemoryPercent    float32                `json:"memoryPercent"`
	MemoryKB         uint64                 `json:"memoryKB"`
	RSSKB            uint64                 `json:"rssKB"`
	Username         string                 `json:"username"`
	Command          string                 `json:"command"`
	FullCommand      string                 `json:"fullCommand"`
	ExecutablePath   string                 `json:"executablePath"`
	ChildCount       int                    `json:"childCount"`
	Status           string                 `json:"status,omitempty"`
	Threads          *int                   `json:"threads,omitempty"`
	Nice             *int                   `json:"nice,omitempty"`
	StartTime        int64                  `json:"startTime,omitempty"`
	GPU              *float64               `json:"gpu,omitempty"`
	GPUVideo         *float64               `json:"gpuVideo,omitempty"`
	VRAMKB           *uint64                `json:"vramKB,omitempty"`
	GPUGttKB         *uint64                `json:"gpuGttKB,omitempty"`
	GPUUnmonitored   bool                   `json:"gpuUnmonitored"`
	DiskRead         *float64               `json:"diskRead,omitempty"`
	DiskWrite        *float64               `json:"diskWrite,omitempty"`
	Connections      *int                   `json:"connections,omitempty"`
	LocalConnections *int                   `json:"localConnections,omitempty"`
	Remotes          []models.NetConnection `json:"remotes"`
	NetRx            *float64               `json:"netRx,omitempty"`
	NetTx            *float64               `json:"netTx,omitempty"`
	NetPartial       bool                   `json:"netPartial"`
	NetAbsent        string                 `json:"netAbsent"`
	AppName          string                 `json:"appName"`
	AppID            string                 `json:"appId,omitempty"`
	Key              string                 `json:"key"`
	MemberOf         *int32                 `json:"memberOf,omitempty"`
	Children         []*ProcessRow          `json:"children"`
}

type ProcessListResult struct {
	Processes  []*ProcessRow `json:"processes"`
	Total      int           `json:"total"`
	Offset     int           `json:"offset"`
	Limit      int           `json:"limit"`
	HasMore    bool          `json:"hasMore"`
	HasSample  bool          `json:"hasSample"`
	Revision   int64         `json:"revision"`
	QueryToken int           `json:"queryToken,omitempty"`
}

type metaResult struct {
	*models.MetaInfo
	ProcessList *ProcessListResult `json:"processList,omitempty"`
}

// Processes the same meta sample query in one round trip when the active process view
// asks for it, so the first cold open does not wait for a second socket request.
func metaWithProcessList(meta *models.MetaInfo, q ProcessQuery, revision int64) *metaResult {
	return &metaResult{
		MetaInfo:    meta,
		ProcessList: queryProcesses(meta.Processes, q, desktopEntriesForQuery(), revision),
	}
}

func processQueryFromMetaParams(p map[string]any) (ProcessQuery, bool) {
	raw, ok := params.AnyMap(p, "processQuery")
	if !ok || len(raw) == 0 {
		return ProcessQuery{}, false
	}
	return processQueryFromParams(raw), true
}

type desktopEntriesCache struct {
	mu         sync.Mutex
	entries    []*desktop.Entry
	loaded     bool
	expires    time.Time
	refreshing bool
	done       chan struct{}
}

var desktopEntries desktopEntriesCache

const desktopEntriesTTL = 60 * time.Second

// Walk the desktop entry directories away from the sampling path: on a cold shell
// the first query must not pay for parsing every installed .desktop file.
func prewarmDesktopEntries() {
	desktopEntries.mu.Lock()
	if (desktopEntries.loaded && time.Now().Before(desktopEntries.expires)) || desktopEntries.refreshing {
		desktopEntries.mu.Unlock()
		return
	}
	desktopEntries.refreshing = true
	done := make(chan struct{})
	desktopEntries.done = done
	desktopEntries.mu.Unlock()
	go func() {
		entries := desktop.AllEntries()
		desktopEntries.mu.Lock()
		desktopEntries.entries = entries
		desktopEntries.loaded = true
		desktopEntries.expires = time.Now().Add(desktopEntriesTTL)
		desktopEntries.refreshing = false
		close(done)
		desktopEntries.mu.Unlock()
	}()
}

func desktopEntriesForQuery() []*desktop.Entry {
	desktopEntries.mu.Lock()
	if desktopEntries.loaded && time.Now().Before(desktopEntries.expires) {
		entries := desktopEntries.entries
		desktopEntries.mu.Unlock()
		return entries
	}
	if desktopEntries.loaded {
		// Serve the stale list now and refresh for the next sample.
		entries := desktopEntries.entries
		refreshing := desktopEntries.refreshing
		desktopEntries.mu.Unlock()
		if !refreshing {
			prewarmDesktopEntries()
		}
		return entries
	}
	if !desktopEntries.refreshing {
		desktopEntries.refreshing = true
		done := make(chan struct{})
		desktopEntries.done = done
		desktopEntries.mu.Unlock()
		go func() {
			entries := desktop.AllEntries()
			desktopEntries.mu.Lock()
			desktopEntries.entries = entries
			desktopEntries.loaded = true
			desktopEntries.expires = time.Now().Add(desktopEntriesTTL)
			desktopEntries.refreshing = false
			close(done)
			desktopEntries.mu.Unlock()
		}()
		<-done
		desktopEntries.mu.Lock()
		entries := desktopEntries.entries
		desktopEntries.mu.Unlock()
		return entries
	}
	done := desktopEntries.done
	desktopEntries.mu.Unlock()
	<-done
	desktopEntries.mu.Lock()
	entries := desktopEntries.entries
	desktopEntries.mu.Unlock()
	return entries
}

func processList(p map[string]any) (*ProcessListResult, error) {
	rows, hasRows, revision := processCache.snapshot()
	if !hasRows {
		return &ProcessListResult{Processes: []*ProcessRow{}, HasSample: false, Revision: revision}, nil
	}
	return queryProcesses(rows, processQueryFromParams(p), desktopEntriesForQuery(), revision), nil
}

func queryProcesses(infos []*models.ProcessInfo, q ProcessQuery, entries []*desktop.Entry, revision int64) *ProcessListResult {
	rows := make([]*ProcessRow, 0, len(infos))
	for _, info := range infos {
		if info == nil {
			continue
		}
		rows = append(rows, processRowFromInfo(info, nil, strconv.Itoa(int(info.PID))))
	}
	registry := newAppRegistry(entries, q.WindowApps)
	if q.Group {
		rows = groupAppRows(rows, registry)
	}
	for _, row := range rows {
		if entry := registry.resolve(row); entry != nil {
			row.AppName = entry.Name
			row.AppID = entry.ID
		}
	}
	filtered := rows[:0]
	for _, row := range rows {
		if matchesProcessQuery(row, q) {
			filtered = append(filtered, row)
		}
	}
	rows = filtered
	sortProcessRows(rows, q.Sort, q.Ascending)
	total := len(rows)
	start := min(max(q.Offset, 0), total)
	end := total
	if q.Limit > 0 {
		end = min(start+q.Limit, total)
	}
	page := rows[start:end]
	if page == nil {
		page = []*ProcessRow{}
	}
	return &ProcessListResult{
		Processes:  page,
		Total:      total,
		Offset:     q.Offset,
		Limit:      q.Limit,
		HasMore:    end < total,
		HasSample:  true,
		Revision:   revision,
		QueryToken: q.QueryToken,
	}
}

func processRowFromInfo(p *models.ProcessInfo, memberOf *int32, key string) *ProcessRow {
	r := &ProcessRow{
		PID:              p.PID,
		PPID:             p.PPID,
		CPU:              p.CPU,
		PTicks:           p.PTicks,
		MemoryPercent:    p.MemoryPercent,
		MemoryKB:         p.MemoryKB,
		RSSKB:            p.RSSKB,
		Username:         p.Username,
		Command:          p.Command,
		FullCommand:      p.FullCommand,
		ExecutablePath:   p.ExecutablePath,
		ChildCount:       p.ChildCount,
		Status:           p.Status,
		Nice:             clonePtr(p.Nice),
		StartTime:        p.StartTime,
		GPU:              clonePtr(p.GPU),
		GPUVideo:         clonePtr(p.GPUVideo),
		VRAMKB:           clonePtr(p.VRAMKB),
		GPUGttKB:         clonePtr(p.GPUGttKB),
		GPUUnmonitored:   p.GPUUnmonitored,
		DiskRead:         clonePtr(p.DiskRead),
		DiskWrite:        clonePtr(p.DiskWrite),
		Connections:      clonePtr(p.Connections),
		LocalConnections: clonePtr(p.LocalConnections),
		NetRx:            clonePtr(p.NetRx),
		NetTx:            clonePtr(p.NetTx),
		NetPartial:       p.NetPartial,
		NetAbsent:        p.NetAbsent,
		Key:              key,
		MemberOf:         memberOf,
		Children:         []*ProcessRow{},
	}
	if p.Threads != 0 {
		threads := p.Threads
		r.Threads = &threads
	}
	if len(p.Remotes) > 0 {
		r.Remotes = append([]models.NetConnection{}, p.Remotes...)
	} else {
		r.Remotes = []models.NetConnection{}
	}
	for _, child := range p.Children {
		if child == nil {
			continue
		}
		member := p.PID
		r.Children = append(r.Children, processRowFromInfo(child, &member, fmt.Sprintf("%d/%d", p.PID, child.PID)))
	}
	return r
}

func clonePtr[T any](p *T) *T {
	if p == nil {
		return nil
	}
	v := *p
	return &v
}

func cloneRow(row *ProcessRow) *ProcessRow {
	c := *row
	c.Threads = clonePtr(row.Threads)
	c.Nice = clonePtr(row.Nice)
	c.GPU = clonePtr(row.GPU)
	c.GPUVideo = clonePtr(row.GPUVideo)
	c.VRAMKB = clonePtr(row.VRAMKB)
	c.GPUGttKB = clonePtr(row.GPUGttKB)
	c.DiskRead = clonePtr(row.DiskRead)
	c.DiskWrite = clonePtr(row.DiskWrite)
	c.Connections = clonePtr(row.Connections)
	c.LocalConnections = clonePtr(row.LocalConnections)
	c.NetRx = clonePtr(row.NetRx)
	c.NetTx = clonePtr(row.NetTx)
	c.MemberOf = clonePtr(row.MemberOf)
	c.Remotes = append([]models.NetConnection{}, row.Remotes...)
	c.Children = append([]*ProcessRow{}, row.Children...)
	return &c
}

// Session processes must not fold their helpers into an app group.
var sessionProcessNames = map[string]bool{
	"systemd": true, "(sd-pam)": true, "sd-pam": true, "dbus-broker": true,
	"dbus-broker-lau": true, "dbus-daemon": true, "hyprland": true, "niri": true,
	"sway": true, "scroll": true, "mango": true, "labwc": true, "miracle-wm": true,
	"umbriel": true, "kwin_wayland": true, "gnome-shell": true,
}

func isSessionProcess(row *ProcessRow) bool {
	return sessionProcessNames[strings.ToLower(row.Command)]
}

func groupAppRows(rows []*ProcessRow, registry *appRegistry) []*ProcessRow {
	byPid := make(map[int32]*ProcessRow, len(rows))
	for _, row := range rows {
		byPid[row.PID] = row
		for _, child := range row.Children {
			byPid[child.PID] = row
		}
	}
	roots := make(map[int32]*ProcessRow, len(rows))
	visiting := make(map[int32]bool, len(rows))
	entries := make(map[int32]*desktop.Entry, len(rows))
	var rootOf func(*ProcessRow) *ProcessRow
	rootOf = func(row *ProcessRow) *ProcessRow {
		if root, done := roots[row.PID]; done {
			return root
		}
		if visiting[row.PID] {
			return nil
		}
		visiting[row.PID] = true
		session := isSessionProcess(row)
		parent := byPid[row.PPID]
		var up *ProcessRow
		if !session && parent != nil && parent != row && parent.Username == row.Username {
			up = rootOf(parent)
		}
		if !session {
			entries[row.PID] = registry.resolve(row)
		}
		entry := entries[row.PID]
		if entry != nil && (up == nil || (entries[up.PID] != entry && !entry.NoDisplay)) {
			roots[row.PID] = row
		} else {
			roots[row.PID] = up
		}
		visiting[row.PID] = false
		return roots[row.PID]
	}
	members := make(map[int32][]*ProcessRow)
	for _, row := range rows {
		root := rootOf(row)
		if root != nil && root != row {
			members[root.PID] = append(members[root.PID], row)
		}
	}
	result := make([]*ProcessRow, 0, len(rows))
	for _, row := range rows {
		root := roots[row.PID]
		if root == nil {
			root = row
		}
		if root != row {
			continue
		}
		group := members[row.PID]
		if len(group) == 0 {
			result = append(result, row)
			continue
		}
		result = append(result, mergeAppRow(row, group))
	}
	return result
}

func mergeAppRow(root *ProcessRow, members []*ProcessRow) *ProcessRow {
	row := cloneRow(root)
	children := make([]*ProcessRow, 0)
	addChildren := func(source *ProcessRow) {
		list := source.Children
		if len(list) == 0 {
			list = []*ProcessRow{source}
		}
		for _, child := range list {
			c := cloneRow(child)
			memberOf := root.PID
			c.MemberOf = &memberOf
			c.Key = fmt.Sprintf("%d/%d", root.PID, child.PID)
			children = append(children, c)
		}
	}
	addChildren(root)
	for _, member := range members {
		addChildren(member)
	}
	row.Children = children
	row.ChildCount = len(children) - 1
	for _, member := range members {
		row.CPU += member.CPU
		row.MemoryKB += member.MemoryKB
		row.MemoryPercent += member.MemoryPercent
		row.RSSKB += member.RSSKB
		row.Threads = intPtr(intValue(row.Threads) + intValue(member.Threads))
		row.GPU = addKnown(row.GPU, member.GPU)
		if row.GPU != nil && *row.GPU > 100 {
			row.GPU = floatPtr(100)
		}
		row.GPUVideo = addKnown(row.GPUVideo, member.GPUVideo)
		if row.GPUVideo != nil && *row.GPUVideo > 100 {
			row.GPUVideo = floatPtr(100)
		}
		row.VRAMKB = addKnown(row.VRAMKB, member.VRAMKB)
		row.GPUGttKB = addKnown(row.GPUGttKB, member.GPUGttKB)
		row.DiskRead = addKnown(row.DiskRead, member.DiskRead)
		row.DiskWrite = addKnown(row.DiskWrite, member.DiskWrite)
		row.Connections = addKnown(row.Connections, member.Connections)
		row.LocalConnections = addKnown(row.LocalConnections, member.LocalConnections)
		row.NetRx = addKnown(row.NetRx, member.NetRx)
		row.NetTx = addKnown(row.NetTx, member.NetTx)
		row.GPUUnmonitored = row.GPUUnmonitored || member.GPUUnmonitored
		row.NetPartial = row.NetPartial || member.NetPartial
		row.NetAbsent = mergeNetAbsent(row.NetAbsent, member.NetAbsent)
		row.Remotes = append(row.Remotes, member.Remotes...)
		if len(row.Remotes) > 32 {
			row.Remotes = row.Remotes[:32]
		}
	}
	return row
}

func intValue(p *int) int {
	if p == nil {
		return 0
	}
	return *p
}

func intPtr(v int) *int { return &v }

func floatPtr(v float64) *float64 { return &v }

func addKnown[T int | float64 | uint64](a, b *T) *T {
	if a == nil || b == nil {
		return nil
	}
	v := *a + *b
	return &v
}

func mergeNetAbsent(a, b string) string {
	for _, reason := range []string{"namespace", "udp", "uncounted", "unreadable"} {
		if a == reason || b == reason {
			return reason
		}
	}
	return ""
}

func matchesProcessQuery(row *ProcessRow, q ProcessQuery) bool {
	if len(q.Filters) == 1 {
		isUser := q.User != "" && row.Username == q.User
		if (q.Filters[0] == "user") != isUser {
			return false
		}
	}
	if q.Online && (row.Connections == nil || *row.Connections <= 0) {
		return false
	}
	if q.Search != "" {
		search := strings.ToLower(q.Search)
		fields := []string{row.Command, row.AppName, row.FullCommand, strconv.Itoa(int(row.PID))}
		matched := false
		for _, field := range fields {
			if strings.Contains(strings.ToLower(field), search) {
				matched = true
				break
			}
		}
		if !matched {
			return false
		}
	}
	return true
}

type processSortValue struct {
	kind int // 0 absent, 1 number, 2 string
	num  float64
	str  string
}

func processSortValueFor(key string, row *ProcessRow) processSortValue {
	num := func(v *float64) processSortValue {
		if v == nil {
			return processSortValue{}
		}
		return processSortValue{kind: 1, num: *v}
	}
	u64 := func(v *uint64) processSortValue {
		if v == nil {
			return processSortValue{}
		}
		return processSortValue{kind: 1, num: float64(*v)}
	}
	i := func(v *int) processSortValue {
		if v == nil {
			return processSortValue{}
		}
		return processSortValue{kind: 1, num: float64(*v)}
	}
	switch key {
	case "cpu":
		return processSortValue{kind: 1, num: row.CPU}
	case "memory":
		return processSortValue{kind: 1, num: float64(row.MemoryKB)}
	case "gpu":
		return num(row.GPU)
	case "vram":
		return u64(row.VRAMKB)
	case "diskRead":
		return num(row.DiskRead)
	case "diskWrite":
		return num(row.DiskWrite)
	case "disk":
		if row.DiskRead == nil && row.DiskWrite == nil {
			return processSortValue{}
		}
		return processSortValue{kind: 1, num: valueOrZero(row.DiskRead) + valueOrZero(row.DiskWrite)}
	case "net":
		if row.NetRx == nil && row.NetTx == nil {
			return processSortValue{}
		}
		return processSortValue{kind: 1, num: valueOrZero(row.NetRx) + valueOrZero(row.NetTx)}
	case "gpuVideo":
		return num(row.GPUVideo)
	case "netRx":
		return num(row.NetRx)
	case "netTx":
		return num(row.NetTx)
	case "status":
		if row.Status == "" {
			return processSortValue{}
		}
		return processSortValue{kind: 2, str: row.Status}
	case "threads":
		return i(row.Threads)
	case "nice":
		return i(row.Nice)
	case "cpuTime":
		return processSortValue{kind: 1, num: row.PTicks}
	case "pid":
		return processSortValue{kind: 1, num: float64(row.PID)}
	case "name":
		name := row.AppName
		if name == "" {
			name = row.Command
		}
		return processSortValue{kind: 2, str: strings.ToLower(name)}
	case "user":
		if row.Username == "" {
			return processSortValue{}
		}
		return processSortValue{kind: 2, str: row.Username}
	}
	return processSortValue{}
}

func valueOrZero(p *float64) float64 {
	if p == nil {
		return 0
	}
	return *p
}

func sortProcessRows(rows []*ProcessRow, key string, ascendingFlag bool) {
	natural := key == "name" || key == "pid" || key == "nice"
	ascending := ascendingFlag != natural
	slices.SortStableFunc(rows, func(a, b *ProcessRow) int {
		x, y := processSortValueFor(key, a), processSortValueFor(key, b)
		if (x.kind == 0) != (y.kind == 0) {
			if x.kind == 0 {
				return 1
			}
			return -1
		}
		c := 0
		if x.kind != 0 {
			if x.kind == 2 {
				c = strings.Compare(x.str, y.str)
			} else {
				c = cmp.Compare(x.num, y.num)
			}
		}
		if c != 0 {
			if ascending {
				return c
			}
			return -c
		}
		return cmp.Compare(a.PID, b.PID)
	})
}

type appCandidate struct {
	entry *desktop.Entry
	arg   string
}

type appRegistry struct {
	entries    []*desktop.Entry
	execIndex  map[string][]appCandidate
	byKey      map[string]*desktop.Entry
	windowApps map[string]string
}

func newAppRegistry(entries []*desktop.Entry, windowApps map[string]string) *appRegistry {
	r := &appRegistry{
		execIndex:  make(map[string][]appCandidate),
		byKey:      make(map[string]*desktop.Entry),
		windowApps: windowApps,
	}
	for _, entry := range entries {
		if entry == nil || entry.Hidden {
			continue
		}
		r.entries = append(r.entries, entry)
		id := strings.ToLower(strings.TrimSuffix(entry.ID, ".desktop"))
		if id != "" {
			r.byKey[id] = entry
		}
		if name := strings.ToLower(entry.Name); name != "" {
			if _, exists := r.byKey[name]; !exists {
				r.byKey[name] = entry
			}
		}
		argv := strings.Fields(entry.Exec)
		if len(argv) == 0 {
			continue
		}
		program := filepath.Base(argv[0])
		arg := ""
		for _, a := range argv[1:] {
			if !strings.HasPrefix(a, "%") {
				arg = a
				break
			}
		}
		for _, key := range []string{argv[0], program} {
			r.execIndex[key] = append(r.execIndex[key], appCandidate{entry: entry, arg: arg})
		}
		if _, exists := r.byKey[strings.ToLower(program)]; !exists {
			r.byKey[strings.ToLower(program)] = entry
		}
	}
	return r
}

func (r *appRegistry) lookup(key string) *desktop.Entry {
	if key == "" {
		return nil
	}
	key = strings.ToLower(strings.TrimSuffix(key, ".desktop"))
	return r.byKey[key]
}

func (r *appRegistry) execEntry(program, fullCommand string) *desktop.Entry {
	if program == "" {
		return nil
	}
	arg := ""
	fields := strings.Fields(fullCommand)
	if len(fields) > 1 {
		arg = fields[1]
	}
	candidates := r.execIndex[program]
	if len(candidates) == 0 {
		candidates = r.execIndex[filepath.Base(program)]
	}
	for _, candidate := range candidates {
		if candidate.arg == arg {
			return candidate.entry
		}
	}
	for _, candidate := range candidates {
		if candidate.arg == "" {
			return candidate.entry
		}
	}
	return nil
}

func (r *appRegistry) resolve(row *ProcessRow) *desktop.Entry {
	if r.windowApps != nil {
		if appID := r.windowApps[strconv.Itoa(int(row.PID))]; appID != "" {
			if entry := r.lookup(appID); entry != nil {
				return entry
			}
		}
	}
	if row.ExecutablePath != "" {
		if entry := r.execEntry(row.ExecutablePath, row.FullCommand); entry != nil {
			return entry
		}
	}
	if entry := r.lookup(row.Command); entry != nil {
		return entry
	}
	if entry := r.execEntry(row.Command, row.FullCommand); entry != nil {
		return entry
	}
	if row.ExecutablePath != "" {
		return r.lookup(filepath.Base(row.ExecutablePath))
	}
	return nil
}
