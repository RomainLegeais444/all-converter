<img src="docs/presentation.png" alt="Enfin, ça rentre. All Converter met tes fichiers au bon format, sans quitter ton Mac. Photo d'un cube de bois blanc qui devient rond pour entrer dans le trou d'une planche orange.">

<h1 align="center">All Converter</h1>

<p align="center">
  Convertir et compresser presque n'importe quel fichier sur ton Mac : vidéo, audio, image, PDF, documents, présentations, tableurs, données, sous-titres et archives. Gratuit, open source, hors ligne.
</p>

<p align="center">
  <img src="docs/capture.png" width="800" alt="Fenêtre d'All Converter">
</p>

<p align="center"><a href="README.md">English version</a></p>

## Pourquoi

Les convertisseurs en ligne envoient tes fichiers sur le serveur de quelqu'un d'autre, et la plupart des convertisseurs Mac se vendent par abonnement. All Converter tourne sur ton Mac et n'envoie rien. L'essentiel du travail est fait par ce que macOS embarque déjà (ImageIO, le moteur de TextEdit, PDFKit, Vision, bsdtar) ; ffmpeg, pandoc et LibreOffice prennent le relais là où macOS s'arrête.

## Ce qu'il convertit

| Tu déposes | Tu obtiens |
|---|---|
| **Vidéo** (MP4, MOV, MKV, AVI, WebM, WMV, MTS, etc.) | MP4 (H.264, H.265, AV1), MOV (H.264, ProRes 422 HQ), MKV, WebM, AVI, WMV, FLV, M4V, MPEG-2, MPEG-TS, 3GP, GIF animé, le son seul, une image clé en JPEG ou PNG |
| **Audio** (MP3, WAV, FLAC, AAC, OGG, Opus, WMA, AIFF, etc.) | MP3, M4A (AAC ou Apple Lossless), AAC, WAV, AIFF, FLAC, Opus, OGG, WMA, AC3, CAF, MKA, sonnerie iPhone |
| **Image** (RAW d'appareil photo et SVG compris) | PNG, JPEG, HEIC, AVIF, WebP, TIFF, GIF, BMP, JPEG 2000, PSD, OpenEXR, ICO, ICNS, TGA, PBM, KTX2, PDF, SVG (tracé, surtout pour les logos et dessins), et le texte par OCR |
| **PDF** | Word, ODT, RTF, HTML, Markdown, texte, EPUB, une image par page, un PDF par page ; plusieurs PDF réunis en un seul |
| **Document** (Word, ODT, RTF, HTML, Markdown, LaTeX, EPUB, livres Kindle, Pages, etc.) | PDF, Word (DOCX, DOC), ODT, RTF, RTFD, HTML, Markdown, texte, EPUB, LaTeX, Typst, reStructuredText, Org, AsciiDoc, MediaWiki, PowerPoint à partir des titres, Kindle (AZW3, MOBI) |
| **Présentation** (PowerPoint, Keynote, ODP) | PDF, PPTX, PPT, ODP, une image par diapo, texte |
| **Tableur et données** (Excel, ODS, Numbers, CSV, JSON, plist) | XLSX, XLS, ODS, CSV, TSV, JSON, YAML, plist, PDF, HTML |
| **Sous-titres** | SRT, WebVTT, ASS, SSA |
| **Archive, fichier ou dossier** (ZIP, 7z, RAR, ISO, TAR) | ZIP, 7z, TAR.GZ, TAR.XZ, TAR.BZ2, TAR |

## Compression vidéo

Dès que la liste contient une vidéo, une barre de compression apparaît :

1. **Poids visé en Mo** : le H.264 est encodé en deux passes, le fichier tombe près du poids demandé (5 Mo demandés, 4,8 Mo obtenus dans nos tests).
2. **Résolution** : originale, ou de 2160p à 360p.
3. **Images par seconde** : 60, 30, 25, 24 ou 15.
4. **Sans le son** : retire la piste audio.
5. **Rapide (puce Apple)** : encodage matériel VideoToolbox, environ 5 fois plus rapide, fichier un peu plus lourd.

Mesuré sur une vidéo de test de 20 secondes en 1080p qui pesait 631 Mo : 10,3 Mo en 720p H.264, 3,4 Mo en 720p H.265, 3,0 Mo avec la puce Apple et 3 Mo visés.

## Sécurité

1. L'original n'est jamais modifié. Le résultat est écrit à côté, ou dans le dossier que tu choisis.
2. Un fichier existant n'est jamais écrasé : le nouveau s'appelle `fichier (1).ext`.
3. Une conversion ratée ne laisse aucun fichier à moitié écrit.

## Prérequis

1. macOS 14 ou plus récent, Mac à puce Apple (construit et testé sur macOS 27).
2. Vidéo, audio, WebP, image vers SVG et livre Kindle vers EPUB marchent sans rien installer : les outils sont dans l'app.
3. Facultatif, pour plus de formats : [pandoc](https://pandoc.org) (EPUB, LaTeX et compagnie), [LibreOffice](https://fr.libreoffice.org) (présentations, vieux Excel, ODS, Numbers, Pages, Keynote), [calibre](https://calibre-ebook.com) (écrire du Kindle AZW3 et MOBI). L'app masque les formats dont l'outil manque. Les livres protégés par DRM sont refusés.

```bash
brew install pandoc
```

```bash
brew install --cask libreoffice calibre
```

## Installation

### Téléchargement

Récupère `AllConverter.app.zip` sur la page [Releases](../../releases), décompresse-le et glisse `All Converter.app` dans Applications.

L'app n'est pas notarisée par Apple : macOS la bloque au premier lancement. Pour l'autoriser, fais un clic droit sur l'app puis « Ouvrir », ou lance :

```bash
xattr -dr com.apple.quarantine "/Applications/All Converter.app"
```

### Construire depuis le code

Il faut Xcode ou ses outils en ligne de commande (Swift 6).

```bash
git clone https://github.com/RomainLegeais444/all-converter.git && cd all-converter && ./build.sh
```

Lance une fois `outils/construire.sh` avant, pour mettre ffmpeg et les autres outils dans l'app (rien n'est installé sur ton Mac) ; sans lui, l'app utilise ceux de Homebrew. `build.sh` construit l'app, la signe localement et l'installe dans `~/Applications`.

## Ligne de commande

Le même programme convertit sans fenêtre, pratique pour les scripts et les automatisations :

```bash
"All Converter.app/Contents/MacOS/AllConverter" --convert video.mov vid.mp4 ~/Desktop compacte --height 720 --mb 10
```

Pour réunir des PDF : `--merge <dossier de sortie> a.pdf b.pdf`. La liste des identifiants de formats s'obtient avec `--list-formats`. Options vidéo : `--height`, `--mb`, `--fps`, `--hw`, `--noaudio`.

## Tests

```bash
swift test
```

21 tests convertissent de vrais fichiers (ffmpeg, pandoc et LibreOffice compris, ignorés si l'outil manque).

## Licence

MIT, voir [LICENSE](LICENSE). Fait par [Liberum Studio](https://github.com/RomainLegeais444) avec Claude Code.

L'app embarque des programmes séparés, sous leur propre licence : ffmpeg avec x264 et x265, et potrace (GPL), libmobi et LAME (LGPL), SVT-AV1, libvpx, dav1d, Opus et libwebp (BSD). Ils sont fabriqués sans modification depuis les sources officielles par [`outils/construire.sh`](outils/construire.sh), qui liste les versions et empreintes exactes. Textes des licences dans `Contents/Resources/licences`.
