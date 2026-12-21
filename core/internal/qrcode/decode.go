package qrcode

import (
	"errors"
	"fmt"
	"image"
	_ "image/jpeg"
	_ "image/png"
	"os"

	"github.com/makiuchi-d/gozxing"
	zxingqr "github.com/makiuchi-d/gozxing/qrcode"
)

// ErrNoQRCode means the image decoded fine but contains no readable QR code.
var ErrNoQRCode = errors.New("no QR code found")

var decodeHints = map[gozxing.DecodeHintType]any{
	gozxing.DecodeHintType_TRY_HARDER:    true,
	gozxing.DecodeHintType_CHARACTER_SET: "UTF-8",
}

// DecodeImage returns the text of the first QR code in img.
func DecodeImage(img image.Image) (string, error) {
	bitmap, err := gozxing.NewBinaryBitmapFromImage(img)
	if err != nil {
		return "", fmt.Errorf("prepare QR image: %w", err)
	}
	// Any QR reader error (not found, checksum, format) means no usable code.
	result, err := zxingqr.NewQRCodeReader().Decode(bitmap, decodeHints)
	if err != nil {
		return "", ErrNoQRCode
	}
	return result.GetText(), nil
}

// DecodeFile reads an image file and returns its QR code text.
func DecodeFile(path string) (string, error) {
	f, err := os.Open(path)
	if err != nil {
		return "", err
	}
	defer f.Close()

	img, _, err := image.Decode(f)
	if err != nil {
		return "", fmt.Errorf("decode image: %w", err)
	}
	return DecodeImage(img)
}
