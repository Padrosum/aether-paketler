//! ae: Termux için yay benzeri paket yardımcısı. apt/dpkg üstünde çalışır.
mod db;
mod tarif;
use db::{surum_kiyas, Db, Pkg};
use std::{
    collections::{BTreeMap, BTreeSet},
    env, fs,
    io::{self, BufRead, IsTerminal, Write},
    path::{Path, PathBuf},
    process::{exit, Command, Stdio},
};
use tarif::Tarif;

pub type Sonuc<T> = Result<T, Box<dyn std::error::Error>>;

pub struct Ortam {
    pub prefix: PathBuf,
    pub durum: PathBuf,
    pub insa: PathBuf,
    onbellek: PathBuf,
    ayar_yolu: PathBuf,
    pub ayar: BTreeMap<String, String>,
    pub onaysiz: bool,
    pub yeniden: bool,
    pub bagimli: bool,
    pub temizle: bool,
    pub yapim_sil: bool,
    yoksay: BTreeSet<String>,
    renk: bool,
}

impl Ortam {
    pub fn depo(&self) -> PathBuf {
        self.onbellek.join("depo")
    }
    fn acik(&self, k: &str) -> bool {
        self.ayar.get(k).is_some_and(|v| v == "evet")
    }
    fn boya(&self, k: &str, s: &str) -> String {
        if self.renk { format!("\x1b[{k}m{s}\x1b[0m") } else { s.into() }
    }
}

pub fn calistir(c: &mut Command) -> Sonuc<()> {
    let ad = c.get_program().to_string_lossy().into_owned();
    match c.status() {
        Ok(s) if s.success() => Ok(()),
        Ok(s) => Err(format!("{ad} başarısız oldu ({s})").into()),
        Err(e) => Err(format!("{ad} çalıştırılamadı: {e}").into()),
    }
}

pub fn apt(o: &Ortam, is: &str) -> Command {
    let mut c = Command::new("apt-get");
    if o.onaysiz {
        c.args(["-y", "-o", "Dpkg::Options::=--force-confdef", "-o", "Dpkg::Options::=--force-confold"]);
    }
    c.arg(is);
    c
}

/// Yerel .deb kurar. Bazı telefonlarda apt sağlam dosyayı okuyamıyor ("Could not read meta data");
/// deneme kurulumu bile olmuyorsa iş dpkg'ye verilir. Kullanıcının apt'ta "hayır" demesi buraya düşmez.
pub fn deb_kur(o: &Ortam, v: &[PathBuf]) -> Sonuc<()> {
    let sec = ["--reinstall", "--allow-downgrades"];
    let dene = Command::new("apt-get").args(["-s", "-y", "install"]).args(sec).args(v).output()?;
    if dene.status.success() {
        return calistir(apt(o, "install").args(sec).args(v));
    }
    let hata = String::from_utf8_lossy(&dene.stderr).into_owned();
    if !hata.contains("Could not read meta data") {
        return Err(format!("apt kuramadı:\n{}", hata.trim()).into());
    }
    eprintln!("uyarı: apt dosyayı okuyamadı, dpkg ile kuruluyor");
    calistir(Command::new("dpkg").args(["--force-confdef", "--force-confold", "-i"]).args(v))
}

pub fn sor(soru: &str, varsayilan: &str) -> Sonuc<String> {
    print!("{soru}");
    io::stdout().flush()?;
    let mut s = String::new();
    if io::stdin().lock().read_line(&mut s)? == 0 {
        return Err("Girdi yok; onaysız çalıştırmak için --noconfirm".into());
    }
    let s = s.trim().to_lowercase();
    Ok(if s.is_empty() { varsayilan.into() } else { s })
}

/// "1 3-5 ^2" -> (seçilen, hariç)
fn secim(s: &str, n: usize) -> Sonuc<(BTreeSet<usize>, BTreeSet<usize>)> {
    let (mut al, mut birak) = (BTreeSet::new(), BTreeSet::new());
    for p in s.split([' ', ',']).filter(|p| !p.is_empty()) {
        let (ters, g) = p.strip_prefix('^').map_or((false, p), |g| (true, g));
        let (a, b) = g.split_once('-').unwrap_or((g, g));
        let (a, b): (usize, usize) = match (a.parse(), b.parse()) {
            (Ok(a), Ok(b)) if 1 <= a && a <= b && b <= n => (a, b),
            _ => return Err(format!("Geçersiz seçim: {p}").into()),
        };
        if ters { &mut birak } else { &mut al }.extend(a..=b);
    }
    Ok((al, birak))
}

fn boyut(kib: u64) -> String {
    if kib < 1024 { format!("{kib} KiB") } else { format!("{:.1} MiB", kib as f64 / 1024.0) }
}

struct Is {
    op: char,
    harf: Vec<char>,
    uzun: BTreeSet<String>,
    hedef: Vec<String>,
}
impl Is {
    fn v(&self, c: char) -> bool {
        self.harf.contains(&c)
    }
    fn u(&self, s: &str) -> bool {
        self.uzun.contains(s)
    }
    fn say(&self, c: char) -> usize {
        self.harf.iter().filter(|x| **x == c).count()
    }
}

const OPLAR: &[(&str, char)] = &[
    ("sync", 'S'), ("query", 'Q'), ("remove", 'R'), ("upgrade", 'U'), ("database", 'D'), ("files", 'F'),
    ("deptest", 'T'), ("build", 'B'), ("getpkgbuild", 'G'), ("show", 'P'), ("yay", 'Y'), ("help", 'h'), ("version", 'V'),
];
/// İşlem -> geçerli küçük harfler.
const HARFLER: &[(char, &str)] = &[
    ('S', "yusciwpqlaN"), ('Q', "seidtmnuolkqp"), ('R', "nscdu"), ('U', "w"), ('D', "kq"), ('F', "ylq"),
    ('T', ""), ('B', "i"), ('G', "p"), ('P', "sugcq"), ('Y', "caN"), ('h', ""), ('V', ""),
];
const UZUN: &[(&str, char)] = &[
    ("refresh", 'y'), ("sysupgrade", 'u'), ("search", 's'), ("info", 'i'), ("clean", 'c'), ("downloadonly", 'w'),
    ("print", 'p'), ("quiet", 'q'), ("list", 'l'), ("aur", 'a'), ("repo", 'N'), ("explicit", 'e'), ("deps", 'd'),
    ("unrequired", 't'), ("foreign", 'm'), ("native", 'n'), ("upgrades", 'u'), ("owns", 'o'), ("check", 'k'),
    ("file", 'p'), ("nosave", 'n'), ("recursive", 's'), ("cascade", 'c'), ("nodeps", 'd'), ("unneeded", 'u'),
    ("stats", 's'), ("complete", 'c'), ("currentconfig", 'g'), ("install", 'i'),
];
const BAYRAK: &[&str] = &[
    "noconfirm", "confirm", "needed", "asdeps", "asexplicit", "devel", "nodevel", "rebuild", "save", "bottomup",
    "topdown", "removemake", "noremovemake", "cleanafter", "singlelineresults", "doublelineresults", "index",
];
const DEGERLI: &[&str] = &["ignore", "builddir", "editor", "depo", "color"];

