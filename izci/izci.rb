#!/data/data/com.termux/files/usr/bin/ruby
# SPDX-License-Identifier: GPL-3.0-or-later
# izci: açık kaynak istihbaratı (OSINT) için tek komut. Yalnız herkese açık kaynaklara bakar.
# Altta çalışanlar: exiftool, whois, dig; WhatsMyName listesi (CC BY-SA 4.0, Micah Hoffman).
require "json"
require "net/http"
require "openssl"
require "open3"
require "digest"
require "ipaddr"
require "securerandom"
require "erb"
require "cgi/escape"
require "time"
require "io/console"

SURUM = "0.1.0"
UA = "izci/#{SURUM} (+https://github.com/Padrosum/aether-paketler)"
TARAYICI = "Mozilla/5.0 (X11; Linux x86_64; rv:140.0) Gecko/20100101 Firefox/140.0"
VERI = ENV["IZCI_VERI"] || File.join(ENV["PREFIX"] || "/usr", "share/izci/wmn-data.json")

KOMUTLAR = {
  "kullanici" => ["AD", "bu ad hangi sitelerde var"],
  "alan" => ["SİTE", "alan adı: sahip, DNS, alt alanlar"],
  "ip" => ["ADRES", "IP: ağ, ülke, açık kapılar"],
  "eposta" => ["ADRES", "e-posta: alan ayarı, sızıntı"],
  "foto" => ["DOSYA", "dosyanın gizli bilgisi, konumu"],
  "link" => ["ADRES", "kısa link nereye gidiyor"],
  "arsiv" => ["ADRES", "sitenin geçmişi"],
  "parola" => ["", "parolan sızmış mı (gizli sorar)"]
}.freeze

def yardim
  <<~Y
    izci #{SURUM} · açık kaynaklarda iz sür

    #{{ "" => ["", "menü"], "HEDEF" => ["", "türünü kendi anlar"] }.merge(KOMUTLAR).map { |k, (a, n)| "  izci #{"#{k} #{a}".ljust(17)} #{n}" }.join("\n")}

      --kaydet    sonucu ~/izci-raporlari içine yazar
      --pasif     alan: hedef siteye hiç bağlanma
      --temizle   foto: bilgisi silinmiş kopya çıkar
      --hepsi     kullanici: yetişkin ve tanışma
                  sitelerine de bak

    Kendi izini, kendi sitelerini ya da izin aldığın
    hedefleri araştırmak içindir.
  Y
end

class Hata < StandardError; end

# --- çıktı: ekrana renkli, rapora Markdown

