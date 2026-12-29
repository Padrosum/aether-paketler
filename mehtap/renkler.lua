-- mehtap: üç görünüm. gece (Luna), siyah (OLED), gunes (dışarıda okunur, açık).
local M = {}

local gece = {
  zemin = "#100f21", yuzey = "#1c1a35", secim = "#39345f", cizgi = "#4a4570",
  yazi = "#e2dcff", soluk = "#aca5d6", mor = "#c5a4ff", mavi = "#a5b2ff", yesil = "#8fe3b4",
  sari = "#ffd38a", kirmizi = "#ff9db4", turkuaz = "#7fd6f0", ekle = "#1b3a33", sil = "#45203a", degis = "#2b2f5c",
}
M.gorunum = {
  gece = gece,
  siyah = vim.tbl_extend("force", gece, { zemin = "#000000", yuzey = "#15132a", yazi = "#ece8ff" }),
  gunes = {
    zemin = "#ffffff", yuzey = "#eeeafa", secim = "#d3c8f7", cizgi = "#8e86b5",
    yazi = "#15122b", soluk = "#544d78", mor = "#5b2bb0", mavi = "#2338a8", yesil = "#0b5a35",
    sari = "#704300", kirmizi = "#a3123f", turkuaz = "#0a5270", ekle = "#d2f2e0", sil = "#fbd9e2", degis = "#dde2ff",
  },
}

function M.uygula(ad)
  local r = assert(M.gorunum[ad], "mehtap: böyle bir görünüm yok: " .. tostring(ad))
  vim.cmd("highlight clear")
  vim.o.background = ad == "gunes" and "light" or "dark"
  vim.o.termguicolors = true
  vim.g.colors_name = ad == "gece" and "mehtap" or "mehtap-" .. ad

  local g = {
    Normal = { fg = r.yazi, bg = r.zemin }, NormalFloat = { fg = r.yazi, bg = r.yuzey }, FloatBorder = { fg = r.cizgi, bg = r.yuzey },
    LineNr = { fg = r.soluk }, CursorLineNr = { fg = r.mor, bg = r.yuzey, bold = true }, CursorLine = { bg = r.yuzey },
    SignColumn = { bg = r.zemin }, Visual = { bg = r.secim }, NonText = { fg = r.cizgi }, Whitespace = { fg = r.cizgi },
    WinSeparator = { fg = r.cizgi }, Folded = { fg = r.soluk, bg = r.yuzey }, ColorColumn = { bg = r.yuzey },
    Search = { fg = r.zemin, bg = r.sari }, CurSearch = { fg = r.zemin, bg = r.mor, bold = true }, IncSearch = { link = "CurSearch" },
    MatchParen = { fg = r.sari, bg = r.secim, bold = true }, Directory = { fg = r.mavi }, Title = { fg = r.mor, bold = true },
    StatusLine = { fg = r.yazi, bg = r.yuzey }, StatusLineNC = { fg = r.soluk, bg = r.yuzey },
    WinBar = { fg = r.yazi, bg = r.zemin }, WinBarNC = { fg = r.soluk, bg = r.zemin },
    TabLine = { fg = r.soluk, bg = r.yuzey }, TabLineSel = { fg = r.zemin, bg = r.mor, bold = true }, TabLineFill = { bg = r.yuzey },
    Pmenu = { fg = r.yazi, bg = r.yuzey }, PmenuSel = { fg = r.zemin, bg = r.mor }, PmenuSbar = { bg = r.yuzey }, PmenuThumb = { bg = r.cizgi },
    ErrorMsg = { fg = r.kirmizi }, WarningMsg = { fg = r.sari }, MoreMsg = { fg = r.yesil }, Question = { fg = r.mavi }, ModeMsg = { fg = r.soluk },
    DiffAdd = { bg = r.ekle }, DiffDelete = { bg = r.sil }, DiffChange = { bg = r.degis }, DiffText = { bg = r.secim, bold = true },
    Added = { fg = r.yesil }, Removed = { fg = r.kirmizi }, Changed = { fg = r.mavi },

    Comment = { fg = r.soluk, italic = true }, Constant = { fg = r.sari }, String = { fg = r.yesil }, Identifier = { fg = r.yazi },
    Function = { fg = r.mavi }, Statement = { fg = r.mor }, Operator = { fg = r.soluk }, Delimiter = { fg = r.soluk },
    PreProc = { fg = r.turkuaz }, Type = { fg = r.turkuaz }, Special = { fg = r.kirmizi }, Underlined = { fg = r.mavi, underline = true },
    Error = { fg = r.kirmizi, bold = true }, Todo = { fg = r.zemin, bg = r.sari, bold = true },
    ["@variable"] = { fg = r.yazi }, ["@variable.builtin"] = { fg = r.kirmizi }, ["@property"] = { fg = r.turkuaz },
    ["@markup.heading"] = { link = "Title" }, ["@markup.link"] = { link = "Underlined" }, ["@markup.raw"] = { fg = r.yesil },

    MehtapTus = { fg = r.mor, bg = r.yuzey, bold = true }, MehtapKirli = { fg = r.sari, bg = r.zemin, bold = true },
    MehtapNormal = { fg = r.zemin, bg = r.mor, bold = true }, MehtapEkle = { fg = r.zemin, bg = r.yesil, bold = true },
    MehtapSecim = { fg = r.zemin, bg = r.sari, bold = true }, MehtapKomut = { fg = r.zemin, bg = r.turkuaz, bold = true },
  }
  for tur, renk in pairs({ Error = r.kirmizi, Warn = r.sari, Info = r.mavi, Hint = r.turkuaz, Ok = r.yesil }) do
    g["Diagnostic" .. tur] = { fg = renk }
    g["DiagnosticUnderline" .. tur] = { sp = renk, underline = true }
  end
  for tur, renk in pairs({ SpellBad = r.kirmizi, SpellCap = r.sari, SpellRare = r.mor, SpellLocal = r.turkuaz }) do
    g[tur] = { sp = renk, underline = true }
  end
  for grup, deger in pairs(g) do vim.api.nvim_set_hl(0, grup, deger) end

  local t = { r.yuzey, r.kirmizi, r.yesil, r.sari, r.mavi, r.mor, r.turkuaz, r.yazi }
  if ad == "gunes" then t[1], t[8] = r.yazi, r.cizgi end
  for i = 0, 15 do vim.g["terminal_color_" .. i] = i == 8 and r.soluk or t[i % 8 + 1] end
end

return M