fn coz(args: Vec<String>) -> Sonuc<(Is, Vec<(String, String)>)> {
    let mut i = Is { op: ' ', harf: vec![], uzun: BTreeSet::new(), hedef: vec![] };
    let mut deger = vec![];
    let mut it = args.into_iter();
    let mut yalniz_hedef = false;
    let opla = |i: &mut Is, c: char| -> Sonuc<()> {
        if i.op != ' ' {
            return Err("Bir seferde tek işlem seçilebilir".into());
        }
        i.op = c;
        Ok(())
    };
    while let Some(a) = it.next() {
        if yalniz_hedef || !a.starts_with('-') {
            i.hedef.push(a);
        } else if a == "--" {
            yalniz_hedef = true;
        } else if a == "-" {
            i.hedef.extend(io::stdin().lock().lines().collect::<Result<Vec<_>, _>>()?.into_iter().filter(|l| !l.trim().is_empty()));
        } else if let Some(u) = a.strip_prefix("--") {
            let (ad, d) = u.split_once('=').map_or((u, None), |(a, d)| (a, Some(d.to_string())));
            if DEGERLI.contains(&ad) {
                let d = d.or_else(|| it.next()).ok_or(format!("--{ad} bir değer ister"))?;
                deger.push((ad.to_string(), d));
            } else if let Some(o) = OPLAR.iter().find(|o| o.0 == ad) {
                opla(&mut i, o.1)?;
            } else if let Some(h) = UZUN.iter().find(|h| h.0 == ad) {
                i.harf.push(h.1);
            } else if BAYRAK.contains(&ad) {
                i.uzun.insert(ad.into());
            } else {
                return Err(format!("Bilinmeyen seçenek: --{ad}").into());
            }
        } else {
            for c in a[1..].chars() {
                match c {
                    'N' => i.harf.push(c),
                    'h' => opla(&mut i, 'h')?,
                    _ if c.is_ascii_uppercase() => opla(&mut i, c)?,
                    _ => i.harf.push(c),
                }
            }
        }
    }
    if i.op == ' ' {
        i.op = 'Y';
        let sade = i.hedef.is_empty() && i.harf.is_empty();
        if sade && !i.u("index") && !i.u("save") {
            i.op = 'S';
            i.harf = vec!['y', 'u'];
        }
    }
    if i.op != 'h' {
        let gecerli = HARFLER.iter().find(|h| h.0 == i.op).ok_or(format!("Bilinmeyen işlem: -{}", i.op))?.1;
        if let Some(c) = i.harf.iter().find(|c| !gecerli.contains(**c)) {
            return Err(format!("-{} ile kullanılamaz: {c}", i.op).into());
        }
    }
    Ok((i, deger))
}

fn ortam(i: &Is, deger: Vec<(String, String)>) -> Sonuc<Ortam> {
    let ev = PathBuf::from(env::var("HOME")?);
    let x = |k: &str, d: &str| env::var(k).ok().filter(|v| v.starts_with('/')).map_or(ev.join(d), PathBuf::from).join("ae");
    let ayar_yolu = x("XDG_CONFIG_HOME", ".config").join("ayar");
    let onbellek = x("XDG_CACHE_HOME", ".cache");
    let mut ayar: BTreeMap<String, String> = fs::read_to_string(&ayar_yolu)
        .unwrap_or_default()
        .lines()
        .filter(|l| !l.trim_start().starts_with('#'))
        .filter_map(|l| l.split_once('='))
        .map(|(a, b)| (a.trim().into(), b.trim().into()))
        .collect();
    let mut yoksay: BTreeSet<String> = BTreeSet::new();
    for (k, v) in deger {
        if v.contains('\n') {
            return Err(format!("--{k}: satır sonu içeremez").into());
        }
        if k == "ignore" {
            yoksay.extend(v.split(',').map(Into::into));
            if i.u("save") {
                ayar.insert(k, v);
            }
        } else {
            ayar.insert(k, v);
        }
    }
    yoksay.extend(ayar.get("ignore").into_iter().flat_map(|v| v.split(',')).map(Into::into));
    for (b, k, v) in [
        ("devel", "devel", "evet"), ("nodevel", "devel", "hayır"), ("topdown", "topdown", "evet"),
        ("bottomup", "topdown", "hayır"), ("removemake", "removemake", "evet"), ("noremovemake", "removemake", "hayır"),
        ("cleanafter", "cleanafter", "evet"), ("singlelineresults", "tek_satir", "evet"),
        ("doublelineresults", "tek_satir", "hayır"),
    ] {
        if i.u(b) {
            ayar.insert(k.into(), v.into());
        }
    }
    let renk = match ayar.get("color").map(String::as_str) {
        Some("always") => true,
        Some("never") => false,
        _ => io::stdout().is_terminal() && env::var_os("NO_COLOR").is_none(),
    };
    let insa = ayar.get("builddir").map_or(onbellek.join("insa"), PathBuf::from);
    if !insa.is_absolute() {
        return Err("--builddir tam yol olmalı".into());
    }
    let mut o = Ortam {
        prefix: env::var("PREFIX").map_err(|_| "PREFIX tanımlı değil; ae Termux içinde çalışır")?.into(),
        durum: x("XDG_STATE_HOME", ".local/state"),
        insa, onbellek, ayar_yolu, ayar, yoksay, renk,
        onaysiz: i.u("noconfirm") && !i.u("confirm"),
        yeniden: i.u("rebuild"),
        bagimli: i.u("asdeps"),
        temizle: false,
        yapim_sil: false,
    };
    o.temizle = o.acik("cleanafter");
    o.yapim_sil = o.acik("removemake");
    if i.u("save") {
        fs::create_dir_all(o.ayar_yolu.parent().unwrap())?;
        fs::write(&o.ayar_yolu, o.ayar.iter().map(|(k, v)| format!("{k}={v}\n")).collect::<String>())?;
        println!("Kaydedildi: {}", o.ayar_yolu.display());
    }
    Ok(o)
}

