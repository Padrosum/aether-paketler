#!/usr/bin/env ruby
# SPDX-License-Identifier: GPL-3.0-or-later
# izle: Android'in root'suz izin verdiği kadar sistem izleyici.
# Android /proc/stat'ı ve başka uygulamaların süreçlerini gizler: işlemci yüzdesi yalnız Termux'un süreçleri içindir.
require 'io/console'
require 'io/wait'

YARDIM = <<~Y
  izle          canlı izler
  izle --bir    bir kez yazar ve çıkar

  ↑ ↓ ya da dokunma   süreç seç      x   seçileni kapat (iki kez x)
  s                   sırala: işlemci / bellek
  q                   çık
Y
PROC = ENV.fetch('IZLE_PROC', '/proc')
SYS = ENV.fetch('IZLE_SYS', '/sys')
MOR, MAVI, YAZI, SOLUK, YESIL, SARI, KIRMIZI, CIZGI =
  %w[197;164;255 131;149;253 226;220;255 111;106;150 143;227;180 255;211;138 255;125;156 74;69;112].map { |r| "\e[38;2;#{r}m" }
SIFIR = "\e[0m"

def oku(yol) = File.read(yol).scrub('?')

# Android'in vermediği bilgi hata değildir, o satır gösterilmez.
def dene
  yield
rescue SystemCallError, IOError, KeyError, NoMethodError
  nil
end

def boy(kb)
  kb >= 1_048_576 ? format('%.1f GB', kb / 1_048_576.0) : format('%d MB', kb / 1024)
end

def renk(oran) = oran > 0.85 ? KIRMIZI : oran > 0.6 ? SARI : YESIL

def cubuk(oran, en)
  dolu = (oran.clamp(0, 1) * en).round
  "#{renk(oran)}#{'━' * dolu}#{CIZGI}#{'─' * (en - dolu)}#{SIFIR}"
end

def egri(gecmis, en)
  s = gecmis.last(en).map { |o| "#{renk(o)}#{'▁▂▃▄▅▆▇█'[(o.clamp(0, 1) * 7).round]}" }.join
  "#{CIZGI}#{'▁' * [en - gecmis.size, 0].max}#{s}#{SIFIR}"
end

def bellek
  b = oku("#{PROC}/meminfo").scan(/^(\w+):\s+(\d+)/).to_h { |k, v| [k, v.to_i] }
  t = b.fetch('MemTotal')
  { toplam: t, dolu: t - b.fetch('MemAvailable'), takas: b['SwapTotal'].to_i, takas_dolu: b['SwapTotal'].to_i - b['SwapFree'].to_i }
end

def depo
  a = IO.popen(['df', '-Pk', Dir.home], err: File::NULL, &:read).lines.last.split
  { toplam: a[1].to_i, dolu: a[1].to_i - a[3].to_i }
end

# Çekirdeklerin o anki hızı; Android'de yük okunamaz, hız okunabilir.
def cekirdekler
  Dir["#{SYS}/devices/system/cpu/cpu[0-9]*/cpufreq"].sort_by { |d| d[/cpu(\d+)/, 1].to_i }.filter_map do |d|
    dene do
      simdi, ust = %w[scaling_cur_freq cpuinfo_max_freq].map { |f| oku("#{d}/#{f}").to_f }
      ust.positive? ? [simdi / ust, simdi / 1e6] : nil
    end
  end
end

def surecler
  Dir.children(PROC).grep(/\A\d+\z/).filter_map do |p|
    dene do
      s = oku("#{PROC}/#{p}/stat")
      a = s[(s.rindex(')') + 2)..].split
      komut = oku("#{PROC}/#{p}/cmdline").split("\0")
      komut.shift if komut.size > 1 && komut[0].end_with?('/linker64') # Android 10+ programları bununla açar
      next if komut.empty?
      ad = File.basename(komut[0]).delete_prefix('-')
      # Yorumlayıcıda asıl iş betiktir.
      if %w[bash sh fish ruby python python3 node].include?(ad) && komut[1] && !komut[1].start_with?('-')
        ad = "#{File.basename(komut[1])} (#{ad})"
      end
      { pid: p.to_i, ad: ad.gsub(/[[:cntrl:]]/, '?'), tik: a[11].to_i + a[12].to_i, kb: oku("#{PROC}/#{p}/status")[/^VmRSS:\s+(\d+)/, 1].to_i }
    end
  end
end

