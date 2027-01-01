#!/bin/bash
# Gerçek Termux'ta uçtan uca sınama. Bilgisayarda: ./derle.sh && ./sina.sh [grup...]
# Gruplar birbirinden bağımsızdır, ayrı konteynerlerde aynı anda çalışır.
if [ "${1-}" != ic ]; then
  cd "$(dirname "$0")"
  m=$(uname -m); taban=termux/termux-docker:$m
  yetki=(); [ $m = aarch64 ] && yetki=(--privileged)   # ARM imajı bunu ister
  if ! docker image inspect ae-sina >/dev/null 2>&1; then
    echo "Taban imaj hazırlanıyor (bir kez)"
    docker run "${yetki[@]}" --name ae-sina-hazirlik $taban bash -c 'export DEBIAN_FRONTEND=noninteractive
      apt-get update -qq && apt-get -y -qq -o Dpkg::Options::=--force-confnew full-upgrade && apt-get install -y -qq git' >/dev/null 2>&1 &&
      docker commit ae-sina-hazirlik ae-sina >/dev/null; r=$?
    docker rm ae-sina-hazirlik >/dev/null
    [ $r = 0 ] || { echo "taban hazırlanamadı"; exit 1; }
  fi
  d=$(mktemp -d); trap 'rm -rf "$d"' EXIT
  [ $# -gt 0 ] || set -- sorgu yukseltme kurma kendi ruby betikler izci mehtap ajan izle zeka seyir
  declare -A is
  for g; do
    i=ae-sina; [ $g = yukseltme ] && i=$taban   # eski sürümler gerekli
    timeout 300 docker run "${yetki[@]}" --rm -v "$PWD:/kaynak:ro" $i bash /kaynak/sina.sh ic $g >"$d/$g" 2>&1 & is[$g]=$!
  done
  son=0
  for g; do wait ${is[$g]} || son=1; echo "## $g"; cat "$d/$g"; done
  exit $son
fi
cd ~; n=0 kotu=0 SECONDS=0
t() { # t AD BEKLENEN_KOD DESEN KOMUT...   (desen "!x": x geçmemeli)
  local ad=$1 kod=$2 desen=$3 c r; shift 3; n=$((n+1))
  c=$("$@" 2>&1 </dev/stdin); r=$?
  local ok=1
  [ "$r" = "$kod" ] || ok=0
  case $desen in "") ;; !*) grep -qE -- "${desen#!}" <<<"$c" && ok=0 ;; *) grep -qE -- "$desen" <<<"$c" || ok=0 ;; esac
  if [ $ok = 1 ]; then echo "ok   $ad"; else kotu=$((kotu+1)); echo "HATA $ad (kod $r, beklenen $kod)"; tail -25 <<<"$c" | sed 's/^/     | /'; fi
}
export DEBIAN_FRONTEND=noninteractive
[ $2 != yukseltme ] || apt-get update -qq >/dev/null 2>&1
rm -f $PREFIX/bin/zstd   # telefonda bulunmayabilir; paketler onsuz da kurulmalı
apt-get install -y -qq /kaynak/cikti/ae_*_$(uname -m).deb >/dev/null 2>&1 || { echo "ae kurulamadı"; exit 1; }
mkdir ~/uzak; cp -R /kaynak/{sayac,palet,paylas,pdolar,psifre,izci,mehtap,ajan,izle,ajan-zeka,kopru,seyir} ~/uzak
gonder() { ae --index ~/uzak >/dev/null && git -C ~/uzak add -A && git -C ~/uzak commit -qm x; }
tarif() { # ad sürüm ek-satırlar
  mkdir -p ~/uzak/$1; { echo "pkgname=$1 pkgver=$2 pkgdesc='deneme $1'"; echo "$3"
  echo "package() { install -d \$pkgdir\$PREFIX/bin; echo 'echo $1 $2' >\$pkgdir\$PREFIX/bin/$1; chmod 755 \$pkgdir\$PREFIX/bin/$1; }"; } >~/uzak/$1/PKGBUILD; }
depo_kur() { git config --global user.email t@t; git config --global user.name t; git -C ~/uzak init -q; gonder; ae --depo ~/uzak --save >/dev/null; ae -Sya; }
surum() { dpkg-query -W -f '${Version}' "$1" 2>/dev/null; }

