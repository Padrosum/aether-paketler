complete -c ae -f
complete -c ae -n 'not string match -qr -- "^-[RQD]" (commandline -opc)[2]' -a '(ae -Pc 2>/dev/null)'
complete -c ae -n 'string match -qr -- "^-[RQD]" (commandline -opc)[2]' -a '(ae -Qq 2>/dev/null)'
complete -c ae -n 'string match -qr -- "^-[UB]" (commandline -opc)[2]' -F
