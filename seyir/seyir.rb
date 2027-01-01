#!/usr/bin/env ruby
# SPDX-License-Identifier: GPL-3.0-or-later
# seyir: yt-dlp ve mpv ile terminalde (veya mpv-android'de) video ve ses izleme aracı.
require 'io/console'
require 'json'
require 'open3'
require 'optparse'

SURUM = '0.1.0'
YARDIM = <<~Y
  seyir ARAMA...            YouTube'da ara, seç, izle
  seyir URL                 bağlantıyı doğrudan oynat

    -s, --ses               yalnızca ses çal (müzik / podcast)
    -t, --terminal          terminal içinde oynat (mpv --vo=tct)
    -u, --uygulama, --hd    telefonda mpv-android, masaüstünde mpv penceresi
    -k, --kalite N          en fazla yükseklik (ör. 360, 720, 1080)
    -n, --sayi N            arama sonuç sayısı (varsayılan 10, en çok 25)
    -a, --altyazi           altyazı aç (varsayılan tr,en)
        --dil DİL           altyazı dili (ör. tr,en — altyazıyı da açar)
        --hiz N             oynatma hızı (ör. 1.25, 1.5, 2)
        --liste             seçmeden sonuçları yazdır
    -v, --surum             sürüm
    -h, --yardim            yardım

  Seçimde: 3 (oynat), 3s (ses), 3u (uygulama/HD), 3t (terminal), q (çık)
  Oynatırken: Space duraklat · ←/→ sar · 9/0 ses · q çık
Y

RENKLI = $stdout.tty? && ENV['NO_COLOR'].to_s.empty?
MOR, MAVI, YAZI, SOLUK, YESIL, SARI, KIRMIZI, CIZGI =
  %w[197;164;255 131;149;253 226;220;255 111;106;150 143;227;180 255;211;138 255;125;156 74;69;112]
    .map { |r| RENKLI ? "\e[38;2;#{r}m" : '' }
SIFIR = RENKLI ? "\e[0m" : ''

YTDLP = ENV.fetch('SEYIR_YTDLP', 'yt-dlp')
MPV   = ENV.fetch('SEYIR_MPV', 'mpv')
AM    = ENV.fetch('SEYIR_AM', 'am')
OPEN  = ENV.fetch('SEYIR_OPEN', 'termux-open')

def hata(mesaj, kod = 1)
  warn "#{KIRMIZI}seyir:#{SIFIR} #{mesaj}"
  exit kod
end

def temizle(metin)
  metin.to_s.scrub('?').gsub(/[[:cntrl:]]/, ' ').gsub(/\s+/, ' ').strip
end

def kisalt(metin, en)
  return '' if en <= 0
  metin.length > en ? "#{metin[0, [en - 1, 0].max]}…" : metin
end

def ekran_eni
  sutun = IO.console&.winsize&.[](1).to_i rescue 0
  sutun = ENV['COLUMNS'].to_i if sutun <= 0
  sutun > 0 ? [sutun, 40].max : 80
end

def komut_var?(ad)
  return File.executable?(ad) && !File.directory?(ad) if ad.include?('/')
  ENV.fetch('PATH', '').split(File::PATH_SEPARATOR).any? do |d|
    yol = File.join(d, ad)
    File.executable?(yol) && !File.directory?(yol)
  end
end

def termux?
  ortam = ENV['SEYIR_ORTAM']
  return ortam == 'termux' if ortam && !ortam.empty?
  ENV['PREFIX'].to_s.include?('com.termux') || !ENV['TERMUX_VERSION'].to_s.empty?
end

def grafik_var?
  ortam = ENV['SEYIR_ORTAM']
  return ortam == 'masaustu' if ortam && !ortam.empty?
  !ENV['DISPLAY'].to_s.empty? || !ENV['WAYLAND_DISPLAY'].to_s.empty?
end

def url_mi?(metin)
  metin.match?(/\Ahttps?:\/\/\S+\z/i)
end

def sure_yaz(saniye, canli = false)
  return 'CANLI' if canli
  s = saniye.to_i
  return '--:--' if s <= 0
  saat, kalan = s.divmod(3600)
  dk, sn = kalan.divmod(60)
  saat.positive? ? format('%d:%02d:%02d', saat, dk, sn) : format('%d:%02d', dk, sn)
end

