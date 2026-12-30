complete -c ajan -n '__fish_is_nth_token 1' -f -a '(ajan --adlar 2>/dev/null)'
complete -c ajan -n '__fish_is_nth_token 1' -f -a 'yardım\t"Kılavuzu açar" kontrol\t"Kurulumu dener"'
complete -c ajan -n '__fish_is_nth_token 2; and __fish_seen_subcommand_from yardım yardim' -f -a '(ajan --adlar 2>/dev/null)'
