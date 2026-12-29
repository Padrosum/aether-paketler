#!/bin/bash
# Bilgisayarda çalışır: cikti/ altına ikili ve .deb üretir. ./derle.sh [mimari...]
# dpkg-deb yoksa Termux imajındaki kullanılır.
set -euo pipefail
cd "$(dirname "$0")"
s=$(sed -n 's/^version = "\(.*\)"/\1/p' Cargo.toml)-1
[ $# -gt 0 ] || set -- aarch64 x86_64
P=data/data/com.termux/files/usr
rm -rf cikti; mkdir cikti
for m; do
  RUSTFLAGS="-C linker=rust-lld -C link-self-contained=yes" cargo build -q --release --target $m-unknown-linux-musl --target-dir target
  k=cikti/$m
  install -Dm755 target/$m-unknown-linux-musl/release/ae $k/$P/bin/ae
  install -Dm644 ae/tamamla.fish $k/$P/share/fish/vendor_completions.d/ae.fish
  mkdir $k/DEBIAN
  cat >$k/DEBIAN/control <<C
Package: ae
Version: $s
Architecture: $m
Maintainer: Padros
Depends: apt, bash, coreutils, curl, diffutils, dpkg, findutils, git, sed, tar, unzip
Description: Termux için yay benzeri paket yardımcısı
C
done
if command -v dpkg-deb >/dev/null; then
  for m; do dpkg-deb --root-owner-group -b cikti/$m cikti/ae_${s}_$m.deb; done
else
  tar -C cikti -c "$@" | docker run --rm -i termux/termux-docker:x86_64 bash -c \
    'cd ~ && mkdir w && cd w && tar -x && for m in *; do dpkg-deb --root-owner-group -b $m '"ae_${s}_"'$m.deb >&2; done && tar -c *.deb' | tar -C cikti -x
fi
for m; do rm -r cikti/$m; cp target/$m-unknown-linux-musl/release/ae cikti/ae-$m; done
ls -l cikti
