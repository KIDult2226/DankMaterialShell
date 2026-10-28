package dgop

// Per-process network usage collector (Dux fork extension).
//
// /proc/net/{tcp,udp} only exposes queue lengths, not cumulative byte counts,
// so per-socket totals come from `ss -tinp` (kernel tcp_info bytes_sent /
// bytes_received) with pid attribution from the socket's `users:` field.
// Bytes are cumulative: a cursor snapshot computes per-interval deltas per
// pid. Sockets owned by other users (no pid visible) are skipped.

import (
	"fmt"
	"os"
	"os/exec"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"
)

type ProcessNetInfo struct {
	PID       int32   `json:"pid"`
	Name      string  `json:"name"`
	RxRate    float64 `json:"rxRate"`
	TxRate    float64 `json:"txRate"`
	RxTotal   uint64  `json:"rxTotal"`
	TxTotal   uint64  `json:"txTotal"`
	Command   string  `json:"command,omitempty"`
	ConnCount int     `json:"connCount"`
}

type ProcessNetResponse struct {
	Processes []ProcessNetInfo `json:"processes"`
	Cursor    string           `json:"cursor"`
}

type pidTotals struct {
	sent  uint64
	recv  uint64
	conns int
	name  string
}

type netCursor struct {
	when     time.Time
	interval float64 // seconds since the previous snapshot (rate basis)
	totals   map[int32]pidTotals
}

var (
	netMu       sync.Mutex
	lastNetSnap *netCursor
	netCacheTTL = 600 * time.Millisecond
)

// GetProcessNetUsage returns per-process rx/tx rates since the previous sample.
func GetProcessNetUsage(cursor string, limit int) (*ProcessNetResponse, string, error) {
	now := time.Now()

	netMu.Lock()
	defer netMu.Unlock()

	if lastNetSnap != nil && cursor != "" && now.Sub(lastNetSnap.when) < netCacheTTL {
		return buildNetResponse(lastNetSnap, nil, limit), encodeNetCursor(now), nil
	}

	totals, err := collectSs()
	if err != nil {
		return nil, "", err
	}

	snap := &netCursor{when: now, interval: 1, totals: totals}
	var rates map[int32]pidTotals
	if lastNetSnap != nil {
		if dt := now.Sub(lastNetSnap.when).Seconds(); dt > 0.05 {
			snap.interval = dt
		}
		rates = map[int32]pidTotals{}
		for pid, t := range totals {
			prev, ok := lastNetSnap.totals[pid]
			if !ok {
				continue // new pid: no baseline yet
			}
			rates[pid] = pidTotals{
				sent:  delta64(t.sent, prev.sent),
				recv:  delta64(t.recv, prev.recv),
				conns: t.conns,
				name:  t.name,
			}
		}
	}

	lastNetSnap = snap
	return buildNetResponse(snap, rates, limit), encodeNetCursor(now), nil
}

func delta64(cur, prev uint64) uint64 {
	if cur < prev { // counter reset (socket re-created)
		return cur
	}
	return cur - prev
}

// buildNetResponse builds the response from a snapshot plus the per-pid byte
// deltas measured against the previous snapshot. A nil rates map (first call or
// cache hit) reports the live sockets with zero rates so the UI can list them.
func buildNetResponse(snap *netCursor, rates map[int32]pidTotals, limit int) *ProcessNetResponse {
	dt := snap.interval
	if dt < 0.05 {
		dt = 1
	}
	resp := &ProcessNetResponse{Cursor: encodeNetCursor(snap.when)}
	type row struct {
		info ProcessNetInfo
		sum  uint64
	}
	rows := make([]row, 0, len(snap.totals))
	for pid, t := range snap.totals {
		r, ok := rates[pid]
		if rates != nil && !ok {
			continue
		}
		info := ProcessNetInfo{
			PID:       pid,
			Name:      t.name,
			RxTotal:   t.recv,
			TxTotal:   t.sent,
			ConnCount: t.conns,
			Command:   commandFor(pid),
		}
		if rates != nil {
			info.RxRate = float64(r.recv) / dt
			info.TxRate = float64(r.sent) / dt
			info.ConnCount = r.conns
			if r.name != "" {
				info.Name = r.name
			}
		}
		if info.Name == "" {
			info.Name = fmt.Sprintf("[%d]", pid)
		}
		rows = append(rows, row{info: info, sum: r.recv + r.sent})
	}
	sort.Slice(rows, func(i, j int) bool {
		if rows[i].sum != rows[j].sum {
			return rows[i].sum > rows[j].sum
		}
		return rows[i].info.RxTotal+rows[i].info.TxTotal > rows[j].info.RxTotal+rows[j].info.TxTotal
	})
	n := limit
	if n <= 0 || n > len(rows) {
		n = len(rows)
	}
	for _, r := range rows[:n] {
		resp.Processes = append(resp.Processes, r.info)
	}
	return resp
}

