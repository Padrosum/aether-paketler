-- mehtap: Neovim'i telefon ekranına ve dokunmaya uydurur.
local M = {}
local renkler = require("mehtap.renkler")
local ayar = { ikon = nil, cubuk = true }
local ALCAK = 16 -- klavye açıkken kalan satır sayısı bunun altına iner
local kayit = vim.fn.stdpath("state") .. "/mehtap"

function M.gorunum(ad)
  renkler.uygula(ad)
  M.simdiki = ad
end

function M.degistir()
  local sira = { gece = "siyah", siyah = "gunes", gunes = "gece" }
  local ad = sira[M.simdiki] or "gece"
  vim.cmd.colorscheme(ad == "gece" and "mehtap" or "mehtap-" .. ad)
  vim.fn.mkdir(vim.fn.fnamemodify(kayit, ":h"), "p")
  pcall(vim.fn.writefile, { ad }, kayit)
end

local function kaydet()
  if vim.bo.buftype ~= "" then return end
  if vim.api.nvim_buf_get_name(0) == "" then
    vim.ui.input({ prompt = "Dosya adı: ", completion = "file" }, function(ad)
      if ad and ad ~= "" then vim.cmd.write(vim.fn.fnameescape(ad)) end
    end)
  else
    vim.cmd.write()
  end
end

-- Dosyadayken klasörünü, klasördeyken bir üstünü açar.
local function dosyalar()
  local ad = vim.api.nvim_buf_get_name(0):gsub("(.)/+$", "%1")
  local k = vim.fn.fnamemodify(ad, ":h")
  vim.cmd.edit(vim.fn.fnameescape(ad ~= "" and vim.fn.isdirectory(k) == 1 and k or vim.fn.getcwd()))
end

-- Fare açıkken Termux dokunuşu tıklama sayar ve klavyeyi açmaz.
local function klavye()
  if vim.o.mouse == "" then return end
  local eski = vim.o.mouse
  vim.o.mouse = ""
  vim.notify("Klavye için ekrana dokun")
  vim.defer_fn(function()
    if vim.o.mouse == "" then vim.o.mouse = eski end
    if vim.api.nvim_get_mode().mode ~= "c" then vim.cmd.echo("''") end
  end, 3000)
end

-- { simge, simgesiz karşılığı, iş }
M.tuslar = {
  { "\u{f0c7}", "Yaz", kaydet },
  { "\u{f0e2}", "Geri", function() vim.cmd("silent! undo") end },
  { "\u{f01e}", "İleri", function() vim.cmd("silent! redo") end },
  { "\u{f002}", "Ara", function() vim.cmd.stopinsert(); vim.api.nvim_feedkeys("/", "n", false) end },
  { "\u{f07b}", "Aç", dosyalar },
  { "\u{f11c}", "Klv", klavye },
  { "\u{f186}", "Renk", M.degistir },
}

function _G.mehtap_tus(no)
  vim.schedule(function()
    local ok, hata = pcall(M.tuslar[no][3])
    if not ok then vim.notify(tostring(hata):gsub("^.-(E%d+:)", "%1"), vim.log.levels.ERROR) end
    vim.cmd.redrawstatus()
  end)
end

local KIP = {
  n = { "N", "MehtapNormal" }, i = { "E", "MehtapEkle" }, R = { "D", "MehtapEkle" }, t = { "T", "MehtapEkle" }, c = { "K", "MehtapKomut" },
  v = { "S", "MehtapSecim" }, V = { "S", "MehtapSecim" }, ["\22"] = { "S", "MehtapSecim" }, s = { "S", "MehtapSecim" },
}

