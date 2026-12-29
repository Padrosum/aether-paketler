#!/data/data/com.termux/files/usr/bin/ruby
16.times { |i| print "\e[48;5;#{i}m   \e[0m#{(i+1)%8==0 ? "\n" : ""}" }
