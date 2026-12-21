package network

import (
	"os"
	"path/filepath"
	"testing"

	"github.com/duxlabs-dev/dux-shell/core/internal/qrcode"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestTextQRCodeIsPrivate(t *testing.T) {
	runtime := t.TempDir()
	t.Setenv("XDG_RUNTIME_DIR", runtime)

	paths, err := generateTextQRCode("WIFI:T:WPA;S:home;P:secret;;")
	require.NoError(t, err)

	dir := filepath.Join(runtime, "dms", "qrcode")
	for _, path := range paths {
		assert.Equal(t, dir, filepath.Dir(path))
		info, err := os.Stat(path)
		require.NoError(t, err)
		assert.Equal(t, os.FileMode(0o600), info.Mode().Perm())
		assert.True(t, isValidQRCodePath(path))
	}
	info, err := os.Stat(dir)
	require.NoError(t, err)
	assert.Equal(t, os.FileMode(0o700), info.Mode().Perm())
}

func TestIsValidQRCodePath(t *testing.T) {
	runtime := t.TempDir()
	t.Setenv("XDG_RUNTIME_DIR", runtime)
	themed, _ := qrCodePaths("home")

	assert.True(t, isValidQRCodePath(themed))
	assert.True(t, isValidQRCodePath(filepath.Join(runtime, "dms", "qrcode", "scan-123.jpg")))
	for _, path := range []string{
		"/tmp/dank-wifi-qrcode-home-themed.png",
		filepath.Join(runtime, "dms", "qrcode", "..", "settings.png"),
		filepath.Join(runtime, "dms", "qrcode", "sub", "x.png"),
		filepath.Join(runtime, "dms", "qrcode", "x.txt"),
		filepath.Join(runtime, "dms", "qrcode", "scan-123.gif"),
		filepath.Join(runtime, "dms", "qrcode", "other-123.jpg"),
	} {
		assert.False(t, isValidQRCodePath(path), path)
	}
}

func TestDecodeScanImage(t *testing.T) {
	runtime := t.TempDir()
	t.Setenv("XDG_RUNTIME_DIR", runtime)

	dir := filepath.Join(runtime, "dms", "qrcode")
	require.NoError(t, os.MkdirAll(dir, 0o700))
	pngBytes, err := qrcode.RenderPNG("WIFI:T:WPA;S:home;P:secret;;", qrcode.ImageOptions{})
	require.NoError(t, err)
	path := filepath.Join(dir, "scan-42.png")
	require.NoError(t, os.WriteFile(path, pngBytes, 0o600))

	text, err := decodeScanImage(path)
	require.NoError(t, err)
	assert.Equal(t, "WIFI:T:WPA;S:home;P:secret;;", text)

	_, err = decodeScanImage(filepath.Join(dir, "wifi-home-themed.png"))
	assert.Error(t, err)
}