def izlenme_yaz(n)
  v = n.to_i
  return nil if v <= 0
  if v >= 1_000_000
    format('%.1fM', v / 1_000_000.0).sub('.0M', 'M')
  elsif v >= 1_000
    format('%.1fB', v / 1_000.0).sub('.0B', 'B')
  else
    v.to_s
  end
end

def format_sec(kip, kalite)
  return 'bestaudio/best' if kip == :ses
  yukseklik = kalite || (kip == :terminal ? 360 : 1080)
  "bv*[height<=#{yukseklik}]+ba/b[height<=#{yukseklik}]/b"
end

def ara(sorgu, sayi)
  hata("yt-dlp bulunamadı (kur: ae -S seyir veya pkg install python-yt-dlp)") unless komut_var?(YTDLP)
  puts "#{SOLUK}Aranıyor: #{YAZI}#{sorgu}#{SIFIR}" if $stdout.tty?
  cmd = [YTDLP, '--flat-playlist', '--dump-json', '--no-warnings', '--ignore-errors', '--', "ytsearch#{sayi}:#{sorgu}"]
  cikti, err, durum = Open3.capture3(*cmd)
  sonuclar = cikti.each_line.filter_map do |satir|
    j = JSON.parse(satir)
    url = j['webpage_url'].to_s
    if !url_mi?(url)
      ham = j['url'].to_s
      url = url_mi?(ham) ? ham : (j['id'] ? "https://www.youtube.com/watch?v=#{j['id']}" : '')
    end
    next unless url_mi?(url)
    {
      baslik: temizle(j['title'] || '(başlıksız)'),
      kanal: temizle(j['channel'] || j['uploader'] || ''),
      sure: sure_yaz(j['duration'], j['is_live'] || j['live_status'] == 'is_live'),
      izlenme: izlenme_yaz(j['view_count']),
      url: url
    }
  rescue JSON::ParserError
    nil
  end
  if sonuclar.empty?
    neden = temizle(err.lines.last)
    hata(neden.empty? ? 'Sonuç bulunamadı.' : "Arama başarısız: #{neden}")
  end
  sonuclar
end

def listele(sonuclar)
  en = ekran_eni
  sonuclar.each_with_index do |v, i|
    no = format('%2d', i + 1)
    baslik = kisalt(v[:baslik], en - 4)
    bilgi = [v[:kanal], v[:sure], v[:izlenme]].compact.reject(&:empty?).join(' · ')
    bilgi = kisalt(bilgi, en - 4)
    puts "#{MOR}#{no}#{SIFIR}  #{YAZI}#{baslik}#{SIFIR}"
    puts "    #{SOLUK}#{bilgi}#{SIFIR}"
  end
end

def uygulamada_ac_termux(url)
  if komut_var?(AM)
    out, err, durum = Open3.capture3(AM, 'start', '--user', '0', '-a', 'android.intent.action.VIEW',
                                     '-d', url, '-n', 'is.xyz.mpv/.MPVActivity')
    birlesik = "#{out}\n#{err}"
    if durum.success? && !birlesik.match?(/Error:|Activity class .* does not exist/i)
      puts "#{YESIL}mpv-android açıldı.#{SIFIR}"
      return true
    end
  end
  if komut_var?(OPEN)
    puts "#{SARI}mpv-android bulunamadı, termux-open ile açılıyor...#{SIFIR}"
    return system(OPEN, url)
  end
  warn "#{KIRMIZI}seyir:#{SIFIR} mpv-android bulunamadı; terminal için '-t' veya ses için '-s' kullan."
  false
end

def oynat(url, baslik:, kip:, kalite:, altyazi:, hiz:)
  etiket = case kip
           when :ses then 'ses'
           when :terminal then "terminal #{kalite || 360}p"
           else termux? ? 'mpv-android' : "pencere #{kalite || 1080}p"
           end
  puts "#{MAVI}▶#{SIFIR} #{YAZI}#{kisalt(baslik || url, ekran_eni - 2)}#{SIFIR}"
  puts "  #{SOLUK}kip: #{etiket}#{hiz ? " · #{hiz}x" : ''}#{altyazi ? " · altyazı: #{altyazi}" : ''}#{SIFIR}"

  return uygulamada_ac_termux(url) if kip == :uygulama && termux?

  hata('mpv bulunamadı (kur: pkg install mpv)') unless komut_var?(MPV)
  hata('yt-dlp bulunamadı (kur: pkg install python-yt-dlp)') unless komut_var?(YTDLP)

  puts "  #{CIZGI}Space duraklat · ←/→ sar · 9/0 ses · q çık#{SIFIR}" if $stdout.tty?

  cmd = [
    MPV,
    '--ytdl=yes',
    "--script-opts=ytdl_hook-ytdl_path=#{YTDLP}",
    "--ytdl-format=#{format_sec(kip, kalite)}"
  ]
  case kip
  when :ses
    cmd << '--no-video'
  when :terminal
    cmd << '--vo=tct'
    cmd << '--really-quiet'
    cmd << '--msg-level=statusline=status'
  end
  if altyazi
    cmd << "--slang=#{altyazi}"
    cmd << '--sub-auto=fuzzy'
  end
  cmd << "--speed=#{hiz}" if hiz
  cmd << '--'
  cmd << url

  system(*cmd)
