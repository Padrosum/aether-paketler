# ae tarif çalıştırıcısı. Kullanım: insa.sh bilgi TARIF | insa.sh insa TARIF CALISMA CIKTI
set -eE -o pipefail
umask 022   # bazı telefonlarda 077; dpkg-deb 700 izinli DEBIAN klasörünü reddeder
kip=$1 tarif=$(realpath "$2")
hata() { echo "Tarif hatası: $*" >&2; exit 1; }
: "${PREFIX:?PREFIX tanımlı değil}"
export CARCH; CARCH=$(dpkg --print-architecture)
unset pkgname pkgver pkgrel epoch pkgdesc url install
pkgrel=1
arch=(any) license=() depends=() makedepends=() provides=() conflicts=() replaces=() source=() sha256sums=() backup=()
startdir=$tarif
cd "$tarif"
. ./PKGBUILD
[[ $pkgname =~ ^[a-z0-9][a-z0-9+.-]+$ ]] || hata "geçersiz pkgname: $pkgname"
[[ $pkgver =~ ^[0-9][A-Za-z0-9.+~]*$ ]] || hata "pkgver rakamla başlamalı: $pkgver"
[[ $pkgrel =~ ^[0-9]+$ ]] || hata "geçersiz pkgrel: $pkgrel"
[[ ${epoch-} =~ ^[0-9]*$ ]] || hata "geçersiz epoch: $epoch"
[[ -n ${pkgdesc-} && $pkgdesc != *[$'\t\n']* ]] || hata "pkgdesc tek satır olmalı"
declare -F package >/dev/null || hata "package() yok"
[ ${#source[@]} = ${#sha256sums[@]} ] || hata "source ve sha256sums sayısı farklı"
surum() { echo "${epoch:+$epoch:}$pkgver-$pkgrel"; }
virgul() { local IFS=,; echo "$*" | sed 's/,/, /g'; }

if [ "$kip" = bilgi ]; then
  printf 'P\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$pkgname" "$(surum)" "${arch[*]}" "$(virgul "${depends[@]}")" \
    "$(virgul "${makedepends[@]}")" "${source[*]}" "${license[*]}" "${url-}" "$pkgdesc"
  exit
fi

[[ " ${arch[*]} " == *" any "* || " ${arch[*]} " == *" $CARCH "* ]] || hata "$pkgname bu mimaride yok: $CARCH"
is=$3 cikti=$4
srcdir=$is/src pkgdir=$is/pkg indir=$is/indir
chmod -R u+w "$srcdir" "$pkgdir" 2>/dev/null || true
rm -rf "$srcdir" "$pkgdir"
mkdir -p "$srcdir" "$pkgdir$PREFIX" "$indir"
: >"$is/devel"
for i in "${!source[@]}"; do
  s=${source[i]} ozet=${sha256sums[i]}
  adres=${s#*::}
  if [[ $adres == git+* ]]; then
    adres=${adres#git+} ref=
    [[ $adres == *#* ]] && { ref=${adres#*#}; ref=${ref#*=}; adres=${adres%%#*}; }
    ad=${adres##*/}; ad=${ad%.git}; [[ $s == *::* ]] && ad=${s%%::*}
    echo "==> $ad çekiliyor"
    git clone -q ${ref:+--branch "$ref"} -- "$adres" "$srcdir/$ad"
    printf '%s\t%s\t%s\n' "$adres" "${ref:-HEAD}" "$(git -C "$srcdir/$ad" rev-parse HEAD)" >>"$is/devel"
    continue
  fi
  ad=${adres##*/}; [[ $s == *::* ]] && ad=${s%%::*}
  [[ $ad =~ ^[A-Za-z0-9][A-Za-z0-9._+-]*$ ]] || hata "geçersiz kaynak adı: $ad"
  [[ $ozet =~ ^[0-9a-f]{64}$ ]] || hata "$ad için SHA-256 gerekli"
  if [[ $adres == *://* ]]; then
    dosya=$indir/$ad
    if ! echo "$ozet  $dosya" | sha256sum -c --status 2>/dev/null; then
      echo "==> $ad iniyor"
      curl -fL --proto '=https' --retry 2 -# -o "$dosya" -- "$adres"
    fi
  else
    dosya=$tarif/$adres
  fi
  echo "$ozet  $dosya" | sha256sum -c --status || hata "$ad: SHA-256 uyuşmuyor"
  cp "$dosya" "$srcdir/$ad"
  case $ad in
    *.tar.*|*.tgz|*.tar) tar -xf "$srcdir/$ad" -C "$srcdir" ;;
    *.zip) unzip -q "$srcdir/$ad" -d "$srcdir" ;;
  esac
done
export PREFIX srcdir pkgdir startdir MAKEFLAGS=${MAKEFLAGS:--j$(nproc)}
adim() { declare -F "$1" >/dev/null || return 0; echo "==> $1()"; cd "$srcdir"; "$1"; }
adim prepare
if declare -F pkgver >/dev/null; then
  cd "$srcdir"; yeni=$(pkgver); pkgver=$yeni
  [[ $pkgver =~ ^[0-9][A-Za-z0-9.+~]*$ ]] || hata "pkgver() geçersiz: $pkgver"
fi
adim build
adim package
cd "$is"
disari=$(find "$pkgdir" ! -type d ! -path "$pkgdir$PREFIX/*" -print -quit)
[ -z "$disari" ] || hata "dosya \$PREFIX dışında: ${disari#"$pkgdir"}"
[ -n "$(find "$pkgdir" ! -type d -print -quit)" ] || hata "paket boş"
chmod -R u+rwX,go+rX,go-w "$pkgdir"
boyut=$(du -sk "$pkgdir" | cut -f1)
mkdir "$pkgdir/DEBIAN"
{
  echo "Package: $pkgname"
  echo "Version: $(surum)"
  if [[ " ${arch[*]} " == *" any "* ]]; then echo "Architecture: all"; else echo "Architecture: $CARCH"; fi
  echo "Maintainer: ${maintainer:-Aether}"
  echo "Installed-Size: $boyut"
  [ ${#depends[@]} = 0 ] || echo "Depends: $(virgul "${depends[@]}")"
  [ ${#provides[@]} = 0 ] || echo "Provides: $(virgul "${provides[@]}")"
  [ ${#conflicts[@]} = 0 ] || echo "Conflicts: $(virgul "${conflicts[@]}")"
  [ ${#replaces[@]} = 0 ] || echo "Replaces: $(virgul "${replaces[@]}")"
  [ -z "${url-}" ] || echo "Homepage: $url"
  echo "Description: $pkgdesc"
} >"$pkgdir/DEBIAN/control"
for b in "${backup[@]}"; do echo "$PREFIX/${b#/}"; done >"$pkgdir/DEBIAN/conffiles"
[ -s "$pkgdir/DEBIAN/conffiles" ] || rm "$pkgdir/DEBIAN/conffiles"
for b in preinst postinst prerm postrm; do
  [ ! -f "$tarif/$b" ] || install -m755 "$tarif/$b" "$pkgdir/DEBIAN/$b"
done
rm -f "$cikti".*
dpkg-deb -Zxz --root-owner-group -b "$pkgdir" "$cikti.yeni" >/dev/null
mv "$cikti.yeni" "$cikti"
chmod -R u+w "$srcdir"; rm -rf "$srcdir" "$pkgdir"
