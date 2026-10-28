package dgop

import "testing"

const sampleSsOutput = `State Recv-Q Send-Q Local Address:Port Peer Address:Port Process
ESTAB 0 0 192.168.1.114:58328 120.233.18.62:443 users:(("firefox",pid=27636,fd=23))
	 cubic wscale:10,12 rto:278 rtt:77.2/16.808 bytes_sent:4578 bytes_acked:4579 bytes_received:3843
ESTAB 0 0 192.168.1.114:58330 120.233.18.62:443 users:(("firefox",pid=27636,fd=24))
	 cubic bytes_sent:1000 bytes_received:2000
ESTAB 0 0 192.168.1.114:53276 115.190.249.110:443 users:(("wpscloudsvr",pid=2041075,fd=146))
	 cubic bytes_sent:10 bytes_received:20
CLOSE-WAIT 32 0 192.168.1.114:1234 1.2.3.4:80
	 cubic bytes_sent:999 bytes_received:999
`

func TestParseSsOutputAggregatesPerPid(t *testing.T) {
	totals := parseSsOutput(sampleSsOutput)

	if len(totals) != 2 {
		t.Fatalf("expected 2 pids, got %d: %+v", len(totals), totals)
	}
	firefox := totals[27636]
	if firefox.sent != 5578 || firefox.recv != 5843 || firefox.conns != 2 {
		t.Fatalf("firefox totals wrong: %+v", firefox)
	}
	if firefox.name != "firefox" {
		t.Fatalf("firefox name wrong: %q", firefox.name)
	}
	if got := totals[2041075]; got.sent != 10 || got.recv != 20 || got.conns != 1 {
		t.Fatalf("wpscloudsvr totals wrong: %+v", got)
	}
	if _, ok := totals[0]; ok {
		t.Fatal("sockets without an owner must not be attributed to pid 0")
	}
}

func TestParseUsersPid(t *testing.T) {
	pid, name := parseUsersPid(`ESTAB 0 0 10.0.0.2:443 users:(("weird (name)",pid=42,fd=7),("dup",pid=43,fd=8))`)
	if pid != 42 || name != "weird (name)" {
		t.Fatalf("got pid=%d name=%q", pid, name)
	}
	if pid, _ := parseUsersPid(`CLOSE-WAIT 0 0 10.0.0.2:443 1.2.3.4:80`); pid != 0 {
		t.Fatalf("line without users must yield pid 0, got %d", pid)
	}
}

func TestParseSsBytes(t *testing.T) {
	sent, recv, ok := parseSsBytes("\t cubic bytes_sent:12345 bytes_acked:1 bytes_received:67890")
	if !ok || sent != 12345 || recv != 67890 {
		t.Fatalf("got sent=%d recv=%d ok=%v", sent, recv, ok)
	}
	if _, _, ok := parseSsBytes("\t cubic rtt:1/2"); ok {
		t.Fatal("line without byte counters must not parse")
	}
}

func TestBuildNetResponseFirstSnapshotListsSockets(t *testing.T) {
	totals := map[int32]pidTotals{
		7:  {sent: 100, recv: 400, conns: 1, name: "alpha"},
		9:  {sent: 900, recv: 100, conns: 2, name: "beta"},
		11: {sent: 5, recv: 5, conns: 1, name: "gamma"},
	}
	snap := &netCursor{interval: 1, totals: totals}

	resp := buildNetResponse(snap, nil, 2)
	if len(resp.Processes) != 2 {
		t.Fatalf("limit not applied: %+v", resp.Processes)
	}
	if resp.Processes[0].PID != 9 || resp.Processes[0].TxRate != 0 {
		t.Fatalf("expected beta first with zero rates, got %+v", resp.Processes[0])
	}
	if resp.Processes[0].TxTotal != 900 || resp.Processes[0].ConnCount != 2 {
		t.Fatalf("totals missing from snapshot row: %+v", resp.Processes[0])
	}
}

func TestBuildNetResponseRatesUseSnapshotInterval(t *testing.T) {
	totals := map[int32]pidTotals{
		3: {sent: 400, recv: 1000, conns: 1, name: "curl"},
	}
	rates := map[int32]pidTotals{
		3: {sent: 200, recv: 500, conns: 1, name: "curl"},
	}
	snap := &netCursor{interval: 2, totals: totals}

	resp := buildNetResponse(snap, rates, 10)
	if len(resp.Processes) != 1 {
		t.Fatalf("expected one row, got %+v", resp.Processes)
	}
	row := resp.Processes[0]
	if row.TxRate != 100 || row.RxRate != 250 {
		t.Fatalf("rates must be deltas / interval: %+v", row)
	}

	// A pid that only appears in the newest snapshot has no baseline yet.
	if got := buildNetResponse(snap, map[int32]pidTotals{}, 10); len(got.Processes) != 0 {
		t.Fatalf("new pids must wait for a baseline, got %+v", got.Processes)
	}
}