end

def main(argv)
  kip = nil
  kalite = nil
  sayi = 10
  altyazi = nil
  hiz = nil
  sadece_liste = false

  parser = OptionParser.new do |o|
    o.on('-s', '--ses') { kip = :ses }
    o.on('-t', '--terminal') { kip = :terminal }
    o.on('-u', '--uygulama', '--hd') { kip = :uygulama }
    o.on('-k', '--kalite N', Integer) do |v|
      hata('kalite 144 ile 4320 arasında olmalı', 2) unless (144..4320).cover?(v)
      kalite = v
    end
    o.on('-n', '--sayi N', '--sayı N', Integer) do |v|
      hata('sonuç sayısı 1 ile 25 arasında olmalı', 2) unless (1..25).cover?(v)
      sayi = v
    end
    o.on('-a', '--altyazi', '--altyazı') { altyazi ||= 'tr,en' }
    o.on('--dil DIL', String) do |v|
      temiz = v.strip
      hata('geçersiz altyazı dili', 2) unless temiz.match?(/\A[a-zA-Z0-9,_-]+\z/)
      altyazi = temiz
    end
    o.on('--hiz N', '--hız N', Float) do |v|
      hata('hız 0.25 ile 4.0 arasında olmalı', 2) unless (0.25..4.0).cover?(v)
      hiz = v
    end
    o.on('--liste') { sadece_liste = true }
    o.on('-v', '--surum', '--sürüm') { puts "seyir #{SURUM}"; exit 0 }
    o.on('-h', '--yardim', '--yardım', '--help') { puts YARDIM; exit 0 }
  end

  begin
    parser.parse!(argv)
  rescue OptionParser::ParseError => e
    warn "#{KIRMIZI}seyir:#{SIFIR} #{e.message}"
    warn YARDIM
    exit 2
  end

  if argv.empty?
    warn YARDIM
    exit 2
  end

  kip ||= (termux? || !grafik_var?) ? :terminal : :uygulama

  if argv.size == 1 && url_mi?(argv[0])
    ok = oynat(argv[0], baslik: nil, kip: kip, kalite: kalite, altyazi: altyazi, hiz: hiz)
    exit(ok ? 0 : 1)
  end

  sorgu = argv.join(' ').strip
  hata('arama metni boş', 2) if sorgu.empty?

  sonuclar = ara(sorgu, sayi)
  listele(sonuclar)
  exit 0 if sadece_liste

  loop do
    print "#{MOR}Seç#{SIFIR} #{SOLUK}[1-#{sonuclar.size}, s=ses, u=uygulama, t=terminal, q=çık]:#{SIFIR} "
    $stdout.flush
    girdi = $stdin.gets
    break if girdi.nil?
    girdi = girdi.strip
    break if girdi.empty? || girdi.match?(/\A[qç]\z/i)

    m = girdi.match(/\A(\d+)\s*([sut])?\z/i)
    unless m
      warn "#{SARI}Geçersiz seçim:#{SIFIR} #{girdi} (ör. 1, 2s, 3u, q)"
      next
    end
    idx = m[1].to_i
    unless (1..sonuclar.size).cover?(idx)
      warn "#{SARI}1 ile #{sonuclar.size} arasında bir numara yaz.#{SIFIR}"
      next
    end
    secilen_kip = case m[2]&.downcase
                  when 's' then :ses
                  when 'u' then :uygulama
                  when 't' then :terminal
                  else kip
                  end
    v = sonuclar[idx - 1]
    oynat(v[:url], baslik: v[:baslik], kip: secilen_kip, kalite: kalite, altyazi: altyazi, hiz: hiz)
  end
end

trap('INT') { puts; exit 130 }
main(ARGV)