sorgu() {
t "bilinmeyen seçenek" 1 "Bilinmeyen" ae -S --yok x
depo_kur || return
t "ayar kalıcı" 0 "depo=.*uzak" ae -Pg
t "-Sy" 0 "" ae -Sy
t "-Ss iki depo" 0 "aether/sayac" ae -Ss sayac
t "-Ss termux" 0 "termux-main/ripgrep" ae -Ss ripgrep
t "-Ss yok" 1 "" ae -Ss olmayanbirsey123
t "-Si termux" 0 "SHA-256" ae -Si ripgrep
t "-Si aether" 0 "ruby" ae -Si sayac
t "-Sl" 0 "aether palet" ae -Sl aether
t "-Qi" 0 "Gerektirenler" ae -Qi bash
t "-Ql" 0 "bin/bash" ae -Ql bash
t "-Qo komut" 0 "sahibi: bash" ae -Qo bash
t "-Qo yok" 1 "" ae -Qo ~/uzak
t "-Qk" 0 "sorun yok" ae -Qk ae
t "-Qm" 0 "^ae " ae -Qm
t "-Qs" 0 "yerel/bash" ae -Qs bash
t "-T var" 0 "" ae -T "bash>=1"
t "-T yok" 127 "bash>=99" ae -T "bash>=99"
t "-Ps" 0 "Kurulu paket" ae -Ps
t "-Dk" 0 "" ae -Dk
t "-Gp termux" 0 "TERMUX_PKG" ae -Gp ripgrep
t "-G aether" 0 "hazır" ae -G palet

t "-S apt-file" 0 "" ae -S apt-file --noconfirm
t "-Fy ve -F" 0 "ripgrep" ae -Fy rg
t "-Fl" 0 "bin/rg" ae -Fl ripgrep
}

yukseltme() {
ae --depo ~/yok --save >/dev/null
ilk=$(ae -Quq | head -1)
eski=$(surum "$ilk")
t "-Qu" 0 "->" ae -Qu
t "--ignore ve numarayla hariç" 0 "yoksayılıyor" bash -c "echo 1 | ae -Su --ignore $ilk --noconfirm"
[ "$(surum "$ilk")" = "$eski" ]; t "$ilk eski sürümde kaldı" 0 "" test $? = 0
t "geri kalan yalnız $ilk" 0 "^$ilk$" ae -Quq
t "menüde 1 hariç" 0 "Hariç" bash -c "echo 1 | ae -Su"
t "$ilk hala bekliyor" 0 "^$ilk$" ae -Quq
t "bozuk depo yükseltmeyi engellemez" 0 "yenilenemedi" ae -Syu --noconfirm
t "bekleyen yok" 1 "" ae -Qu

}

kurma() {
depo_kur || return
t "-Sp" 0 "https://.*ripgrep" ae -Sp ripgrep
t "-Sw" 0 "" ae -Sw ripgrep --noconfirm
t "-Sw kurmadı" 1 "" ae -Q ripgrep
t "-S" 0 "" ae -S ripgrep --noconfirm
t "--needed" 0 "güncel" ae -S ripgrep --needed
t "bağımlılığı reddet" 1 "ripgrep bozulur" ae -R pcre2 --noconfirm
t "-Rs" 0 "" ae -Rs ripgrep --noconfirm
t "ripgrep gitti" 1 "" ae -Q ripgrep
t "--asdeps" 0 "" ae -S tree --asdeps --noconfirm
t "-Qdt" 0 "^tree " ae -Qdt
t "-Yc" 0 "" ae -Yc --noconfirm
t "tree gitti" 1 "" ae -Q tree
tarif hafif 1.0; gonder; ae -Sya >/dev/null 2>&1
t "menüden seçim" 0 "" bash -c "printf '1\ne\n' | ae hafif -a"
t "menüden kurulan çalışır" 0 "hafif 1.0" hafif
t "menüden kurulan açık sayılır" 0 "^hafif " ae -Qe
t "menüde boş seçim" 0 "Yapılacak bir şey yok" bash -c "echo | ae ripgrep"
}

ruby() {
depo_kur || return
t "sayac kurulur" 0 "" ae -S sayac palet --noconfirm
t "sayac çalışır" 0 "doldu" sayac 1
t "palet çalışır" 0 "" palet
t "sayac depo dışı" 0 "^sayac " ae -Qm
t "ruby otomatik" 0 "^ruby " ae -Qd
t "paylas kurulur" 0 "" ae -S paylas --noconfirm
mkdir pay; echo merhaba >"pay/Türkçe ad.txt"; echo iki >pay/b; paylas --ip 127.0.0.1 pay >pay.txt 2>&1 & pp=$!
for _ in $(seq 20); do adres=$(grep -ao 'http://[0-9.:]*/[A-Za-z0-9]*' pay.txt) && break; sleep .5; done
t "paylas listeler" 0 "Türkçe ad.txt" curl -fsS "$adres"
t "paylas indirir" 0 "^merhaba$" curl -fsS "$adres/0/x"
t "paylas anahtarsız vermez" 22 "404" curl -fsS "${adres%/*}/0"
kill $pp; t "paylas QR basar" 0 "▀" cat pay.txt
t "-Rs ruby'yi de kaldırır" 0 "" ae -Rs sayac palet paylas --noconfirm
t "ruby gitti" 1 "" ae -Q ruby
}

