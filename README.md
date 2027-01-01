# aether-paketler

Termux paket depomuz ve onu kullanan `ae` komutu.

## ae

Termux için yay benzeri paket yardımcısı. Termux paketleri `apt` ile, kendi paketlerimiz PKGBUILD benzeri tariflerle kurulur.
Tarif gerçek bir `.deb` üretir; tek paket veritabanı vardır.

## Kurulum

[termux-padros](https://github.com/Padrosum/termux-padros) kullanıyorsan `guncelle` yeterli. Tek başına:

```sh
pkg upgrade
curl -fLO https://github.com/Padrosum/aether-paketler/releases/download/v0.1.3/ae_0.1.3-1_aarch64.deb
apt install ./ae_0.1.3-1_aarch64.deb
ae --depo https://github.com/Padrosum/aether-paketler --save
ae            # listeleri yenile, her şeyi yükselt
ae neovim     # ara, numarayla seç
ae -h         # bütün komutlar
```

F-Droid ya da GitHub Termux'u gerekir. `apt` yerine `pacman` kullanan Termux kurulumu desteklenmez.

## Paketler

| Paket | İş |
|---|---|
| `ajan KOMUT` | [Termux:API](https://github.com/termux/termux-api) komutlarının Türkçesi: `ajan pil`, `ajan fener aç`, `ajan bildirim --başlık Selam`. `ajan yardım` bütün kılavuzu, `ajan yardım pil` tek komutu açar. Termux:API uygulaması gerekir; `ajan kontrol` dener |
| `seyir [ARAMA\|URL]` | `yt-dlp` ve `mpv` ile terminal içinde (`--vo=tct`), yalnız ses (`-s`) ya da `mpv-android` (`-u`) üzerinden video ve ses izler |
| `izle` | Sistem izleyici: bellek, takas, depolama, çekirdek hızı, pil ve Termux süreçleri; dokunarak seç, `x` ile kapat. Android öteki uygulamaların süreçlerini ve toplam işlemci yükünü göstermez |
| `ajan-zeka` | `ajan` düz cümle de anlasın: `ajan feneri aç`, `ajan pil kaç kaldı`. Telefonda çalışan 63 MB'lık Padros Needle modeli ([Cactus](https://github.com/cactus-compute/cactus) Needle 3, Apache-2.0); cümle telefondan çıkmaz. Yanılabilir: komutu önce gösterir, bir şeyi değiştirecekse sorar. Yalnız arm64 |
| `kopru` | Telefon ile bilgisayar arasında şifreli dosya, pano ve bildirim ([kaynak](https://github.com/Padrosum/kopru)): `kopru gonder foto.jpg`. `ajan-zeka` kuruluysa `ajan foto.jpg'i bilgisayara gönder` de olur |
| `izci [HEDEF]` | Açık kaynak istihbaratı (OSINT): kullanıcı adı, alan adı, IP, e-posta, fotoğraf bilgisi, kısa link, site geçmişi, parola sızıntısı. exiftool, whois, dig ve [WhatsMyName](https://github.com/WebBreacher/WhatsMyName) (CC BY-SA 4.0) kullanır. Aradığın şey ilgili servislere gider (RIPEstat, Shodan, crt.sh, Cert Spotter, Wayback, XposedOrNot, Gravatar, Have I Been Pwned) |
| `hilal` | `gez` okuma tarayıcısı: sayfaları Tor üstünden açar, yalnız arm64 ([kaynak](https://github.com/Padrosum/hilal)) |
| `mehtap ac` | Neovim için telefon teması: dokunmatik çubuk, dar ekrana uyan başlık, üç görünüm (gece, siyah, güneş). `mehtap DOSYA` ayarına dokunmadan dener, `mehtap kapat` kapatır |
| `paylas DOSYA...` | Dosya ya da klasörü aynı Wi-Fi'daki cihazlara QR kodla açar. 30 dakika sonra ya da Ctrl+C ile kapanır. Şifresiz HTTP kullanır; güvenmediğin ağda gizli dosya paylaşma |
| `pdolar MİKTAR` | Doları güncel kurla liraya çevirir ([kaynak](https://github.com/Padrosum/pdolar)) |
| `psifre` | Şifreli parola yöneticisi; Termux:API uygulamasıyla pano ve parmak izi ([kaynak](https://github.com/Padrosum/psifre)) |
| `sayac [SANİYE]` | Odak sayacı |
| `palet` | Terminalin 16 rengi |

## Kendi depomuz

Depo sıradan bir git deposudur: her paket için `ad/PKGBUILD`, kökte `liste.txt`. Bu depo öyledir; `src/` ise `ae`nin kaynağıdır.

```sh
ae --index KLASÖR          # liste.txt üretir; her değişiklikten sonra çalıştır, commit'le
ae -Sy && ae -S sayac
```

PKGBUILD alanları: `pkgname pkgver pkgrel epoch pkgdesc arch url license depends makedepends provides conflicts replaces
source sha256sums backup`, işlevler `prepare pkgver build package`. Farklar:

- Bağımlılıklar Termux adlarıyla, Debian biçiminde yazılır: `depends=('ruby (>= 3.0)')`.
- Dosyalar `$pkgdir$PREFIX/...` altına konur; dışına yazan tarif reddedilir.
- Her dosyanın SHA-256'sı zorunludur; `SKIP` yalnız `git+https://` kaynaklarında geçer.
- Kurulum betikleri klasördeki `postinst`, `prerm` gibi dosyalardır.

Yeni ya da değişen tarif, çalıştırılmadan önce gösterilir ve onay istenir. `--noconfirm` bunu da atlar.
Tarif senin yetkilerinle çalışır, yalıtım yoktur.

## yay'dan farklar

- `-Pw` (haberler), paket grupları (`-Sg`), `-W` (oy), PGP ve AUR adres seçenekleri yok: Termux'ta karşılıkları yok.
- `-F` için `apt-file` gerekir.
- `-Syy`, `-Sy` ile aynıdır. `-Si` yerine `-Sii` ayrıntısı yoktur.

## Geliştirme

`cargo test`, `./derle.sh`, `./sina.sh [grup]`. Sınama Docker'daki resmî Termux imajında, GitHub'da ARM üzerinde çalışır.

Yeni `ae` sürümü: `Cargo.toml` ve `ae/PKGBUILD` sürümünü artır, dalı gönder, GitHub'ın derlediği `cikti` dosyalarını Release'e yükle, özetleri
`ae/PKGBUILD` içine yaz, `ae --index`. Sonra termux-padros'taki `AE_URL` ve `AE_SHA`.

## Lisans

GPL-3.0-or-later
