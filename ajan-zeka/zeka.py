#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""ajan-zeka: Türkçe cümleyi telefonda çalışan Padros Needle ile komuta çevirir.

  ajan "feneri aç"            komutu gösterir; zararsızsa çalıştırır, değilse sorar
  ajan-zeka                   cümleyi sorar (kesme işareti kabukta dert olmaz)
  ajan-zeka --göster CÜMLE    yalnız komutu yazar

Model sık yanılır. Bu yüzden: konusu tutmayan cümle modele hiç gitmez, cümlede açıkça yazan
fiil, sayı ve ad modelin yazdığının yerine geçer, cümlede geçmeyen değer kabul edilmez,
bir şeyi değiştiren komut onaysız çalışmaz.
"""
import json, os, re, shlex, subprocess, sys, tempfile

SURUM = "0.1.1"
VERI = os.environ.get("AJAN_ZEKA_VERI") or os.path.join(os.environ.get("PREFIX", "/usr"), "share/ajan-zeka")
MOTOR = os.environ.get("AJAN_ZEKA_MOTOR") or os.path.join(VERI, "cactus")

EK = r"(?:[iu]|[iu]?[mn]|[iu]?n[iu]n|[iu]?m[iu]n?|[yn]?[iu]|[ns]?[iu]n?[iu]?|[dt][ea]n?|l[ea]r\w*|y?l[ea])?"
# Aracı ele veren sözcükler (sadeleştirilmiş). Hiçbiri yoksa cümle kapsam dışıdır.
KONU = {
    "ae_paket": rf"\bae\b|\bpaket(?!\s+tur){EK}\b|\b(?:kur|kurar|yukle|yukler|kaldir|kaldirir)\b|\bprogram{EK}\b|\buygulama\w*\b",
    "padros_sistem": r"(?<![/.])\bpadros\w*|\bmasaustu\w*|^(?!.*\b(?:pil|batarya|sarj)).*\bdurum(?:u|a|una|unu)?\b|\bmenu(?:yu)?\b|\bizle\b|\bbellek\w*|\bsurec\w*|\bne eksik\b",
    "padros_yedek": r"\byede(?:k|g)\w*",
    "padros_arac": r"\bhilal\w*|\bgez\b|\btor(?:la|dan|suz)?\b|\bizci\b|\bpaylas\w*|\bqr\b|\bmehta[pb]\w*|\bsite\w*|https?://|\bosint\b|\btema\w*",
    "pil": rf"\bpil{EK}\b|\bbatarya\w*|\bsarj\w*",
    "fener": rf"\bfener{EK}\b|\bflas\w*|\bisi(?:k|g)\w*",
    "parlaklik": r"\bparlakli\w*|\bekran\w*",
    "ses": rf"\bses{EK}\b|\bmuzi(?:k|g)\w*",
    "titret": r"\btitre\w*",
    "bildirim": r"\bbildirim\w*",
    "pano": rf"\bpano{EK}\b|\bpanoda\w*|\bkopyala\w*",
    "wifi": r"\bwi-?fi\w*|\bkablosuz (?:ag|baglanti)\w*|\bip\b|\binternet\w*",
    "konum": r"\bkonum\w*|\bgps\b|\bneredeyim\b|\benlem\b|\bboylam\b",
    "sms_arama": r"\bsms\w*|\bmesaj\w*|\baramalar\w*|\barama\b|\baramam\w*|\baradi\w*|\b0\d{10}\b|\b\+90\d{10}\b",
}

def sade(s):
    return s.replace("İ", "i").replace("I", "ı").lower().translate(str.maketrans("çğıöşüâîû", "cgiosuaiu"))


def rakam_birlestir(s):
    """0532 111 22 33 → 05321112233"""
    return re.sub(r"(?<!\d)(?:\+90|0)[\d ()-]{10,16}(?!\d)", lambda m: re.sub(r"[ ()-]+(?=\S)", "", m[0]), s)


def konular(cumle):
    """Cümlede konusu geçen araçlar, en çok tutan önde. Modele yalnız bunlar gösterilir."""
    k = rakam_birlestir(sade(cumle))
    puan = {a: len(set(re.findall(d, k))) for a, d in KONU.items()}
    return sorted((a for a in puan if puan[a]), key=lambda a: -puan[a])[:5]


KANAL = {"muzik": r"muzi[kg]\w*", "zil": r"zil\w*", "bildirim": r"bildirim\w*", "alarm": r"alarm\w*",
         "sistem": r"sistem\w*", "arama": r"arama\w*"}
PAKET_DEGIL = {"paket", "paketi", "paketini", "program", "programi", "programini", "uygulama", "uygulamayi", "uygulamasini",
               "bana", "ile", "su", "bu", "bir", "onu", "bunu", "sunu", "lutfen", "simdi", "hemen", "ae", "ve", "yeni", "uzerinden", "alarm", "sayac"}


def cikar(cumle, ad):
    """Cümlede açıkça yazan değerler. Emin olunmayan alan boş bırakılır."""
    k = sade(cumle)
    v = lambda d: re.search(rf"\b(?:{d})", k)
    tirnak = re.findall(r"(?:(?<=\s)|^)['\"“‘]([^\"“”‘]+?)['\"”’](?=\s|$|[.,!?])", cumle)
    sayilar = re.findall(r"(?<![\w.])\d{1,5}(?![\d.])", cumle)
    sayi = {} if len(sayilar) != 1 else int(sayilar[0])
    kapat, ac = v(r"kapa\w*|sondur\w*"), v(r"(?:ac|acar|acsana|yak|yakar|yaksana|baslat)\b")
    yon = "kapat" if kapat else "ac" if ac else None
    a = {}
    if ad == "ae_paket":
        for isl, d in (("guncelle", r"guncelle|yukselt|syu\b"), ("kaldir", r"kaldir|sil\b|-?r\b"),
                       ("kur", r"kur\b|kurar\b|yukle|indir"), ("liste", r"liste"), ("ara", r"ara\b|arat\b")):
            if v(d):
                a["islem"] = isl
                break
        if a.get("islem") in ("kur", "kaldir", "ara"):
            soz = [re.split(r"['’]", w)[0].strip(".,!?\"") for w in cumle.split()]
            fiil = r"kur|kurar|yukle\w*|indir\w*|kaldir\w*|sil|ara|arat"
            yer = next((i for i, w in enumerate(soz) if re.fullmatch(fiil, sade(w))), 0)
            for w in reversed(soz[:yer]):
                if sade(w) not in PAKET_DEGIL:
                    if re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9.+-]*", w):
                        a["paket"] = w.lower()
                    break
    elif ad == "padros_sistem":
        if v("masaustu"): a = {"islem": f"masaustu_{yon}"} if yon else {}
        elif v(r"guncelle|yukselt"): a["islem"] = "guncelle"
        elif v("menu"): a["islem"] = "menu"
        elif v(r"izle\b|bellek|surec"): a["islem"] = "izle"
        elif v(r"durum|ne eksik"): a["islem"] = "durum"
    elif ad == "padros_yedek":
        # Günlük dilde "yedek al" yedeklemek demektir; komut olarak ise eskisini geri getirir.
        if v(r"geri\b|getir|yedekten|yukle"): a["islem"] = "al"
        elif v(r"gonder|yedekle|yolla|al\b"): a["islem"] = "gonder"
    elif ad == "padros_arac":
        ar = next((x for x, d in (("mehtap", "mehta[pb]"), ("paylas", r"paylas|qr\b"), ("izci", r"izci\b"),
                                  ("hilal", r"hilal|gez\b|tor|site|https?")) if v(d)), None)
        if ar: a["arac"] = ar
        if ar == "mehtap" and yon: a["hedef"] = yon
        elif ar and ar != "mehtap":
            h = re.findall(r"https?://[^\s'’]+|(?<![\w@/])[\w-]+(?:\.[\w-]+)+", cumle)
            if len(h) == 1: a["hedef"] = h[0]
    elif ad == "fener":
        if yon: a["durum"] = yon
    elif ad == "parlaklik":
        if v("otomatik"): a["otomatik"] = True
        elif sayi != {}: a["deger"] = sayi
    elif ad == "ses":
        kn = [x for x, d in KANAL.items() if v(d)]
        if len(kn) == 1: a["kanal"] = kn[0]
        if sayi != {}: a["duzey"] = sayi
    elif ad == "titret":
        if v("saniye|sn"): sayi = sayi * 1000 if sayi != {} else sayi
        elif sayi != {} and not v(r"ms\b|milisaniye") and "ajan" not in k: sayi = {}
        if sayi != {}: a["sure_ms"] = sayi
        if v(r"zorla|sessiz"): a["zorla"] = True
    elif ad == "bildirim":
        iki = re.match(r"\s*(\S+) başlıklı [^:]*:\s*(.+)", cumle)
        if len(tirnak) == 2: a = {"baslik": tirnak[0], "icerik": tirnak[1]}
        elif iki: a = {"baslik": iki[1], "icerik": iki[2]}
        if v(r"sesli\b"): a["ses"] = True
    elif ad == "pano":
        if v("kopyala") and len(tirnak) == 1: a = {"islem": "kopyala", "metin": tirnak[0]}
        elif v(r"ne var|oku|goster|getir") or "ajan pano" in k: a["islem"] = "oku"
    elif ad == "wifi":
        a["islem"] = yon or ("tara" if v(r"tara|aglari|aglar\b") else "bilgi" if v(r"ip\b|hangi|bilgi|bagli") else None)
        if not a["islem"]: a = {}
    elif ad == "konum":
        kn = [x for x, d in (("gps", r"gps\b"), ("ag", r"ag\b"), ("pasif", "pasif")) if v(d)]
        if len(kn) == 1: a["kaynak"] = kn[0]
    elif ad == "sms_arama":
        no = re.findall(r"(?<!\d)(?:\+90|0)\d{10}(?!\d)", rakam_birlestir(cumle))
        if len(no) == 1:
            a["numara"] = no[0]
            if v(r"sms|mesaj"):
                if len(tirnak) == 1: a.update(islem="sms_gonder", metin=tirnak[0])
            elif v(r"ara\b|arar\b|arama"): a["islem"] = "ara"
        elif not no and v(r"listele|goster|son\b|oku|neler|kim|sayi\b"):
            a["islem"] = "sms_listele" if v(r"sms|mesaj") else "aramalar"
            if sayi != {}: a["sayi"] = sayi
    return a


# Değersiz de anlamlı olan araçlar, cümle gerçekten bunu soruyorsa.
SORU = {"pil": r"\bkac\b|\bne\b|\bnasil\b|\bgoster|\bbak\b|\bbilgi|\bdurum|\byuzde|\bajan\b|\bm[iu]\b|\bbitiyor",
        "ses": r"\bseviye|\bduzey|\bajan ses\b|\bkacta\b|\bacik mi\b",
        "konum": r"\bkonumu(?:m|n)|\bneredeyim|\bajan konum|\bgetir|\bgoster|\bal\b",
        "titret": r"\btitret|\btitresim ver"}


def sor_model(cumle, araclar):
    with tempfile.NamedTemporaryFile("w", suffix=".json", encoding="utf-8") as f:
        json.dump(araclar, f, ensure_ascii=False)
        f.flush()
        r = subprocess.run([MOTOR, "--model", os.path.join(VERI, "model.cact"), "--tools", f.name,
                            "--prompt", cumle, "--max", "192"], capture_output=True, text=True, timeout=60)
    if r.returncode:
        raise RuntimeError((r.stderr or r.stdout).strip()[-300:] or f"motor {r.returncode} ile kapandı")
    return json.loads(r.stdout).get("function_calls") or []


def dayanakli(cumle, arac, a):
    """Şemaya uymayan ya da cümlede geçmeyen değer varsa komut çalışmaz."""
    k, rakam = sade(cumle), rakam_birlestir(cumle)
    sema = arac["parameters"]["properties"]
    for ad, d in a.items():
        s = sema.get(ad)
        if s is None:
            return False
        if "enum" in s:
            tamam = d in s["enum"]
        elif s["type"] == "boolean":
            tamam = isinstance(d, bool)
        elif s["type"] == "integer":
            tamam = (type(d) is int and s.get("minimum", d) <= d <= s.get("maximum", d) and
                     any(re.search(rf"(?<!\d){x}(?!\d)", cumle) for x in {d, d // 1000 if ad == "sure_ms" else d}))
        elif not isinstance(d, str) or not d.strip() or d.startswith("-") or any(ord(c) < 32 for c in d):
            tamam = False
        elif ad == "numara":
            tamam = re.fullmatch(r"\+?\d{3,15}", d) and re.search(rf"(?<!\d){re.escape(d)}(?!\d)", rakam)
        elif ad == "hedef" and d in ("ac", "kapat"):
            tamam = True
        else:
            tamam = re.search(rf"(?<!\w){re.escape(sade(d.strip()))}(?!\w)", k)
        if not tamam:
            return False
    return all(z in a for z in arac["parameters"].get("required", []))


# komut: argüman listesi, çalıştırma biçimi ("" doğrudan, "fish" Padros Script işlevi), onay gerekir mi
def komut(ad, a):
    f = lambda *k: (list(k), "fish", True)
    d = lambda *k: (list(k), "", False)
    s = lambda *k: (list(k), "", True)
    isl = a.get("islem")
    if ad == "ae_paket":
        p = a.get("paket")
        if isl == "guncelle": return s("ae", "-Syu")
        if isl == "liste": return d("ae", "-Q")
        if not p or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9.+-]*", p): return None
        return {"kur": s("ae", "-S", p), "kaldir": s("ae", "-R", p), "ara": d("ae", "-Ss", p)}[isl]
    if ad == "padros_sistem":
        if isl == "durum": return ["durum"], "fish", False
        if isl == "izle": return d("izle")
        return {"guncelle": f("guncelle"), "masaustu_ac": f("masaustu", "ac"),
                "masaustu_kapat": f("masaustu", "kapat"), "menu": (["menu"], "fish", False)}[isl]
    if ad == "padros_yedek":
        return f("yedek", isl) if isl in ("gonder", "al") else None
    if ad == "padros_arac":
        ar, h = a["arac"], a.get("hedef")
        if ar == "mehtap": return s("mehtap", h) if h in ("ac", "kapat") else None
        if not h: return None
        if ar == "hilal": return s("gez", *(["--torsuz"] if a.get("torsuz") else []), h)
        return s(ar, h)
    if ad == "pil": return d("ajan", "pil")
    if ad == "fener": return d("ajan", "fener", "aç" if a["durum"] == "ac" else "kapat")
    if ad == "parlaklik":
        if a.get("otomatik"): return s("ajan", "parlaklık", "otomatik")
        return s("ajan", "parlaklık", str(a["deger"])) if "deger" in a else None
    if ad == "ses":
        if not a: return d("ajan", "ses")
        if "kanal" not in a or "duzey" not in a: return None
        return s("ajan", "ses", a["kanal"].replace("muzik", "müzik"), str(a["duzey"]))
    if ad == "titret":
        return d("ajan", "titret", *(["--süre", str(a["sure_ms"])] if "sure_ms" in a else []), *(["--zorla"] if a.get("zorla") else []))
    if ad == "bildirim":
        return s("ajan", "bildirim", "--başlık", a["baslik"], "--içerik", a["icerik"], *(["--ses"] if a.get("ses") else []))
    if ad == "pano":
        if isl == "oku": return d("ajan", "pano")
        return s("ajan", "kopyala", a["metin"]) if a.get("metin") else None
    if ad == "wifi":
        return {"bilgi": d("ajan", "wifi"), "tara": d("ajan", "wifi-ağlar"),
                "ac": s("ajan", "wifi-güç", "aç"), "kapat": s("ajan", "wifi-güç", "kapat")}[isl]
    if ad == "konum":
        return s("ajan", "konum", *(["--kaynak", a["kaynak"].replace("ag", "ağ")] if a.get("kaynak") else []))
    if ad == "sms_arama":
        sayi = str(a.get("sayi", 10))
        if isl == "sms_listele": return s("ajan", "sms", "--sayı", sayi)
        if isl == "aramalar": return s("ajan", "aramalar", "--sayı", sayi)
        if not a.get("numara"): return None
        if isl == "ara": return s("ajan", "telefonla", a["numara"])
        return s("ajan", "sms-gönder", "--kime", a["numara"], a["metin"]) if a.get("metin") else None
    return None


def kopru(cumle):
    """'… bilgisayara gönder' cümleleri. Model köprüyü bilmez; bunlar kuralla çözülür."""
    k = sade(cumle)
    if not re.search(r"\bbilgisayar(?:a|im[ae])\b|\bpc'?y?e\b", k) or not re.search(r"\b(?:gonder|yolla|aktar|at|atar|kopyala)", k):
        return None
    if re.search(r"\bpano", k):
        return ["kopru", "pano"], "", True
    metin = re.findall(r"(?:(?<=\s)|^)['\"“‘]([^\"“”‘]+?)['\"”’](?=\s|$)", cumle)
    if len(metin) == 1 and not os.path.exists(os.path.expanduser(metin[0])):
        return ["kopru", "bildir" if "bildirim" in k else "pano", "--", metin[0]], "", True
    dosya = metin or re.findall(r"(?<!\S)[\w~./][\w~./+-]*\.\w{1,8}(?=['’\s]|$)", cumle)
    if len(dosya) != 1:
        return None
    yol = os.path.expanduser(dosya[0])
    indir = os.path.join(os.path.expanduser("~/storage/downloads"), dosya[0])
    return ["kopru", "gonder", "--", indir if not os.path.exists(yol) and os.path.exists(indir) else yol], "", True


def coz(cumle, sor=sor_model):
    """Cümleyi komuta çevirir: (argümanlar, biçim, onay) ya da None."""
    if re.search(r"bilgisayar|\bpc\b", sade(cumle)) and (k := kopru(cumle)):
        return k
    with open(os.path.join(VERI, "araclar.json"), encoding="utf-8") as f:
        araclar = {a["name"]: {k: a[k] for k in ("name", "description", "parameters")} for a in json.load(f)}
    tutan = konular(cumle)
    if not tutan:
        return None
    cagri = sor(cumle, [araclar[a] for a in tutan])
    if len(cagri) > 1:   # iki işi birden isteyen cümlede model güvenilmez
        return None
    if cagri:
        ad, a = cagri[0].get("name"), cagri[0].get("arguments") or {}
        if ad not in tutan:
            return None
    elif len(tutan) == 1:
        ad, a = tutan[0], {}
    else:
        return None
    yazan = cikar(cumle, ad)
    # Seçenekler yalnız cümleden gelir (model "kapat"ı sık sık "aç" anlıyor); modelden serbest değerler alınır.
    sema = araclar[ad]["parameters"]["properties"]
    serbest = {x: y for x, y in a.items() if "enum" not in sema.get(x, {}) and sema.get(x, {}).get("type") != "boolean"}
    if ad == "sms_arama":
        serbest = {x: y for x, y in serbest.items() if x == "metin" and yazan.get("islem") == "sms_gonder"}
    a = {**serbest, **yazan}
    if ad == "padros_arac" and a.get("arac") == "hilal" and re.search(r"\btorsuz", sade(cumle)):
        a["torsuz"] = True
    if not a and not re.search(SORU.get(ad, r"(?!)"), sade(cumle)):
        return None
    if not dayanakli(cumle, araclar[ad], a):
        return None
    k = komut(ad, a)
    return k and (k[0], k[1], k[2] or not cagri and bool(a))


def main():
    arg = sys.argv[1:]
    goster = bool(arg) and sade(arg[0]) == "--goster"
    if goster:
        arg = arg[1:]
    if arg and arg[0] in ("--sürüm", "--surum", "--version"):
        print(f"ajan-zeka {SURUM}")
        return 0
    cumle = " ".join(arg).strip()
    if not arg and sys.stdin.isatty():
        try:
            cumle = input("Ne yapayım? ").strip()
        except (EOFError, KeyboardInterrupt):
            print()
        if not cumle:
            return 1
    if not cumle or cumle in ("-h", "--help", "--yardım", "--yardim"):
        print(__doc__.strip())
        return 0 if cumle else 2
    try:
        sonuc = coz(cumle)
    except (OSError, RuntimeError, ValueError, subprocess.TimeoutExpired) as h:
        print(f"ajan: model çalışmadı: {h}", file=sys.stderr)
        return 1
    if not sonuc:
        print("ajan: bunu bir komuta çeviremedim. Komutlar: ajan · Kılavuz: ajan yardım", file=sys.stderr)
        return 1
    k, bicim, onay = sonuc
    print("→ " + shlex.join(k) if not goster else shlex.join(k), flush=True)
    if goster:
        return 0
    if onay:
        try:
            with open("/dev/tty", "r+b", buffering=0) as t:
                t.write("Çalışsın mı? [e/H] ".encode())
                if sade(t.readline().decode(errors="replace").strip()) not in ("e", "evet"):
                    print("Çalıştırılmadı.")
                    return 1
        except OSError:
            print("ajan: onay soracak ekran yok, çalıştırılmadı.", file=sys.stderr)
            return 1
    if bicim == "fish":   # Padros Script'in fish işlevleri; k yalnız sabit sözcüklerden oluşur
        k = ["fish", "-ic", shlex.join(k)]
    try:
        os.execvp(k[0], k)
    except OSError as h:
        print(f"ajan: {k[0]} çalışmadı: {h.strerror}", file=sys.stderr)
        return 127


if __name__ == "__main__":
    sys.exit(main())
