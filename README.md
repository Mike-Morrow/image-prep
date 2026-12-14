# Image Prep

A small, native macOS app for getting an image ready to use: crop it, resize it, convert it, and fit it under an upload size limit. Everything runs on your Mac; nothing is uploaded.

## Features

- **Get images in:** drag and drop, Choose File (⌘O), paste from the clipboard (⌘V), or drop onto the Dock icon.
- **Crop:** drag the crop box and its corners. Free or fixed aspect ratios (1:1, 4:3, 3:2, 16:9, 4:5, 9:16).
- **Upscale:** 2×, 3× or 4× (Lanczos resampling plus light sharpening, not AI), with Undo.
- **Resize:** original size, scale by %, custom width × height, or common sizes: slides, thumbnails and icons, HD/4K screens, social media, web and email, print at 300 dpi. Choosing a size locks the crop to its shape, so images are never stretched.
- **Convert:** JPEG, PNG, WebP, HEIC, AVIF, TIFF, GIF, BMP, with a quality slider for lossy formats.
- **File size limit:** set a maximum in KB or MB. The app lowers quality first (down to 40%), then shrinks dimensions until the file fits, and tells you what it changed.
- **Get images out:** Export (⌘S), or drag the "Drag out" handle above the image into Finder, Mail, Slack, or a browser upload box.

Metadata (EXIF, location, etc.) is stripped from saved files.

## Requirements

- macOS 14 or later on Apple Silicon
- Xcode Command Line Tools (`xcode-select --install`); full Xcode isn't needed
- Optional, for WebP output: `brew install webp` (macOS can't write WebP on its own; the option is hidden without it)

## Build and run

```sh
./build.sh
open "Image Prep.app"
```

To install, copy `Image Prep.app` into `/Applications`.

## Notes

- Size limits use 1 MB = 1,000,000 bytes (like Finder), which is slightly stricter than sites that mean 1,048,576, so files always fit.
- Output is capped at 16,000 px per side.

## License

MIT