izci() { # ağsız: siteler yerelde taklit edilir
depo_kur || return
t "izci kurulur" 0 "" ae -S izci --noconfirm
t "izci yardım" 0 "iz sür" command izci --help
t "izci site listesi gerçek" 0 "^[5-9][0-9][0-9]$" command ruby -rjson -e 'puts JSON.parse(File.read("#{ENV["PREFIX"]}/share/izci/wmn-data.json"))["sites"].size'
cat >s.rb <<'R'
require "socket"; require "json"
s = TCPServer.new("127.0.0.1", 8098)
b = "http://127.0.0.1:8098"
g = ->(n, u, **x) { { "name" => n, "uri_check" => "#{b}/#{u}/{account}", "e_code" => 200, "e_string" => "profil", "m_string" => "yok", "m_code" => 404, "cat" => "social" }.merge(x.transform_keys(&:to_s)) }
File.write("liste.json", JSON.dump("sites" => [g["VarSite", "var"], g["YokSite", "yok"], g["Yalanci", "hep"], g["Engelli", "engel"], g["Yetiskin", "hep", cat: "xx NSFW xx"],
  g["Kotu\e[31mAd", "var"], { **g["PostSite", "post"], "uri_check" => "#{b}/post", "uri_pretty" => "#{b}/u/{account}", "post_body" => '{"a":"{account}"}' }]))
loop do
  Thread.new(s.accept) do |c|
    y = c.gets.split[1]; n = 0
    while (l = c.gets) && l != "\r\n" do n = $1.to_i if l =~ /content-length: (\d+)/i end
    g = n > 0 ? c.read(n) : ""
    k, m = case y when "/var/deneme" then [200, "profil"] when %r{^/hep/} then [200, "profil"] when %r{^/engel/} then [403, "dur"]
           when "/post" then g == '{"a":"deneme"}' ? [200, "profil"] : [404, "yok"] else [404, "yok"] end
    c.write "HTTP/1.1 #{k} X\r\nContent-Length: #{m.bytesize}\r\nConnection: close\r\n\r\n#{m}"; c.close
  end
end
R
command ruby s.rb & sp=$!; for _ in $(seq 20); do curl -s http://127.0.0.1:8098/ >/dev/null && break; sleep .3; done
export IZCI_VERI=$HOME/liste.json
command izci kullanici deneme --kaydet >k.txt 2>&1
t "izci bulur (GET ve POST)" 0 "PostSite http://127.0.0.1:8098/u/deneme" grep -E "✓ (VarSite|PostSite)" k.txt
t "izci sayıları" 0 "" bash -c 'grep -qE "Bulunan +3$" k.txt && grep -qE "Yok +1$" k.txt && grep -qE "Bakılamadı +2 " k.txt'
t "izci yalancı ve yetişkin siteyi göstermez" 1 "" grep -E "✓ (Yalanci|Yetiskin|YokSite)" k.txt
t "izci uzak metinle terminali bozmaz" 1 "" grep -q $'\e' k.txt
t "izci raporu yalnız sahibine açık" 0 "^600$" bash -c 'stat -c %a ~/izci-raporlari/*.md'
t "izci raporda bakılamayanlar" 0 "Engelli, Yalanci" bash -c 'cat ~/izci-raporlari/*.md'
unset IZCI_VERI; kill $sp
command ruby -rzlib -e 'c=->(t,d){[d.bytesize].pack("N")+t+d+[Zlib.crc32(t+d)].pack("N")}; File.binwrite("a.png","\x89PNG\r\n\x1a\n".b+c["IHDR",[1,1,8,2,0,0,0].pack("NNCCCCC")]+c["IDAT",Zlib.deflate("\0\0\0\0")]+c["IEND",""])'
exiftool -q -overwrite_original -GPSLatitude=41.0082 -GPSLatitudeRef=N -GPSLongitude=28.9784 -GPSLongitudeRef=E a.png
t "izci foto konumu bulur, temiz kopya çıkarır" 0 "41.0082, 28.9784" command izci a.png --temizle
t "izci temiz kopyada konum yok" 0 "Konum bilgisi yok" command izci foto a-temiz.png
t "izci foto PDF'i temiz saymaz" 1 "yalnız JPEG" command izci foto liste.json --temizle
t "izci iç ağa bağlanmaz" 0 "iç ağ adresi" command izci link http://127.0.0.1:8098/
t "izci özel IP" 0 "Özel ya da ayrılmış" command izci 192.168.1.1
t "izci kabuk enjeksiyonu" 1 "Alan adı değil" command izci alan 'a.com;id'
t "izci parolayı komutta istemez" 1 "geçmişte kalır" command izci parola gizli
t "izci menü" 0 "Özel ya da ayrılmış" command python3 - <<'P'
import os, pty
p, f = pty.fork()
if p == 0: os.execvp("izci", ["izci"])
def bekle(m):
    o = b""
    while m.encode() not in o: o += os.read(f, 4096)
    print(o.decode(errors="replace"), flush=True)
bekle("çık):"); os.write(f, b"3\n"); bekle("ADRES:"); os.write(f, b"10.0.0.1\n"); bekle("raporu kaydet"); os.write(f, b"\n"); bekle("çık):"); os.write(f, b"\n")
os._exit(os.waitstatus_to_exitcode(os.waitpid(p, 0)[1]))
P
}

