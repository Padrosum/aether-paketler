//! Kendi paket depomuz: git deposu + liste.txt, PKGBUILD'den .deb üretimi.
use crate::{apt, calistir, db::{gruplar, Db}, sor, Ortam, Sonuc};
use std::{
    collections::{BTreeMap, BTreeSet},
    fs,
    path::{Path, PathBuf},
    process::{Command, Stdio},
};

const INSA: &str = include_str!("insa.sh");

#[derive(Clone, Default)]
pub struct Tarif {
    pub ad: String,
    pub surum: String,
    pub mimari: String,
    pub gerek: Vec<Vec<String>>,
    pub yapim: Vec<Vec<String>>,
    pub kaynak: String,
    pub lisans: String,
    pub url: String,
    pub aciklama: String,
    pub dizin: PathBuf,
}

pub fn gecerli_ad(s: &str) -> bool {
    s.len() > 1
        && s.as_bytes()[0].is_ascii_alphanumeric()
        && s.bytes().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || b"+.-".contains(&c))
}

fn satir(l: &str, dizin: PathBuf) -> Option<Tarif> {
    let v: Vec<&str> = l.split('\t').collect();
    if v.len() != 10 || v[0] != "P" || !gecerli_ad(v[1]) {
        return None;
    }
    let s = |i: usize| v[i].to_string();
    Some(Tarif {
        ad: s(1), surum: s(2), mimari: s(3), gerek: gruplar(v[4]), yapim: gruplar(v[5]),
        kaynak: s(6), lisans: s(7), url: s(8), aciklama: s(9), dizin,
    })
}

pub fn oku(depo: &Path) -> BTreeMap<String, Tarif> {
    fs::read_to_string(depo.join("liste.txt"))
        .unwrap_or_default()
        .lines()
        .filter_map(|l| satir(l, PathBuf::new()))
        .map(|mut t| {
            t.dizin = depo.join(&t.ad);
            (t.ad.clone(), t)
        })
        .collect()
}

fn betik(args: &[&Path], kip: &str) -> Command {
    let mut c = Command::new("bash");
    c.args(["-c", INSA, "insa", kip]).args(args);
    c
}

/// Tarifi çalıştırıp bilgisini alır; yalnız güvenilen/incelenen dizinlerde kullanılır.
pub fn bilgi(dizin: &Path) -> Sonuc<Tarif> {
    let o = betik(&[dizin], "bilgi").stderr(Stdio::inherit()).output()?;
    let s = String::from_utf8(o.stdout)?;
    let t = s.lines().last().and_then(|l| satir(l, dizin.into()));
    match t {
        Some(t) if o.status.success() => Ok(t),
        _ => Err(format!("Tarif okunamadı: {}", dizin.display()).into()),
    }
}

pub fn liste_uret(depo: &Path) -> Sonuc<()> {
    let mut s = String::new();
    let mut dizinler: Vec<_> = fs::read_dir(depo)?.flatten().map(|e| e.path()).collect();
    dizinler.sort();
    for d in dizinler.iter().filter(|d| d.join("PKGBUILD").is_file()) {
        let o = betik(&[d], "bilgi").stderr(Stdio::inherit()).output()?;
        let l = String::from_utf8(o.stdout)?;
        let t = satir(l.trim_end_matches('\n'), d.clone());
        let ad = d.file_name().unwrap_or_default().to_string_lossy();
        if !o.status.success() || t.is_none_or(|t| t.ad != ad) {
            return Err(format!("{ad}: tarif geçersiz ya da pkgname klasör adından farklı").into());
        }
        s += &l;
    }
    fs::write(depo.join("liste.txt"), &s)?;
    println!("liste.txt: {} paket", s.lines().count());
    Ok(())
}

pub fn yenile(o: &Ortam) -> Sonuc<()> {
    let Some(adres) = o.ayar.get("depo") else { return Ok(()) };
    println!(":: Aether deposu yenileniyor...");
    let d = o.depo();
    if d.join(".git").is_dir() {
        calistir(Command::new("git").arg("-C").arg(&d).args(["remote", "set-url", "origin", adres]))?;
        calistir(Command::new("git").arg("-C").arg(&d).args(["fetch", "-q", "--depth=1", "origin", "HEAD"]))?;
        // Bu klasör yalnız ae'nin kopyasıdır; kullanıcı düzenlemesi tutulmaz.
        calistir(Command::new("git").arg("-C").arg(&d).args(["reset", "-q", "--hard", "FETCH_HEAD"]))
    } else {
        fs::create_dir_all(d.parent().unwrap())?;
        calistir(Command::new("git").args(["clone", "-q", "--depth=1", "--", adres]).arg(&d))
    }
}

