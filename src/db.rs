//! apt/dpkg dosyalarını okur; hiçbir şeyi değiştirmez.
use std::{
    cmp::Ordering,
    collections::{BTreeMap, BTreeSet, HashMap},
    fs,
    path::Path,
};

#[derive(Clone, Default)]
pub struct Pkg {
    pub ad: String,
    pub surum: String,
    pub depo: String,
    pub aciklama: String,
    /// Her öğe bir "a | b" grubudur.
    pub gerek: Vec<Vec<String>>,
    pub saglar: Vec<String>,
    pub alan: Vec<(String, String)>,
}

impl Pkg {
    pub fn al(&self, k: &str) -> &str {
        self.alan.iter().find(|(a, _)| a == k).map_or("", |(_, v)| v)
    }
    pub fn kib(&self) -> u64 {
        self.al("Installed-Size").parse().unwrap_or(0)
    }
}

#[derive(Default)]
pub struct Db {
    pub kurulu: BTreeMap<String, Pkg>,
    pub depo: BTreeMap<String, Pkg>,
    pub oto: BTreeSet<String>,
    pub tutulan: BTreeSet<String>,
}

fn paragraflar(s: &str) -> impl Iterator<Item = Vec<(String, String)>> + '_ {
    s.split("\n\n").filter(|p| !p.trim().is_empty()).map(|p| {
        let mut v: Vec<(String, String)> = vec![];
        for l in p.lines() {
            if l.starts_with([' ', '\t']) {
                if let Some(son) = v.last_mut() {
                    son.1.push('\n');
                    son.1.push_str(l.trim());
                }
            } else if let Some((k, d)) = l.split_once(':') {
                v.push((k.into(), d.trim().into()));
            }
        }
        v
    })
}

pub fn gruplar(s: &str) -> Vec<Vec<String>> {
    s.split(',')
        .map(|g| {
            g.split('|')
                .filter_map(|a| a.split_whitespace().next())
                .map(|a| a.split([':', '(']).next().unwrap().to_string())
                .collect::<Vec<_>>()
        })
        .filter(|g| !g.is_empty())
        .collect()
}

fn pkg(alan: Vec<(String, String)>, depo: &str) -> Pkg {
    let mut p = Pkg { depo: depo.into(), alan, ..Default::default() };
    p.ad = p.al("Package").into();
    p.surum = p.al("Version").into();
    p.aciklama = p.al("Description").lines().next().unwrap_or("").into();
    p.gerek = gruplar(p.al("Pre-Depends"));
    p.gerek.extend(gruplar(p.al("Depends")));
    p.saglar = gruplar(p.al("Provides")).concat();
    p
}

/// "..._apt_termux-main_dists_stable_..." -> "termux-main"
fn depo_adi(dosya: &str) -> String {
    let bas = dosya.split("_dists_").next().unwrap_or(dosya);
    bas.rsplit('_').next().unwrap_or(bas).into()
}

impl Db {
    pub fn oku(prefix: &Path) -> Result<Db, String> {
        let mut db = Db::default();
        let durum = prefix.join("var/lib/dpkg/status");
        let s = fs::read_to_string(&durum).map_err(|e| format!("{}: {e}", durum.display()))?;
        for a in paragraflar(&s) {
            let p = pkg(a, "yerel");
            let d = p.al("Status").to_string();
            if d.ends_with(" installed") {
                if d.starts_with("hold ") {
                    db.tutulan.insert(p.ad.clone());
                }
                db.kurulu.insert(p.ad.clone(), p);
            }
        }
        let oto = fs::read_to_string(prefix.join("var/lib/apt/extended_states")).unwrap_or_default();
        for a in paragraflar(&oto) {
            let p = pkg(a, "");
            if p.al("Auto-Installed") == "1" {
                db.oto.insert(p.ad);
            }
        }
        if let Ok(d) = fs::read_dir(prefix.join("var/lib/apt/lists")) {
            for e in d.flatten() {
                let ad = e.file_name().to_string_lossy().into_owned();
                if !ad.ends_with("_Packages") {
                    continue;
                }
                let ham = fs::read(e.path()).map_err(|e| format!("{ad}: {e}"))?;
                for a in paragraflar(&String::from_utf8_lossy(&ham)) {
                    let p = pkg(a, &depo_adi(&ad));
                    let yeni = db.depo.get(&p.ad).is_none_or(|x| surum_kiyas(&p.surum, &x.surum).is_gt());
                    if yeni {
                        db.depo.insert(p.ad.clone(), p);
                    }
                }
            }
        }
        Ok(db)
    }