struct Sonuclar<'a> {
    puan: u8,
    ad: &'a str,
    ust: String,
    aciklama: &'a str,
}

fn ara<'a>(o: &Ortam, db: &'a Db, kendi: &'a BTreeMap<String, Tarif>, i: &Is, yalniz_kurulu: bool) -> Vec<Sonuclar<'a>> {
    let terim: Vec<String> = i.hedef.iter().map(|t| t.to_lowercase()).collect();
    let puan = |ad: &str, ac: &str| -> Option<u8> {
        let ac = ac.to_lowercase();
        if !terim.iter().all(|t| ad.contains(t.as_str()) || ac.contains(t.as_str())) {
            return None;
        }
        let ilk = terim.first().map_or("", String::as_str);
        Some(if ad == ilk { 0 } else if ad.starts_with(ilk) { 1 } else if ad.contains(ilk) { 2 } else { 3 })
    };
    let kurulu = |ad: &str, s: &str| match db.kurulu.get(ad) {
        Some(k) if yalniz_kurulu || k.surum == s => o.boya("1;36", " [kurulu]"),
        Some(k) => o.boya("1;36", &format!(" [kurulu: {}]", k.surum)),
        None => String::new(),
    };
    let bas = |d: &str, ad: &str, s: &str| format!("{}{} {}", o.boya("1;35", &format!("{d}/")), o.boya("1", ad), o.boya("1;32", s));
    let mut v = vec![];
    let kaynak = if yalniz_kurulu { &db.kurulu } else { &db.depo };
    if yalniz_kurulu || !i.v('a') {
        for p in kaynak.values() {
            if let Some(puan) = puan(&p.ad, &p.aciklama) {
                let d = if yalniz_kurulu { "yerel" } else { &p.depo };
                let b = format!(" ({} {})", boyut(p.al("Size").parse().unwrap_or(0) / 1024), boyut(p.kib()));
                let b = if yalniz_kurulu { String::new() } else { b };
                v.push(Sonuclar { puan, ad: &p.ad, ust: bas(d, &p.ad, &p.surum) + &b + &kurulu(&p.ad, &p.surum), aciklama: &p.aciklama });
            }
        }
    }
    if !yalniz_kurulu && !i.v('N') {
        for t in kendi.values() {
            if let Some(puan) = puan(&t.ad, &t.aciklama) {
                v.push(Sonuclar { puan, ad: &t.ad, ust: bas("aether", &t.ad, &t.surum) + &kurulu(&t.ad, &t.surum), aciklama: &t.aciklama });
            }
        }
    }
    v.sort_by(|a, b| (a.puan, a.ad).cmp(&(b.puan, b.ad)));
    v
}

fn yaz(o: &Ortam, no: Option<usize>, s: &Sonuclar) {
    let no = no.map_or(String::new(), |n| o.boya("35", &format!("{n} ")));
    println!("{no}{}{}{}", s.ust, if o.acik("tek_satir") { " · " } else { "\n    " }, s.aciklama);
}

fn menu(o: &Ortam, db: &Db, kendi: &BTreeMap<String, Tarif>, i: &Is) -> Sonuc<()> {
    let v = ara(o, db, kendi, i, false);
    if v.is_empty() {
        return Err("Eşleşen paket yok".into());
    }
    let mut sira: Vec<usize> = (0..v.len()).collect();
    if !o.acik("topdown") {
        sira.reverse();
    }
    for n in sira {
        yaz(o, Some(n + 1), &v[n]);
    }
    if o.onaysiz {
        return Ok(());
    }
    let s = sor("==> Kurulacaklar (örn: 1 2 3, 1-3, ^4)\n==> ", "")?;
    let (mut al, birak) = secim(&s, v.len())?;
    if al.is_empty() && !birak.is_empty() {
        al = (1..=v.len()).collect();
    }
    let hedef: Vec<String> = al
        .difference(&birak)
        .map(|n| &v[n - 1])
        // Numarası seçilen satır hangi depodansa oradan kurulur.
        .map(|s| if s.ust.contains("aether/") { format!("aether/{}", s.ad) } else { s.ad.to_string() })
        .collect();
    if hedef.is_empty() {
        println!("Yapılacak bir şey yok.");
        return Ok(());
    }
    kur(o, db, kendi, &hedef, i)
}

fn kur(o: &Ortam, db: &Db, kendi: &BTreeMap<String, Tarif>, hedef: &[String], i: &Is) -> Sonuc<()> {
    let (mut ana, mut biz): (Vec<String>, Vec<Tarif>) = (vec![], vec![]);
    for h in hedef {
        let (depo, ad) = h.split_once('/').map_or((None, h.as_str()), |(d, a)| (Some(d), a));
        let bizden = depo == Some("aether") || i.v('a');
        let anada = !bizden && match depo {
            Some(d) => db.depo.get(ad).is_some_and(|p| p.depo == d),
            None => Db::karsilar(&db.depo, ad),
        };
        let bizde = !i.v('N') && (bizden || depo.is_none());
        let s = if anada {
            db.depo.get(ad).map(|p| p.surum.clone())
        } else if let Some(t) = kendi.get(ad).filter(|_| bizde) {
            Some(t.surum.clone())
        } else {
            return Err(format!("Paket bulunamadı: {h}").into());
        };
        if i.u("needed") && s.is_some() && db.kurulu.get(ad).map(|k| &k.surum) == s.as_ref() {
            println!("{ad} güncel, atlanıyor");
            continue;
        }
        if anada {
            ana.push(ad.into());
        } else if !biz.iter().any(|t| t.ad == ad) {
            biz.push(kendi[ad].clone());
        }
    }
    if i.v('p') {
        if !ana.is_empty() {
            calistir(apt(o, "install").args(["--print-uris", "-qq", "--reinstall"]).args(&ana))?;
        }
        biz.iter().for_each(|t| println!("aether/{} {}", t.ad, t.kaynak));
        return Ok(());
    }
    if i.v('w') {
        if !biz.is_empty() {
            return Err("-Sw yalnız Termux depolarında çalışır; tarif için: ae -G PAKET".into());
        }
        return calistir(apt(o, "install").args(["--download-only", "--reinstall"]).args(&ana));
    }
    let sirali = tarif::sirala(&biz, kendi, db)?;
    if !ana.is_empty() {
        calistir(apt(o, "install").arg("--reinstall").args(&ana))?;
        neden(o, &ana, db, i)?;
    }
    if !sirali.is_empty() {
        println!(":: Aether paketleri: {}", sirali.iter().map(|t| format!("{} {}", t.ad, t.surum)).collect::<Vec<_>>().join(", "));
        tarif::kur(o, &sirali, &biz.iter().map(|t| t.ad.clone()).collect())?;
    }
    Ok(())
}

