-- Right-click a step in the journal: the quest as its quest giver would show it. Text, objective, rewards, XP and reputation,
-- laid out like the game's own quest window (but its own frames: the game's read the quest that's open with an NPC).
-- The game only has a quest's description for quests in my log or offered to me. Those are remembered in my settings, and
-- someone in the group who has one sends it to whoever asks: T = who has it, X = the answer in parts.
local ns = select(2, ...)   -- filled by QuestDM.lua and Matrix.lua

local WIDTH, HEIGHT, WIDE, LEFT = 338, 496, 275, 10
local MOST_BYTES, MOST_PARTS, PIECE = 3000, 16, 228   -- a message holds 255 with its header
local MISSING = "The game only shows this text to someone who has the quest or is offered it. It fills in here once you, or someone in your group with Quest DM, has seen it. To see most of them right away, install the addon LibQuestDB."
local FAILED = "The game didn't send the rewards. Close and right-click again to retry."

local D            -- the window
local shown        -- what's in it: { id, at, loaded, failed, items = { [itemID] = asked for } }
local spare = {}   -- if the settings aren't there
local render

local function global(name) return rawget(_G, name) end   -- for things that may not exist
local function secret(v) local f = global("issecretvalue") return f and f(v) or false end
local function passed(good, ...) if good then return ... end end
local function try(f, ...) if type(f) == "function" then return passed(pcall(f, ...)) end end
local function api(space, name, ...) local s = global(space) if s then return try(s[name], ...) end end
local function str(v) if not secret(v) and type(v) == "string" and v ~= "" then return v end end
local function num(v) if not secret(v) and type(v) == "number" then return v end end
local function now() return try(global("GetTime")) or 0 end

---------------------------------------------------------------------------------------------------
-- quest texts: remembered without my name in them, shown with the reader's
---------------------------------------------------------------------------------------------------
local function locale() local l = str(try(global("GetLocale"))) return l and l:match("^%l%l%u%u$") or "enUS" end
local function store(loc)
  local db = ns.db or spare
  db.text = db.text or {}
  db.text[loc] = db.text[loc] or {}
  return db.text[loc]
end
local function myName()
  local first, last = try(global("UnitName"), "player")
  return str(first), str(last)
end

local function letter(s, i)   -- part of a word? Bytes above 127 are letters with accents, except the game's dashes and quotes
  local c = i >= 1 and s:byte(i)
  if not c then return false end
  if c < 128 then return s:sub(i, i):match("%w") ~= nil end
  return not (c == 226 or i > 2 and (s:byte(i - 1) == 226 or s:byte(i - 2) == 226))