function M.cubuk()
  local kip = KIP[vim.api.nvim_get_mode().mode:sub(1, 1)] or KIP.n
  local genislik = vim.o.columns - 3
  local yazilar, toplam = {}, 0
  for i, t in ipairs(M.tuslar) do
    yazilar[i] = ayar.ikon and t[1] or t[2]
    toplam = toplam + vim.fn.strdisplaywidth(yazilar[i])
  end
  -- Parmak için: boş kalan bütün sütunlar düğmelere paylaştırılır.
  local bos = math.max(0, genislik - toplam)
  local p = { ("%%#%s# %s "):format(kip[2], kip[1]), "%#MehtapTus#" }
  for i, y in ipairs(yazilar) do
    local pay = math.floor(bos * i / #yazilar) - math.floor(bos * (i - 1) / #yazilar)
    local sol = math.floor(pay / 2)
    p[#p + 1] = ("%%%d@v:lua.mehtap_tus@%s%s%s%%X"):format(i, (" "):rep(sol), y, (" "):rep(pay - sol))
  end
  return table.concat(p)
end

function M.baslik()
  local b = vim.api.nvim_win_get_buf(vim.g.statusline_winid or 0)
  local ad = vim.api.nvim_buf_get_name(b)
  local kisa = vim.fn.fnamemodify(ad, ":~:.")
  ad = ad == "" and "adsız" or kisa ~= "" and kisa or vim.fn.fnamemodify(ad, ":~")
  local yer = math.max(8, vim.api.nvim_win_get_width(vim.g.statusline_winid or 0) - 18)
  if vim.fn.strdisplaywidth(ad) > yer then ad = vim.fn.pathshorten(ad) end
  local p = { " %<", (ad:gsub("%%", "%%%%")), vim.bo[b].modified and " %#MehtapKirli#●%*" or "", "%=" }
  local say = vim.diagnostic.count(b)
  if say[1] then p[#p + 1] = "%#DiagnosticError#" .. say[1] .. "H%* " end
  if say[2] then p[#p + 1] = "%#DiagnosticWarn#" .. say[2] .. "U%* " end
  p[#p + 1] = "%l:%c %P "
  return table.concat(p)
end

-- Klavye açılınca başlık gizlenir, yer yazıya kalır.
local function boyut()
  vim.o.winbar = vim.o.lines >= ALCAK and "%{%v:lua.require'mehtap'.baslik()%}" or ""
  vim.o.scrolloff = vim.o.lines >= ALCAK and 3 or 1
end

function M.setup(istek)
  ayar = vim.tbl_extend("force", ayar, istek or {})
  if ayar.ikon == nil then -- Termux'un kendi yazı tipinde simgeler yok
    ayar.ikon = vim.uv.fs_stat(vim.fn.expand("~/.termux/font.ttf")) ~= nil
  end
  local o = vim.o
  o.mouse = "a"
  o.mousescroll = "ver:1,hor:2" -- Termux parmağın geçtiği her satır için bir olay yollar
  o.number, o.relativenumber, o.numberwidth, o.signcolumn = true, false, 2, "number"
  o.wrap, o.linebreak, o.breakindent, o.showbreak = true, true, true, "↪ "
  o.showmode, o.ruler, o.showcmd = false, false, false
  o.cursorline = true
  vim.opt.shortmess:append("I")
  if vim.g.netrw_banner == nil then vim.g.netrw_banner = 0 end
  for tus, gorsel in pairs({ j = "gj", k = "gk", ["<Down>"] = "gj", ["<Up>"] = "gk" }) do
    if vim.fn.maparg(tus, "n") == "" then
      vim.keymap.set({ "n", "x" }, tus, function() return vim.v.count == 0 and gorsel or tus end, { expr = true, desc = "Görünen satırda gez" })
    end
  end

  local ad = ayar.gorunum
  if not ad then
    local ok, s = pcall(vim.fn.readfile, kayit)
    ad = ok and s[1] or "gece"
  end
  if not renkler.gorunum[ad] then ad = "gece" end
  vim.cmd.colorscheme(ad == "gece" and "mehtap" or "mehtap-" .. ad)

  if ayar.cubuk then
    o.laststatus = 3
    o.statusline = "%!v:lua.require'mehtap'.cubuk()"
    boyut()
    local grup = vim.api.nvim_create_augroup("mehtap", { clear = true })
    vim.api.nvim_create_autocmd("VimResized", { group = grup, callback = boyut })
    vim.api.nvim_create_autocmd("ModeChanged", { group = grup, callback = function() vim.cmd.redrawstatus() end })
  end
  vim.api.nvim_create_autocmd("FileType", {
    group = vim.api.nvim_create_augroup("mehtap_klasor", { clear = true }),
    pattern = { "directory", "netrw" },
    callback = function(o)
      vim.keymap.set("n", "<LeftRelease>", function()
        local m = vim.fn.getmousepos()
        local ic = m.winrow > (vim.o.winbar ~= "" and 1 or 0) and m.screenrow < vim.o.lines - vim.o.cmdheight -- başlık ve çubuk hariç
        if ic and m.winid == vim.api.nvim_get_current_win() and m.line > 0 then
          vim.api.nvim_feedkeys(vim.keycode("<CR>"), "m", false)
        end
      end, { buffer = o.buf, desc = "Dokununca aç" })
    end,
  })
  vim.api.nvim_create_user_command("Mehtap", M.degistir, { desc = "Görünümü değiştir: gece, siyah, güneş" })
end

return M