/// Kurulum nedeni: --asdeps yalnız yeni kurulanı bağımlılık sayar (pacman gibi).
fn neden(o: &Ortam, adlar: &[String], eski: &Db, i: &Is) -> Sonuc<()> {
    let simdi = Db::oku(&o.prefix)?;
    let v: Vec<_> = adlar
        .iter()
        .filter(|a| simdi.kurulu.contains_key(*a))
        .filter(|a| i.u("asexplicit") || !i.u("asdeps") || !eski.kurulu.contains_key(*a))
        .collect();
    if v.is_empty() {
        return Ok(());
    }
    let k = if i.u("asdeps") { "auto" } else { "manual" };
    calistir(Command::new("apt-mark").arg(k).args(v).stdout(Stdio::null()))
}

fn kendi_yukseltme(o: &Ortam, db: &Db, kendi: &BTreeMap<String, Tarif>) -> Vec<(Tarif, String, String)> {
    let mut v = vec![];
    for t in kendi.values() {
        let Some(k) = db.kurulu.get(&t.ad).filter(|k| !db.tutulan.contains(&k.ad)) else { continue };
        // Aynı ad Termux deposunda da varsa ve oradan kurulduysa karışma.
        if db.depo.contains_key(&t.ad) && !o.durum.join("onay").join(&t.ad).exists() {
            continue;
        }
        if surum_kiyas(&t.surum, &k.surum).is_gt() {
            v.push((t.clone(), k.surum.clone(), t.surum.clone()));
        } else if o.acik("devel") && tarif::devel_yeni(o, &t.ad) {
            v.push((t.clone(), k.surum.clone(), "yeni commit".into()));
        }
    }
    v
}

fn yukselt(o: &Ortam, db: &Db, kendi: &BTreeMap<String, Tarif>, i: &Is) -> Sonuc<()> {
    let ana: Vec<(&Pkg, &Pkg)> = if i.v('a') { vec![] } else { db.yukseltmeler() };
    let biz = if i.v('N') { vec![] } else { kendi_yukseltme(o, db, kendi) };
    let mut satir: Vec<(String, String, String, String)> = vec![];
    satir.extend(ana.iter().map(|(k, d)| (d.depo.clone(), k.ad.clone(), k.surum.clone(), d.surum.clone())));
    satir.extend(biz.iter().map(|(t, e, y)| ("aether".into(), t.ad.clone(), e.clone(), y.clone())));
    let mut haric: BTreeSet<String> = BTreeSet::new();
    satir.retain(|s| {
        let yok = o.yoksay.contains(&s.1);
        if yok {
            println!("uyarı: {} yoksayılıyor ({} => {})", s.1, s.2, s.3);
            haric.insert(s.1.clone());
        }
        !yok
    });
    if satir.is_empty() {
        println!("Yükseltilecek paket yok.");
        return Ok(());
    }
    let en = satir.iter().map(|s| s.0.len() + s.1.len()).max().unwrap_or(0) + 1;
    println!(":: Yükseltilecek {} paket", satir.len());
    for (n, s) in satir.iter().enumerate().rev() {
        let ad = format!("{}/{}", s.0, s.1);
        println!("{} {ad:en$}  {} -> {}", o.boya("35", &format!("{:>3}", n + 1)), o.boya("31", &s.2), o.boya("32", &s.3));
    }
    if !o.onaysiz {
        let g = sor("==> Hariç tutulacaklar (örn: 1 2 3, 1-3, ^4 yalnız 4)\n==> ", "")?;
        let (cikar, yalniz) = secim(&g, satir.len())?;
        for (n, s) in satir.iter().enumerate() {
            if cikar.contains(&(n + 1)) || (!yalniz.is_empty() && !yalniz.contains(&(n + 1))) {
                haric.insert(s.1.clone());
            }
        }
    }
    if ana.iter().any(|(k, _)| !haric.contains(&k.ad)) {
        let mut c = apt(o, "full-upgrade");
        // Hariç tutulanlar yalnız bu çalıştırmada geçici pin ile sabitlenir.
        let pin = o.onbellek.join(format!("pin-{}", std::process::id()));
        if !haric.is_empty() {
            let eski = fs::read_to_string(o.prefix.join("etc/apt/preferences")).unwrap_or_default();
            let ad = haric.iter().cloned().collect::<Vec<_>>().join(" ");
            fs::create_dir_all(&o.onbellek)?;
            fs::write(&pin, format!("Package: {ad}\nPin: release *\nPin-Priority: -1\n\n{eski}"))?;
            c.arg("-o").arg(format!("Dir::Etc::Preferences={}", pin.display()));
        }
        let r = calistir(&mut c);
        let _ = fs::remove_file(&pin);
        r?;
    }
    let secili: Vec<Tarif> = biz.into_iter().map(|b| b.0).filter(|t| !haric.contains(&t.ad)).collect();
    if !secili.is_empty() {
        let db = Db::oku(&o.prefix)?;
        let sirali = tarif::sirala(&secili, kendi, &db)?;
        tarif::kur(o, &sirali, &BTreeSet::new())?;
    }
    Ok(())
}

