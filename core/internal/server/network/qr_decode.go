package network

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"

	"github.com/duxlabs-dev/dux-go/ipc"
	"github.com/duxlabs-dev/dux-go/ipc/params"
	"github.com/duxlabs-dev/dux-shell/core/internal/qrcode"
)

const maxScanImageBytes = 8 << 20

type qrDecodeResult struct {
	Text string `json:"text"`
}

// Scanner frames are written by the shell into the private runtime QR directory.
// They use a scan- prefix and never overwrite generated QR code files.
func isValidScanImagePath(path string) bool {
	clean := filepath.Clean(path)
	if filepath.Dir(clean) != qrCodeDir() {
		return false
	}
	base := filepath.Base(clean)
	if !strings.HasPrefix(base, "scan-") {
		return false
	}
	switch strings.ToLower(filepath.Ext(base)) {
	case ".jpg", ".jpeg", ".png":
		return true
	default:
		return false
	}
}

func decodeScanImage(path string) (string, error) {
	if !isValidScanImagePath(path) {
		return "", fmt.Errorf("invalid QR scan image path")
	}
	info, err := os.Lstat(path)
	if err != nil {
		return "", err
	}
	if !info.Mode().IsRegular() {
		return "", fmt.Errorf("invalid QR scan image")
	}
	if info.Size() > maxScanImageBytes {
		return "", fmt.Errorf("QR scan image too large")
	}
	return qrcode.DecodeFile(path)
}

func handleDecodeQRCode(conn *ipc.ConnWriter, req ipc.Request, _ *Manager) {
	path, err := params.String(req.Params, "path")
	if err != nil {
		conn.RespondError(req.ID, err.Error())
		return
	}
	if !isValidScanImagePath(path) {
		conn.RespondError(req.ID, "invalid QR scan image path")
		return
	}
	// The captured frame can contain anything in front of the camera; don't keep it around.
	defer os.Remove(path)

	text, err := decodeScanImage(path)
	if err != nil && !errors.Is(err, qrcode.ErrNoQRCode) {
		conn.RespondError(req.ID, err.Error())
		return
	}
	conn.Respond(req.ID, qrDecodeResult{Text: text})
}
