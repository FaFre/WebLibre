# image_metadata

Finds and removes private metadata in JPEG and PNG files before a website
receives them. Pure Kotlin under `android/`, with no Android API in the format
code and no Dart API: `flutter_mozilla_components` calls it from the upload
review (`feature/uploadreview/`).

- `ImageMetadata.sniff` tells formats apart by their first bytes.
- `ImageMetadata.inspect` walks a file's segments or chunks and its EXIF IFDs,
  and reports what it found. Only what is on disk is reported; nothing is
  derived or filled in.
- `ImageMetadata.clean` writes a copy that keeps the compressed image data
  byte for byte and only an Orientation tag, then verifies that copy's bytes
  against the source.

One parser decides what is clean, what is shown and what is verified, so what
the review shows and what it removes cannot disagree.

Tests are plain JUnit (`melos run test-android --no-select`). The fixtures in
`android/src/test/resources/fixtures/` are made by `tool/make_fixtures.py`; their
README says what each holds.
