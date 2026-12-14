# Fixtures

Tiny synthetic images (16×16 or 32×32 gradients); no personal photo. Made by

```bash
python3 packages/image_metadata/tool/make_fixtures.py
```

which encodes the base images with Pillow and builds every metadata segment and
chunk byte by byte, so each file holds exactly what its tests expect, including
the malformed ones no tool writes. The script's comments say what goes where.
exiftool (`exiftool -a -G1 -u <file>`) reads all of them as described below;
it is a check, not a dependency.

| File | Holds |
|---|---|
| `base.jpg`, `base.png` | nothing private: clean |
| `exif_full.jpg` | Orientation 6; GPS N/E with altitude, GPS date and time; DateTimeOriginal with OffsetTimeOriginal, DateTimeDigitized, DateTime; make, model, lens make and model, software; body and lens serial numbers, ImageUniqueID, owner, artist, copyright; rendering tags (big-endian) |
| `gps_below_sea.jpg` | GPS S/W, GPSAltitudeRef 1; Make stored as a SHORT, PrintIM, a tag of unknown type 99, UserComment and MakerNote (UNDEFINED) (little-endian) |
| `orientation_only.jpg` | Orientation 6 and rendering tags only: clean |
| `original_time_only.jpg` | DateTimeOriginal only (no DateTime to derive) |
| `previews_presence.jpg` | progressive; JFIF thumbnail, EXIF IFD1 thumbnail, JFXX thumbnail, XMP, Extended XMP, IPTC, a COM between scans |
| `duplicate_exif_c2pa.jpg` | two EXIF blocks (Orientation 6; then Orientation 3 and a make), APP11 JUMBF (C2PA) |
| `ultra_hdr.jpg` | MPF, `hdrgm` XMP, a gain map JPEG after the EOI |
| `motion_photo.jpg` | `GCamera:MotionPhoto` XMP, MP4 boxes after the EOI |
| `cmyk_adobe.jpg` | CMYK with APP14 Adobe, EXIF Orientation 3 and a make, no JFIF |
| `restart_markers.jpg` | DRI and RSTn markers in the entropy-coded data, Orientation 5 |
| `grayscale.jpg` | one component, a model |
| `truncated.jpg` | cut inside the entropy-coded data |
| `bad_length.jpg` | an APP1 length running past the end of the file |
| `exif_loop.jpg` | IFD1's next-IFD offset points back at IFD0 |
| `exif_text.png` | eXIf (Orientation 8, make, DateTimeOriginal), tEXt `parameters`, iTXt XMP, tIME before IDAT; zTXt `Comment` after it |
| `trns_text.png` | palette with tRNS, tEXt `Author` |
| `apng_idot.png` | APNG (acTL, fcTL, fdAT), iDOT, eXIf Orientation 6 |
| `bad_crc.png` | an IDAT CRC that does not match |
| `bad_length.png` | an IDAT length running past the end of the file |
| `trailing.png` | bytes after IEND |
| `exif_gps.png` | eXIf (make, DateTimeOriginal, GPS N/E with altitude and date), tEXt `Comment` |
| `exif_gps_redacted.png` | `exif_gps.png` as Android's media location redaction serves it to an app without ACCESS_MEDIA_LOCATION: the GPS values zeroed in place, the eXIf chunk's CRC left stale. Byte for byte what Waydroid's MediaProvider (Android 13) returned for `exif_gps.png` through DocumentsUI's device root (2026-12-11). |
| `exif_gps_rotated_redacted.png` | the same redaction with Orientation 6 in IFD0 |