module Cikti
  MOR, MAVI, YESIL, SARI, KIRMIZI, SOLUK = "197;164;255", "131;149;253", "143;227;180", "255;211;138", "255;125;156", "111;106;150"
  @rapor = []
  class << self
    attr_reader :rapor

    # Uzaktan gelen metin terminali yönetemesin: denetim ve yön değiştiren karakterler atılır.
    def temiz(m, en = 400)
      m = m.to_s.dup
      m.force_encoding("UTF-8") unless m.encoding == Encoding::UTF_8
      m = m.scrub("?").gsub(/[\p{Cc}\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]+/, " ").strip
      m.size > en ? "#{m[0, en]}…" : m
    end

    def renk(r, m) = $stdout.tty? && !ENV["NO_COLOR"] ? "\e[38;2;#{r}m#{m}\e[0m" : m

    def en = $stdout.tty? ? (IO.console&.winsize&.last || 80).clamp(30, 100) : 80

    def sar(m, genis)
      m.split(" ").each_with_object([+""]) do |k, s|
        s << +"" if !s[-1].empty? && s[-1].size + 1 + k.size > genis
        s[-1] << " " unless s[-1].empty?
        s[-1] << k
      end
    end

    def bas(ad, hedef)
      @rapor = ["# izci #{ad}: #{temiz(hedef)}", "", "#{Time.now.strftime("%Y-%m-%d %H:%M")} · izci #{SURUM}"]
      puts "", "  #{renk(MOR, "● izci")} #{renk(SOLUK, "·")} #{ad} #{renk(SOLUK, "·")} #{temiz(hedef)}"
    end

    def bolum(ad)
      @rapor.push("", "## #{ad}", "")
      puts "", "  #{renk(MAVI, ad)}"
    end

    def satir(ad, deger, r = nil)
      d = temiz(deger)
      return if d.empty?
      @rapor << "- **#{ad}:** #{md(d)}"
      ilk, *kalan = sar(d, en - 16)
      puts "  #{renk(SOLUK, ad.ljust(11))} #{r ? renk(r, ilk) : ilk}"
      kalan.each { |k| puts "  #{" " * 11} #{r ? renk(r, k) : k}" }
    end

    def madde(m, r = YESIL, isaret = "✓")
      d = temiz(m)
      @rapor << "- #{md(d)}"
      ilk, *kalan = sar(d, en - 6)
      puts "  #{renk(r, isaret)} #{ilk}"
      kalan.each { |k| puts "    #{k}" }
    end

    def uyari(m) = madde(m, SARI, "!")
    def bilgi(m) = madde(m, SOLUK, "·")
    # Bakılamadı ile bulunamadı karışmasın.
    def olmadi(ne) = madde("#{ne}: bakılamadı", KIRMIZI, "×")

    def md(m) = m.gsub(/([\\`*\[\]<>|])/) { "\\#{$1}" }

    def ilerleme(n, toplam)
      return unless $stderr.tty?
      dolu = 20 * n / [toplam, 1].max
      $stderr.print "\r  \e[38;2;#{MOR}m#{"━" * dolu}\e[38;2;#{SOLUK}m#{"━" * (20 - dolu)}\e[0m #{n}/#{toplam} "
      $stderr.print "\r\e[K" if n == toplam
    end

    def kaydet(ad, hedef)
      d = File.join(Dir.home, "izci-raporlari")
      Dir.mkdir(d, 0o700) unless Dir.exist?(d)
      f = File.join(d, "#{Time.now.strftime("%Y%m%d-%H%M%S")}-#{ad}-#{hedef.gsub(/[^A-Za-z0-9.-]+/, "_")[0, 40]}.md")
      File.write(f, @rapor.join("\n") + "\n", perm: 0o600)
      puts "", "  #{renk(YESIL, "✓")} Rapor: #{f}"
    end
  end
end
C = Cikti

# --- ağ

Yanit = Struct.new(:kod, :baslik, :govde, :sertifika)
AG_HATALARI = [SystemCallError, SocketError, IOError, Timeout::Error, OpenSSL::SSL::SSLError, Net::ProtocolError,
               Net::HTTPBadResponse, Net::HTTPHeaderSyntaxError, Zlib::Error, URI::Error, ArgumentError].freeze

# Yönlendirme izlemez; gövdeyi ve toplam süreyi sınırlar. Ağ hatasında nil döner.
def getir(url, ua: UA, basliklar: {}, govde: nil, sinir: 2_000_000, sure: 20)
  u = url.is_a?(URI) ? url : URI.parse(url)
  return unless u.is_a?(URI::HTTP) && u.host
  son = Process.clock_gettime(Process::CLOCK_MONOTONIC) + sure
  h = Net::HTTP.new(u.hostname, u.port)
  h.use_ssl = u.scheme == "https"
  h.open_timeout = h.ssl_timeout = [sure, 8].min
  h.read_timeout = sure
  h.max_retries = 0
  istek = (govde ? Net::HTTP::Post : Net::HTTP::Get).new(u)
  istek["User-Agent"] = ua
  basliklar.each { |k, v| istek[k] = v unless k.casecmp?("accept-encoding") }
  istek.body = govde if govde
  h.start do |b|
    sertifika = b.peer_cert if h.use_ssl?
    metin = +"".b
    b.request(istek) do |y|
      catch(:yeter) do
        y.read_body do |p|
          metin << p
          throw :yeter if metin.bytesize > sinir || Process.clock_gettime(Process::CLOCK_MONOTONIC) > son
        end
      end
      # Kalan gövdeyi beklemeden dön.
      return Yanit.new(y.code.to_i, y, metin.force_encoding("UTF-8").scrub("?"), sertifika)
    end
  end
rescue *AG_HATALARI
  nil
end

def json(url, **s)
  y = getir(url, **s)
  if y.nil? || y.kod == 429 || y.kod >= 500 # bir kez daha
    sleep 1.5
    y = getir(url, **s)
  end
  return unless y&.kod == 200
  JSON.parse(y.govde)
rescue JSON::ParserError
  nil
end

def enc(m) = ERB::Util.url_encode(m)

# Komutlar kabuktan geçmez, dizi olarak çalışır.
def calistir(*komut, sure: 25)
  c, d = Open3.capture2e("timeout", sure.to_s, *komut, stdin_data: "")
  [c.force_encoding("UTF-8").scrub("?"), d.success?]
rescue Errno::ENOENT
  raise Hata, "#{komut[0]} kurulu değil"
end

# Kayıt yoksa [], sorgu yapılamadıysa nil.
def dig(ad, tur)
  c, ok = calistir("dig", "+time=4", "+tries=2", "+noall", "+comments", "+answer", "-q", ad, "-t", tur)
  return nil unless ok && c.match?(/status: (NOERROR|NXDOMAIN)/)
  c.lines.reject { |l| l.start_with?(";") || l.strip.empty? }.filter_map do |l|
    _, _, _, t, v = l.strip.split(/\s+/, 5)
    v if t == tur
  end
end

def txt(v) = v.scan(/"((?:[^"\\]|\\.)*)"/).join
def paralel(h) = h.transform_values { |i| Thread.new { Thread.current.report_on_exception = false; i.call } }.transform_values(&:value)

OZEL = %w[0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12 192.168.0.0/16 224.0.0.0/3
          ::/128 ::1/128 fc00::/7 fe80::/10 ff00::/8].map { |a| IPAddr.new(a) }
def ozel_ip?(ip)
  a = IPAddr.new(ip).native
  OZEL.any? { |o| o.ipv4? == a.ipv4? && o.include?(a) }
end

ETIKET = /[a-z0-9_](?:[a-z0-9_-]{0,61}[a-z0-9])?/i
ALAN = /\A(?:#{ETIKET}\.)+(?:[a-z]{2,63}|xn--[a-z0-9-]{1,59})\z/i

def alan_al(m)
  a = m.strip.sub(%r{\Ahttps?://}i, "").sub(%r{[/?#].*\z}m, "").sub(/:\d+\z/, "").chomp(".").downcase
  raise Hata, "Türkçe harfli alan adını xn-- biçiminde yaz: #{m}" if a.match?(/[^\x00-\x7f]/)
  raise Hata, "Alan adı değil: #{m}" unless a.size <= 253 && a.match?(ALAN)
  a
end

def url_al(m)
  m = m.strip
  m = "https://#{m}" unless m.match?(%r{\A[a-z][a-z0-9+.-]*://}i)
  u = URI.parse(m)
  raise Hata, "http ya da https adresi gerekli: #{m}" unless u.is_a?(URI::HTTP) && u.host
  u
rescue URI::Error
  raise Hata, "Geçersiz adres: #{m}"
end

# whois kayıtlı adı ister: mail.ornek.com.tr -> ornek.com.tr
def kok_alan(a)
  p = a.split(".")
  iki = p.size > 2 && p[-1].size == 2 && p[-2].match?(/\A(com|org|net|gov|edu|gen|web|co|ac|bel|k12|av|dr|pol|tsk|info|biz|name|tel|tv|or|ne|go|mil)\z/)
  p.last(iki ? 3 : 2).join(".")
end

def tarih(m)
  Time.parse(m).strftime("%d.%m.%Y")
rescue ArgumentError
  m
end

# --- komutlar

def whois_goster(a)
  kok = kok_alan(a)
  c, = calistir("whois", kok)
  C.bolum "Kayıt (#{kok})"
  al = ->(d) { c[d, 1]&.strip&.delete_suffix(".") }
  acilis = al[/^\s*(?:Creation Date|Created on|Registered on|created|Registration Time)[. ]*:\s*(.+)$/i]
  bitis = al[/^\s*(?:Registry Expiry Date|Registrar Registration Expiration Date|Expires on|Expiry date|expires|paid-till)[. ]*:\s*(.+)$/i]
  firma = al[/^\s*Registrar\s*:[ \t]*(\S.*)$/i] || al[/Organization Name\s*:[ \t]*(\S.*)$/i]
  sahip = al[/^\s*(?:Registrant Organization|org-name|holder)\s*:[ \t]*(\S.*)$/i] || al[/^\*\* Registrant:\s*\n\s*(\S.*)$/i]
  if acilis || bitis || firma
    C.satir "Sahibi", sahip
    C.satir "Firma", firma
    C.satir "Açılış", tarih(acilis) if acilis
    if acilis && (t = (Time.parse(acilis) rescue nil)) && (gun = ((Time.now - t) / 86_400).to_i) < 90
      C.uyari "Alan adı çok yeni: #{gun} günlük"
    end
    C.satir "Bitiş", tarih(bitis) if bitis
  elsif c.match?(/no match|not found|no entries|no data found|status:\s*(free|available)/i)
    C.bilgi "Kayıt yok, alan adı boşta görünüyor"
  else
    C.olmadi "whois"
  end
end

def posta_ayari(a, spf, dmarc)
  if spf.nil? then C.olmadi "SPF"
  elsif (s = spf.map { |t| txt(t) }.find { |t| t.match?(/\Av=spf1\b/i) }) then C.satir "SPF", s
  else C.uyari "SPF yok: #{a} adına sahte posta atmak kolaylaşır"
  end
  if dmarc.nil? then C.olmadi "DMARC"
  elsif (s = dmarc.map { |t| txt(t) }.find { |t| t.match?(/\Av=DMARC1\b/i) })
    C.satir "DMARC", s
    C.uyari "DMARC yalnız izliyor (p=none), sahte postayı engellemiyor" if s.match?(/;\s*p=none/i)
  else C.uyari "DMARC yok"
  end
end

def alt_alanlar(a)
  k = paralel(
    crt: -> { json("https://crt.sh/?q=#{enc(a)}&output=json", sure: 25, sinir: 20_000_000)&.flat_map { |s| s["name_value"].to_s.split("\n") } },
    cs: -> { json("https://api.certspotter.com/v1/issuances?domain=#{enc(a)}&include_subdomains=true&expand=dns_names", sinir: 20_000_000)&.flat_map { |s| s["dns_names"] || [] } }
  )
  return if k.values.none?
  k.values.compact.flatten.map { |x| x.downcase.delete_prefix("*.") }.select { |x| x.end_with?(".#{a}") && x.match?(ALAN) }.uniq.sort
end

# Yönlendirmeleri tek tek izler. İç ağa giden adıma bağlanmaz.
def izle(u, adim: 10)
  zincir = []
  adim.times do
    ip = begin
      Addrinfo.getaddrinfo(u.hostname, u.port, nil, :STREAM).map(&:ip_address)
    rescue SocketError
      return zincir << [u, nil, "adres çözülemedi"]
    end
    return zincir << [u, nil, "iç ağ adresi, bağlanılmadı"] if ip.any? { |i| ozel_ip?(i.sub(/%.*/, "")) }
    y = getir(u, sinir: 300_000, sure: 12)
    zincir << [u, y, y ? nil : "yanıt yok"]
    yeni = y && (300..399).cover?(y.kod) && y.baslik["location"]
    return zincir unless yeni
    u = begin
      URI.join(u, yeni.strip)
    rescue URI::Error
      return zincir << [u, nil, "bozuk yönlendirme"]
    end
    return zincir << [u, nil, "web dışı adres: #{u.scheme}"] unless u.is_a?(URI::HTTP) && u.host
  end
  zincir << [u, nil, "çok fazla yönlendirme"]
end

def baslik_oku(y) = CGI.unescapeHTML(y.govde[%r{<title[^>]*>(.*?)</title>}mi, 1].to_s)

def web_goster(a)
  C.bolum "Web"
  z = izle(URI("https://#{a}/"))
  z = izle(URI("http://#{a}/")) if z.size == 1 && z[0][1].nil?
  u, y, h = z.last
  return C.bilgi("Site açılmadı (#{h})") unless y
  C.satir "Adres", u.to_s
  C.satir "Yanıt", y.kod
  C.satir "Başlık", baslik_oku(y)
  C.satir "Sunucu", [y.baslik["server"], y.baslik["x-powered-by"]].compact.join(", ")
  if (s = y.sertifika)
    C.satir "Sertifika", "#{s.issuer.to_a.find { |k,| k == "O" }&.at(1)}, #{s.not_after.strftime("%d.%m.%Y")} tarihine kadar"
  else C.uyari "Şifresiz (http) çalışıyor"
  end
  eksik = { "strict-transport-security" => "HSTS", "content-security-policy" => "CSP", "x-content-type-options" => "nosniff" }
          .reject { |k,| y.baslik[k] }.values
  C.bilgi "Olmayan güvenlik başlıkları: #{eksik.join(", ")}" unless eksik.empty?
end

def alan(m, pasif: false, **)
  a = alan_al(m)
  C.bas "alan", a
  whois_goster(a)
  k = paralel(%w[A AAAA MX NS TXT].to_h { |t| [t, -> { dig(a, t) }] }.merge("SPF" => -> { dig(kok_alan(a), "TXT") }, "DM" => -> { dig("_dmarc.#{kok_alan(a)}", "TXT") }))
  C.bolum "DNS"
  %w[A AAAA NS MX].each do |t|
    next C.olmadi(t) if k[t].nil?
    C.satir t, k[t].map { |v| v.chomp(".") }.sort.join(", ")
  end
  k["TXT"]&.map { |t| txt(t) }&.reject { |t| t.match?(/\Av=spf1/i) }&.first(8)&.each { |t| C.satir "TXT", t[0, 120] }
  C.bolum "Posta güvenliği (#{kok_alan(a)})"
  posta_ayari(kok_alan(a), k["SPF"], k["DM"])
  if (ip = k["A"]&.first)
    ag_goster(ip)
  end
  pasif ? C.bilgi("Pasif kip: siteye bağlanılmadı") : web_goster(a)
  C.bolum "Alt alanlar (sertifika kayıtlarından)"
  alt = alt_alanlar(a)
  if alt.nil? then C.olmadi "Sertifika kayıtları"
  elsif alt.empty? then C.bilgi "Kayıt yok"
  else
    alt.first(60).each { |x| C.madde x }
    C.bilgi "#{alt.size - 60} tane daha var" if alt.size > 60
    C.bilgi "Liste eksik olabilir; yalnız sertifikası görülen adlar çıkar"
  end
  arsiv_ozet(a)
end

def ripe(ne, ip) = json("https://stat.ripe.net/data/#{ne}/data.json?resource=#{enc(ip)}&sourceapp=izci")&.dig("data")

def ag_goster(ip)
  C.bolum "Ağ (#{ip})"
  k = paralel(on: -> { ripe("prefix-overview", ip) }, yer: -> { ripe("maxmind-geo-lite", ip) },
              kotu: -> { ripe("abuse-contact-finder", ip) }, ters: -> { ters_ad(ip) })
  if k[:on]
    C.satir "Blok", k[:on]["resource"]
    (k[:on]["asns"] || []).each { |s| C.satir "Ağ sahibi", "AS#{s["asn"]} #{s["holder"]}" }
    C.bilgi "İnternette duyurulmuyor" unless k[:on]["announced"]
  else C.olmadi "Ağ sahibi"
  end
  if k[:yer]
    y = k[:yer]["located_resources"]&.first&.dig("locations")&.first
    C.satir "Ülke", [y["country"], y["city"]].reject { |x| ["", "?"].include?(x.to_s) }.then { |l| "#{l.join(", ")} (yaklaşık)" unless l.empty? } if y
  else C.olmadi "Ülke"
  end
  C.satir "Ters ad", k[:ters].join(", ") if k[:ters]
  C.satir "Şikâyet", k[:kotu]["abuse_contacts"]&.join(", ") if k[:kotu]
end

def ters_ad(ip) = dig(IPAddr.new(ip).reverse, "PTR")&.map { |v| v.chomp(".") }

def ip(m, **)
  a = begin
    IPAddr.new(m.strip)
  rescue IPAddr::Error
    raise Hata, "IP adresi değil: #{m}"
  end
  raise Hata, "Tek adres ver, blok değil: #{m}" if m.include?("/")
  a = a.to_s
  C.bas "ip", a
  return C.bilgi("Özel ya da ayrılmış adres; internette izi olmaz.") if ozel_ip?(a)
  ag_goster(a)
  C.bolum "Görünen kapılar (Shodan kaydı, bağlanılmadı)"
  y = getir("https://internetdb.shodan.io/#{enc(a)}")
  d = y&.kod == 200 ? (JSON.parse(y.govde) rescue nil) : nil
  if d
    C.satir "Kapılar", (d["ports"] || []).join(", ")
    C.satir "Adlar", (d["hostnames"] || []).first(10).join(", ")
    C.satir "Yazılım", (d["cpes"] || []).first(10).join(", ")
    C.satir "Etiket", (d["tags"] || []).join(", ")
    v = d["vulns"] || []
    C.uyari "Olası açıklar (doğrulanmamış): #{v.first(12).join(", ")}#{" ve #{v.size - 12} tane daha" if v.size > 12}" unless v.empty?
  elsif y&.kod == 404 then C.bilgi "Kayıt yok"
  else C.olmadi "Shodan"
  end
end

def eposta(m, **)
  e = m.strip
  yerel, a = e.split("@", 2)
  raise Hata, "E-posta adresi değil: #{m}" unless a && yerel.match?(/\A[A-Za-z0-9.!#$%&'*+\/=?^_`{|}~-]{1,64}\z/)
  a = alan_al(a)
  e = "#{yerel}@#{a}"
  C.bas "eposta", e
  k = paralel(mx: -> { dig(a, "MX") }, spf: -> { dig(a, "TXT") },
              dm: -> { d = dig("_dmarc.#{a}", "TXT"); d == [] ? dig("_dmarc.#{kok_alan(a)}", "TXT") : d },
              gr: -> { getir("https://api.gravatar.com/v3/profiles/#{Digest::SHA256.hexdigest(e.downcase)}") },
              sz: -> { getir("https://api.xposedornot.com/v1/check-email/#{enc(e)}") })
  C.bolum "Posta sunucusu"
  if k[:mx].nil? then C.olmadi "MX"
  elsif k[:mx].empty? || k[:mx] == ["0 ."] then C.uyari "Bu alan adı posta almıyor, adres geçersiz olabilir"
  else C.satir "Sunucu", k[:mx].map { |v| v.split.last.chomp(".") }.join(", ")
  end
  posta_ayari(a, k[:spf], k[:dm])

  C.bolum "Bilinen sızıntılar (XposedOrNot)"
  s = k[:sz]
  liste = begin
    s&.kod == 200 ? JSON.parse(s.govde)["breaches"]&.flatten : nil
  rescue JSON::ParserError
    nil
  end
  if liste && !liste.empty?
    liste.first(40).each { |x| C.madde x, Cikti::KIRMIZI, "●" }
    C.uyari "#{liste.size} sızıntıda geçiyor. Adres seninse oralardaki parolayı değiştir, aynısını başka yerde kullanma."
  elsif s&.kod == 404 then C.madde "Bu kaynakta kaydı yok"
  else C.olmadi "Sızıntı kaydı"
  end

  C.bolum "Açık profil (Gravatar)"
  if k[:gr]&.kod == 200 && (p = (JSON.parse(k[:gr].govde) rescue nil))
    { "Ad" => "display_name", "Yer" => "location", "İş" => "job_title", "Kurum" => "company", "Hakkında" => "description", "Adres" => "profile_url" }
      .each { |ad, x| C.satir ad, p[x] }
    (p["verified_accounts"] || []).each { |h| C.madde "#{h["service_label"]}: #{h["url"]}" }
  elsif k[:gr]&.kod == 404 then C.bilgi "Profil yok"
  else C.olmadi "Gravatar"
  end
end

KATEGORI = { "social" => "Sosyal", "coding" => "Yazılım", "tech" => "Teknoloji", "gaming" => "Oyun", "hobby" => "Hobi", "blog" => "Blog",
             "finance" => "Finans", "political" => "Siyaset", "video" => "Video", "art" => "Sanat", "misc" => "Diğer", "music" => "Müzik",
             "business" => "İş", "shopping" => "Alışveriş", "news" => "Haber", "images" => "Görsel", "dating" => "Tanışma",
             "archived" => "Arşiv", "health" => "Sağlık", "xx NSFW xx" => "Yetişkin" }.freeze

# :var, :yok ya da :belirsiz
def sitede(s, ad)
  ad = ad.delete(s["strip_bad_char"]) if s["strip_bad_char"].to_s != ""
  y = getir(s["uri_check"].gsub("{account}", enc(ad)), ua: TARAYICI, basliklar: s["headers"] || {},
            govde: s["post_body"].to_s.empty? ? nil : s["post_body"].gsub("{account}", ad), sure: 10)
  return :belirsiz unless y
  uyar = ->(kod, metin) { y.kod == s[kod] && (s[metin].to_s.empty? || y.govde.include?(s[metin])) }
  return :yok if uyar["m_code", "m_string"] && !(uyar["e_code", "e_string"] && s["m_string"].to_s.empty?)
  return :var if uyar["e_code", "e_string"]
  # Metni değişmiş ama kodu açık olan "yok" yanıtları. 403 ve 429 engeldir, yok demek değildir.
  [404, 410].include?(y.kod) || (y.kod == s["m_code"] && y.kod != s["e_code"] && y.kod.between?(300, 399)) ? :yok : :belirsiz
end

def havuz(liste, n = 40)
  q = Queue.new
  liste.each { |x| q << x }
  q.close
  sonuc = {}
  kilit = Mutex.new
  Array.new([n, liste.size].min) do
    Thread.new do
      while (x = q.pop)
        r = yield x
        kilit.synchronize { sonuc[x] = r; Cikti.ilerleme(sonuc.size, liste.size) }
      end
    end
  end.each(&:join)
  sonuc
end

def kullanici(m, hepsi: false, **)
  ad = m.strip.delete_prefix("@")
  raise Hata, "Kullanıcı adında yalnız harf, rakam, nokta, tire ve alt çizgi olur: #{m}" unless ad.match?(/\A[A-Za-z0-9._-]{2,40}\z/)
  raise Hata, "Site listesi bulunamadı: #{VERI}" unless File.file?(VERI)
  siteler = JSON.parse(File.read(VERI, encoding: "UTF-8"))["sites"].reject { |s| s["valid"] == false }
  siteler.reject! { |s| ["xx NSFW xx", "dating"].include?(s["cat"]) } unless hepsi
  C.bas "kullanici", ad
  puts "  #{siteler.size} siteye bakılıyor, bir iki dakika sürebilir."
  r = havuz(siteler) { |s| sitede(s, ad) }
  var = r.select { |_, d| d == :var }.keys
  # Her ada "var" diyen siteler: olmayan rastgele bir adla yeniden sor.
  sahte = "zq#{SecureRandom.hex(6)}"
  yalan = havuz(var) { |s| sitede(s, sahte) }.select { |_, d| d == :var }.keys
  var -= yalan
  if var.empty?
    C.bolum "Sonuç"
    C.bilgi "Hiçbir sitede bulunamadı"
  end
  var.group_by { |s| KATEGORI[s["cat"]] || s["cat"] }.sort_by { |k, v| [-v.size, k] }.each do |kat, l|
    C.bolum "#{kat} (#{l.size})"
    l.sort_by { |s| s["name"].downcase }.each { |s| C.madde "#{s["name"]} #{(s["uri_pretty"] || s["uri_check"]).gsub("{account}", ad)}" }
  end
  C.bolum "Özet"
  C.satir "Bulunan", var.size
  C.satir "Yok", r.count { |_, d| d == :yok }
  atlanan = (r.select { |_, d| d == :belirsiz }.keys + yalan).map { |s| s["name"] }.sort_by(&:downcase)
  C.satir "Bakılamadı", "#{atlanan.size} (çoğu otomatik sorguyu engelliyor)" unless atlanan.empty?
  C.rapor.push("", "Bakılamayan siteler: #{atlanan.map { |x| C.md(C.temiz(x)) }.join(", ")}", "") unless atlanan.empty?
  C.uyari "Aynı ad aynı kişi demek değildir; her birini açıp doğrula." unless var.empty?
end

EXIF = { "Tür" => "FileType", "Boyut" => "ImageSize", "Marka" => "Make", "Model" => "Model", "Lens" => "LensModel", "Seri no" => "SerialNumber",
         "Çekim" => "DateTimeOriginal", "Oluşturma" => "CreateDate", "Değişiklik" => "ModifyDate", "Yazılım" => "Software", "Üreten" => "Producer",
         "Araç" => "CreatorTool", "Yazar" => "Author", "Sanatçı" => "Artist", "Hazırlayan" => "Creator", "Son yazan" => "LastModifiedBy",
         "Kurum" => "Company", "Telif" => "Copyright", "Başlık" => "Title", "Açıklama" => "ImageDescription", "Yorum" => "UserComment" }.freeze

def foto(m, temizle: false, **)
  f = File.expand_path(m)
  raise Hata, "Dosya yok: #{m}" unless File.file?(f)
  raise Hata, "Okunamıyor: #{m} (önce: termux-setup-storage)" unless File.readable?(f)
  c, = Open3.capture2("exiftool", "-j", "-GPSLatitude#", "-GPSLongitude#", *EXIF.values.map { |e| "-#{e}" }, f, err: File::NULL)
  d = (JSON.parse(c)[0] rescue nil) or raise Hata, "exiftool dosyayı okuyamadı: #{m}"
  C.bas "foto", File.basename(f)
  C.bolum "Dosya"
  EXIF.each { |ad, e| C.satir ad, d[e] }
  C.satir "SHA-256", Digest::SHA256.file(f).hexdigest
  C.bolum "Konum"
  en, boy = d.values_at("GPSLatitude", "GPSLongitude")
  if en.is_a?(Numeric) && boy.is_a?(Numeric)
    C.uyari "Dosyada konum var: #{en.round(6)}, #{boy.round(6)}"
    C.satir "Harita", "https://www.openstreetmap.org/?mlat=#{en.round(6)}&mlon=#{boy.round(6)}#map=17/#{en.round(6)}/#{boy.round(6)}"
    C.bilgi "Paylaşmadan önce: izci foto DOSYA --temizle" unless temizle
  else C.madde "Konum bilgisi yok"
  end
  temiz_kopya(f, d["FileType"]) if temizle
end

def temiz_kopya(f, tur)
  # PDF gibi türlerde exiftool'un silmesi geri alınabilir; temiz deyip yanıltmayalım.
  raise Hata, "Temizleme yalnız JPEG, PNG, WEBP ve HEIC için: #{tur}" unless %w[JPEG PNG WEBP HEIC].include?(tur)
  yeni = f.sub(/(\.[^.\/]*)?\z/) { "-temiz#{$1}" }
  raise Hata, "Zaten var: #{yeni}" if File.exist?(yeni)
  # Yön ve renk profili kalır, yoksa resim yan döner ya da rengi değişir.
  c, d = Open3.capture2e("exiftool", "-all=", "-tagsfromfile", "@", "-Orientation", "-ICC_Profile", "-o", yeni, f)
  raise Hata, "Temizlenemedi: #{c.strip}" unless d.success? && File.file?(yeni)
  C.bolum "Temiz kopya"
  C.madde yeni
end

def link(m, **)
  u = url_al(m)
  C.bas "link", u.to_s
  C.bolum "Yol"
  z = izle(u)
  z.each_with_index { |(a, y, h), i| C.satir "#{i + 1}. #{y ? y.kod : "—"}", "#{a}#{" (#{h})" if h}" }
  C.bolum "Sonuç"
  son, y, h = z.last
  C.satir "Varış", son.to_s
  C.satir "Site", son.hostname
  C.satir "Başlık", baslik_oku(y) if y
  C.uyari "Son adım tamamlanmadı: #{h}" if h
  C.uyari "Şifresiz (http) adres" if son.scheme == "http"
  C.uyari "Alan adında özel harf var (xn--); bilinen bir siteyi taklit ediyor olabilir" if son.hostname.to_s.match?(/(\A|\.)xn--/)
  C.uyari "Alan adı yerine çıplak IP kullanıyor" if (IPAddr.new(son.hostname.to_s) rescue nil)
  C.uyari "Adreste @ var; gerçek site #{son.hostname}" if son.userinfo
  C.bilgi "Sayfadaki kodla yapılan yönlendirmeler görünmez. Güvenli olduğunu göstermez, yalnız nereye gittiğini söyler."
end

def arsiv_ozet(a)
  C.bolum "Arşiv (Wayback Machine)"
  t = "https://web.archive.org/cdx/search/cdx?url=#{enc(a)}&output=json&fl=timestamp,original,statuscode"
  k = paralel(yil: -> { json("#{t}&collapse=timestamp:4&limit=60", sure: 40) }, son: -> { json("#{t}&limit=-1", sure: 40) })
  return C.olmadi("Arşiv") if k.values.any?(&:nil?)
  yil = k[:yil].drop(1)
  return C.bilgi("Kayıt yok") if yil.empty?
  g = ->(s) { "#{s[6, 2]}.#{s[4, 2]}.#{s[0, 4]}" }
  adres = ->(s) { "https://web.archive.org/web/#{s[0]}/#{s[1]}" }
  C.satir "İlk kayıt", g[yil[0][0]]
  C.satir "Son kayıt", g[k[:son].last[0]]
  [yil, adres]
end

def arsiv(m, **)
  u = url_al(m)
  C.bas "arsiv", u.to_s
  yil, adres = arsiv_ozet(u.to_s)
  return unless yil.is_a?(Array) && adres
  C.bolum "Yıl yıl"
  yil.each { |s| C.satir s[0][0, 4], adres[s] }
end

def parola(_ = nil, **)
  C.bas "parola", "sızıntı denetimi"
  p = $stdin.tty? ? IO.console.getpass("  Parola (görünmez): ") : $stdin.gets&.chomp
  raise Hata, "Parola boş" if p.to_s.empty?
  o = Digest::SHA1.hexdigest(p).upcase
  # Parola gitmez: özetinin ilk 5 harfi sorulur, karşılaştırma burada yapılır.
  y = getir("https://api.pwnedpasswords.com/range/#{o[0, 5]}", basliklar: { "Add-Padding" => "true" })
  C.bolum "Sonuç"
  return C.olmadi("Have I Been Pwned") unless y&.kod == 200
  n = y.govde[/^#{o[5..]}:(\d+)/, 1].to_i
  if n.positive? then C.madde "Bu parola sızıntılarda #{n} kez geçiyor. Kullanma, kullandığın yerde değiştir.", Cikti::KIRMIZI, "●"
  else C.madde "Bilinen sızıntılarda yok"
  end
  C.bilgi "Parolan bu cihazdan çıkmadı; yalnız özetinin ilk 5 harfi soruldu."
end

def tur_bul(h)
  return "foto" if File.file?(File.expand_path(h))
  return "ip" if (IPAddr.new(h) rescue nil)
  return "link" if h.match?(%r{\Ahttps?://}i)
  return "eposta" if h.match?(/\A[^@\s]+@[^@\s]+\.[^@\s]+\z/)
  h.match?(ALAN) ? "alan" : "kullanici"
end

def yap(komut, hedef, secenek)
  raise Hata, "Hedef gerekli: izci #{komut} #{KOMUTLAR[komut][0]}" if hedef.to_s.strip.empty? && komut != "parola"
  send(komut, hedef, **secenek.except(:kaydet))
  C.kaydet(komut, hedef.to_s) if secenek[:kaydet]
end

def menu
  loop do
    puts "", "  #{C.renk(C::MOR, "● izci")} #{C.renk(C::SOLUK, "· açık kaynaklarda iz sür")}", ""
    KOMUTLAR.each_with_index { |(k, (_, n)), i| puts "  #{C.renk(C::MAVI, (i + 1).to_s)}  #{k.ljust(10)} #{C.renk(C::SOLUK, n)}" }
    print "\n  Numara ya da doğrudan hedef (boş: çık): "
    s = $stdin.gets&.strip
    return if s.nil? || s.empty? || s == "q"
    if s.match?(/\A[1-#{KOMUTLAR.size}]\z/)
      k = KOMUTLAR.keys[s.to_i - 1]
      if k != "parola"
        print "  #{KOMUTLAR[k][0]}: "
        h = $stdin.gets&.strip
      end
    else
      k, h = tur_bul(s), s
    end
    begin
      yap(k, h, {})
    rescue Hata => e
      puts "  #{C.renk(C::KIRMIZI, "×")} #{C.temiz(e.message)}"
    end
    next if C.rapor.empty?
    print "\n  Enter: menü, k: raporu kaydet "
    C.kaydet(k, h.to_s) if $stdin.gets&.strip&.downcase == "k"
  end
end

if $PROGRAM_NAME == __FILE__
  $stdout.sync = true
  trap("INT") { print "\e[0m\n"; exit!(130) }
  secenek = {}
  arg = []
  gelen = ARGV.dup
  until gelen.empty?
    case a = gelen.shift
    when "--kaydet", "--pasif", "--temizle", "--hepsi" then secenek[a[2..].to_sym] = true
    when "-h", "--help", "yardim" then puts yardim; exit
    when "--version" then puts "izci #{SURUM}"; exit
    when "--" then arg.concat(gelen); gelen.clear
    when /\A-./ then abort "Bilinmeyen seçenek: #{a}\n\n#{yardim}"
    else arg << a
    end
  end
  begin
    if arg.empty?
      $stdin.tty? ? menu : (puts yardim; exit 2)
    elsif KOMUTLAR.key?(arg[0])
      raise Hata, "Tek hedef ver" if arg.size > 2
      raise Hata, "Parolayı komuta yazma, geçmişte kalır. Yalnız: izci parola" if arg[0] == "parola" && arg[1]
      yap(arg[0], arg[1], secenek)
    elsif arg.size == 1 then yap(tur_bul(arg[0]), arg[0], secenek)
    else raise Hata, "Bilinmeyen komut: #{arg[0]}"
    end
  rescue Hata => e
    warn "  × #{C.temiz(e.message)}"
    exit 1
  end
end