fn bilgi(o: &Ortam, db: &Db, p: &Pkg, kurulu: bool) {
    let y = |k: &str, v: &str| {
        if !v.is_empty() {
            println!("{}: {}", o.boya("1", &format!("{k}{}", " ".repeat(18 - k.chars().count()))), v.replace('\n', "\n                    "))
        }
    };
    y("Depo", &p.depo);
    y("Ad", &p.ad);
    y("Sürüm", &p.surum);
    y("Açıklama", p.al("Description"));
    y("Mimari", p.al("Architecture"));
    y("Adres", p.al("Homepage"));
    y("Bağımlılıklar", p.al("Depends"));
    y("Önerilenler", &[p.al("Recommends"), p.al("Suggests")].iter().filter(|s| !s.is_empty()).copied().collect::<Vec<_>>().join(", "));
    y("Sağladıkları", p.al("Provides"));
    y("Çakıştıkları", p.al("Conflicts"));
    y("Bakımcı", p.al("Maintainer"));
    if kurulu {
        y("Gerektirenler", &db.isteyenler(&p.ad).join(" "));
        y("Kurulum nedeni", if db.oto.contains(&p.ad) { "Başka bir paketin bağımlılığı" } else { "Açıkça kuruldu" });
    } else {
        y("İndirme boyutu", &boyut(p.al("Size").parse().unwrap_or(0) / 1024));
        y("SHA-256", p.al("SHA256"));
    }
    y("Kurulu boyut", &boyut(p.kib()));
    println!();
}

fn tarif_bilgi(o: &Ortam, db: &Db, t: &Tarif) {
    let gr = |g: &[Vec<String>]| g.iter().map(|g| g.join(" | ")).collect::<Vec<_>>().join(", ");
    let alan = [
        ("Version", t.surum.clone()), ("Description", t.aciklama.clone()), ("Architecture", t.mimari.clone()),
        ("Homepage", t.url.clone()), ("Depends", gr(&t.gerek)),
    ];
    let p = Pkg {
        ad: t.ad.clone(), surum: t.surum.clone(), depo: "aether".into(),
        alan: alan.into_iter().map(|(k, v)| (k.to_string(), v)).collect(), ..Default::default()
    };
    for (k, v) in [("Lisans", &t.lisans), ("Kaynaklar", &t.kaynak), ("Derleme için", &gr(&t.yapim))] {
        if !v.is_empty() {
            println!("{}: {v}", o.boya("1", &format!("{k:18}")));
        }
    }
    bilgi(o, db, &p, db.kurulu.contains_key(&t.ad));
}

fn sorgu(o: &Ortam, db: &Db, kendi: &BTreeMap<String, Tarif>, i: &Is) -> Sonuc<bool> {
    let q = i.v('q');
    let mut tamam = true;
    if i.v('p') {
        for h in &i.hedef {
            let k = if i.v('l') { "-c" } else { "-I" };
            calistir(Command::new("dpkg-deb").arg(k).arg(h))?;
        }
        return Ok(true);
    }
    if i.v('s') {
        let v = ara(o, db, kendi, i, true);
        v.iter().for_each(|s| if q { println!("{}", s.ad) } else { yaz(o, None, s) });
        return Ok(!v.is_empty());
    }
    if i.v('o') {
        for h in &i.hedef {
            let mut yol = PathBuf::from(h);
            if !h.contains('/') && !yol.exists() {
                yol = o.prefix.join("bin").join(h);
            }
            if yol.symlink_metadata().is_err() {
                eprintln!("hata: dosya yok: {h}");
                tamam = false;
                continue;
            }
            // Üst dizini çöz, son bağlantıyı koru: dpkg bağlantının kendisini tanır.
            let ust = yol.parent().filter(|p| !p.as_os_str().is_empty()).unwrap_or(Path::new("."));
            let tam = match yol.file_name() {
                Some(a) => ust.canonicalize()?.join(a),
                None => yol.canonicalize()?,
            };
            let c = Command::new("dpkg-query").env("LC_ALL", "C").arg("-S").arg(&tam).stderr(Stdio::null()).output()?;
            let s = String::from_utf8_lossy(&c.stdout).into_owned();
            let sahip = s.lines().filter(|l| !l.starts_with("diversion")).find_map(|l| l.split_once(": ")).map(|x| x.0);
            match sahip {
                Some(p) if q => println!("{p}"),
                Some(p) => println!("{} dosyasının sahibi: {p} {}", tam.display(), db.kurulu.get(p).map_or("", |k| &k.surum)),
                None => {
                    eprintln!("hata: hiçbir paket {} dosyasının sahibi değil", tam.display());
                    tamam = false
                }
            }
        }
        return Ok(tamam);
    }
    for h in &i.hedef {
        if !db.kurulu.contains_key(h) {
            eprintln!("hata: {h} kurulu değil");
            tamam = false;
        }
    }
    let kendi_yeni: BTreeMap<String, String> =
        if i.v('u') { kendi_yukseltme(o, db, kendi).into_iter().map(|(t, _, y)| (t.ad, y)).collect() } else { BTreeMap::new() };
    let ana_yeni: BTreeMap<&str, &str> =
        if i.v('u') { db.yukseltmeler().into_iter().map(|(k, d)| (k.ad.as_str(), d.surum.as_str())).collect() } else { BTreeMap::new() };
    let yetim = if i.v('t') { db.gerekmeyen() } else { BTreeSet::new() };
    let mut bulundu = false;
    for p in db.kurulu.values() {
        let oto = db.oto.contains(&p.ad);
        let yeni = kendi_yeni.get(&p.ad).map(String::as_str).or(ana_yeni.get(p.ad.as_str()).copied());
        if (!i.hedef.is_empty() && !i.hedef.contains(&p.ad))
            || (i.v('e') && oto)
            || (i.v('d') && !oto)
            || (i.v('m') && db.depo.contains_key(&p.ad))
            || (i.v('n') && !db.depo.contains_key(&p.ad))
            || (i.v('t') && !yetim.contains(&p.ad))
            || (i.v('u') && yeni.is_none())
        {
            continue;
        }
        bulundu = true;
        if i.v('i') {
            bilgi(o, db, p, true);
        } else if i.v('l') {
            let c = Command::new("dpkg-query").arg("-L").arg(&p.ad).output()?;
            String::from_utf8_lossy(&c.stdout).lines().filter(|l| *l != "/.").for_each(|l| if q { println!("{l}") } else { println!("{} {l}", p.ad) });
        } else if i.v('k') {
            let c = Command::new("dpkg").arg("--verify").arg(&p.ad).output()?;
            if c.stdout.is_empty() && c.status.success() {
                if !q { println!("{}: sorun yok", p.ad) }
            } else {
                print!("{}:\n{}", p.ad, String::from_utf8_lossy(&c.stdout));
                tamam = false;
            }
        } else if q {
            println!("{}", p.ad);
        } else {
            let y = yeni.map_or(String::new(), |y| format!(" -> {}", o.boya("1;32", y)));
            println!("{} {}{y}", o.boya("1", &p.ad), o.boya("1;32", &p.surum));
        }
    }
    Ok(tamam && bulundu)
}

