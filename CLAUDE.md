# All Converter

Règles durables du projet. L'état et la prochaine action vivent dans `00-PLAN.md` ; les erreurs à ne pas refaire dans `lessons.md`.

## Ce que c'est
App Mac native (SwiftUI) qui convertit et compresse vidéo, audio, image (RAW, SVG compris), PDF, documents, présentations, tableurs, livres numériques, données, sous-titres et archives. Outil perso Liberum Studio, glisser-déposer, file de conversion.

## Où vit quoi
1. `Sources/AllConverter/Formats.swift` : catalogue des formats, détection de nature d'entrée, préfixe d'id = moteur (`vid.`, `aud.`, `img.`, `frame.`, `ocr.`, `doc.`, `data.`, `sub.`, `arc.`).
2. `AppModel.swift` : file de jobs + `Converter.run` (aiguillage nature × moteur).
3. Moteurs : `MediaEngine` (ffmpeg), `ImageEngine` (ImageIO, cwebp, iconutil, PDFKit, Vision OCR), `DocumentEngine` (AppKit/TextEdit + Markdown maison + PDF par NSPrintOperation), `DataEngine` (JSON, CSV, TSV, plist, YAML, XLSX maison), `ArchiveEngine` (bsdtar), `OfficeEngine.swift` (LibreOffice sans interface + pandoc).
5. `VideoOptions` (MediaEngine) : compression (résolution max, poids visé en deux passes H.264, cadence, sans son, puce Apple VideoToolbox).
4. `EntryPoint.swift` : interface ou mode ligne de commande de test.

## Stack
Swift 6.4 en mode langage 5, macOS 14+, SwiftPM sans Xcode. Outils externes (Homebrew) : ffmpeg/ffprobe, cwebp, pandoc, LibreOffice (cask, `/Applications/LibreOffice.app`) ; formats masqués si l'outil manque. Le reste est natif macOS.

## Commandes
1. Construire et installer dans `~/Applications` : `./build.sh`
2. Tests automatisés : `swift test` (16 tests, vrais fichiers, ffmpeg, pandoc et LibreOffice compris, environ 80 s)
3. Tester une conversion sans interface : `.build/release/AllConverter --convert <fichier> <id-format> [dossier] [maximale|équilibrée|compacte] [--height 720 --mb 10 --fps 30 --hw --noaudio]`
4. Lister les formats : `.build/release/AllConverter --list-formats`

## Règles du projet
1. Natif d'abord (ImageIO, AppKit, PDFKit, Vision, bsdtar) ; un outil externe seulement s'il n'existe aucun équivalent natif, cherché via `Tools.find` (app > Homebrew > système).
2. Tout nouveau format : ajouté au catalogue, puis testé en ligne de commande sur un vrai fichier avant livraison.
3. `DocumentEngine` reste `@MainActor` (AppKit HTML et impression l'exigent).
4. Échec de conversion : fichier partiel supprimé, jamais d'écrasement (`Paths.uniqueOutput`).

## Pièges
1. Regex littérales `/…/` : réglage `BareSlashRegexLiterals` dans Package.swift, et pas d'espace juste avant le `/` final.
2. `WindowGroup` ouvre une fenêtre par fichier ouvert : garder `Window`.
3. ImageIO n'écrit pas l'ICNS ni le DDS seul : ICNS via `iconutil`, DDS retiré.
4. VP9 depuis un GIF : forcer `-pix_fmt yuv420p`.
5. Ligne de commande : `NSApplication.shared.run()`, jamais `dispatchMain()` (l'acteur principal y quitte le fil principal et AppKit plante).
6. `Shell.run` : fin signalée par l'EOF des deux tuyaux + la fin du processus (DispatchGroup) ; jamais `readDataToEndOfFile` avec un `readabilityHandler` actif (blocage).
7. VideoToolbox dépasse le débit demandé : débit x0,87 + `-maxrate`.

## Liens
1. Dépôt public MIT : https://github.com/RomainLegeais444/all-converter (commits avec l'adresse noreply GitHub, jamais l'e-mail perso ; `00-PLAN.md` hors dépôt).
2. Icône : studio visuels, projet `logo-all-converter` (`finaliser.py` refait `AppIcon.icns` ; maîtres `ressources/poupees.svg` et `poupees-petit.svg`, ce dernier ne sert que dans `AppIcon.icns`, pas sur les macOS récents). `assets/AppIcon.icon` compilé par `xcrun actool` donne `assets/Assets.car` : sans lui, macOS repeint le fond en noir en mode icônes sombres.