func encodeNetCursor(t time.Time) string {
	return strconv.FormatInt(t.UnixMilli(), 10)
}

// collectSs parses `ss -tinp` into cumulative per-pid byte totals.
func collectSs() (map[int32]pidTotals, error) {
	out, err := exec.Command("ss", "-tinp").Output()
	if err != nil {
		return nil, fmt.Errorf("ss -tinp failed: %w", err)
	}
	return parseSsOutput(string(out)), nil
}

// parseSsOutput walks `ss -tinp` output. Connection lines may carry a
// `users:(("name",pid=N,fd=M),...)` suffix and are followed by one
// tab-indented tcp_info line carrying bytes_sent and bytes_received.
func parseSsOutput(out string) map[int32]pidTotals {
	totals := map[int32]pidTotals{}
	lines := strings.Split(out, "\n")
	var pendingPid int32
	var pendingName string
	var pendingSockets int
	for _, line := range lines {
		if line == "" {
			continue
		}
		if line[0] != '\t' && line[0] != ' ' {
			// Connection header line: extract the first pid owner.
			pendingPid, pendingName = parseUsersPid(line)
			pendingSockets = 0
			if pendingPid > 0 {
				pendingSockets = strings.Count(line, "pid=")
			}
			continue
		}
		if pendingPid <= 0 {
			continue
		}
		sent, recv, ok := parseSsBytes(line)
		if !ok {
			continue
		}
		t := totals[pendingPid]
		t.sent += sent
		t.recv += recv
		t.conns += pendingSockets
		if t.name == "" {
			if pendingName != "" {
				t.name = pendingName
			} else {
				t.name = commFor(pendingPid)
			}
		}
		totals[pendingPid] = t
		pendingPid = 0 // one info line per connection line
	}
	return totals
}

// parseUsersPid extracts `users:(("name",pid=123,fd=4))` from an ss line.
func parseUsersPid(line string) (int32, string) {
	idx := strings.Index(line, "users:(")
	if idx < 0 {
		return 0, ""
	}
	rest := line[idx:]
	pidIdx := strings.Index(rest, "pid=")
	if pidIdx < 0 {
		return 0, ""
	}
	numStart := pidIdx + len("pid=")
	numEnd := numStart
	for numEnd < len(rest) && rest[numEnd] >= '0' && rest[numEnd] <= '9' {
		numEnd++
	}
	pid, err := strconv.ParseInt(rest[numStart:numEnd], 10, 32)
	if err != nil {
		return 0, ""
	}
	name := ""
	if nameIdx := strings.Index(rest, "((\""); nameIdx >= 0 {
		nameStart := nameIdx + 3
		if nameEnd := strings.Index(rest[nameStart:], "\""); nameEnd > 0 {
			name = rest[nameStart : nameStart+nameEnd]
		}
	}
	return int32(pid), name
}

// parseSsBytes extracts bytes_sent / bytes_received from a tcp_info line.
func parseSsBytes(line string) (uint64, uint64, bool) {
	sent, ok1 := tokenUint(line, "bytes_sent:")
	recv, ok2 := tokenUint(line, "bytes_received:")
	if !ok1 && !ok2 {
		return 0, 0, false
	}
	return sent, recv, true
}

func tokenUint(line, token string) (uint64, bool) {
	idx := strings.Index(line, token)
	if idx < 0 {
		return 0, false
	}
	numStart := idx + len(token)
	numEnd := numStart
	for numEnd < len(line) && line[numEnd] >= '0' && line[numEnd] <= '9' {
		numEnd++
	}
	if numEnd == numStart {
		return 0, false
	}
	v, err := strconv.ParseUint(line[numStart:numEnd], 10, 64)
	if err != nil {
		return 0, false
	}
	return v, true
}

func commFor(pid int32) string {
	b, err := os.ReadFile(fmt.Sprintf("/proc/%d/comm", pid))
	if err != nil {
		return ""
	}
	return strings.TrimSpace(string(b))
}

// commandFor returns a short command line for the pid, used as the row subtitle.
func commandFor(pid int32) string {
	b, err := os.ReadFile(fmt.Sprintf("/proc/%d/cmdline", pid))
	if err != nil {
		return ""
	}
	parts := strings.Split(strings.TrimRight(string(b), "\x00"), "\x00")
	keep := parts[:0]
	for _, part := range parts {
		if part != "" {
			keep = append(keep, part)
		}
	}
	cmd := strings.Join(keep, " ")
	if len(cmd) > 200 {
		cmd = cmd[:200]
	}
	return cmd
}
