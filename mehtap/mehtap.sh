#!/bin/sh
# mehtap ac|kapat|DOSYA...
yol=${PREFIX:-/usr}/share/mehtap
ek=${XDG_CONFIG_HOME:-$HOME/.config}/nvim/plugin/mehtap.lua
imza='-- mehtap ac yazdı; mehtap kapat siler.'
bizim() { [ "$(head -n 1 "$ek" 2>/dev/null)" = "$imza" ]; }
case ${1-} in
  ac)
    if [ -e "$ek" ] && ! bizim; then echo "Bu dosya mehtap'ın değil, dokunulmadı: $ek" >&2; exit 1; fi
    mkdir -p "${ek%/*}" && cat >"$ek" <<L || exit 1
$imza
local yol = "$yol"
if vim.uv.fs_stat(yol) then
  vim.opt.rtp:append(yol)
  require("mehtap").setup()
end
L
    echo "Açıldı. nvim artık mehtap ile başlar." ;;
  kapat)
    if [ ! -e "$ek" ]; then echo "Zaten kapalı."
    elif bizim; then rm "$ek" && echo "Kapandı."
    else echo "Bu dosya mehtap'ın değil, dokunulmadı: $ek" >&2; exit 1; fi ;;
  ''|-h|--help)
    cat <<'Y'
mehtap: Neovim için telefon teması

  mehtap ac        kalıcı aç
  mehtap kapat     kapat
  mehtap DOSYA     ayarına dokunmadan dene

Neovim içinde :Mehtap ya da çubuktaki ay: gece, siyah, güneş.
Klavye düğmesine basıp ekrana dokununca klavye açılır.
Aşağıdaki çubuk soldan sağa: kaydet, geri al, yinele, ara, dosyalar, klavye, renk.
Baştaki harf kiptir: N normal, E ekleme, S seçim, D değiştirme, K komut, T terminal.
Y
    ;;
  *) exec nvim --cmd "set rtp+=$yol" -c 'lua require("mehtap").setup()' -- "$@" ;;
esac
