<img src="docs/presentation-en.png" alt="Finally, it fits. All Converter puts your files in the right format, without leaving your Mac. Photo of a white wooden cube turning into a cylinder to enter a round hole in an orange board.">

<h1 align="center">All Converter</h1>

<p align="center">
  Convert and compress almost any file on your Mac: video, audio, images, PDF, documents, slides, spreadsheets, data, subtitles and archives. Free, open source, offline.
</p>

<p align="center">
  <img src="docs/capture.png" width="800" alt="All Converter window">
</p>

<p align="center"><a href="README.fr.md">Version française</a></p>

> The app interface is in French for now.

## Why

Online converters upload your files to someone else's server, and most Mac converters are sold by subscription. All Converter runs on your Mac and sends nothing anywhere. Most of the work is done by what macOS already ships (ImageIO, the TextEdit engine, PDFKit, Vision, bsdtar); ffmpeg, pandoc and LibreOffice take over where macOS stops.

## What it converts

| You drop | You get |
|---|---|
| **Video** (MP4, MOV, MKV, AVI, WebM, WMV, MTS, and more) | MP4 (H.264, H.265, AV1), MOV (H.264, ProRes 422 HQ), MKV, WebM, AVI, WMV, FLV, M4V, MPEG-2, MPEG-TS, 3GP, animated GIF, audio only, a key frame as JPEG or PNG |
| **Audio** (MP3, WAV, FLAC, AAC, OGG, Opus, WMA, AIFF, and more) | MP3, M4A (AAC or Apple Lossless), AAC, WAV, AIFF, FLAC, Opus, OGG, WMA, AC3, CAF, MKA, iPhone ringtone |
| **Image** (camera RAW and SVG included) | PNG, JPEG, HEIC, AVIF, WebP, TIFF, GIF, BMP, JPEG 2000, PSD, OpenEXR, ICO, ICNS, TGA, PBM, KTX2, PDF, SVG (traced, best for logos and drawings), and text by OCR |
| **PDF** | Word, ODT, RTF, HTML, Markdown, text, EPUB, one image per page, one PDF per page; several PDFs merged into one |
| **Document** (Word, ODT, RTF, HTML, Markdown, LaTeX, EPUB, Kindle books, Pages, and more) | PDF, Word (DOCX, DOC), ODT, RTF, RTFD, HTML, Markdown, text, EPUB, LaTeX, Typst, reStructuredText, Org, AsciiDoc, MediaWiki, PowerPoint from headings, Kindle (AZW3, MOBI) |
| **Slides** (PowerPoint, Keynote, ODP) | PDF, PPTX, PPT, ODP, one image per slide, text |
| **Spreadsheet and data** (Excel, ODS, Numbers, CSV, JSON, plist) | XLSX, XLS, ODS, CSV, TSV, JSON, YAML, plist, PDF, HTML |
| **Subtitles** | SRT, WebVTT, ASS, SSA |
| **Archive, file or folder** (ZIP, 7z, RAR, ISO, TAR) | ZIP, 7z, TAR.GZ, TAR.XZ, TAR.BZ2, TAR |

## Video compression

When the list holds a video, a compression bar appears:

1. **Target size in MB**: H.264 is encoded in two passes, so the file lands close to the size you asked for (5 MB asked, 4.8 MB obtained in our tests).
2. **Resolution**: original, or from 2160p down to 360p.
3. **Frame rate**: 60, 30, 25, 24 or 15.
4. **No sound**: drops the audio track.
5. **Fast (Apple chip)**: hardware encoding with VideoToolbox, about 5 times faster, slightly larger file.

Measured on a 20-second 1080p test clip of 631 MB: 10.3 MB at 720p in H.264, 3.4 MB at 720p in H.265, 3.0 MB with the Apple chip and a 3 MB target.

## Safety

1. The original is never touched. The result is written next to it, or in the folder you choose.
2. An existing file is never overwritten: the new one is named `file (1).ext`.
3. A failed conversion leaves no half-written file behind.

## Requirements

1. macOS 14 or later, Mac with Apple silicon (built and tested on macOS 27).
2. Video, audio, WebP, SVG tracing and turning Kindle books into EPUB work out of the box: the tools are inside the app.
3. Optional, for more formats: [pandoc](https://pandoc.org) (EPUB, LaTeX and friends), [LibreOffice](https://www.libreoffice.org) (slides, old Excel files, ODS, Numbers, Pages, Keynote), [calibre](https://calibre-ebook.com) (writing Kindle AZW3 and MOBI). The app hides the formats whose tool is missing. Books protected by DRM are refused.

```bash
brew install pandoc
```

```bash
brew install --cask libreoffice calibre
```

## Install

### Download

Get `AllConverter.app.zip` from the [Releases](../../releases) page, unzip it and drag `All Converter.app` to Applications.

The app is not notarized by Apple, so macOS blocks it on first launch. To allow it, right-click the app and choose "Open", or run:

```bash
xattr -dr com.apple.quarantine "/Applications/All Converter.app"
```

### Build from source

You need Xcode or its command line tools (Swift 6).

```bash
git clone https://github.com/RomainLegeais444/all-converter.git && cd all-converter && ./build.sh
```

Run `outils/construire.sh` once before to put ffmpeg and the other tools inside the app (nothing is installed on your Mac); without it the app uses the Homebrew ones. `build.sh` builds the app, signs it locally and installs it in `~/Applications`.

## Command line

The same binary converts without the window, which is handy for scripts and automations:

```bash
"All Converter.app/Contents/MacOS/AllConverter" --convert video.mov vid.mp4 ~/Desktop compacte --height 720 --mb 10
```

To merge PDFs: `--merge <output folder> a.pdf b.pdf`. List the format ids with `--list-formats`. Video options: `--height`, `--mb`, `--fps`, `--hw`, `--noaudio`.

## Tests

```bash
swift test
```

21 tests convert real files (ffmpeg, pandoc and LibreOffice included, skipped when the tool is missing).

## License

MIT, see [LICENSE](LICENSE). Built by [Liberum Studio](https://github.com/RomainLegeais444) with Claude Code.

The app ships separate programs under their own licenses: ffmpeg with x264 and x265, and potrace (GPL), libmobi and LAME (LGPL), SVT-AV1, libvpx, dav1d, Opus and libwebp (BSD). They are built unmodified from the official sources by [`outils/construire.sh`](outils/construire.sh), which lists the exact versions and checksums. License texts are in `Contents/Resources/licences`.