betikler() {
depo_kur || return
t "pdolar ve psifre kurulur" 0 "" ae -S pdolar psifre --noconfirm
t "pdolar yardım" 0 "Kullanım" pdolar --help
t "pdolar yanlış miktar" 1 "Geçersiz miktar" pdolar abc
t "psifre ilk kurulum ve kayıt" 0 "Kaydedildi ve şifrelendi" psifre <<<$'ana-parola-1\nana-parola-1\n2\nposta\ngizli-deger-42\n\n\nq'
t "psifre kaydı açar" 0 "gizli-deger-42" psifre <<<$'ana-parola-1\n4\n1\nq'
t "psifre yanlış parolayı reddeder" 0 "Hatalı ana parola" psifre <<<$'yanlis-parola\nana-parola-1\nq'
t "psifre düz yazı saklamaz" 1 "" grep -r gizli-deger ~/.psifre
t "psifre deposu yalnız sahibine açık" 0 "^700$" stat -c %a ~/.psifre
}

mehtap() {
depo_kur || return
t "mehtap kurulur" 0 "" ae -S mehtap --noconfirm
t "mehtap ac" 0 "Açıldı" command mehtap ac
t "nvim mehtap ile açılır" 0 "^mehtap 3 a$" nvim --headless "+lua io.write(vim.g.colors_name, ' ', vim.o.laststatus, ' ', vim.o.mouse, '\n')" +q
t "mehtap görünümleri" 0 "mehtap-gunes light" nvim --headless "+Mehtap" "+Mehtap" "+lua io.write(vim.g.colors_name, ' ', vim.o.background, '\n')" +q
t "mehtap seçimi hatırlar" 0 "mehtap-gunes" nvim --headless "+lua io.write(vim.g.colors_name, '\n')" +q
t "mehtap çubuğu hatasız" 0 "Yaz.*Renk" nvim --headless "+set columns=45" "+lua io.write(vim.api.nvim_eval_statusline(require('mehtap').cubuk(), {maxwidth=45}).str, '\n')" +q
t "mehtap kapat" 0 "Kapandı" command mehtap kapat
t "kapatınca iz kalmaz" 0 "^yok$" nvim --headless "+lua io.write(vim.g.colors_name or 'yok', '\n')" +q
mkdir -p ~/.config/nvim/plugin; echo benim >~/.config/nvim/plugin/mehtap.lua
t "mehtap yabancı dosyaya dokunmaz" 1 "dokunulmadı" command mehtap ac
t "mehtap kapat da dokunmaz" 1 "dokunulmadı" command mehtap kapat
}

