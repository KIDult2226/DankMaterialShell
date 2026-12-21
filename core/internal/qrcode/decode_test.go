package qrcode

import (
	"errors"
	"image"
	"image/color"
	"image/png"
	"os"
	"path/filepath"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestDecodeFileRoundTrip(t *testing.T) {
	payload := `WIFI:T:WPA;S:测试网络;P:p@ss\;word\\;H:true;;`
	pngBytes, err := RenderPNG(payload, ImageOptions{})
	require.NoError(t, err)

	path := filepath.Join(t.TempDir(), "scan.png")
	require.NoError(t, os.WriteFile(path, pngBytes, 0o600))

	text, err := DecodeFile(path)
	require.NoError(t, err)
	assert.Equal(t, payload, text)
}

func TestDecodeFileWithoutQRCode(t *testing.T) {
	img := image.NewRGBA(image.Rect(0, 0, 64, 64))
	for y := range 64 {
		for x := range 64 {
			img.Set(x, y, color.RGBA{R: 255, G: 255, B: 255, A: 255})
		}
	}
	var buf []byte
	buf, err := func() ([]byte, error) {
		f, err := os.CreateTemp(t.TempDir(), "blank-*.png")
		if err != nil {
			return nil, err
		}
		defer f.Close()
		if err := png.Encode(f, img); err != nil {
			return nil, err
		}
		return os.ReadFile(f.Name())
	}()
	require.NoError(t, err)

	path := filepath.Join(t.TempDir(), "blank.png")
	require.NoError(t, os.WriteFile(path, buf, 0o600))

	text, err := DecodeFile(path)
	assert.ErrorIs(t, err, ErrNoQRCode)
	assert.Empty(t, text)
}

func TestDecodeFileRejectsNonImage(t *testing.T) {
	path := filepath.Join(t.TempDir(), "scan.jpg")
	require.NoError(t, os.WriteFile(path, []byte("not an image"), 0o600))

	_, err := DecodeFile(path)
	require.Error(t, err)
	assert.False(t, errors.Is(err, ErrNoQRCode))
}
