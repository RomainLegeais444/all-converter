#!/bin/zsh
# Fabrique les outils embarqués dans l'app (ffmpeg, ffprobe, cwebp, potrace, mobitool) depuis les sources officielles.
# Résultat : outils/bin et outils/licences. Autonomes : seules les bibliothèques de macOS sont utilisées (14.0 minimum, puce Apple).
# Rien n'est installé sur le Mac : cmake, meson, ninja et pkgconf vont dans un environnement Python à part.
# Usage : outils/construire.sh            Dossier de travail : ~/Library/Caches/all-converter-outils (supprimable après)
set -e
ICI="$(cd "$(dirname "$0")" && pwd)"
T="${TRAVAIL:-$HOME/Library/Caches/all-converter-outils}"   # sans espace : exigé par les scripts configure
P="$T/prefix"; S="$T/src"; L="$T/log"
mkdir -p "$P" "$S" "$L" "$T/dl"
export MACOSX_DEPLOYMENT_TARGET=14.0
export PATH="$T/venv/bin:/usr/bin:/bin:/usr/sbin:/sbin"      # sans Homebrew : aucune dépendance cachée
export PKG_CONFIG_LIBDIR="$P/lib/pkgconfig" PKG_CONFIG_PATH=""
export CMAKE_POLICY_VERSION_MINIMUM=3.5
J=4

SOURCES=(
  "ffmpeg 1a4d394ae63d190a526cd052eb4415c156b5c5e2df37efab41a7de0b8fde2433 https://ffmpeg.org/releases/ffmpeg-9.1.tar.xz"
  "x265 b33b181351b004994cc02a92b4d24f389c2d666caf5edb8a96a43422e0989aee https://github.com/Multicorewareinc/x265/releases/download/4.4/x265_4.4.tar.gz"
  "svtav1 9223ce06e6172ad41357ed23b3b00f036e03794b86b0e20ea9ccb3f648b8955d https://gitlab.com/AOMediaCodec/SVT-AV1/-/archive/v4.3.0/SVT-AV1-v4.3.0.tar.bz2"
  "libvpx 1020f184046187baa2985dbde38e0691f49c44088bca7a1842b0236c6081dc0a https://github.com/webmproject/libvpx/archive/refs/tags/v1.17.0.tar.gz"
  "lame 9e429838b6f7d222c1c8b13aba22adf51a3dbb5e85ef835a1a9dc3d17967bb11 https://downloads.sourceforge.net/project/lame/lame/4.1/lame-4.1.tar.gz"
  "opus 6ffcb593207be92584df15b32466ed64bbec99109f007c82205f0194572411a1 https://ftp.osuosl.org/pub/xiph/releases/opus/opus-1.6.1.tar.gz"
  "dav1d 5df52713ac44bb3465aa423ff6000974a783ff09d6b0bff4099488ea30bdc061 https://code.videolan.org/videolan/dav1d/-/archive/1.6.0/dav1d-1.6.0.tar.bz2"
  "webp e4ab7009bf0629fd11982d4c2aa83964cf244cffba7347ecd39019a9e38c4564 https://storage.googleapis.com/downloads.webmproject.org/releases/webp/libwebp-1.6.0.tar.gz"
  "potrace be8248a17dedd6ccbaab2fcc45835bb0502d062e40fbded3bc56028ce5eb7acc https://potrace.sourceforge.net/download/1.16/potrace-1.16.tar.gz"
  "libmobi 9a6fb2c56b916f8fa8b15e0c71008d908109508c944ea1d297881d4e277bf7e7 https://github.com/bfabiszewski/libmobi/releases/download/v0.12/libmobi-0.12.tar.gz"
)
X264_REV=b35605ace3ddf7c1a5d67a2eb553f034aef41d55
X264_URL=https://code.videolan.org/videolan/x264.git

prendre() { # nom empreinte adresse : télécharge, vérifie l'empreinte, déplie
  local n=$1 h=$2 u=$3 f="$T/dl/$1.tar"
  [ -d "$S/$n" ] && return 0
  [ -f "$f" ] || curl -fsSL --retry 3 -o "$f" "$u"
  [ "$(shasum -a 256 "$f" | cut -d' ' -f1)" = "$h" ] || { echo "Empreinte fausse : $n"; rm -f "$f"; return 1; }
  mkdir -p "$S/$n.tmp" && tar -xf "$f" -C "$S/$n.tmp" --strip-components 1 && mv "$S/$n.tmp" "$S/$n"
}
prendre_x264() {
  [ -d "$S/x264" ] && return 0
  git init -q "$S/x264.tmp" && cd "$S/x264.tmp" && git fetch -q --depth 1 "$X264_URL" "$X264_REV" && git checkout -q FETCH_HEAD
  [ "$(git rev-parse HEAD)" = "$X264_REV" ] && mv "$S/x264.tmp" "$S/x264"
}