izle() {
depo_kur || return
t "izle kurulur" 0 "" ae -S izle --noconfirm
t "izle bir kez yazar" 0 "Bellek.*GB|Bellek.*MB" command izle --bir
t "izle süreçleri görür" 0 "izle \(ruby\)" command izle --bir
t "izle renk sızdırmaz" 0 "!$(printf '\033')" command izle --bir
t "izle bilinmeyen seçenek" 2 "canlı izler" command izle --yok
# Android gibi: yük, açık kalma ve çekirdek bilgisi okunamaz
mkdir -p proc/7 sys; printf 'MemTotal: 8000000 kB\nMemAvailable: 6000000 kB\n' >proc/meminfo; echo gizli >proc/7/stat; chmod 0 proc/7
t "okunamayan bilgi hata olmaz" 0 "Bellek.*1.9 GB / 7.6 GB" env IZLE_PROC=proc IZLE_SYS=sys izle --bir
# Canlı ekran: seç, sırala, kapat, çık
apt-get update -qq; apt-get install -y -qq python >/dev/null 2>&1
cat >canli.py <<'P'
import fcntl, os, pty, struct, subprocess, sys, termios, threading, time
k = subprocess.Popen(["sleep", "4321"]); p, f = pty.fork()
if p == 0:
    fcntl.ioctl(0, termios.TIOCSWINSZ, struct.pack("HHHH", 40, 45, 0, 0)); os.execvp("izle", ["izle"])
o = []
def oku():
    try:
        while True: o.append(os.read(f, 65536))
    except OSError: pass
threading.Thread(target=oku, daemon=True).start(); time.sleep(3)
for _ in range(40):
    son = b"".join(o).split(b"\x1b[H")[-1].decode(errors="replace").split("\r\n")
    s = [i for i, x in enumerate(son) if "sleep" in x and "4321" not in x]
    if s: break
    time.sleep(.2)
os.write(f, b"\x1b[<0;5;%dM" % (s[0] + 1)); time.sleep(.3); os.write(f, b"x"); time.sleep(.3)
print("onaysiz", k.poll()); os.write(f, b"x")
try: print("sinyal", k.wait(5))
except subprocess.TimeoutExpired: print("yasiyor"); k.kill()
os.write(f, b"q"); print("cikis", os.waitstatus_to_exitcode(os.waitpid(p, 0)[1])); time.sleep(.3)
print("imlec", b"\x1b[?25h" in b"".join(o)[-40:])
P
python canli.py >canli.txt 2>&1
t "ilk x yalnız sorar" 0 "onaysiz None" cat canli.txt
t "ikinci x kapatır" 0 "sinyal -15" cat canli.txt
t "q temiz çıkar" 0 "cikis 0" cat canli.txt
t "imleç geri gelir" 0 "imlec True" cat canli.txt
}
ajan() { # Termux:API uygulaması taklit edilir; termux-* betikleri gerçektir
depo_kur || return
t "ajan kurulur" 0 "" ae -S ajan --noconfirm
local v=$PREFIX/share/ajan/komutlar.txt b ad asil tur a o d e x eksik= kabul=
for b in $PREFIX/bin/termux-*; do b=${b##*/}
  dpkg -S $PREFIX/bin/$b 2>/dev/null | grep -q ^termux-api: || continue
  [ $b = termux-sms-inbox ] || grep -q "^@[^|]*|[^|]*|$b|" $v || eksik+=" $b"
done
t "ajan bütün termux-api komutlarını kapsar" 0 "^$" echo "$eksik"
printf '#!%s\nprintf "[%%s]" "$@"; echo; cat\n' $PREFIX/bin/bash >sahte; chmod 755 sahte; cp sahte $PREFIX/libexec/termux-api
while IFS='|' read -r tur a o d e x; do
  case $tur in
    @*) ad=${tur#@}; asil=$o ;;
    s) x=1; case $ad$a in konumkaynak) x=gps ;; konumistek) x=son ;; paylaşişlem) x=gönder ;; esac
       case $ad$a in anahtarayrıntı) set -- listele ;; anahtar*) set -- üret k ;; sorsınır) set -- sayaç ;; sorseçenekler) set -- tek ;; *) set -- ;; esac
       b=$(command ajan "$ad" "$@" "--$a" ${d:+"$x"} 2>&1 </dev/null) || true
       ! grep -qiE "illegal option|unknown (option|param)|unrecognized|invalid (option|encoder)|bilinmeyen|ister \(" <<<"$b" || kabul+=" $ad:--$a" ;;
  esac
done <$v
t "ajan seçeneklerini özgün komutlar tanır" 0 "^$" echo "$kabul"
t "ajan değer çevirir" 0 "^\[Torch\]\[--ez\]\[enabled\]\[true\]" command ajan FENER AÇ
t "ajan harfsiz yazımı tanır" 0 "\[--es\]\[provider\]\[network\]" command ajan konum --kaynak ag
t "ajan özgün adı ve seçeneği tanır" 0 "\[duration_ms\]\[300\]" command ajan vibrate -d 300
t "ajan boşluklu metni bölmez" 0 "\[title\]\[İki sözcük\]" command ajan bildirim --başlık "İki sözcük" --içerik=x
t "ajan girdiyi iletir" 0 "^merhaba dünya$" bash -c 'echo "merhaba dünya" | ajan kopyala'
t "ajan metindeki seçeneğe dokunmaz" 0 "^gel --dil aç$" command ajan konuş --dil türkçe gel --dil aç
t "ajan sms seçenekleri" 0 "type == 1" command ajan sms --sayı 1 --süz "type == 1"
t "ajan pencere" 0 "\[input_method\]\[radio\].*\[input_values\]\[a,b\]" command ajan sor tek --seçenekler a,b
t "ajan --göster çalıştırmaz" 0 "^termux-wifi-enable false$" command ajan --göster wifi-güç kapat
t "ajan bilinmeyen seçenek" 1 "bilinmeyen seçenek: --olmaz" command ajan pil --olmaz
t "ajan bilinmeyen komut" 1 "bir komut yok" command ajan olmaz
t "ajan eksik değer" 1 "bir değer ister" command ajan titret --süre
t "ajan yardım bütün kılavuz" 0 "AJAN KILAVUZU" command ajan yardım
t "ajan yardım tek komut" 0 "şarj oluyor" command ajan yardim pil
t "ajan komut --yardım" 0 "ajan fener aç" command ajan fener --yardım
t "ajan yardım özgün adla" 0 "termux-toast" command ajan yardım termux-toast
t "ajan açıklamaları dar ekrana sığar" 0 "^0$" bash -c 'n=0; while IFS= read -r l; do [[ $l != "      "* || ${#l} -le 45 ]] || n=$((n+1)); done < <(COLUMNS=45 ajan yardım); echo $n'
t "ajan yardım ekranda sayfalanır" 0 "KULLANIM.*|AÇIKLAMA" bash -c 'export TERM=xterm-256color; (sleep 2; printf q) | timeout 20 script -qec "stty rows 20 cols 45; ajan yardım" /dev/null'
t "ajan kontrol uygulama yoksa" 1 "cevap vermedi" command ajan kontrol
printf '#!%s\necho "{\\"percentage\\": 80}"\n' $PREFIX/bin/bash >$PREFIX/libexec/termux-api
t "ajan kontrol uygulama varsa" 0 "çalışıyor" command ajan kontrol
}