fn kaldir(o: &Ortam, db: &Db, i: &Is) -> Sonuc<()> {
    let mut hedef: BTreeSet<String> = i.hedef.iter().cloned().collect();
    if hedef.is_empty() {
        return Err("Kaldırılacak paket yazılmadı".into());
    }
    if let Some(h) = hedef.iter().find(|h| !db.kurulu.contains_key(*h)) {
        return Err(format!("{h} kurulu değil").into());
    }
    if i.v('d') {
        if !o.onaysiz && sor("Bağımlılıklar denetlenmeden kaldırılacak. Sürsün mü? [e/H]: ", "h")? != "e" {
            return Err("Vazgeçildi".into());
        }
        return calistir(Command::new("dpkg").args(["--force-depends", if i.v('n') { "--purge" } else { "--remove" }]).args(&hedef));
    }
    if i.v('u') {
        loop {
            let g: BTreeSet<_> = hedef.iter().filter(|h| {
                db.bozulan(&hedef).iter().any(|p| db.isteyenler(h).contains(&p.ad))
            }).cloned().collect();
            if g.is_empty() {
                break;
            }
            g.iter().for_each(|h| println!("{h} gerekli, atlanıyor"));
            hedef.retain(|h| !g.contains(h));
        }
        if hedef.is_empty() {
            return Ok(());
        }
    }
    let bozulan = db.bozulan(&hedef);
    if !i.v('c') && !bozulan.is_empty() {
        for p in &bozulan {
            eprintln!(":: {} kaldırılırsa {} bozulur", hedef.iter().cloned().collect::<Vec<_>>().join(", "), p.ad);
        }
        return Err("Bağımlılıklar karşılanmıyor; onları da kaldırmak için -Rc".into());
    }
    if i.v('c') {
        loop {
            let ek: Vec<_> = db.bozulan(&hedef).iter().map(|p| p.ad.clone()).collect();
            if ek.is_empty() {
                break;
            }
            hedef.extend(ek);
        }
    }
    if i.v('s') {
        hedef = db.ozyineli(&hedef);
    }
    calistir(apt(o, if i.v('n') { "purge" } else { "remove" }).args(&hedef))
}

fn sync(o: &Ortam, mut db: Db, mut kendi: BTreeMap<String, Tarif>, i: &Is) -> Sonuc<bool> {
    if i.v('c') {
        calistir(&mut apt(o, if i.say('c') > 1 { "clean" } else { "autoclean" }))?;
        if o.insa.is_dir() {
            for e in fs::read_dir(&o.insa)?.flatten() {
                let ad = e.file_name().to_string_lossy().into_owned();
                // Yalnız ae'nin oluşturduğu iş klasörleri silinir.
                if tarif::gecerli_ad(&ad) && e.path().join("tarif").is_dir() && (i.say('c') > 1 || !db.kurulu.contains_key(&ad)) {
                    println!("siliniyor: {}", e.path().display());
                    fs::remove_dir_all(e.path())?;
                }
            }
        }
        return Ok(true);
    }
    if i.v('y') {
        println!(":: Paket listeleri yenileniyor...");
        if !i.v('a') {
            if o.prefix.join("bin/pkg").exists() {
                // pkg, Termux'un ayna seçimini de yapar.
                calistir(Command::new("pkg").arg("update"))?;
            } else {
                calistir(Command::new("apt-get").arg("update"))?;
            }
        }
        if !i.v('N') {
            // Bizim depoya ulaşılamaması sistem yükseltmesini engellememeli.
            if let Err(e) = tarif::yenile(o) {
                eprintln!("uyarı: Aether deposu yenilenemedi, eldeki liste kullanılıyor: {e}");
            }
        }
        db = Db::oku(&o.prefix)?;
        kendi = tarif::oku(&o.depo());
    }
    if db.depo.is_empty() {
        eprintln!("uyarı: paket listesi yok; önce: ae -Sy");
    }
    if i.v('s') {
        let mut v = ara(o, &db, &kendi, i, false);
        if !o.acik("topdown") && io::stdout().is_terminal() {
            v.reverse();
        }
        v.iter().for_each(|s| if i.v('q') { println!("{}", s.ad) } else { yaz(o, None, s) });
        return Ok(!v.is_empty());
    }
    if i.v('i') {
        let mut tamam = true;
        for h in &i.hedef {
            let (d, ad) = h.split_once('/').unwrap_or(("", h));
            match (db.depo.get(ad), kendi.get(ad)) {
                (Some(p), _) if d != "aether" && !i.v('a') => bilgi(o, &db, p, false),
                (_, Some(t)) if !i.v('N') => tarif_bilgi(o, &db, t),
                _ => {
                    eprintln!("hata: paket bulunamadı: {h}");
                    tamam = false
                }
            }
        }
        return Ok(tamam);
    }
    if i.v('l') {
        let uygun = |d: &str| i.hedef.is_empty() || i.hedef.iter().any(|h| h == d);
        let hepsi = db.depo.values().map(|p| (p.depo.as_str(), &p.ad, &p.surum)).chain(kendi.values().map(|t| ("aether", &t.ad, &t.surum)));
        for (d, ad, s) in hepsi.filter(|x| uygun(x.0)) {
            if i.v('q') { println!("{ad}") } else { println!("{d} {ad} {s}{}", if db.kurulu.contains_key(ad) { " [kurulu]" } else { "" }) }
        }
        return Ok(true);
    }
    if i.v('u') {
        if i.v('p') || i.v('w') {
            calistir(apt(o, "full-upgrade").arg(if i.v('p') { "--print-uris" } else { "--download-only" }))?;
        } else {
            yukselt(o, &db, &kendi, i)?;
            db = Db::oku(&o.prefix)?;
        }
    }
    if !i.hedef.is_empty() {
        kur(o, &db, &kendi, &i.hedef, i)?;
    } else if !i.v('y') && !i.v('u') {
        return Err("Hedef yazılmadı".into());
    }
    Ok(true)
}

