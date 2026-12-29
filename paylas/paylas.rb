#!/data/data/com.termux/files/usr/bin/ruby
# SPDX-License-Identifier: GPL-3.0-or-later
# paylas: dosyaları aynı Wi-Fi'daki cihazlara QR kodla açar. Yalnız Ruby'nin kendisi gerekir.
require "socket"
require "securerandom"
require "ipaddr"
require "cgi"
require "erb"

SURUM = "0.1.0"
YARDIM = <<~Y
  paylas DOSYA|KLASÖR...    QR kodla paylaş, Ctrl+C ile kapat
    --sure DK    kaç dakika açık kalsın (varsayılan 30)
    --ip ADRES   adresi elle ver
Y

# QR kod: bayt kipi, L düzeyi, sürüm 1-5 (hepsi tek blok; en çok 106 bayt).
module QR
  VERI = [19, 34, 55, 80, 108].freeze
  ECC = [7, 10, 15, 20, 26].freeze
  EXP = Array.new(512)
  LOG = Array.new(256)
  x = 1
  255.times { |i| EXP[i] = EXP[i + 255] = x; LOG[x] = i; x <<= 1; x ^= 0x11d if x > 255 }

  MASKE = [
    ->(y, x) { (y + x).even? }, ->(y, _) { y.even? }, ->(_, x) { (x % 3).zero? }, ->(y, x) { ((y + x) % 3).zero? },
    ->(y, x) { (y / 2 + x / 3).even? }, ->(y, x) { (y * x % 2 + y * x % 3).zero? },
    ->(y, x) { (y * x % 2 + y * x % 3).even? }, ->(y, x) { ((y + x) % 2 + y * x % 3).even? }
  ].freeze

  def self.carp(a, b) = a.zero? || b.zero? ? 0 : EXP[LOG[a] + LOG[b]]

  def self.duzelt(veri, n)
    uretec = [1]
    n.times do |i|
      y = Array.new(uretec.size + 1, 0)
      uretec.each_with_index { |k, j| y[j] ^= k; y[j + 1] ^= carp(k, EXP[i]) }
      uretec = y
    end
    kalan = veri + [0] * n
    veri.size.times { |i| (k = kalan[i]).zero? || uretec.each_with_index { |g, j| kalan[i + j] ^= carp(g, k) } }
    kalan.last(n)
  end

  def self.kodla(metin)
    s = VERI.index { |n| metin.bytesize <= n - 2 } or raise "adres QR kod için uzun"
    bit = format("0100%08b", metin.bytesize) + metin.unpack1("B*")
    bit += "0" * [4, VERI[s] * 8 - bit.size].min
    bit += "0" * (-bit.size % 8)
    v = [bit].pack("B*").bytes
    dolgu = [0xec, 0x11].cycle
    v << dolgu.next while v.size < VERI[s]
    bitler = (v + duzelt(v, ECC[s])).pack("C*").unpack1("B*").chars.map { |c| c == "1" }
    (0..7).map { |m| ciz(s + 1, bitler, m) }.min_by { |k| ceza(k) }
  end

  def self.ciz(surum, bitler, maske)
    n = 17 + 4 * surum
    k = Array.new(n) { Array.new(n) }
    [[0, 0], [0, n - 7], [n - 7, 0]].each do |a, b|
      (-1..7).each do |i|
        (-1..7).each do |j|
          next unless (0...n).cover?(a + i) && (0...n).cover?(b + j)
          u = [(i - 3).abs, (j - 3).abs].max
          k[a + i][b + j] = u != 2 && u != 4
        end
      end
    end
    (8..n - 9).each { |i| k[6][i] = k[i][6] = i.even? }
    if surum > 1
      (-2..2).each { |i| (-2..2).each { |j| k[n - 7 + i][n - 7 + j] = [i.abs, j.abs].max != 1 } }
    end
    bicim = 0b01 << 3 | maske
    r = bicim << 10
    4.downto(0) { |i| r ^= 0x537 << i if r[i + 10] == 1 }
    f = (bicim << 10 | r) ^ 0x5412
    15.times do |i|
      b = f[i] == 1
      k[i < 6 ? i : i < 8 ? i + 1 : n - 15 + i][8] = b
      k[8][i < 8 ? n - 1 - i : i == 8 ? 7 : 14 - i] = b
    end
    k[n - 8][8] = true
    sira = -1
    yukari = true
    (n - 1).step(1, -2) do |x|
      x -= 1 if x <= 6
      (yukari ? (n - 1).downto(0) : 0.upto(n - 1)).each do |y|
        [x, x - 1].each do |xx|
          next unless k[y][xx].nil?
          # Artan hücreler (sürüm 2-5'te 7 tane) sıfır sayılır.
          k[y][xx] = (bitler[sira += 1] || false) ^ MASKE[maske].call(y, xx)
        end
      end
      yukari = !yukari
    end
    k
  end

  def self.ceza(k)
    n = k.size
    p = 0
    [k, k.transpose].each do |g|
      g.each do |s|
        p += s.chunk_while { |a, b| a == b }.sum { |c| c.size >= 5 ? c.size - 2 : 0 }
        m = s.map { |b| b ? "1" : "0" }.join
        p += 40 * (m.scan(/(?=10111010000)/).size + m.scan(/(?=00001011101)/).size)
      end
    end
    (n - 1).times { |y| (n - 1).times { |x| p += 3 if [k[y][x + 1], k[y + 1][x], k[y + 1][x + 1]].all? { |b| b == k[y][x] } } }
    p + (k.flatten.count(true) * 100.0 / n / n - 50).abs.div(5) * 10
  end

  # Renk temasından bağımsız: her zaman beyaz üstüne siyah.
  def self.yaz(k)
    n = k.size
    acik = ->(y, x) { !((0...n).cover?(y) && (0...n).cover?(x) && k[y][x]) }
    (-2...n + 2).step(2).map do |y|
      "  " + (-2...n + 2).map { |x|
        "\e[38;2;#{acik[y, x] ? "255;255;255" : "0;0;0"};48;2;#{acik[y + 1, x] ? "255;255;255" : "0;0;0"}m▀"
      }.join + "\e[0m"
    end.join("\n")
  end