zeka() { # ARM'de gerçek paket ve model; x86'da motor taklit edilir
local z=$PREFIX/share/ajan-zeka
depo_kur || return
t "ajan kurulur" 0 "" ae -S ajan --noconfirm
t "zeka yokken yolunu gösterir" 1 "ae -S ajan-zeka" command ajan feneri aç
if [ "$(uname -m)" = aarch64 ]; then
  t "ajan-zeka kurulur" 0 "" ae -S ajan-zeka --noconfirm
  t "gerçek model feneri açar" 0 "^ajan fener 'aç'$" command ajan --göster feneri aç
  t "gerçek model pili okur" 0 "^ajan pil$" command ajan --göster "pil kaç kaldı"
else
  apt-get install -y -qq python >/dev/null 2>&1
  mkdir -p $z; cp /kaynak/ajan-zeka/araclar.json $z
  sed "1s|.*|#!$PREFIX/bin/python3|" /kaynak/ajan-zeka/zeka.py >$PREFIX/bin/ajan-zeka; chmod 755 $PREFIX/bin/ajan-zeka
fi
# Buradan sonrası modelin ne dediğine bağlı olmasın diye taklit motorla.
printf '#!%s\necho "$*" >>~/motor.txt; cat ~/yanit\n' $PREFIX/bin/bash >sahte-motor; chmod 755 sahte-motor; export AJAN_ZEKA_MOTOR=~/sahte-motor
yanit() { printf '{"function_calls":[%s]}' "$1" >~/yanit; }
printf '#!%s\nprintf "[%%s]" "$@"; echo\n' $PREFIX/bin/bash >sahte; chmod 755 sahte; cp sahte $PREFIX/libexec/termux-api
yanit '{"name":"fener","arguments":{"durum":"ac"}}'
t "zararsız komut çalışır" 0 "\[Torch\].*\[true\]" command ajan feneri aç
t "ters fiil düzeltilir" 0 "\[Torch\].*\[false\]" command ajan feneri kapat
t "tek sözcük modele gitmez" 1 "bir komut yok" command ajan olmaz
t "kapsam dışı reddedilir" 1 "çeviremedim" command ajan pilav tarifi ver
t "kapsam dışı cümle modele gitmez" 1 "" grep pilav motor.txt
yanit '{"name":"wifi","arguments":{"islem":"kapat"}}'
printf '#!%s\npython3 - "$1" <<P\nimport os,pty,sys\np,f=pty.fork()\nif p==0: os.execvp("ajan",["ajan","kablosuz ağı kapat"])\no=b""\nwhile b"[e/H]" not in o: o+=os.read(f,999)\nos.write(f,(sys.argv[1]+chr(10)).encode())\ntry:\n    while True: o+=os.read(f,999)\nexcept OSError: pass\nprint(o.decode())\nP\n' $PREFIX/bin/bash >onay; chmod 755 onay
t "onaysız kapatmaz" 0 "Çalıştırılmadı" ./onay h
t "onayla kapatır" 0 "\[false\]" ./onay e
t "ekran yoksa çalıştırmaz" 1 "onay soracak ekran yok" setsid -w ajan "kablosuz ağı kapat"
yanit '{"name":"ae_paket","arguments":{"islem":"kur","paket":"baska"}}'
t "paket adını cümleden alır" 0 "^ae -S htop$" command ajan --göster htop kur
yanit '{"name":"ae_paket","arguments":{"islem":"kur","paket":"x; rm -rf ~"}}'
t "uydurma paket kurulmaz" 1 "çeviremedim" command ajan --göster bana bunu kur
yanit '{"name":"sms_arama","arguments":{"islem":"ara","numara":"05550000000"}}'
t "uydurma numara aranmaz" 1 "çeviremedim" command ajan bana mesaj atanı ara
echo bozuk >yanit; t "bozuk yanıt" 1 "model çalışmadı" command ajan feneri aç
>motor.txt; echo x >foto.jpg
t "köprüye dosya" 0 "^kopru gonder -- foto.jpg$" command ajan --göster "foto.jpg'i bilgisayara gönder"
t "köprüye pano" 0 "^kopru pano$" command ajan --göster panomu bilgisayara gönder
t "köprüye metin" 0 "^kopru pano -- 'geç kaldım'$" command ajan --göster "'geç kaldım' yazısını bilgisayarıma gönder"
t "köprü sorusu komut olmaz" 1 "çeviremedim" command ajan --göster hangi bilgisayara para vereyim
t "köprü modele sorulmaz" 0 "" test ! -s motor.txt
rm sahte-motor; t "motor yoksa" 1 "model çalışmadı" command ajan feneri aç
}