    /// Adı ya da "Provides" ile karşılayan paket var mı?
    pub fn karsilar(kume: &BTreeMap<String, Pkg>, ad: &str) -> bool {
        kume.contains_key(ad) || kume.values().any(|p| p.saglar.iter().any(|s| s == ad))
    }

    pub fn yukseltmeler(&self) -> Vec<(&Pkg, &Pkg)> {
        self.kurulu
            .values()
            .filter(|k| !self.tutulan.contains(&k.ad))
            .filter_map(|k| self.depo.get(&k.ad).map(|d| (k, d)))
            .filter(|(k, d)| surum_kiyas(&d.surum, &k.surum).is_gt())
            .collect()
    }

    /// `giden` kalkınca bağımlılığı bozulacak kurulu paketler.
    pub fn bozulan(&self, giden: &BTreeSet<String>) -> Vec<&Pkg> {
        let mut saglayan: HashMap<&str, Vec<&str>> = HashMap::new();
        for p in self.kurulu.values() {
            for s in p.saglar.iter().chain([&p.ad]) {
                saglayan.entry(s).or_default().push(&p.ad);
            }
        }
        let bozuk = |g: &Vec<String>| {
            let v: Vec<&str> = g.iter().filter_map(|a| saglayan.get(a.as_str())).flatten().copied().collect();
            !v.is_empty() && v.iter().all(|a| giden.contains(*a))
        };
        self.kurulu
            .values()
            .filter(|p| !giden.contains(&p.ad) && p.gerek.iter().any(bozuk))
            .collect()
    }

    pub fn isteyenler(&self, ad: &str) -> Vec<String> {
        self.bozulan(&BTreeSet::from([ad.to_string()])).iter().map(|p| p.ad.clone()).collect()
    }

    /// pacman -Rs: yalnız hedeflerin, başkasına gerekmeyen otomatik bağımlılıkları.
    pub fn ozyineli(&self, hedef: &BTreeSet<String>) -> BTreeSet<String> {
        let mut giden = hedef.clone();
        loop {
            let aday: BTreeSet<String> = giden
                .iter()
                .filter_map(|a| self.kurulu.get(a))
                .flat_map(|p| p.gerek.concat())
                .filter(|a| !giden.contains(a) && self.oto.contains(a))
                .filter(|a| self.kurulu.get(a).is_some_and(|p| p.al("Essential") != "yes"))
                .collect();
            let ek: Vec<String> = aday
                .into_iter()
                .filter(|a| {
                    let mut g = giden.clone();
                    g.insert(a.clone());
                    let once: BTreeSet<_> = self.bozulan(&giden).iter().map(|p| p.ad.clone()).collect();
                    self.bozulan(&g).iter().all(|p| once.contains(&p.ad))
                })
                .collect();
            if ek.is_empty() {
                return giden;
            }
            giden.extend(ek);
        }
    }

    /// Kurulu hiçbir paketin istemedikleri.
    pub fn gerekmeyen(&self) -> BTreeSet<String> {
        self.kurulu.keys().filter(|a| self.isteyenler(a).is_empty()).cloned().collect()
    }

    pub fn yetimler(&self) -> BTreeSet<String> {
        self.gerekmeyen().intersection(&self.oto).cloned().collect()
    }
}