end
local function swap(s, word, by)   -- whole words only
  if not word or #word < 2 then return s end
  local out, from, at = {}, 1, 1
  while true do
    local a, b = s:find(word, at, true)
    if not a then break end
    if not letter(s, a - 1) and not letter(s, b + 1) then
      out[#out + 1] = s:sub(from, a - 1) .. by
      from = b + 1
    end
    at = b + 1
  end
  out[#out + 1] = s:sub(from)
  return table.concat(out)
end
local function hide(s)
  if not s then return nil end
  local first, last = myName()
  if first and last then s = swap(s, first .. " " .. last, "\001N \001L") end
  return swap(s, first, "\001N")
end
local function reveal(s)
  if not s then return nil end
  local first, last = myName()
  return (s:gsub("\001N", function() return first or "" end):gsub(" ?\001L", function(x) return last and x:gsub("\001L", function() return last end) or "" end))
end

local function fromLog(id)   -- description and objective of a quest in my own log, and where it is in it
  local i = num(api("C_QuestLog", "GetLogIndexForQuestID", id))
  if not i then return nil end
  local d, o = try(global("GetQuestLogQuestText"), i)
  return str(d), str(o), i
end
local function fromJournal(id)   -- the dungeon journal addon keeps the ones it saw too. Only read
  local j = global("ForeverDungeonJournal_NS")
  if type(j) ~= "table" then return nil end
  local o, d = try(j.LearnedQuestText, id)
  return str(d), str(o)
end

local function fromLibrary(id)   -- the addon LibQuestDB has most of them, if it's installed. Only read, nothing of it is kept or sent
  local stub = global("LibStub")
  local lib = stub and try(stub.GetLibrary, stub, "LibQuestDB-1.0", true)
  local t = type(lib) == "table" and try(lib.GetQuestText, lib, id)
  if type(t) ~= "table" then return nil end
  local female = try(global("UnitSex"), "player") == 3
  local words = { N = myName(), C = str(try(global("UnitClass"), "player")), R = str(try(global("UnitRace"), "player")), B = "\n" }
  local function fill(x)
    x = str(x)
    if not x then return nil end
    x = x:gsub("%$[Gg]%s*([^:;$]*):([^;$]*);", function(m, f) return female and f or m end)
    return str((x:gsub("%$([NnCcRrBb])", function(c) return words[c:upper()] or "" end)):match("^%s*(.-)%s*$"))
  end
  return fill(t.details), fill(t.objectives)
end

local function keep(id, d, o, over)
  d, o = str(d), str(o)
  if not (id and d) then return end
  local t = store(locale())
  if over or not t[id] then t[id] = { d = hide(d), o = hide(o) } end
end

function ns.learnOffered()   -- a quest is being offered to me
  local id = num(try(global("GetQuestID")))
  if id and id > 0 then keep(id, try(global("GetQuestText")), try(global("GetObjectiveText")), true) end
end

local learning = false
local function learn(from)   -- my log, a few milliseconds at a time
  local clock = global("GetTimePreciseSec")
  local start, i, n = clock and clock(), from or 1, num(api("C_QuestLog", "GetNumQuestLogEntries")) or 0
  local t = store(locale())
  while i <= n do
    local q = api("C_QuestLog", "GetInfo", i)
    if q and not q.isHeader and num(q.questID) and q.questID > 0 and not t[q.questID] then keep(q.questID, try(global("GetQuestLogQuestText"), i)) end
    i = i + 1
    if start and i <= n and (clock() - start) * 1000 >= 3 then return C_Timer.After(0, function() learn(i) end) end
  end
  learning = false
end
local function learnSoon()
  if learning then return end
  learning = true
  C_Timer.After(1, function() learn() end)
end

-- the description I have, without names: from the log, my store or the dungeon journal. Another language: only my store
local function have(loc, id)
  local mine = loc == locale()
  if mine then
    local d, o = fromLog(id)
    if d then return hide(d), hide(o) end
  end
  local t = store(loc)[id]
  if t and t.d then return t.d, t.o end
  if mine then
    local d, o = fromJournal(id)
    if d then return hide(d), hide(o) end
  end
end

---------------------------------------------------------------------------------------------------
-- asking the group, and answering
---------------------------------------------------------------------------------------------------
local asked, mineAsked, answered, waiting, parts = {}, {}, {}, {}, {}   -- by "<id>:<locale>", parts by sender too
local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"
local function b36(n)
  local s = ""
  repeat local d = n % 36 s = DIGITS:sub(d + 1, d + 1) .. s n = (n - d) / 36 until n == 0
  return s
end
local function questID(x) return #x < 6 and tonumber(x, 36) or nil end

local function cut(s, n)   -- the first n bytes, without splitting a letter
  if #s <= n then return #s end
  while n > 0 and s:byte(n + 1) >= 128 and s:byte(n + 1) < 192 do n = n - 1 end
  return n
end
local function escape(s)
  return (s:gsub("\t", " "):gsub("[|\r]", ""):gsub("\\", "\\\\"):gsub("\n", "\\n"):gsub("\001N", "\\N"):gsub("\001L", "\\L"):gsub("%c", ""))
end
local function pack(d, o)
  d, o = escape(d), escape(o or "")
  if #o > 1000 then o = o:sub(1, cut(o, 1000)):gsub("\\+$", "") end
  local room = MOST_BYTES - #o - 2
  if #d > room then
    d = d:sub(1, cut(d, room))
    if #d:match("\\*$") % 2 == 1 then d = d:sub(1, -2) end
  end
  return d .. "\\o" .. o
end
local BACK = { ["\\"] = "\\", n = "\n", N = "\001N", L = "\001L", o = "\002" }
local function unpackText(s)   -- nil when it isn't what Quest DM sends
  if #s > MOST_BYTES or s:find("%c") then return nil end
  local bad = false
  s = s:gsub("|", ""):gsub("\\(.?)", function(c) if not BACK[c] then bad = true end return BACK[c] or "" end)
  local d, o = s:match("^([^\002]*)\002([^\002]*)$")
  if bad or not d or d == "" then return nil end
  return d, o ~= "" and o or nil
end

local function answer(id, loc, key)
  local d, o = have(loc, id)
  if not d then return end
  answered[key] = now()
  local s, out = pack(d, o), {}
  while s ~= "" do
    local n = cut(s, PIECE)
    if n == 0 then n = PIECE end
    out[#out + 1], s = s:sub(1, n), s:sub(n + 1)
  end
  if #out > MOST_PARTS then return end
  for i, p in ipairs(out) do ns.send("X", b36(id) .. ":" .. loc .. ":" .. i .. ":" .. #out .. ":" .. p) end
end

local function wanted(_, _, body)   -- T
  local x, loc = body:match("^([0-9a-z]+):(%l%l%u%u)$")
  local id = x and questID(x)
  if not id then return end
  local key = id .. ":" .. loc
  asked[key] = now()
  if waiting[key] or now() - (answered[key] or -100) < 60 or not have(loc, id) then return end
  local mine = {}
  waiting[key] = mine
  C_Timer.After(.3 + math.random() * 1.2, function()
    if waiting[key] ~= mine then return end   -- someone else was quicker
    waiting[key] = nil
    answer(id, loc, key)
  end)
end

local function heard(_, k, body)   -- X
  local x, loc, i, n, piece = body:match("^([0-9a-z]+):(%l%l%u%u):(%d+):(%d+):(.*)$")
  local id = x and questID(x)
  i, n = tonumber(i), tonumber(n)
  if not id or i < 1 or n < 1 or i > n or n > MOST_PARTS or #piece > 240 then return end
  local key, at = id .. ":" .. loc, now()
  waiting[key], answered[key] = nil, at
  for who, b in pairs(parts) do if at - b.at > 30 then parts[who] = nil end end
  local who = k .. "/" .. key
  local b = parts[who]
  if not b then
    if at - math.max(asked[key] or -100, mineAsked[key] or -100) > 60 or store(loc)[id] then return end
    b = { at = at, n = n, got = 0, size = 0 }
    parts[who] = b
  end
  if b.n ~= n then parts[who] = nil return end
  if b[i] then return end
  b[i], b.got, b.size = piece, b.got + 1, b.size + #piece
  if b.size > MOST_BYTES then parts[who] = nil return end
  if b.got < n then return end
  parts[who] = nil
  local d, o = unpackText(table.concat(b, "", 1, n))
  if not d or store(loc)[id] then return end
  store(loc)[id] = { d = d, o = o }
  if shown and shown.id == id then render() end
end
if ns.on then ns.on.T, ns.on.X = wanted, heard end

local function ask(id)
  local loc = locale()
  local key = id .. ":" .. loc
  if not ns.send or not try(global("IsInGroup")) or have(loc, id) or fromLibrary(id) or now() - (mineAsked[key] or -100) < 60 then return end
  mineAsked[key] = now()
  ns.send("T", b36(id) .. ":" .. loc)
end

---------------------------------------------------------------------------------------------------
-- the rewards, as the game knows them
---------------------------------------------------------------------------------------------------
local function known(id)   -- the game says so, or it answered my request: it may say no for a quest without item rewards
  if shown and shown.id == id and shown.loaded then return true end
  local f = global("HaveQuestRewardData")
  return f and try(f, id) and true or false
end

local function item(kind, i, id)   -- kind = "Reward" or "Choice"
  local name, texture, count, quality, usable, itemID = try(global("GetQuestLog" .. kind .. "Info"), i, id)
  local e = { name = str(name), texture = not secret(texture) and texture or nil, count = num(count) or 1, quality = num(quality), usable = usable, itemID = num(itemID) }
  if e.itemID and (not e.name or not e.quality or e.quality < 0) then
    local n, _, q, _, _, _, _, _, _, t = api("C_Item", "GetItemInfo", e.itemID)
    if str(n) then e.name, e.quality, e.texture = n, num(q), e.texture or t
    else
      e.quality = nil
      if not shown.items[e.itemID] then shown.items[e.itemID] = true api("C_Item", "RequestLoadItemDataByID", e.itemID) end
    end
  end
  return e
end

local function rewards(id)   -- nil = not known (yet)
  local n = num(try(global("GetNumQuestLogRewards"), id))
  local c = num(try(global("GetNumQuestLogChoices"), id))
  if not (n and c and known(id)) then return nil end
  local r = { choices = {}, items = {}, spells = {}, currencies = {} }
  for i = 1, c do r.choices[i] = item("Choice", i, id) end
  for i = 1, n do r.items[i] = item("Reward", i, id) end
  r.money, r.xp = num(try(global("GetQuestLogRewardMoney"), id)) or 0, num((try(global("GetQuestLogRewardXP"), id))) or 0
  for _, spell in ipairs(api("C_QuestInfoSystem", "GetQuestRewardSpells", id) or {}) do
    local s = num(spell) and api("C_QuestInfoSystem", "GetQuestRewardSpellInfo", id, spell)
    if s and str(s.name) then r.spells[#r.spells + 1] = { name = s.name, texture = s.texture, count = 1, spellID = spell } end
  end
  for _, x in ipairs(api("C_QuestLog", "GetQuestRewardCurrencies", id) or {}) do
    if str(x.name) then r.currencies[#r.currencies + 1] = { name = x.name, texture = x.texture, count = num(x.totalRewardAmount) or 1, quality = num(x.quality), currencyID = num(x.currencyID) } end
  end
  return r
end

local function faction(id)
  local f = api("C_Reputation", "GetFactionDataByID", id)
  return type(f) == "table" and str(f.name) or nil
end

---------------------------------------------------------------------------------------------------
-- item buttons, like the game's quest rewards
---------------------------------------------------------------------------------------------------
local over   -- the button under the mouse

local function link(e) if e.itemID then return (select(2, api("C_Item", "GetItemInfo", e.itemID))) end end
local function tip(b)
  local e = b.reward
  if not e then return end
  over = b
  GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
  if e.spellID then GameTooltip:SetSpellByID(e.spellID)
  elseif e.itemID then
    local l = link(e)
    if l then GameTooltip:SetHyperlink(l) else GameTooltip:SetItemByID(e.itemID) end
    if try(global("IsShiftKeyDown")) or api("C_CVar", "GetCVarBool", "alwaysCompareItems") then try(global("GameTooltip_ShowCompareItem"), GameTooltip) end
  else GameTooltip:SetText(e.name or "") end
  GameTooltip:Show()
end
local function untip() over = nil GameTooltip:Hide() end

local function newButton()
  local b = CreateFrame("Button", nil, D.content, "LargeItemButtonTemplate")
  b:SetScript("OnEnter", tip)
  b:SetScript("OnLeave", untip)
  b:SetScript("OnClick", function(self)   -- shift = link it, ctrl = dressing room. The game decides
    local l = self.reward and link(self.reward)
    if l then try(global("HandleModifiedItemClick"), l) end
  end)
  return b
end

---------------------------------------------------------------------------------------------------
-- the page
---------------------------------------------------------------------------------------------------
local function colours()
  local contrast = global("QuestTextContrast")
  local light = contrast and try(contrast.UseLightText) and true or false
  local text, title = try(global("GetMaterialTextColors"), light and "Stone" or "Parchment")
  local c = { text = type(text) == "table" and text or { .18, .12, .06 }, title = type(title) == "table" and title or { 0, 0, 0 },
    gray = light and { .65, .62, .55 } or { .36, .3, .22 }, bad = light and { 1, .35, .3 } or { .6, .05, 0 } }
  return c, contrast and str(try(contrast.GetDefaultBackgroundAtlas)) or "QuestBG-Parchment"
end

local y, used, buttons = 0, {}, 0   -- where the next thing goes, and what of the pools is taken
local function words(font, text, gap, colour, x, width)
  local pool = D.strings[font] or {}
  D.strings[font] = pool
  local i = (used[font] or 0) + 1
  used[font] = i
  local s = pool[i]
  if not s then
    s = D.content:CreateFontString(nil, "ARTWORK", font)
    s:SetJustifyH("LEFT")
    s:SetWordWrap(true)
    pool[i] = s
  end
  s:SetWidth(width or WIDE)
  s:SetText(text)
  if colour then s:SetTextColor(colour[1], colour[2], colour[3]) end
  s:ClearAllPoints()
  y = y + (gap or 0)
  s:SetPoint("TOPLEFT", D.content, "TOPLEFT", x or LEFT, -y)
  s:Show()
  y = y + s:GetStringHeight()
  return s
end
local function beside(s, font, text, colour)   -- on the same line, after s
  local top = y
  local t = words(font, text, 0, colour, LEFT, 170)
  t:ClearAllPoints()
  t:SetPoint("LEFT", s, "LEFT", s:GetUnboundedStringWidth() + 15, 0)
  y = top
  return t
end

local function grid(list, gap)   -- two per row
  y = y + gap
  for i, e in ipairs(list) do
    buttons = buttons + 1
    local b = D.buttons[buttons] or newButton()
    D.buttons[buttons] = b
    b.reward = e
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", D.content, "TOPLEFT", LEFT + (i - 1) % 2 * 148, -y)
    b.Icon:SetTexture(e.texture or "Interface\\Icons\\INV_Misc_QuestionMark")
    if e.itemID and e.usable == false then b.Icon:SetVertexColor(.9, 0, 0) else b.Icon:SetVertexColor(1, 1, 1) end
    b.Count:SetText(e.count > 1 and e.count or "")
    b.Name:SetText(e.name or "Loading...")
    try(global("SetItemButtonQuality"), b, e.quality, e.itemID)
    local r, g, bl = 1, 1, 1
    if e.quality then
      local cr, cg, cb = api("C_Item", "GetItemQualityColor", e.quality)
      local all = global("ITEM_QUALITY_COLORS")
      if not cr and all and all[e.quality] then cr, cg, cb = all[e.quality].r, all[e.quality].g, all[e.quality].b end
      if cr then r, g, bl = cr, cg, cb end
    end
    b.Name:SetTextColor(r, g, bl)
    b:Show()
    if i % 2 == 0 or i == #list then y = y + 41 + (i < #list and 2 or 0) end
  end
end

local function said(name, english) return str(global(name)) or english end

function render()
  if not (D and shown and D:IsShown()) then return end
  local id = shown.id
  local q = ns.questInfo(id)
  local c, atlas = colours()
  D.bg:SetAtlas(atlas, true)
  D:SetTitle(q.from or q.title)
  y, used, buttons = 10, {}, 0
  for _, pool in pairs(D.strings) do for _, s in ipairs(pool) do s:Hide() end end
  for _, b in ipairs(D.buttons) do b:Hide() end

  words("QuestTitleFont", q.title, 0, c.title)
  if q.level > 0 then words("QuestFontNormalSmall", "Level " .. q.level .. (q.need > 0 and " (from " .. q.need .. ")" or ""), 3, c.gray) end
  local d, o, index = fromLog(id)
  local saved = store(locale())[id]
  local jd, jo
  if not (d or saved) then jd, jo = fromJournal(id) end
  if not (d or saved or jd) then
    local ld, lo = fromLibrary(id)
    jd, jo = ld, jo or lo
  end
  d = d or saved and reveal(saved.d) or jd
  o = o or saved and reveal(saved.o) or jo or q.objective
  if d then words("QuestFont", d, 7, c.text) else words("QuestFontNormalSmall", MISSING, 7, c.gray) end

  local progress = index and api("C_QuestLog", "GetQuestObjectives", id) or {}
  if o or #progress > 0 then
    words("QuestTitleFont", said("QUEST_OBJECTIVES", "Quest Objectives"), 15, c.title)
    if o then words("QuestFont", o, 5, c.text) end
    local gap = 8
    for _, x in ipairs(progress) do
      if str(x.text) then words("QuestFontNormalSmall", "- " .. x.text, gap, x.finished and c.gray or c.text) gap = 2 end
    end
  end
  if q.to then words("QuestFont", "Turn in to " .. q.to, 10, c.text) end

  local r = rewards(id)
  local xp = r and r.xp > 0 and r.xp or q.xp
  local rep = {}
  for _, x in ipairs(q.rep) do
    local name = faction(x[1])
    local n = x[2] < 0 and math.ceil(x[2]) or math.floor(x[2])   -- the other cities get a share, such as 12.5
    if name and n ~= 0 then rep[#rep + 1] = { (n > 0 and "+" or "") .. n .. " " .. name, n < 0 } end
  end
  local fixed = r and (#r.items > 0 or #r.spells > 0 or r.money > 0)
  if not r or fixed or #r.choices > 0 or #r.currencies > 0 or (xp or 0) > 0 or #rep > 0 then
    words("QuestTitleFont", said("QUEST_REWARDS", "Rewards"), 15, c.title)
    if not r then words("QuestFont", shown.failed and FAILED or "Loading...", 5, c.text) end
    if r and #r.choices > 0 then
      words("QuestFont", #r.choices == 1 and said("REWARD_ITEMS_ONLY", "You will receive:") or said("REWARD_CHOICES", "You will be able to choose one of these rewards:"), 5, c.text)
      grid(r.choices, 5)
    end
    if fixed or (xp or 0) > 0 then
      local also = r and (#r.choices > 0)
      words("QuestFont", also and said("REWARD_ITEMS", "You will also receive:") or said("REWARD_ITEMS_ONLY", "You will receive:"), 5, c.text)
    end
    if r then
      grid(r.items, #r.items > 0 and 5 or 0)
      grid(r.spells, #r.spells > 0 and (#r.items > 0 and 2 or 5) or 0)
      if r.money > 0 then words("QuestFont", api("C_CurrencyInfo", "GetCoinTextureString", r.money) or r.money .. " copper", 5, c.text) end
    end
    if (xp or 0) > 0 then
      local s = words("QuestFont", said("EXPERIENCE_COLON", "Experience:"), 5, c.text, LEFT, 100)
      local v = beside(s, "NumberFontNormalLarge", tostring(xp), { 1, 1, 1 })
      local most = num(try(global("GetMaxPlayerLevel")))
      if most and most > 0 and (num(try(global("UnitLevel"), "player")) or 0) >= most then
        beside(v, "QuestFontNormalSmall", "(none at level " .. most .. ")", c.gray)
      end
    end
    local gap = 6
    for _, x in ipairs(rep) do words("QuestFont", x[1], gap, x[2] and c.bad or c.text) gap = 2 end
    if r then grid(r.currencies, #r.currencies > 0 and 6 or 0) end
  end
  D.content:SetSize(300, y + 20)
  if over and over:IsShown() then tip(over) end
end

---------------------------------------------------------------------------------------------------
-- the window
---------------------------------------------------------------------------------------------------
local function specials(with)   -- Esc closes this one first: the journal is off the list while it's up
  local list = global("UISpecialFrames")
  if type(list) ~= "table" then return end
  local there = false
  for i = #list, 1, -1 do
    if list[i] == "QuestDMMatrix" then
      if with then there = true else table.remove(list, i) end
    end
  end
  if with and not there and ns.journal and ns.journal() then table.insert(list, "QuestDMMatrix") end
end

local function place()   -- right of the journal, else left of it: the screen clamps it, so at worst it covers some of the list
  local W = ns.journal and ns.journal()
  D:ClearAllPoints()
  if not W then D:SetPoint("CENTER", UIParent, "CENTER", 0, 0) return end
  local k = W:GetScale()
  D:SetScale(k)
  local right = W:GetRight()
  if right and (right + WIDTH + 4) * k <= UIParent:GetWidth() then D:SetPoint("TOPLEFT", W, "TOPRIGHT", 4, 0)
  else D:SetPoint("TOPRIGHT", W, "TOPLEFT", -4, 0) end
end

local function build()
  D = CreateFrame("Frame", "QuestDMDetail", UIParent, "ButtonFrameTemplate")
  D:Hide()
  local list = global("UISpecialFrames")
  if type(list) == "table" then table.insert(list, "QuestDMDetail") end
  D:SetSize(WIDTH, HEIGHT)
  D:SetFrameStrata("DIALOG")   -- above the journal
  D:SetToplevel(true)
  D:SetClampedToScreen(true)
  D:SetMovable(true)
  D:EnableMouse(true)
  D:SetPortraitToAsset("Interface\\QuestFrame\\UI-QuestLog-BookIcon")
  D.CloseButton:SetScript("OnClick", function() D:Hide() end)
  local grip = CreateFrame("Frame", nil, D)
  grip:SetPoint("TOPLEFT", D, "TOPLEFT", 58, 0)
  grip:SetPoint("TOPRIGHT", D, "TOPRIGHT", -26, 0)
  grip:SetHeight(24)
  grip:EnableMouse(true)
  grip:RegisterForDrag("LeftButton")
  grip:SetScript("OnDragStart", function() D.moved = true D:StartMoving() end)
  grip:SetScript("OnDragStop", function() D:StopMovingOrSizing() D:SetUserPlaced(false) end)
  local page = CreateFrame("Frame", nil, D)
  page:SetAllPoints(D)
  D.bg = page:CreateTexture(nil, "BACKGROUND")
  D.bg:SetPoint("TOPLEFT", page, "TOPLEFT", 7, -62)
  D.scroll = CreateFrame("ScrollFrame", nil, page, "ScrollFrameTemplate")
  D.scroll:SetSize(300, 403)
  D.scroll:SetPoint("TOPLEFT", D, "TOPLEFT", 5, -65)
  local bar = D.scroll.ScrollBar
  if bar then   -- where the quest window has it
    bar:ClearAllPoints()
    bar:SetPoint("TOPLEFT", D.scroll, "TOPRIGHT", 9, -2)
    bar:SetPoint("BOTTOMLEFT", D.scroll, "BOTTOMRIGHT", 9, 2)
  end
  D.content = CreateFrame("Frame", nil, D.scroll)
  D.content:SetSize(300, 403)
  D.scroll:SetScrollChild(D.content)
  D.strings, D.buttons = {}, {}
  local close = CreateFrame("Button", nil, D, "UIPanelButtonTemplate")
  close:SetSize(78, 22)
  close:SetPoint("BOTTOMRIGHT", D, "BOTTOMRIGHT", -6, 4)
  close:SetText(said("CLOSE", "Close"))
  close:SetScript("OnClick", function() D:Hide() end)
  D.close = close
  D:SetScript("OnShow", function() specials(false) end)
  D:SetScript("OnHide", function()
    if D:IsShown() then return end   -- only the whole screen was hidden
    shown = nil
    if over then untip() end
    C_Timer.After(0, function() if not D:IsShown() then specials(true) end end)   -- later, or the same Esc would close the journal too
  end)
end

function ns.detail(id)   -- right-click: open it, swap to another quest, or close the one that's up
  if D and D:IsShown() and shown and shown.id == id then D:Hide() return end
  if not D then build() end
  local this = { id = id, items = {} }
  shown = this
  api("C_QuestLog", "RequestLoadQuestByID", id)
  C_Timer.After(3, function()
    if shown == this and not known(id) then this.failed = true render() end
  end)
  if not D:IsShown() then
    D.moved = nil
    place()
    D:Show()
    specials(false)
  end
  D:Raise()
  render()
  D.scroll:SetVerticalScroll(0)
  ask(id)
end
function ns.detailClose() if D then D:Hide() end end
function ns.detailFollow()   -- the journal changed its size or place
  if not (D and D:IsShown()) then return end
  local W = ns.journal and ns.journal()
  if D.moved and W then D:SetScale(W:GetScale()) else place() end
end

local again = false
local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, a, b)
  if event == "QUEST_ACCEPTED" then learnSoon()
  elseif event == "QUEST_LOG_UPDATE" then
    learnSoon()
    if shown and not again then
      again = true
      C_Timer.After(.3, function() again = false render() end)
    end
  elseif event == "QUEST_DATA_LOAD_RESULT" then
    if shown and a == shown.id then
      if b == false then shown.failed = true else shown.loaded, shown.failed = true, false end
      render()
    end
  elseif event == "GET_ITEM_INFO_RECEIVED" then
    if shown and shown.items[a] then render() end
  elseif event == "MODIFIER_STATE_CHANGED" then
    if over and over:IsShown() then GameTooltip:Hide() tip(over) end
  end
end)
for _, e in ipairs({ "QUEST_ACCEPTED", "QUEST_LOG_UPDATE", "QUEST_DATA_LOAD_RESULT", "GET_ITEM_INFO_RECEIVED", "MODIFIER_STATE_CHANGED" }) do events:RegisterEvent(e) end