fn deptest(db: &Db, i: &Is) -> bool {
    let mut tamam = true;
    for h in &i.hedef {
        let b = h.find(['<', '>', '=']).unwrap_or(h.len());
        let (ad, kalan) = h.split_at(b);
        let s = kalan.trim_start_matches(['<', '>', '=']);
        let op = &kalan[..kalan.len() - s.len()];
        let var = match db.kurulu.get(ad) {
            None => op.is_empty() && Db::karsilar(&db.kurulu, ad),
            Some(p) => {
                let k = surum_kiyas(&p.surum, s);
                match op {
                    "" => true,
                    ">=" => k.is_ge(),
                    "<=" => k.is_le(),
                    ">" => k.is_gt(),
                    "<" => k.is_lt(),
                    "=" => k.is_eq() || p.surum.rsplit_once('-').is_some_and(|x| x.0 == s),
                    _ => false,
                }
            }
        };
        if !var {
            println!("{h}");
            tamam = false;
        }
    }
    tamam
}

fn getir(kendi: &BTreeMap<String, Tarif>, db: &Db, i: &Is) -> Sonuc<()> {
    for h in &i.hedef {
        let ad = h.rsplit('/').next().unwrap();
        if !tarif::gecerli_ad(ad) {
            return Err(format!("Geçersiz ad: {h}").into());
        }
        let hedef = Path::new(ad);
        if !i.v('p') && hedef.exists() {
            return Err(format!("{ad} zaten var; üzerine yazılmadı").into());
        }
        if let Some(t) = kendi.get(ad).filter(|_| h.starts_with("aether/") || !db.depo.contains_key(ad)) {
            if i.v('p') {
                print!("{}", fs::read_to_string(t.dizin.join("PKGBUILD"))?);
            } else {
                calistir(Command::new("cp").arg("-R").arg(&t.dizin).arg(hedef))?;
                println!("{ad}/ hazır");
            }
        } else if let Some(p) = db.depo.get(ad) {
            let kok = match p.depo.as_str() {
                "termux-x11" => "x11-packages",
                "termux-root" => "root-packages",
                _ => "packages",
            };
            let url = format!("https://raw.githubusercontent.com/termux/termux-packages/master/{kok}/{ad}/build.sh");
            let c = Command::new("curl").args(["-fsSL", "--", &url]).output()?;
            if !c.status.success() {
                return Err(format!("{ad} tarifi alınamadı; alt paket olabilir: {url}").into());
            }
            if i.v('p') {
                io::stdout().write_all(&c.stdout)?;
            } else {
                fs::create_dir(hedef)?;
                fs::write(hedef.join("build.sh"), c.stdout)?;
                println!("{ad}/build.sh hazır (Termux'un tarifi)");
            }
        } else {
            return Err(format!("Paket bulunamadı: {h}").into());
        }
    }
    Ok(())
}

fn dosyadan(o: &Ortam, db: &Db, i: &Is) -> Sonuc<()> {
    let mut v = vec![];
    for h in &i.hedef {
        if h.starts_with("https://") {
            let d = o.onbellek.join("indir");
            fs::create_dir_all(&d)?;
            let ad = h.split(['?', '#']).next().unwrap().rsplit('/').next().unwrap();
            if !ad.ends_with(".deb") || ad.starts_with('.') {
                return Err(format!("Adres .deb ile bitmeli: {h}").into());
            }
            let f = d.join(ad);
            calistir(Command::new("curl").args(["-fL", "--proto", "=https", "-#", "-o"]).arg(&f).args(["--", h]))?;
            v.push(f);
        } else if h.contains("://") {
            return Err("Yalnız https adresleri kabul edilir".into());
        } else {
            v.push(Path::new(h).canonicalize().map_err(|e| format!("{h}: {e}"))?);
        }
    }
    if v.is_empty() {
        return Err("Dosya yazılmadı".into());
    }
    let mut adlar = vec![];
    for f in &v {
        let c = Command::new("dpkg-deb").arg("-f").arg(f).arg("Package").output()?;
        if !c.status.success() {
            return Err(format!("Geçerli bir .deb değil: {}", f.display()).into());
        }
        adlar.push(String::from_utf8(c.stdout)?.trim().to_string());
    }
    if i.v('w') {
        return Ok(());
    }
    deb_kur(o, &v)?;
    neden(o, &adlar, db, i)
}

fn istatistik(db: &Db) {
    let yabanci = db.kurulu.keys().filter(|a| !db.depo.contains_key(*a)).count();
    println!("Kurulu paket        : {}", db.kurulu.len());
    println!("Açıkça kurulan      : {}", db.kurulu.keys().filter(|a| !db.oto.contains(*a)).count());
    println!("Depo dışı           : {yabanci}");
    println!("Yetim               : {}", db.yetimler().len());
    println!("Toplam kurulu boyut : {}", boyut(db.kurulu.values().map(Pkg::kib).sum()));
    println!("En büyük 10 paket:");
    let mut v: Vec<_> = db.kurulu.values().collect();
    v.sort_by_key(|p| std::cmp::Reverse(p.kib()));
    v.iter().take(10).for_each(|p| println!("  {:>10}  {}", boyut(p.kib()), p.ad));
}

const YARDIM: &str = "\
ae · Termux için yay benzeri paket yardımcısı

  ae                    listeleri yenile, her şeyi yükselt (-Syu)
  ae METİN              ara, numarayla seç, kur
  ae -S PAKET           kur            (aether/PAKET: bizim depodan)
     -Ss ara  -Si bilgi  -Sl liste  -Sw yalnız indir  -Sp adresleri yaz
     -Sy yenile  -Su yükselt  -Sc / -Scc önbelleği temizle
     -a yalnız Aether   -N yalnız Termux depoları
  ae -R PAKET           kaldır
     -Rs gereksiz bağımlılıklarla  -Rn ayarlarla  -Rc isteyenlerle
     -Ru gerekliyse atla  -Rdd bağımlılığa bakmadan
  ae -Q                 kurulu paketler
     -Qs ara  -Qi bilgi  -Ql dosyalar  -Qo DOSYA sahibi  -Qk denetle
     -Qe açıkça kurulan  -Qd bağımlılık  -Qdt yetim  -Qm depo dışı
     -Qn depodan  -Qu yükseltilebilir  -Qp DOSYA.deb  -q yalnız adlar
  ae -U DOSYA|https://  .deb kur
  ae -F DOSYA           dosyayı hangi paket verir (apt-file; -Fy, -Fl)
  ae -D --asdeps|--asexplicit PAKET   kurulum nedenini değiştir; -Dk denetle
  ae -T 'PAKET>=1.0'    bağımlılık karşılanıyor mu
  ae -G PAKET           tarifi buraya kopyala; -Gp ekrana yaz
  ae -B KLASÖR          yerel PKGBUILD'i derle ve kur
  ae -Yc                yetimleri kaldır
  ae -Ps istatistik  -Pu yükseltmeler  -Pg ayarlar  -Pc tamamlama listesi
  ae --index [KLASÖR]   depo bakımı: liste.txt üret