kendi() {
depo_kur || return
tarif alt 1.0; tarif ust 1.0 'depends=(alt) makedepends=(tree)'; gonder; ae -Sy >/dev/null 2>&1
t "inceleme reddi" 1 "Vazgeçildi" bash -c "echo h | ae -S ust"
t "reddedilen kurulmadı" 1 "" ae -Q ust
t "bağımlı kurulum + --removemake" 0 "" ae -S ust --noconfirm --removemake
t "ust çalışır" 0 "ust 1.0" ust
t "alt otomatik" 0 "^alt " ae -Qd
t "tree kaldırıldı" 1 "" ae -Q tree
tarif alt 1.1; gonder
t "tarif farkı gösterilir" 0 "pkgver=1.1" bash -c "printf '\ne\n' | ae -Syu"
t "alt yükseldi" 0 "alt 1.1" alt
t "alt hala otomatik" 0 "^alt " ae -Qd
tarif kotu 1.0 'source=(a.txt) sha256sums=(0000000000000000000000000000000000000000000000000000000000000000)'; echo x >~/uzak/kotu/a.txt
tarif d1 1.0 'depends=(d2)'; tarif d2 1.0 'depends=(d1)'
gonder; ae -Sy >/dev/null 2>&1
t "bozuk SHA" 1 "uyuşmuyor" ae -S kotu --noconfirm
t "döngü" 1 "Döngüsel" ae -S d1 --noconfirm
t "bulunamayan" 1 "bulunamadı" ae -S olmayan123 --noconfirm
mkdir ~/disari; printf 'pkgname=disari pkgver=1 pkgdesc=x\npackage() { mkdir -p $pkgdir/etc; echo >$pkgdir/etc/x; }\n' >~/disari/PKGBUILD
t "PREFIX dışı" 1 "dışında" ae -B ~/disari --noconfirm
git init -q ~/kod; echo 1 >~/kod/a; git -C ~/kod add -A; git -C ~/kod commit -qm 1
tarif canli-git 1 "source=(git+file://$HOME/kod) sha256sums=(SKIP)
pkgver() { echo 1.r\$(git -C kod rev-list --count HEAD); }"
gonder; ae -Sy >/dev/null 2>&1
t "git paketi" 0 "" ae -S canli-git --noconfirm
t "devel güncel" 0 "Yükseltilecek paket yok" ae -Su --devel --noconfirm
git -C ~/kod commit -q --allow-empty -m 2
t "devel yeni commit" 0 "yeni commit" ae -Su --devel --noconfirm
t "devel sürümü" 0 "1.r2-1" ae -Q canli-git
t "-U dosya" 0 "" bash -c 'ae -U ~/.cache/ae/insa/alt/*.deb --noconfirm'
t "-U http reddi" 1 "https" ae -U http://ornek/x.deb
mkdir ~/k; printf '#!%s\nfor a; do case $a in *.deb) echo "E: Could not read meta data from $a" >&2; exit 100;; esac; done\nexec %s "$@"\n' $PREFIX/bin/bash $PREFIX/bin/apt-get >~/k/apt-get; chmod 755 ~/k/apt-get
t "apt .deb okuyamazsa dpkg kurar" 0 "dpkg ile kuruluyor" env PATH=$HOME/k:$PATH ae -S alt --rebuild --noconfirm
t "-U da öyle" 0 "dpkg ile kuruluyor" bash -c 'PATH=~/k:$PATH ae -U ~/.cache/ae/insa/alt/*.deb --noconfirm'
t "alt çalışıyor" 0 "alt 1.1" alt
t "-Rc" 0 "" ae -Rc alt --noconfirm
t "ust da gitti" 1 "" ae -Q ust
t "-Scc" 0 "" ae -Scc --noconfirm
t "iş klasörü boş" 0 "!." ls ~/.cache/ae/insa
}

