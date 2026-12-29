#!/data/data/com.termux/files/usr/bin/ruby
n = Integer(ARGV.first || '1500', exception: false)
abort 'Süre 1–86400 saniye olmalı' unless n && (1..86400).cover?(n)
$stdout.sync = true
n.downto(1) do |t|
  printf "\r  Odak   %02d:%02d", t/60, t%60
  sleep 1
end
puts "\r  Süre doldu.    \a"