Seçenekler: --noconfirm --needed --asdeps --asexplicit --ignore A,B --devel
  --rebuild --removemake --cleanafter --topdown --bottomup --singlelineresults
  --builddir YOL --editor KOMUT --color always|never|auto
Kalıcı yapmak için --save ekle. Kendi depomuz: ae --depo ADRES --save";

fn ana() -> Sonuc<bool> {
    let (i, deger) = coz(env::args().skip(1).collect())?;
    match i.op {
        'h' => {
            println!("{YARDIM}");
            return Ok(true);
        }
        'V' => {
            println!("ae {}", env!("CARGO_PKG_VERSION"));
            return Ok(true);
        }
        _ => {}
    }
    let o = ortam(&i, deger)?;
    if i.u("index") {
        let d = i.hedef.first().map_or(".", String::as_str);
        return tarif::liste_uret(&Path::new(d).canonicalize()?).map(|_| true);
    }
    let db = Db::oku(&o.prefix)?;
    let kendi = tarif::oku(&o.depo());
    match i.op {
        'S' => return sync(&o, db, kendi, &i),
        'Q' => return sorgu(&o, &db, &kendi, &i),
        'R' => kaldir(&o, &db, &i)?,
        'U' => dosyadan(&o, &db, &i)?,
        'T' => {
            if !deptest(&db, &i) {
                exit(127)
            }
        }
        'G' => getir(&kendi, &db, &i)?,
        'D' if i.v('k') => {
            calistir(Command::new("apt-get").arg("check"))?;
            calistir(Command::new("dpkg").arg("--audit"))?;
        }
        'D' => {
            let k = match (i.u("asdeps"), i.u("asexplicit")) {
                (true, false) => "auto",
                (false, true) => "manual",
                _ => return Err("--asdeps ya da --asexplicit seç".into()),
            };
            if let Some(h) = i.hedef.iter().find(|h| !db.kurulu.contains_key(*h)) {
                return Err(format!("{h} kurulu değil").into());
            }
            calistir(Command::new("apt-mark").arg(k).args(&i.hedef))?;
        }
        'F' => {
            if !o.prefix.join("bin/apt-file").exists() {
                return Err("Dosya araması için apt-file gerekli: ae -S apt-file && ae -Fy".into());
            }
            if i.v('y') {
                calistir(Command::new("apt-file").arg("update"))?;
            }
            for h in &i.hedef {
                let mut c = Command::new("apt-file");
                c.arg(if i.v('l') { "list" } else { "search" });
                if i.v('q') {
                    c.arg("-l");
                }
                if i.v('l') || !h.contains('/') {
                    // Yalnız dosya adı: yolun son parçasıyla tam eşleşme.
                    c.arg("-x").arg(if i.v('l') { format!("^{}$", kacir(h)) } else { format!("/{}$", kacir(h)) });
                } else {
                    c.arg("-F").arg(h);
                }
                calistir(&mut c)?;
            }
        }
        'B' => {
            let d = Path::new(i.hedef.first().map_or(".", String::as_str)).canonicalize()?;
            let t = tarif::bilgi(&d)?;
            let sirali = tarif::sirala(std::slice::from_ref(&t), &kendi, &db)?;
            tarif::kur(&o, &sirali, &BTreeSet::from([t.ad]))?;
        }
        'P' if i.v('u') => {
            let i = Is { op: 'Q', harf: vec!['u'], uzun: BTreeSet::new(), hedef: vec![] };
            sorgu(&o, &db, &kendi, &i)?;
        }
        'P' if i.v('g') => {
            println!("# {}", o.ayar_yolu.display());
            o.ayar.iter().for_each(|(k, v)| println!("{k}={v}"));
        }
        'P' if i.v('c') => db.depo.keys().chain(kendi.keys()).for_each(|a| println!("{a}")),
        'P' => istatistik(&db),
        'Y' if i.v('c') => {
            let y = db.yetimler();
            if y.is_empty() {
                println!("Yetim paket yok.");
            } else {
                calistir(apt(&o, "remove").args(db.ozyineli(&y)))?;
            }
        }
        'Y' if !i.hedef.is_empty() => menu(&o, &db, &kendi, &i)?,
        'Y' if i.u("save") => {}
        _ => return Err("Eksik komut; ae -h".into()),
    }
    Ok(true)
}

fn kacir(s: &str) -> String {
    s.chars().flat_map(|c| if c.is_alphanumeric() || c == '_' { vec![c] } else { vec!['\\', c] }).collect()
}

fn main() {
    // "ae -Ss x | head" sessizce bitsin.
    extern "C" {
        fn signal(s: i32, h: usize) -> usize;
    }
    unsafe { signal(13, 0) };
    match ana() {
        Ok(true) => {}
        Ok(false) => exit(1),
        Err(e) => {
            eprintln!("hata: {e}");
            exit(1)
        }
    }
}

#[cfg(test)]
mod test {
    use super::*;
    #[test]
    fn secimler() {
        let (a, b) = secim("1 3-5, ^2", 5).unwrap();
        assert_eq!(a.into_iter().collect::<Vec<_>>(), [1, 3, 4, 5]);
        assert!(b.contains(&2));
        for k in ["0", "6", "3-2", "x", "1-9"] {
            assert!(secim(k, 5).is_err(), "{k}");
        }
    }
    #[test]
    fn argumanlar() {
        let c = |s: &str| coz(s.split_whitespace().map(Into::into).collect()).map(|x| x.0);
        let i = c("").unwrap();
        assert!(i.op == 'S' && i.v('y') && i.v('u'));
        let i = c("-Rns foo").unwrap();
        assert!(i.op == 'R' && i.v('n') && i.v('s') && i.hedef == ["foo"]);
        assert!(c("neovim").unwrap().op == 'Y');
        assert!(c("--sync --refresh --sysupgrade --noconfirm").unwrap().u("noconfirm"));
        assert!(c("-Sz").is_err() && c("-SQ").is_err() && c("--yok").is_err());
    }
}