end

def boyut(b)
  return "#{b} B" if b < 1024
  birim = %w[KB MB GB TB]
  b = b / 1024.0
  (b /= 1024; birim.shift) while b >= 1024 && birim.size > 1
  format("%.1f %s", b, birim[0])
end

OZEL = %w[10.0.0.0/8 172.16.0.0/12 192.168.0.0/16].map { |a| IPAddr.new(a) }
def ozel?(ip) = OZEL.any? { |a| a.include?(IPAddr.new(ip)) }

# VPN açıkken varsayılan yol VPN'dir; bu yüzden önce Wi-Fi ve paylaşım noktası arayüzlerine bakılır.
def adres_bul
  ag = begin
    Socket.getifaddrs.select { |i| i.addr&.ipv4? && i.name.match?(/\A(s?wlan|ap|softap|eth|en|wl)/) }.map { |i| i.addr.ip_address }
  rescue SystemCallError
    [] # Android arayüz listesini vermeyebilir
  end
  ag << UDPSocket.open { |u| u.connect("192.0.2.1", 9); u.addr[3] } rescue nil
  ag.compact.find { |ip| ozel?(ip) } or abort "Wi-Fi bulunamadı. Bir ağa bağlan ya da --ip ADRES ver."
end

Dosya = Struct.new(:yol, :ad)

