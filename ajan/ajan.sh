#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# ajan: Termux:API komutlarının Türkçesi ve kılavuzu. Bütün bilgi komutlar.txt içindedir.
SURUM=0.2.0
VERI=${AJAN_VERI:-${PREFIX:-/usr}/share/ajan/komutlar.txt}
# Bildirim eylemleri gibi boş ortamlarda da Türkçe harfler tek karakter sayılsın.
[[ ${LC_ALL:-${LC_CTYPE:-${LANG-}}} == *[Uu][Tt][Ff]* ]] || LC_ALL=C.UTF-8

hata() { echo "ajan: $*" >&2; exit 1; }
[ -r "$VERI" ] || hata "komut listesi bulunamadı: $VERI"

# Türkçe harfli ve harfsiz yazım aynı sayılır: REPLY=sade biçim
sade() {
  local s=${1,,}
  s=${s//i̇/i} s=${s//İ/i} s=${s//ı/i} s=${s//ş/s} s=${s//ç/c} s=${s//ğ/g} s=${s//ö/o} s=${s//ü/u}
  REPLY=${s//_/-}
}

# Komutun satırlarını KAYIT dizisine koyar; AD, ASIL, OZET değerlerini verir.
bul() {
  local satir aranan ad digerleri grup var= d
  sade "$1"; aranan=${REPLY#termux-}
  KAYIT=()
  while IFS= read -r satir; do
    if [[ $satir == @* ]]; then
      [ -z "$var" ] || return 0
      IFS='|' read -r ad digerleri ASIL grup OZET <<<"${satir#@}"
      for d in "$ad" $digerleri "${ASIL#termux-}"; do
        sade "$d"; [ "$REPLY" != "$aranan" ] || { var=1 AD=$ad; break; }
      done
    elif [ -n "$var" ] && [ -n "$satir" ]; then KAYIT+=("$satir"); fi
  done <"$VERI"
  [ -n "$var" ]
}

# --- kılavuz

bicim() { # renk ve genişlik; çıktı ekrana gitmiyorsa renksiz
  local boy
  K= M= Y= S= B=
  if [ -t 1 ]; then
    K=$'\e[1;38;2;197;164;255m' M=$'\e[38;2;131;149;253m' Y=$'\e[38;2;143;227;180m' S=$'\e[2m' B=$'\e[0m'
    boy=$(stty size 2>/dev/null </dev/tty); boy=${boy#* }
  fi
  EN=${COLUMNS:-${boy:-80}}; [[ $EN =~ ^[1-9][0-9]*$ ]] || EN=80
  [ "$EN" -le 80 ] || EN=80
  [ "$EN" -ge 24 ] || EN=24
}
yaz() { # yaz GİRİNTİ METİN: sözcükleri bölmeden sarar
  local bos kelime satir= en=$((EN - $1)); printf -v bos '%*s' "$1" ''
  set -f
  for kelime in $2; do
    if [ -z "$satir" ]; then satir=$kelime
    elif [ $((${#satir} + ${#kelime} + 1)) -le $en ]; then satir+=" $kelime"
    else printf '%s%s\n' "$bos" "$satir"; satir=$kelime; fi
  done
  set +f
  printf '%s%s\n' "$bos" "$satir"
}
baslik() { printf '\n%s%s%s\n' "$K" "$1" "$B"; }

sayfa() { # bul sonrası çağrılır
  local s tur a b c d e i son= ayrac=$'\x01'
  printf '\n%s%s%s %s(%s)%s\n' "$K" "ajan $AD" "$B" "$S" "$ASIL" "$B"
  yaz 2 "$OZET"
  for s in "${KAYIT[@]}"; do
    IFS='|' read -r tur a b c d e <<<"${s//\\|/$ayrac}"   # \| metindeki dikey çizgidir
    a=${a//$ayrac/|} b=${b//$ayrac/|}
    if [ "$tur" != "$son" ]; then
      case $tur in
        k) baslik KULLANIM ;; a) baslik AÇIKLAMA ;; d) baslik DEĞERLER ;; s) baslik SEÇENEKLER ;;
        c) baslik ÇIKTI ;; o) baslik ÖRNEKLER ;; i) baslik İZİN ;; n) baslik NOTLAR ;; b) baslik "AYRICA BAK" ;;
      esac
      son=$tur
    fi
    case $tur in
      k) yaz 2 "ajan $AD $a" ;;
      a|i) yaz 2 "$a" ;;
      n) yaz 2 "• $a" ;;
      b) yaz 2 "ajan yardım: $a" ;;
      d) printf '  %s%s%s %s(%s)%s\n' "$Y" "$b" "$B" "$S" "$a" "$B"; yaz 6 "$c" ;;
      c) printf '  %s%s%s\n' "$Y" "$a" "$B"; yaz 6 "$b" ;;
      s) printf '  %s--%s%s%s %s(%s)%s\n' "$Y" "$a" "${c:+ $c}" "$B" "$S" "${b//,/, }" "$B"; yaz 6 "$d"
         s=; for i in $e; do s+=", ${i%%=*}"; done
         [ -z "$s" ] || yaz 6 "Değerler: ${s#, }" ;;
      o) printf '  %s%s%s\n' "$M" "$a" "$B"; [ -z "$b" ] || yaz 6 "$b" ;;
    esac
  done
}

