#!/usr/bin/env bash
# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

# Flutter SDK in ~/Documents/apps/flutter (dotfiles/zsh/my_profile puts its bin
# on PATH), plus what `flutter build linux` needs. Pinned to the version
# Fladder's .fvmrc asks for; bump it here when that changes.
FLUTTER_VERSION=3.50.1
FLUTTER_DIR="$HOME/Documents/apps/flutter"

# Linux desktop toolchain and the libraries Fladder's plugins link against
# (media_kit -> mpv, AppImage packaging -> patchelf/fuse).
if [[ $DISTRO == fedora ]]; then
  pkg_install clang cmake ninja-build pkgconf-pkg-config gtk3-devel xz-devel \
    libX11-devel libXi-devel mpv-devel patchelf fuse-libs
else
  fuse=libfuse2
  apt-cache show libfuse2t64 >/dev/null 2>&1 && fuse=libfuse2t64
  pkg_install clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev \
    libx11-dev libxi-dev libmpv-dev patchelf "$fuse"
fi

current="$(git -C "$FLUTTER_DIR" describe --tags --exact-match 2>/dev/null || echo none)"
if [[ $current == "$FLUTTER_VERSION" ]]; then
  ok "Flutter $FLUTTER_VERSION already installed"
else
  log "installing Flutter $FLUTTER_VERSION (current: $current)"
  git clone --depth 1 --branch "$FLUTTER_VERSION" https://github.com/flutter/flutter.git "$WORKDIR/flutter"
  rm -rf "$FLUTTER_DIR"
  mkdir -p "$(dirname "$FLUTTER_DIR")"
  mv "$WORKDIR/flutter" "$FLUTTER_DIR"
  ok "Flutter $FLUTTER_VERSION installed"
fi

# First run downloads the Dart SDK and engine artifacts.
"$FLUTTER_DIR/bin/flutter" --version
"$FLUTTER_DIR/bin/flutter" precache --linux