class Izle
  def initialize
    @sira = :cpu
    @gecmis = []
    @onceki = {}
    @an = nil
    @secili = nil
    @ilk = 0
    @cihaz = dene { IO.popen(%w[getprop ro.product.model], err: File::NULL, &:read).strip }.to_s
    @cihaz = dene { oku('/etc/hostname').strip }.to_s if @cihaz.empty?
  end

  # Termux:API uygulaması yoksa komut sonsuza dek bekler; bir kez cevap alınamazsa bir daha sorulmaz.
  def pil_baslat
    @pil_is = Thread.new do
      loop do
        c = dene { IO.popen(%w[timeout 6 termux-battery-status], err: File::NULL, &:read) }.to_s
        y = c[/"percentage":\s*(\d+)/, 1] or break
        @pil = { yuzde: y.to_i, isi: c[/"temperature":\s*([\d.]+)/, 1].to_f, sarj: c.match?(/"status":\s*"(CHARGING|FULL)"/) }
        sleep 30
      end
    end
  end

  def olc
    simdi = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    gecen = @an ? simdi - @an : nil
    @an = simdi
    @bellek = dene { bellek }
    @gecmis = (@gecmis << @bellek[:dolu].fdiv(@bellek[:toplam])).last(200) if @bellek
    if !@depo_an || simdi - @depo_an > 20
      @depo = dene { depo }
      @depo_an = simdi
    end
    @cekirdek = cekirdekler
    @surec = surecler.each do |s|
      once = @onceki[s[:pid]]
      s[:cpu] = gecen && once && s[:tik] >= once ? (s[:tik] - once) / gecen : 0.0 # saniyede 100 tik: yüzdeye eşit
    end
    @onceki = @surec.to_h { |s| [s[:pid], s[:tik]] }
    sirala
  end

  def sirala
    @surec.sort_by! { |s| @sira == :cpu ? [-s[:cpu], -s[:kb]] : [-s[:kb], -s[:cpu]] }
  end

  def satir(simge, ad, icerik) = "  #{MOR}#{simge}  #{ad.ljust(9)}#{SIFIR}#{icerik}"

  def ust(en)
    acik = Process.clock_gettime(Process::CLOCK_BOOTTIME).to_i
    cb = [[en - 36, 6].max, 24].min
    s = ["  \e[1m#{KIRMIZI}İZLE#{SIFIR}  #{YAZI}#{@cihaz[0, en - 28]}#{SOLUK}  #{acik / 86_400} gün #{acik / 3600 % 24} sa#{SIFIR}", '']
    if @bellek
      o = @bellek[:dolu].fdiv(@bellek[:toplam])
      s << satir("\uf233", 'Bellek', "#{cubuk(o, cb)} #{YAZI}#{boy(@bellek[:dolu])}#{SOLUK} / #{boy(@bellek[:toplam])}")
      s << "              #{egri(@gecmis, [en - 16, 60].min)}"
      if @bellek[:takas].positive?
        s << satir("\uf0ec", 'Takas', "#{cubuk(@bellek[:takas_dolu].fdiv(@bellek[:takas]), cb)} #{YAZI}#{boy(@bellek[:takas_dolu])}#{SOLUK} / #{boy(@bellek[:takas])}")
      end
    end
    if @depo && @depo[:toplam].positive?
      s << satir("\uf0a0", 'Depolama', "#{cubuk(@depo[:dolu].fdiv(@depo[:toplam]), cb)} #{YAZI}#{boy(@depo[:dolu])}#{SOLUK} / #{boy(@depo[:toplam])}")
    end
    unless @cekirdek.empty?
      c = @cekirdek.first(16).map { |o, _| "#{renk(o)}#{'▁▂▃▄▅▆▇█'[(o.clamp(0, 1) * 7).round]}" }.join(@cekirdek.size > 8 ? '' : ' ')
      s << satir("\uf2db", 'Hız', "#{c} #{SOLUK}#{format('%.1f', @cekirdek.map(&:last).max)} GHz")
    end
    if (p = @pil)
      s << satir(p[:sarj] ? "\uf0e7" : "\uf240", 'Pil', "#{p[:yuzde] < 20 ? KIRMIZI : YESIL}%#{p[:yuzde]}#{SOLUK} · #{p[:isi]}°C#{' · doluyor' if p[:sarj]}")
    end
    s << ''
    ok = ->(k) { @sira == k ? '▾' : ' ' }
    s << "  #{MAVI}#{'SÜREÇ'.ljust(en - 25)}#{"#{ok[:cpu]}İŞLEMCİ".rjust(9)}#{"#{ok[:kb]}BELLEK".rjust(10)}#{SIFIR}"
  end

  def surec_satiri(s, en)
    ad = s[:ad].length > en - 26 ? "#{s[:ad][0, en - 27]}…" : s[:ad]
    r = s[:cpu] >= 50 ? KIRMIZI : s[:cpu] >= 10 ? SARI : SOLUK
    sec = s[:pid] == @secili
    "#{sec ? "\e[48;2;42;38;76m#{MOR}▌ " : '  '}#{YAZI}#{ad.ljust(en - 25)}#{r}#{format('%8.1f%%', s[:cpu])}#{YAZI}#{boy(s[:kb]).rjust(10)}#{SIFIR}"
  end

  def ciz
    boyut = IO.console&.winsize || [24, 45]
    sat = boyut[0]
    en = [boyut[1], 90].min
    return print("\e[H\e[2JEkran çok dar") if en < 34 || sat < 14
    ust = ust(en)
    yer = sat - ust.size - 2
    i = @surec.index { |s| s[:pid] == @secili }
    @secili = nil unless i
    @ilk = i ? @ilk.clamp([i - yer + 1, 0].max, i) : 0
    @ust_boy = ust.size
    liste = @surec[@ilk, yer].map { |s| surec_satiri(s, en) }
    alt = @mesaj || "#{MAVI}x#{SOLUK} kapat  #{MAVI}s#{SOLUK} sırala  #{MAVI}q#{SOLUK} çık   #{@surec.size} süreç"
    print "\e[H", (ust + liste).map { |x| "#{x}\e[K\r\n" }.join, "\e[J\e[#{sat};1H  #{alt}#{SIFIR}\e[K"
  end

  def sec(yon)
    i = @surec.index { |s| s[:pid] == @secili }
    @secili = @surec[i ? (i + yon).clamp(0, @surec.size - 1) : 0]&.fetch(:pid)
  end

  def kapat
    s = @surec.find { |x| x[:pid] == @secili }
    return @mesaj = "#{SARI}Önce bir süreç seç." unless s
    if @onay == s[:pid]
      Process.kill(:TERM, s[:pid])
      @mesaj = "#{YESIL}#{s[:ad]} kapatılıyor."
      @onay = nil
    else
      @onay = s[:pid]
      @mesaj = "#{SARI}#{s[:ad][0, 20]} kapansın mı? Yine x"
    end
  rescue SystemCallError => e
    @onay = nil
    @mesaj = "#{KIRMIZI}Kapatılamadı: #{e.class.name.split('::').last}"
  end

  def tus(t)
    @mesaj = nil
    @onay = nil unless t == 'x'
    case t
    when 'q', "\u0003", "\e" then return false
    when 's' then @sira = @sira == :cpu ? :kb : :cpu; sirala
    when 'x' then kapat
    when "\e[A", "\eOA", 'k', /\A\e\[<64;/ then sec(-1)
    when "\e[B", "\eOB", 'j', /\A\e\[<65;/ then sec(1)
    when /\A\e\[<0;\d+;(\d+)M/
      i = $1.to_i - 1 - @ust_boy
      @secili = @surec[@ilk + i][:pid] if i >= 0 && @surec[@ilk + i]
    end
    true
  end

  def bir_kez
    olc
    sleep 0.5
    olc
    en = [IO.console&.winsize&.last || 60, 34].max.clamp(34, 90)
    s = ust(en) + @surec.first(15).map { |x| surec_satiri(x, en) }
    s = s.map { |x| x.gsub(/\e\[[\d;]*m/, '') } unless $stdout.tty?
    puts s
  end

  def canli
    pil_baslat
    olc
    IO.console.raw do
      print "\e[?1049h\e[?25l\e[?1000h\e[?1006h"
      son = 0
      loop do
        simdi = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        if simdi - son >= 1.5
          olc
          son = simdi
        end
        ciz
        next unless $stdin.wait_readable([son + 1.5 - simdi, 0.05].max)
        g = $stdin.readpartial(256)
        break unless g.scan(/\e\[<[\d;]+[Mm]|\e[\[O][A-Z]|\e|[^\e]/).all? { |t| tus(t) }
      end
    end
  rescue EOFError, Errno::EIO
    nil # pencere kapandı
  ensure
    print "\e[?1006l\e[?1000l\e[?25h\e[?1049l"
  end
end

Signal.trap(:TERM) { exit }
Signal.trap(:HUP) { exit }
case ARGV
when [] then $stdin.tty? && $stdout.tty? ? Izle.new.canli : Izle.new.bir_kez
when ['--bir'] then Izle.new.bir_kez
when ['-h'], ['--help'], ['--yardım'], ['--version'] then puts YARDIM
else warn YARDIM; exit 2
end
