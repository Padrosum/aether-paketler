#!/bin/bash
# Bilgisayarda çalışır: cikti/ altına ikili ve .deb üretir. ./derle.sh [mimari...]
# Yayımlanan dosyalar NDK=... ile (GitHub'da) derlenir. NDK yoksa çıkan musl ikilisi yalnız yerel sınama içindir:
# bazı telefonlar programı linker64 ile açar ve onu "unexpected e_type: 2" diye reddeder.
# -Zxz: Ubuntu varsayılanı zstd'dir; zstd programı olmayan telefonda apt "Could not read meta data" der.
# dpkg-deb yoksa Termux imajındaki kullanılır.
set -euo pipefail
cd "$(dirname "$0")"
s=$(sed -n 's/^version = "\(.*\)"/\1/p' Cargo.toml)-1
[ $# -gt 0 ] || set -- aarch64 x86_64
P=data/data/com.termux/files/usr
rm -rf cikti; mkdir cikti
for m; do
  if [ -n "${NDK-}" ]; then
    h=$m-linux-android
    RUSTFLAGS="-C linker=$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin/${h}24-clang -C link-arg=-Wl,-z,max-page-size=16384" \
      cargo build -q --release --locked --target $h --target-dir target
  else
    h=$m-unknown-linux-musl
    RUSTFLAGS="-C linker=rust-lld -C link-self-contained=yes" cargo build -q --release --target $h --target-dir target
  fi
  k=cikti/$m
  install -Dm755 target/$h/release/ae $k/$P/bin/ae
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
  for m; do dpkg-deb -Zxz --root-owner-group -b cikti/$m cikti/ae_${s}_$m.deb; done
else
  tar -C cikti -c "$@" | docker run --rm -i termux/termux-docker:x86_64 bash -c \
    'cd ~ && mkdir w && cd w && tar -x && for m in *; do dpkg-deb -Zxz --root-owner-group -b $m '"ae_${s}_"'$m.deb >&2; done && tar -c *.deb' | tar -C cikti -x
fi
for m; do mv cikti/$m/$P/bin/ae cikti/ae-$m; rm -r cikti/$m; done
ls -l cikti