fn devel_dosya(o: &Ortam, ad: &str) -> PathBuf {
    o.durum.join("devel").join(ad)
}

/// git kaynaklarının uzaktaki ucu, son derlenenden farklı mı?
pub fn devel_yeni(o: &Ortam, ad: &str) -> bool {
    let s = fs::read_to_string(devel_dosya(o, ad)).unwrap_or_default();
    s.lines().any(|l| {
        let v: Vec<&str> = l.split('\t').collect();
        let [url, reff, eski] = v[..] else { return false };
        let c = Command::new("git").env("GIT_TERMINAL_PROMPT", "0").args(["ls-remote", "--", url, reff]).output();
        let c = c.map(|c| String::from_utf8_lossy(&c.stdout).into_owned()).unwrap_or_default();
        match c.split_whitespace().next() {
            Some(uc) => uc != eski,
            None => {
                eprintln!("uyarı: {ad}: {url} denetlenemedi");
                false
            }
        }
    })
}

/// Bağımlılıkları önce gelecek biçimde sıralar.
pub fn sirala(hedef: &[Tarif], kendi: &BTreeMap<String, Tarif>, db: &Db) -> Sonuc<Vec<Tarif>> {
    fn gez(
        t: &Tarif, kendi: &BTreeMap<String, Tarif>, db: &Db, yol: &mut Vec<String>, son: &mut Vec<Tarif>,
        hedef: &[Tarif],
    ) -> Sonuc<()> {
        if son.iter().any(|x| x.ad == t.ad) {
            return Ok(());
        }
        if yol.contains(&t.ad) {
            return Err(format!("Döngüsel bağımlılık: {} -> {}", yol.join(" -> "), t.ad).into());
        }
        yol.push(t.ad.clone());
        for g in t.gerek.iter().chain(&t.yapim) {
            // Aynı işlemde yükseltilecek bağımlılık önce derlenir.
            if let Some(h) = hedef.iter().find(|h| g.contains(&h.ad)) {
                gez(h, kendi, db, yol, son, hedef)?;
                continue;
            }
            if g.iter().any(|a| Db::karsilar(&db.kurulu, a) || Db::karsilar(&db.depo, a)) {
                continue;
            }
            match g.iter().find_map(|a| kendi.get(a)) {
                Some(b) => gez(b, kendi, db, yol, son, hedef)?,
                None => return Err(format!("{} için gerekli paket bulunamadı: {}", t.ad, g.join(" | ")).into()),
            }
        }
        yol.pop();
        son.push(t.clone());
        Ok(())
    }
    let mut son = vec![];
    for t in hedef {
        gez(t, kendi, db, &mut vec![], &mut son, hedef)?;
    }
    Ok(son)
}

fn kopyala(a: &Path, b: &Path) -> Sonuc<()> {
    if b.exists() {
        fs::remove_dir_all(b)?;
    }
    fs::create_dir_all(b.parent().unwrap())?;
    calistir(Command::new("cp").arg("-R").arg(a).arg(b))
}

fn ayni(a: &Path, b: &Path) -> bool {
    Command::new("diff").arg("-rq").arg(a).arg(b).stdout(Stdio::null()).stderr(Stdio::null())
        .status().is_ok_and(|s| s.success())
}

/// Yeni ya da değişen tarifi gösterir, onay ister.
fn incele(o: &Ortam, t: &Tarif, is: &Path) -> Sonuc<()> {
    let onay = o.durum.join("onay").join(&t.ad);
    // Depo dışındaki tarif (-B) kullanıcının kendi dosyasıdır.
    if o.onaysiz || !t.dizin.starts_with(o.depo()) || ayni(&onay, &t.dizin) {
        return Ok(());
    }
    loop {
        println!("\n:: {} {} · {}", t.ad, t.surum, if onay.exists() { "tarif değişti" } else { "yeni tarif" });
        let bos = Path::new("/dev/null");
        if onay.exists() {
            Command::new("git").args(["--no-pager", "diff", "--no-index", "--"]).arg(&onay).arg(is).status()?;
        } else {
            let mut d: Vec<_> = fs::read_dir(is)?.flatten().map(|e| e.path()).collect();
            d.sort();
            for f in d {
                if f.is_dir() {
                    println!("--- {}/ (klasör)", f.display());
                    continue;
                }
                Command::new("git").args(["--no-pager", "diff", "--no-index", "--"]).arg(bos).arg(&f).status()?;
            }
        }
        println!("Tarif senin yetkilerinle çalışır.");
        match sor("Derlensin mi? [E]vet / [h]ayır / [d]üzenle: ", "e")?.as_str() {
            "e" | "evet" | "y" => return Ok(()),
            "d" => {
                let ed = o.ayar.get("editor").cloned().or_else(|| std::env::var("EDITOR").ok()).unwrap_or("nano".into());
                calistir(Command::new("sh").args(["-c", &format!("{ed} \"$1\""), "sh"]).arg(is.join("PKGBUILD")))?
            }
            _ => return Err("Vazgeçildi".into()),
        }
    }
}