seyir() {
depo_kur || return
t "seyir kurulur" 0 "" ae -S seyir --noconfirm
t "yt-dlp ve mpv kurulu (tct destekli)" 0 "tct" bash -c 'command -v yt-dlp >/dev/null && test -f "$PREFIX/share/fish/vendor_completions.d/seyir.fish" && mpv --vo=help'
t "seyir sürüm" 0 "^seyir 0\.1\.0$" command seyir --surum
t "seyir yardım" 0 "YouTube" command seyir --yardim
t "seyir argümansız kod 2" 2 "YouTube" command seyir
t "seyir geçersiz kalite" 2 "144 ile 4320" command seyir --kalite 50 deneme
t "seyir geçersiz hız" 2 "0\.25 ile 4\.0" command seyir --hiz 9 deneme
mkdir -p ~/sahte
cat >~/sahte/yt-dlp <<'S'
#!/data/data/com.termux/files/usr/bin/bash
printf '%s\n' "$*" >~/yt.args
cat <<'J'
{"id":"abc12345678","title":"Test \u001b[31mVideo\u001b[0m Bir","channel":"Kanal A","duration":185,"view_count":1500000}
{"webpage_url":"https://www.youtube.com/watch?v=def98765432","title":"Canli Yayin","uploader":"Kanal B","is_live":true}
J
S
cat >~/sahte/mpv <<'S'
#!/data/data/com.termux/files/usr/bin/bash
printf '%s\n' "$*" >>~/mpv.args
S
cat >~/sahte/am <<'S'
#!/data/data/com.termux/files/usr/bin/bash
printf '%s\n' "$*" >~/am.args
[ -n "${SAHTE_AM_HATA:-}" ] && { echo "Error: Activity class {is.xyz.mpv/is.xyz.mpv.MPVActivity} does not exist." >&2; exit 0; }
exit 0
S
cat >~/sahte/termux-open <<'S'
#!/data/data/com.termux/files/usr/bin/bash
printf '%s\n' "$*" >~/open.args
S
chmod 755 ~/sahte/*
export SEYIR_YTDLP=$HOME/sahte/yt-dlp SEYIR_MPV=$HOME/sahte/mpv SEYIR_AM=$HOME/sahte/am SEYIR_OPEN=$HOME/sahte/termux-open
t "seyir liste yazar" 0 "Kanal A · 3:05 · 1\.5M" command seyir --liste deneme
t "seyir renk ve kontrol karakteri sızdırmaz" 0 "!$(printf '\033')" command seyir --liste deneme
t "seyir canlı etiketi" 0 "Kanal B · CANLI" command seyir --liste deneme
rm -f ~/mpv.args
t "seyir seçim: terminal ve ses" 0 "Test.*Video" bash -c 'printf "1\n2s\nq\n" | seyir deneme'
t "seyir 1. seçim tct 360p" 0 "--vo=tct.*watch\?v=abc12345678" sed -n '1p' ~/mpv.args
t "seyir 2s seçim sadece ses" 0 "--ytdl-format=bestaudio/best --no-video.*watch\?v=def98765432" sed -n '2p' ~/mpv.args
rm -f ~/mpv.args
t "seyir URL kalite hız altyazı" 0 "" command seyir -k 720 --hiz 1.5 --dil tr https://youtu.be/abc12345678
t "seyir mpv argümanları doğru" 0 "height<=720.*--slang=tr --sub-auto=fuzzy --speed=1\.5 -- https://youtu\.be/abc12345678" cat ~/mpv.args
t "seyir -u mpv-android açar" 0 "mpv-android açıldı" command seyir -u https://youtu.be/abc12345678
t "seyir am intent doğru" 0 "is\.xyz\.mpv/\.MPVActivity" cat ~/am.args
rm -f ~/open.args
t "seyir mpv-android yoksa termux-open" 0 "termux-open" env SAHTE_AM_HATA=1 seyir -u https://youtu.be/abc12345678
t "seyir termux-open url doğru" 0 "^https://youtu\.be/abc12345678$" cat ~/open.args
rm -f ~/mpv.args
t "seyir masaüstü pencere kipi" 0 "" env SEYIR_ORTAM=masaustu seyir https://youtu.be/abc12345678
t "seyir masaüstü tct eklemez" 0 "!--vo=tct" cat ~/mpv.args
t "seyir file url reddeder (arama sayar)" 0 "ytsearch10:file:///etc/passwd" bash -c 'seyir --liste file:///etc/passwd >/dev/null && cat ~/yt.args'
}

case $2 in kendi|ruby|betikler|izci|mehtap|ajan|izle|zeka|seyir) umask 077 ;; esac   # bazı telefonlardaki gibi
$2 || kotu=$((kotu+1)); echo "$((n-kotu))/$n geçti, ${SECONDS}s"; [ $kotu = 0 ]