liste() { # liste [SÜZGEÇ]: gruplu kısa liste, süzgeç tutmazsa 1
  local satir ad digerleri asil grup ozet son= var=1 suz=
  [ -z "${1-}" ] || { sade "$1"; suz=$REPLY; }
  while IFS= read -r satir; do
    [[ $satir == @* ]] || continue
    IFS='|' read -r ad digerleri asil grup ozet <<<"${satir#@}"
    sade "$ad $digerleri $asil $grup $ozet"; [[ -z $suz || $REPLY == *"$suz"* ]] || continue
    var=0
    [ "$grup" = "$son" ] || { baslik "$grup"; son=$grup; }
    if [ "$EN" -ge 60 ]; then printf '  %s%s%s%*s%s\n' "$Y" "$ad" "$B" $((18 - ${#ad})) '' "$ozet"
    else printf '  %s%s%s\n' "$Y" "$ad" "$B"; yaz 6 "$ozet"; fi
  done <"$VERI"
  return $var
}

kilavuz() {
  local satir
  printf '%s%s%s\n' "$K" "AJAN KILAVUZU" "$B"
  baslik AD; yaz 2 "ajan $SURUM: Termux:API komutlarının Türkçesi"
  baslik KULLANIM
  yaz 2 "ajan KOMUT [SEÇENEKLER]"
  yaz 2 "ajan yardım [KOMUT]"
  yaz 2 "ajan kontrol"
  yaz 2 "ajan --göster KOMUT ..."
  yaz 2 'ajan "feneri aç"'
  baslik AÇIKLAMA
  yaz 2 "ajan, termux- ile başlayan komutları Türkçe adla çalıştırır. Örneğin 'ajan fener aç', 'termux-torch on' demektir."
  yaz 2 "Türkçe harf şart değildir: parlaklık ve parlaklik aynıdır. Özgün kısa seçenekler (-t gibi) ve özgün komut adları da geçer."
  yaz 2 "Komutlar telefona Termux:API uygulaması üzerinden ulaşır. Uygulama yoksa komutlar cevap beklerken takılır; 'ajan kontrol' bunu dener."
  yaz 2 "ajan-zeka paketi kuruluysa düz cümle de yazabilirsin. Cümle telefondan çıkmaz; yanılabildiği için komutu önce gösterir, bir şeyi değiştirecekse sorar."
  yaz 2 "Bir izin gerekiyorsa Android ilk kullanımda sorar. Sonradan: Ayarlar, Uygulamalar, Termux:API, İzinler."
  yaz 2 "Çıktıların çoğu JSON'dur ve alan adları İngilizcedir; ÇIKTI bölümleri anlamlarını verir. Tek alan almak için: ajan pil | jq .percentage (pkg install jq)"
  baslik "BU SAYFADA GEZİNME"
  yaz 2 "Boşluk: ileri · b: geri · /sözcük: ara · n: sonraki · q: çık"
  baslik KOMUTLAR; yaz 2 "Ayrıntıları listenin altındadır."
  liste
  AD=
  while IFS= read -r satir; do
    if [[ $satir == @* ]]; then
      [ -z "$AD" ] || { sayfa; echo; }
      KAYIT=(); IFS='|' read -r AD _ ASIL _ OZET <<<"${satir#@}"
    elif [ -n "$satir" ]; then KAYIT+=("$satir"); fi
  done <"$VERI"
  sayfa
}

goster() { # kılavuzu less ile, boru içindeyse düz
  bicim
  if [ -t 1 ]; then "$@" | LESS= less -FR; else "$@"; fi
}
yardim() {
  [ $# -gt 0 ] || { goster kilavuz; exit; }
  if bul "$1"; then goster sayfa; exit; fi
  bicim
  liste "$1" || hata "'$1' diye bir komut yok. Hepsi: ajan"
}

kontrol() {
  local c
  command -v termux-battery-status >/dev/null || hata "termux-api paketi yok. Kur: pkg install termux-api"
  echo "termux-api paketi: var"
  c=$(timeout 10 termux-battery-status 2>&1 </dev/null)
  if [[ $c == *'"percentage"'* ]]; then echo "Termux:API uygulaması: çalışıyor"; return; fi
  echo "Termux:API uygulaması: cevap vermedi"
  [ -z "$c" ] || echo "$c"
  echo "Uygulamayı Termux'u kurduğun yerden (F-Droid ya da GitHub) kur, bir kez aç, yeniden dene."
  return 1
}

# --- çeviri

cevir() { # argümanları özgün komutun argümanlarına çevirir: CIKTI
  local s tur a b c d e x ad deger aranan karisik= ilk=1 i esit
  CIKTI=()
  for s in "${KAYIT[@]}"; do [[ $s != d\|* && $s != s\|*\|*--* ]] || karisik=1; done
  while [ $# -gt 0 ]; do
    x=$1; shift
    case $x in
      --) CIKTI+=(-- "$@"); return ;;
      -h|--help) goster sayfa; exit ;;
      -?*)
        ad=${x%%=*} esit=; [[ $x != --*=* ]] || esit=1
        sade "$ad"; aranan=$REPLY
        [ "$aranan" != --yardim ] || { goster sayfa; exit; }
        for s in "${KAYIT[@]}"; do
          IFS='|' read -r tur a b c d e <<<"$s"
          [ "$tur" = s ] || continue
          sade "--$a"
          [[ $aranan == "$REPLY" || ",${b//=/}," == *",$ad,"* ]] || continue
          b=${b%%,*}
          if [ -z "$c" ]; then
            [ -z "$esit" ] || hata "$ad değer almaz. Bak: ajan yardım $AD"
            CIKTI+=("$b"); continue 2
          fi
          if [ -n "$esit" ]; then deger=${x#*=}
          else [ $# -gt 0 ] || hata "$ad bir değer ister ($c). Bak: ajan yardım $AD"; deger=$1; shift; fi
          sade "$deger"; aranan=$REPLY
          for i in $e; do sade "${i%%=*}"; [ "$REPLY" != "$aranan" ] || deger=${i#*=}; done
          if [[ $b == *= ]]; then CIKTI+=("$b$deger"); else CIKTI+=("$b" "$deger"); fi
          continue 2
        done
        [[ $x != --* ]] || hata "bilinmeyen seçenek: $x. Bak: ajan yardım $AD"
        CIKTI+=("$x") ;;
      *)
        if [ -n "$ilk" ]; then
          ilk=; sade "$x"; aranan=$REPLY
          for s in "${KAYIT[@]}"; do
            IFS='|' read -r tur a b c <<<"$s"
            [ "$tur" = d ] || continue
            sade "$b"; [ "$REPLY" != "$aranan" ] || { x=$a; break; }
          done
        fi
        CIKTI+=("$x")
        # Serbest metinden sonrası metindir, seçenek aranmaz.
        [ -n "$karisik" ] || { CIKTI+=("$@"); return; } ;;
    esac
  done
}

yalniz_goster=
sade "${1-}"
case $REPLY in --goster) yalniz_goster=1; shift; [ $# -gt 0 ] || hata "kullanım: ajan --göster KOMUT ..." ;; esac
sade "${1-}"
case $REPLY in
  '') bicim; echo "ajan $SURUM: Termux:API'nin Türkçesi"; liste; printf '\n'; yaz 0 "Kılavuz: ajan yardım · Tek komut: ajan yardım pil"; exit ;;
  yardim|kilavuz|-h|--help|--yardim) shift; yardim "$@"; exit ;;
  kontrol) kontrol; exit ;;
  --surum|--version) echo "ajan $SURUM"; exit ;;
  --adlar) while IFS='|' read -r ad _ _ _ ozet; do [[ $ad != @* ]] || printf '%s\t%s\n' "${ad#@}" "$ozet"; done <"$VERI"; exit ;;
esac
bul "$1" || {
  # Komut değil de cümleyse (en az iki sözcük, seçeneksiz) telefondaki modele sorulur.
  if [[ "$*" == *[![:space:]]' '[![:space:]]* && " $*" != *' -'* ]]; then
    ! command -v ajan-zeka >/dev/null || exec ajan-zeka ${yalniz_goster:+--göster} "$*"
    hata "'$1' diye bir komut yok. Cümle de anlasın istersen: ae -S ajan-zeka"
  fi
  hata "'$1' diye bir komut yok. Hepsi: ajan · Ara: ajan yardım SÖZCÜK"
}
shift
cevir "$@"
if [ -n "$yalniz_goster" ]; then
  printf '%s' "$ASIL"; [ ${#CIKTI[@]} = 0 ] || printf ' %q' "${CIKTI[@]}"; echo; exit
fi
command -v "$ASIL" >/dev/null || hata "$ASIL yok. Kur: pkg install termux-api"
exec "$ASIL" "${CIKTI[@]}"