pub fn kur(o: &Ortam, sira: &[Tarif], acik: &BTreeSet<String>) -> Sonuc<()> {
    // Bütün tarifler, hiçbiri çalışmadan önce incelenir.
    for t in sira {
        let is = o.insa.join(&t.ad).join("tarif");
        kopyala(&t.dizin, &is)?;
        incele(o, t, &is)?;
    }
    let mut yapim_eklenen = BTreeSet::new();
    let mut calisma: BTreeSet<String> = BTreeSet::new();
    for t in sira {
        let db = Db::oku(&o.prefix)?;
        let kok = o.insa.join(&t.ad);
        let tarif = kok.join("tarif");
        let deb = kok.join(format!("{}_{}.deb", t.ad, t.surum.replace(':', "%3a")));
        let onay = o.durum.join("onay").join(&t.ad);
        let sec = |g: &[Vec<String>]| -> Vec<String> {
            g.iter()
                .filter(|g| !g.iter().any(|a| Db::karsilar(&db.kurulu, a)))
                .filter_map(|g| g.iter().find(|a| Db::karsilar(&db.depo, a)).cloned())
                .collect()
        };
        calisma.extend(t.gerek.concat());
        let hazir = !o.yeniden && deb.exists() && ayni(&onay, &tarif) && !t.kaynak.contains("git+");
        let mut eksik = sec(&t.gerek);
        if !hazir {
            let y = sec(&t.yapim);
            yapim_eklenen.extend(y.iter().cloned());
            eksik.extend(y);
        }
        if !eksik.is_empty() {
            println!(":: {} için bağımlılıklar: {}", t.ad, eksik.join(" "));
            calistir(apt(o, "install").arg("--no-upgrade").args(&eksik))?;
            calistir(Command::new("apt-mark").arg("auto").args(&eksik).stdout(Stdio::null()))?;
        }
        if hazir {
            println!(":: {} {} önbellekten kuruluyor", t.ad, t.surum);
        } else {
            println!(":: {} {} derleniyor", t.ad, t.surum);
            calistir(&mut betik(&[&tarif, &kok, &deb], "insa"))?;
        }
        let alan = |a: &str| -> Sonuc<String> {
            let c = Command::new("dpkg-deb").arg("-f").arg(&deb).arg(a).output()?;
            Ok(String::from_utf8(c.stdout)?.trim().to_string())
        };
        if alan("Package")? != t.ad {
            return Err(format!("{}: derlenen paketin adı farklı", t.ad).into());
        }
        let oto = if acik.contains(&t.ad) { o.bagimli } else { db.oto.contains(&t.ad) || !db.kurulu.contains_key(&t.ad) };
        calistir(apt(o, "install").args(["--reinstall", "--allow-downgrades"]).arg(&deb))?;
        // apt, kullanıcı işlemi reddetse de bazı durumlarda 0 dönebilir.
        let yeni = Db::oku(&o.prefix)?;
        if yeni.kurulu.get(&t.ad).map(|p| p.surum.clone()) != Some(alan("Version")?) {
            return Err(format!("{} kurulmadı", t.ad).into());
        }
        calistir(Command::new("apt-mark").arg(if oto { "auto" } else { "manual" }).arg(&t.ad).stdout(Stdio::null()))?;
        if t.dizin.starts_with(o.depo()) {
            kopyala(&t.dizin, &onay)?;
        }
        let dev = fs::read_to_string(kok.join("devel")).unwrap_or_default();
        let hedef = devel_dosya(o, &t.ad);
        if dev.is_empty() {
            let _ = fs::remove_file(hedef);
        } else {
            fs::create_dir_all(hedef.parent().unwrap())?;
            fs::write(hedef, dev)?;
        }
        if o.temizle {
            fs::remove_dir_all(&kok)?;
        }
    }
    let sil: Vec<_> = yapim_eklenen.difference(&calisma).collect();
    if o.yapim_sil && !sil.is_empty() {
        println!(":: Yalnız derlemede gereken paketler kaldırılıyor");
        calistir(apt(o, "remove").args(sil))?;
    }
    Ok(())
}
