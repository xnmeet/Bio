#!/usr/bin/env bash
# Extract only the pinned, checksum-verified upstream distribution.
set -euo pipefail
version=2.11.1
sha256=d1ab0b72bb04127d1bc3c530a65521a69399149c772d18937e4b5a18a73ade98
cache="$(cd "$(dirname "$0")/.." && pwd)/.build/sparkle"
archive="Sparkle-$version.tar.xz"
dest="${1:?Provide an empty staging directory}"
mkdir -p "$cache" "$dest"
if [[ ! -f "$cache/$archive" ]]; then
    tmp="$(mktemp "$cache/download.XXXXXX")"
    trap 'rm -f "$tmp"' EXIT
    curl --proto '=https' --proto-redir '=https' -fsSL --retry 3 \
        "https://github.com/sparkle-project/Sparkle/releases/download/$version/$archive" -o "$tmp"
    [[ "$(shasum -a 256 "$tmp" | cut -d' ' -f1)" == "$sha256" ]] || { echo "Sparkle checksum mismatch" >&2; exit 1; }
    mv "$tmp" "$cache/$archive"
fi
(cd "$cache" && echo "$sha256  $archive" | shasum -a 256 -c -)
tar xf "$cache/$archive" -C "$dest" ./Sparkle.framework ./LICENSE ./bin
codesign --verify --strict --deep "$dest/Sparkle.framework"