/// Debian sürüm karşılaştırması (deb-version(7)).
pub fn surum_kiyas(a: &str, b: &str) -> Ordering {
    fn bol(s: &str) -> (u64, &str, &str) {
        let (e, s) = match s.split_once(':') {
            Some((e, r)) => (e.parse().unwrap_or(0), r),
            None => (0, s),
        };
        let (u, r) = s.rsplit_once('-').unwrap_or((s, ""));
        (e, u, r)
    }
    fn sira(c: Option<&u8>) -> i32 {
        match c {
            None => 0,
            Some(b'~') => -1,
            Some(c) if c.is_ascii_digit() => 0,
            Some(c) if c.is_ascii_alphabetic() => *c as i32,
            Some(c) => *c as i32 + 256,
        }
    }
    fn parca(a: &str, b: &str) -> Ordering {
        let (mut a, mut b) = (a.as_bytes(), b.as_bytes());
        while !a.is_empty() || !b.is_empty() {
            while a.first().is_some_and(|c| !c.is_ascii_digit()) || b.first().is_some_and(|c| !c.is_ascii_digit()) {
                let o = sira(a.first()).cmp(&sira(b.first()));
                if o.is_ne() {
                    return o;
                }
                a = a.get(1..).unwrap_or(&[]);
                b = b.get(1..).unwrap_or(&[]);
            }
            let say = |s: &[u8]| s.iter().take_while(|c| c.is_ascii_digit()).count();
            let (na, nb) = (say(a), say(b));
            let kirp = |s: &[u8]| -> Vec<u8> { s.iter().copied().skip_while(|c| *c == b'0').collect() };
            let (x, y) = (kirp(&a[..na]), kirp(&b[..nb]));
            let o = x.len().cmp(&y.len()).then(x.cmp(&y));
            if o.is_ne() {
                return o;
            }
            a = &a[na..];
            b = &b[nb..];
        }
        Ordering::Equal
    }
    let (x, y) = (bol(a), bol(b));
    x.0.cmp(&y.0).then_with(|| parca(x.1, y.1)).then_with(|| parca(x.2, y.2))
}

#[cfg(test)]
mod test {
    use super::*;
    #[test]
    fn surumler() {
        for (a, b) in [
            ("1.0", "1.1"), ("1.9", "1.10"), ("1.0~rc1", "1.0"), ("9", "1:1"), ("1.0-1", "1.0-2"),
            ("1.0", "1.0a"), ("1.0a", "1.0+b"), ("1.0-9", "1.0.1-1"), ("1.0", "1.0-1"), ("2.0~~", "2.0~"),
        ] {
            assert_eq!(surum_kiyas(a, b), Ordering::Less, "{a} < {b}");
            assert_eq!(surum_kiyas(b, a), Ordering::Greater, "{b} > {a}");
        }
        assert_eq!(surum_kiyas("1.01", "1.1"), Ordering::Equal);
        assert_eq!(surum_kiyas("0:1.0-0", "1.0"), Ordering::Equal);
    }

    fn ornek() -> Db {
        let mut db = Db::default();
        for (ad, gerek, saglar) in [
            ("uyg", "kit (>= 1), ortak", ""), ("kit", "alt", ""), ("alt", "", ""), ("ortak", "", ""),
            ("diger", "ortak, sanal | yok", ""), ("s1", "", "sanal"),
        ] {
            let p = Pkg { ad: ad.into(), gerek: gruplar(gerek), saglar: gruplar(saglar).concat(), ..Default::default() };
            db.kurulu.insert(ad.into(), p);
            if ad != "uyg" && ad != "diger" {
                db.oto.insert(ad.into());
            }
        }
        db
    }
    #[test]
    fn kaldirma() {
        let db = ornek();
        let r = db.ozyineli(&BTreeSet::from(["uyg".into()]));
        assert_eq!(r.into_iter().collect::<Vec<_>>(), ["alt", "kit", "uyg"]);
        assert_eq!(db.isteyenler("ortak"), ["diger", "uyg"]);
        assert_eq!(db.isteyenler("s1"), ["diger"]);
        assert!(db.yetimler().is_empty());
    }
}