faire_x264()   { cd "$S/x264" && ./configure --prefix="$P" --enable-static --enable-pic --disable-cli --disable-opencl && make -j$J && make install; }
faire_x265()   { cmake -S "$S/x265/source" -B "$S/x265/b" -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$P" -DENABLE_SHARED=OFF -DENABLE_CLI=OFF && ninja -C "$S/x265/b" -j$J install; }
faire_svtav1() { cmake -S "$S/svtav1" -B "$S/svtav1/b" -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$P" -DCMAKE_INSTALL_LIBDIR=lib -DBUILD_SHARED_LIBS=OFF -DBUILD_APPS=OFF -DBUILD_TESTING=OFF && ninja -C "$S/svtav1/b" -j$J install; }
faire_libvpx() { mkdir -p "$S/libvpx/b" && cd "$S/libvpx/b" && ../configure --prefix="$P" --target=arm64-darwin23-gcc --disable-shared --enable-static --enable-pic --disable-examples --disable-tools --disable-docs --disable-unit-tests --enable-vp9-highbitdepth && make -j$J && make install; }
faire_lame()   { cd "$S/lame" && ./configure --prefix="$P" --disable-shared --enable-static --disable-frontend --disable-decoder && make -j$J && make install; }
faire_opus()   { cd "$S/opus" && ./configure --prefix="$P" --disable-shared --enable-static --disable-doc --disable-extra-programs && make -j$J && make install; }
faire_dav1d()  { meson setup "$S/dav1d/b" "$S/dav1d" --prefix="$P" --libdir=lib --buildtype=release -Ddefault_library=static -Denable_tools=false -Denable_tests=false && ninja -C "$S/dav1d/b" -j$J install; }
faire_webp()   { cd "$S/webp" && ./configure --prefix="$P" --disable-shared --enable-static --disable-png --disable-jpeg --disable-tiff --disable-gif --disable-wic --disable-sdl --disable-gl && make -j$J && make install; }
faire_potrace(){ cd "$S/potrace" && ./configure --prefix="$P" --disable-shared && make -j$J && make install; }
# Sans déchiffrement : les livres protégés (DRM) sont refusés, c'est voulu.
faire_libmobi(){ cd "$S/libmobi" && ./configure --prefix="$P" --disable-shared --enable-static --disable-encryption --with-libxml2=no && make -j$J && make install; }
faire_ffmpeg() {
  # Sans réseau, sans caméra ni micro : l'app ne lit que des fichiers.
  cd "$S/ffmpeg" && ./configure --prefix="$P" --cc=clang --pkg-config-flags=--static \
    --extra-cflags="-I$P/include" --extra-ldflags="-L$P/lib" --extra-libs=-liconv \
    --enable-static --disable-shared --disable-debug --disable-doc --disable-ffplay --disable-network --disable-autodetect \
    --disable-indevs --enable-indev=lavfi --disable-outdevs \
    --enable-gpl --enable-libx264 --enable-libx265 --enable-libsvtav1 --enable-libvpx --enable-libdav1d --enable-libopus --enable-libmp3lame \
    --enable-videotoolbox --enable-audiotoolbox --enable-zlib --enable-bzlib --enable-iconv \
    && make -j8 && make install
}

etape() { # nom : une seule fois, journal dans log/
  [ -f "$P/.$1" ] && return 0
  if ( set -e; faire_$1 ) > "$L/$1.log" 2>&1; then touch "$P/.$1"; echo "OK $1"; else echo "ÉCHEC $1 : $L/$1.log"; tail -15 "$L/$1.log"; return 1; fi
}

[ -x "$T/venv/bin/pkgconf" ] || { /usr/bin/python3 -m venv "$T/venv" 2>/dev/null; "$T/venv/bin/pip" install -q --disable-pip-version-check cmake meson ninja pkgconf; }
[ -e "$T/venv/bin/pkg-config" ] || ln -s pkgconf "$T/venv/bin/pkg-config"

pids=(); for s in $SOURCES; do prendre ${=s} & pids+=$!; done; ( prendre_x264 ) & pids+=$!
for p in $pids; do wait $p; done
echo "Sources vérifiées"
pids=(); for n in x264 x265 svtav1; do etape $n & pids+=$!; done; for p in $pids; do wait $p; done
pids=(); for n in libvpx lame opus dav1d webp potrace libmobi; do etape $n & pids+=$!; done; for p in $pids; do wait $p; done
etape ffmpeg

mkdir -p "$ICI/bin" "$ICI/licences"
for b in ffmpeg ffprobe cwebp potrace mobitool; do
  cp "$P/bin/$b" "$ICI/bin/$b"; strip -x "$ICI/bin/$b" 2>/dev/null; codesign --force --sign - "$ICI/bin/$b" 2>/dev/null
  if otool -L "$ICI/bin/$b" | tail -n +2 | grep -vqE '^\s+(/usr/lib/|/System/)'; then echo "$b dépend d'une bibliothèque extérieure à macOS"; exit 1; fi
done
lic() { cp "$S/$1/$2" "$ICI/licences/$1.txt"; }
lic ffmpeg COPYING.GPLv2; lic x264 COPYING; lic x265 COPYING; lic svtav1 LICENSE.md; lic libvpx LICENSE; lic lame COPYING
lic opus COPYING; lic dav1d COPYING; lic webp COPYING; lic potrace COPYING; lic libmobi COPYING
{
  echo "Outils embarqués dans All Converter, programmes séparés de l'app et lancés par elle."
  echo "ffmpeg, ffprobe, x264, x265 et potrace : licence GPL. libmobi et lame : LGPL. Les autres : BSD. Textes dans ce dossier."
  echo; echo "Code source exact, non modifié (empreinte SHA-256) :"
  for s in $SOURCES; do a=(${=s}); echo "$a[1]  $a[3]  $a[2]"; done
  echo "x264  $X264_URL  révision $X264_REV"
  echo; echo "Recette de fabrication : outils/construire.sh dans https://github.com/RomainLegeais444/all-converter"
} > "$ICI/licences/SOURCES.txt"
ls -lh "$ICI/bin"