def topla(hedefler)
  hedefler.flat_map do |h|
    abort "Bulunamadı: #{h}" unless File.exist?(h)
    unless File.readable?(h)
      abort "Okunamıyor: #{h}\nTelefonun dosyalarıysa önce: termux-setup-storage"
    end
    next [Dosya.new(File.expand_path(h), File.basename(File.expand_path(h)))] if File.file?(h)
    kok = File.expand_path(h)
    # Klasördeki bağlantılar izlenmez: dışarıdaki bir dosya farkında olmadan açılmasın.
    Dir.glob("**/*", File::FNM_DOTMATCH, base: kok).sort.filter_map do |a|
      y = File.join(kok, a)
      Dosya.new(y, File.join(File.basename(kok), a)) if File.file?(y) && !File.symlink?(y) && File.readable?(y)
    end
  end
end

class Sunucu
  def initialize(dosyalar, anahtar)
    @dosyalar = dosyalar
    @anahtar = anahtar
  end

  def karsila(s)
    istek = baslik = nil
    # Yavaş ya da bozuk bağlantı iş parçacığını tutmasın.
    ham = +""
    son = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
    until ham.include?("\r\n\r\n")
      kalan = son - Process.clock_gettime(Process::CLOCK_MONOTONIC)
      return if kalan <= 0 || ham.bytesize > 16_384 || !s.wait_readable(kalan)
      ham << s.readpartial(4096)
    end
    istek, *baslik = ham.split("\r\n\r\n", 2)[0].split("\r\n")
    yontem, yol, = istek.split(" ")
    return yanit(s, "405 Method Not Allowed", "Yalnız GET") unless %w[GET HEAD].include?(yontem)
    _, anahtar, no, = yol.to_s.split("?")[0].split("/")
    return yanit(s, "404 Not Found", "Yok") unless anahtar == @anahtar
    govde = yontem == "GET"
    if no.nil?
      return yanit(s, "302 Found", "", "Location: #{adres(0)}") if @dosyalar.size == 1
      return yanit(s, "200 OK", sayfa, "Content-Type: text/html; charset=utf-8", govde: govde)
    end
    d = no.match?(/\A\d{1,6}\z/) && @dosyalar[no.to_i]
    return yanit(s, "404 Not Found", "Yok") unless d
    aralik = baslik.find { |b| b.match?(/\Arange:/i) }.to_s[/bytes=(\d*-\d*)\s*\z/, 1]
    gonder(s, d, aralik, govde)
  rescue EOFError, SystemCallError, IOError
    nil # karşı taraf kapattı
  ensure
    s.close rescue nil
  end

  private

  def adres(i) = "/#{@anahtar}/#{i}/#{ERB::Util.url_encode(File.basename(@dosyalar[i].ad))}"

  def yanit(s, durum, metin, *baslik, govde: true)
    baslik << "Content-Type: text/plain; charset=utf-8" if baslik.none? { |b| b.start_with?("Content-Type") }
    s.write("HTTP/1.1 #{durum}\r\n#{baslik.join("\r\n")}\r\nContent-Length: #{metin.bytesize}\r\n" \
            "Cache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\n\r\n")
    s.write(metin) if govde
  end

  def gonder(s, d, aralik, govde)
    File.open(d.yol, "rb") do |f|
      n = f.size
      bas, son = 0, n - 1
      if aralik && aralik != "-"
        a, b = aralik.split("-", 2)
        a.empty? ? bas = [n - b.to_i, 0].max : (bas = a.to_i; son = [b.to_i, son].min unless b.empty?)
        return yanit(s, "416 Range Not Satisfiable", "", "Content-Range: bytes */#{n}") if bas > son
      end
      ad = ERB::Util.url_encode(File.basename(d.ad))
      s.write("HTTP/1.1 #{aralik ? "206 Partial Content" : "200 OK"}\r\nContent-Type: application/octet-stream\r\n" \
              "Content-Length: #{son - bas + 1}\r\nAccept-Ranges: bytes\r\n" \
              "#{"Content-Range: bytes #{bas}-#{son}/#{n}\r\n" if aralik}" \
              "Content-Disposition: attachment; filename*=UTF-8''#{ad}\r\n" \
              "X-Content-Type-Options: nosniff\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n")
      return unless govde && n.positive?
      yazilan = IO.copy_stream(f, s, son - bas + 1, bas)
      puts "  \e[38;2;143;227;180m✓\e[0m #{s.peeraddr(false)[3]} indirdi: #{d.ad.inspect[1..-2]}" if yazilan == son - bas + 1 && son == n - 1
    end
  end

  def sayfa
    satir = @dosyalar.each_with_index.map do |d, i|
      b = File.size(d.yol) rescue 0
      "<a href=\"#{adres(i)}\"><span>#{CGI.escapeHTML(d.ad.scrub)}</span><small>#{boyut(b)}</small></a>"
    end
    <<~H
      <!doctype html><html lang="tr"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
      <title>paylas</title><style>body{background:#100f21;color:#e2dcff;font:16px system-ui;max-width:42rem;margin:auto;padding:1.5rem 1rem}
      h1{font-size:1.2rem;color:#c5a4ff}a{display:flex;justify-content:space-between;gap:1rem;padding:.9rem;margin:.4rem 0;background:#1c1a35;
      border-radius:.6rem;color:inherit;text-decoration:none}a:hover,a:focus{background:#2a2750}span{overflow-wrap:anywhere}small{color:#a9a3cc;white-space:nowrap}</style>
      <h1>#{@dosyalar.size} dosya</h1>#{satir.join("\n")}</html>
    H
  end
end

sure = 30
ip = nil
hedef = []
arg = ARGV.dup
until arg.empty?
  case a = arg.shift
  when "--sure"
    sure = Integer(arg.shift.to_s, 10, exception: false)
    abort "--sure 1 ile 1440 dakika arası olmalı" unless sure && (1..1440).cover?(sure)
  when "--ip" then ip = arg.shift or abort "--ip bir adres ister"
  when "-h", "--help" then puts YARDIM; exit
  when "--version" then puts "paylas #{SURUM}"; exit
  when "--" then hedef.concat(arg); arg.clear
  when /\A-./ then abort "Bilinmeyen seçenek: #{a}\n#{YARDIM}"
  else hedef << a
  end
end
if hedef.empty?
  puts YARDIM
  exit 2
end

$stdout.sync = true
dosyalar = topla(hedef)
abort "Paylaşılacak dosya yok." if dosyalar.empty?
ip ||= adres_bul
anahtar = SecureRandom.alphanumeric(12)
begin
  dinle = TCPServer.new(ip, 0) # yalnız bu ağ, boş bir kapı
rescue SystemCallError, SocketError => e
  abort "#{ip} açılamadı: #{e.message}"
end
adres = "http://#{ip}:#{dinle.addr[1]}/#{anahtar}"
puts "", QR.yaz(QR.kodla(adres)), "", "  \e[38;2;197;164;255m#{adres}\e[0m", ""
toplam = dosyalar.sum { |d| File.size(d.yol) }
puts "  #{dosyalar.size == 1 ? dosyalar[0].ad.inspect[1..-2] : "#{dosyalar.size} dosya"}, #{boyut(toplam)}"
puts "  Aynı Wi-Fi'da QR'ı okut. #{sure} dakika açık; kapatmak için Ctrl+C."

sunucu = Sunucu.new(dosyalar, anahtar)
%w[INT TERM].each { |s| trap(s) { puts "\n  Paylaşım kapandı."; exit!(0) } }
bitis = Process.clock_gettime(Process::CLOCK_MONOTONIC) + sure * 60
isler = []
while (kalan = bitis - Process.clock_gettime(Process::CLOCK_MONOTONIC)).positive?
  next unless dinle.wait_readable([kalan, 60].min)
  isler.select!(&:alive?)
  s = dinle.accept
  next s.close if isler.size >= 32
  isler << Thread.new(s) { |x| sunucu.karsila(x) }
end
dinle.close
isler.each(&:join) # süren indirme yarım kalmasın
puts "  Süre doldu, paylaşım kapandı."
