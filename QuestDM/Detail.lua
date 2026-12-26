-- The quest page: the last level of the journal (Matrix.lua puts it there). The quest as its quest giver would show it, with
-- text, objective, rewards, XP and reputation, on parchment with a bar over each part, like the game's dungeon journal.
-- Its own frames: the game's quest window reads the quest that's open with an NPC.
-- The game only has a quest's description for quests in my log or offered to me. Those are remembered in my settings, and
-- someone in the group who has one sends it to whoever asks: T = who has it, X = the answer in parts.
-- Rewards are the same: the game only has them for quests in my log or in the quest window, and answers 0 for the rest,
-- even when it says the quest loaded. So: what I saw before, then other addons (read live, nothing of theirs is kept).
local ns = select(2, ...)   -- filled by QuestDM.lua and Matrix.lua

local WIDE, LEFT = 275, 16   -- WIDE = the width of the text, set to the page it's put in
local MOST_BYTES, MOST_PARTS, PIECE = 3000, 16, 228   -- a message holds 255 with its header
local MISSING = "The game only shows this text to someone who has the quest or is offered it. It fills in here once you, or someone in your group with Quest DM, has seen it. To see most of them right away, install the addon LibQuestDB."
local FAILED = "The game didn't send the rewards. Go back and open the quest again to retry."
local UNSEEN = "Items from Questie or LibQuestDB. The game only shows them for quests you have."
local NONE = "No item rewards known."

local D            -- the page
local shown        -- what's on it: { id, at, loaded, failed, items = { [itemID] = asked for } }
local spare = {}   -- if the settings aren't there
local render
local inWindow = false   -- a quest is offered or being turned in

local function global(name) return rawget(_G, name) end   -- for things that may not exist
local function secret(v) local f = global("issecretvalue") return f and f(v) or false end
local function passed(good, ...) if good then return ... end end
local function try(f, ...) if type(f) == "function" then return passed(pcall(f, ...)) end end
local function api(space, name, ...) local s = global(space) if s then return try(s[name], ...) end end
local function str(v) if not secret(v) and type(v) == "string" and v ~= "" then return v end end
local function num(v) if not secret(v) and type(v) == "number" then return v end end
local function at(t, k) return t[k] end
local function field(t, k) if type(t) == "table" then return try(at, t, k) end end   -- of another addon's table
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
  local o, d = try(field(j, "LearnedQuestText"), id)
  return str(d), str(o)
end

local function libQuestDB()
  local stub = global("LibStub")
  local lib = try(field(stub, "GetLibrary"), stub, "LibQuestDB-1.0", true)
  return type(lib) == "table" and lib or nil
end

local function fromLibrary(id)   -- the addon LibQuestDB has most of them, if it's installed. Only read, nothing of it is kept or sent
  local lib = libQuestDB()
  local t = try(field(lib, "GetQuestText"), lib, id)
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

---------------------------------------------------------------------------------------------------
-- the rewards as the game has them, and my memory of them
---------------------------------------------------------------------------------------------------
local function positive(v) v = num(v) if v and v > 0 then return v end end

local function entry(name, texture, count, quality, usable, itemID)
  return { name = str(name), texture = not secret(texture) and texture or nil, count = num(count) or 1, quality = num(quality), usable = usable, itemID = positive(itemID) }
end
local function listed(n, info, a, b)   -- n rewards; false when one has neither ID nor name yet
  local list, whole = {}, true
  for i = 1, n do
    local e
    if b then e = entry(try(info, b, i)) else e = entry(try(info, i, a)) end
    whole = whole and (e.itemID or e.name) and true or false
    list[i] = e
  end
  return list, whole
end

local function inGame(id)   -- { items = { fixed, choices } or nil, money = or nil, final = that's all there is }, nil = it knows nothing
  local n = num(try(global("GetNumQuestLogRewards"), id))
  local c = num(try(global("GetNumQuestLogChoices"), id))
  if not (n and c) then return nil end
  local money = num(try(global("GetQuestLogRewardMoney"), id)) or 0
  local have = global("HaveQuestRewardData")
  local mine = num(api("C_QuestLog", "GetLogIndexForQuestID", id)) and have and try(have, id) and true or false   -- its zeros count
  if not (mine or n > 0 or c > 0 or money > 0) then return nil end
  local fixed, a = listed(n, global("GetQuestLogRewardInfo"), id)
  local choices, b = listed(c, global("GetQuestLogChoiceInfo"), id)
  local r = { final = mine and a and b }
  if a and b and (mine or n + c > 0) then r.items = { fixed, choices } end
  if mine or money > 0 then r.money = money end
  return r
end

local function memory()
  local db = ns.db or spare
  db.rewards = db.rewards or {}
  return db.rewards
end
local function flat(list)   -- { itemID, count, ... }, nil when empty; false when an ID is missing
  local out = {}
  for _, e in ipairs(list) do
    if not e.itemID then return nil, false end
    out[#out + 1], out[#out + 2] = e.itemID, e.count
  end
  return out[1] and out or nil, true
end
local function remember(id, fixed, choices, money)
  local i, a = flat(fixed)
  local c, b = flat(choices)
  if not (a and b) then return false end
  memory()[id] = { i = i, c = c, m = positive(money) }
  return true
end

local function learnWindow()   -- what the quest window shows: offered, or being turned in
  local id = positive(try(global("GetQuestID")))
  local n = num(try(global("GetNumQuestRewards")))
  local c = num(try(global("GetNumQuestChoices")))
  if not (id and n and c) then return end
  local money = num(try(global("GetRewardMoney"))) or 0
  if n + c == 0 and money <= 0 then return end   -- not "no rewards": it may just not say
  local info = global("GetQuestItemInfo")
  if remember(id, listed(n, info, nil, "reward"), (listed(c, info, nil, "choice")), money) and shown and shown.id == id then render() end
end

---------------------------------------------------------------------------------------------------
-- learning from the log and the quest window
---------------------------------------------------------------------------------------------------
local function keep(id, d, o, over)
  d, o = str(d), str(o)
  if not (id and d) then return end
  local t = store(locale())
  if over or not t[id] then t[id] = { d = hide(d), o = hide(o) } end
end

function ns.learnOffered()   -- a quest is being offered to me
  inWindow = true
  learnWindow()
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
    if q and not q.isHeader and num(q.questID) and q.questID > 0 then
      if not t[q.questID] then keep(q.questID, try(global("GetQuestLogQuestText"), i)) end
      if not memory()[q.questID] then
        local r = inGame(q.questID)
        if r and r.final then remember(q.questID, r.items[1], r.items[2], r.money) end
      end
    end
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
-- the rewards of any quest: the game, my memory, the dungeon journal, LibQuestDB, QuestieDB
---------------------------------------------------------------------------------------------------
local function known(id)   -- the game has answered: it says so, or it answered my request. Not that it has the rewards
  if shown and shown.id == id and shown.loaded then return true end
  local f = global("HaveQuestRewardData")
  return f and try(f, id) and true or false
end

local function byID(itemID, count) return { itemID = itemID, count = positive(count) or 1 } end
local function set(fixed, choices) if fixed[1] or choices[1] then return { fixed, choices } end end
local function add(to, list, id, count)   -- the entries of another addon's list, keyed by id and count
  for _, x in ipairs(type(list) == "table" and list or {}) do
    local item = type(x) == "table" and positive(x[id])
    if item then to[#to + 1] = byID(item, x[count]) end
  end
  return to
end

-- each of these gives: items = { fixed, choices } or nil, money or nil
local function fromMemory(id)
  local t = memory()[id]
  if type(t) ~= "table" then return end
  local function read(flatList)
    local out = {}
    for i = 1, type(flatList) == "table" and #flatList or 0, 2 do
      if positive(flatList[i]) then out[#out + 1] = byID(flatList[i], flatList[i + 1]) end
    end
    return out
  end
  return set(read(t.i), read(t.c)), positive(t.m)
end

local dungeons   -- the dungeon journal addon's quests by ID, made on the first quest page
local function hasItems(q) return type(q.rewardItems) == "table" and q.rewardItems[1] ~= nil end
local function indexDungeons(db)
  local out = {}
  for _, d in pairs(db) do
    for _, q in pairs(type(d) == "table" and type(d.quests) == "table" and d.quests or {}) do
      local id = type(q) == "table" and positive(q.id)
      if id and (not out[id] or hasItems(q) and not hasItems(out[id])) then out[id] = q end
    end
  end
  return out
end
local function summaryMoney(s)   -- "1g 57s 50c  \226\128\162  Ironforge +100": the part before the bullet, unless it's reputation
  s = str(s)
  if not s then return end
  s = s:gsub("^%s*[%d,%.]+%s*XP%s*\226\128\162", "")
  local part = s:match("^(.-)\226\128\162") or s
  local worth, sum = { g = 10000, s = 100, c = 1 }, 0
  local rest = part:gsub("(%d+)%s*([gsc])%f[%A]", function(n, unit) sum = sum + n * worth[unit] return "" end)
  if rest:match("^%s*$") and sum > 0 then return sum end
end
local function fromDungeons(id)   -- entries are { itemID, name, quality, count }
  local j = global("ForeverDungeonJournal_NS")
  if type(j) ~= "table" then return end
  if not dungeons and type(j.DB) == "table" then dungeons = try(indexDungeons, j.DB) end
  local q = dungeons and dungeons[id]
  local fixed, choices, money = {}, {}, nil
  if q then
    local list = add({}, q.rewardItems, 1, 4)
    if q.rewardChoice and #list > 1 then choices = list else fixed = list end
    add(fixed, q.additionalRewardItems, 1, 4)
    money = summaryMoney(q.rewardSummary)
  end
  local more = type(j.PREREQ_REWARD_ITEMS_FALLBACK) == "table" and j.PREREQ_REWARD_ITEMS_FALLBACK[id]
  if not (fixed[1] or choices[1]) and type(more) == "table" then
    add(more.choice and choices or fixed, more.items, 1, 4)
    add(fixed, more.also, 1, 4)
  end
  local coins = type(j.PREREQ_REWARD_MONEY_FALLBACK) == "table" and positive(j.PREREQ_REWARD_MONEY_FALLBACK[id])
  return set(fixed, choices), money or coins or nil
end

local function fromRewardDB(id)   -- LibQuestDB. Third answer: paid on top at the level cap
  local lib = libQuestDB()
  local t = try(field(lib, "GetRewards"), lib, id)
  if type(t) ~= "table" then return end
  return set(add({}, t.items, "id", "count"), add({}, t.choices, "id", "count")), positive(t.money), positive(t.moneyMaxLevel)
end

-- QuestieDB only says which quests reward an item. Turned round once, a few milliseconds at a time
local questItems, turning   -- questID -> { itemID, ... }
local function itemReader()
  local lib = ns.questieLib()
  local all, of = lib.Item.GetAllIds, lib.Item.questRewards
  if type(all) == "function" and type(of) == "function" then return all, of end
end
local function turnItems()
  if questItems or turning then return end
  local all, of = try(itemReader)
  if not all then return end
  turning = true
  local out, ids, i = {}, nil, 1
  local function step()
    local clock = global("GetTimePreciseSec")
    local start, done = clock and clock(), 0
    if not ids then
      ids = try(all)
      if type(ids) ~= "table" then ids = {} end
      return C_Timer.After(0, step)
    end
    while i <= #ids do
      local item = ids[i]
      local quests = try(of, item)
      if type(quests) == "table" then
        for _, q in pairs(quests) do
          if positive(q) and positive(item) then
            out[q] = out[q] or {}
            out[q][#out[q] + 1] = item
          end
        end
      end
      i, done = i + 1, done + 1
      if i <= #ids and (start and (clock() - start) * 1000 >= 3 or not start and done >= 500) then return C_Timer.After(0, step) end
    end
    questItems, turning = out, false
    if shown then render() end
  end
  C_Timer.After(0, step)
end

local function fill(e)   -- name, quality and icon of an item, asked for if the game doesn't have it yet
  if e.itemID and (not e.name or not e.quality or e.quality < 0) then
    local n, _, q, _, _, _, _, _, _, t = api("C_Item", "GetItemInfo", e.itemID)
    if str(n) then e.name, e.quality, e.texture = n, num(q), e.texture or t
    else
      e.quality = nil
      e.texture = e.texture or num(api("C_Item", "GetItemIconByID", e.itemID))
      if not shown.items[e.itemID] then shown.items[e.itemID] = true api("C_Item", "RequestLoadItemDataByID", e.itemID) end
    end
  end
  return e
end

local function rewards(id)   -- items and money each from the first that has them
  local g = inGame(id)
  local r = { choices = {}, items = {}, other = {}, spells = {}, currencies = {}, final = g and g.final or false }
  local items, money, from, moneyFrom, cap
  if g then items, money, from, moneyFrom = g.items, g.money, g.items and 1, g.money and 1 end
  if r.final then remember(id, items[1], items[2], money)
  else
    for n, source in ipairs({ fromMemory, fromDungeons, fromRewardDB }) do
      if items and money then break end
      local i, m, top = try(source, id)
      if i and not items then items, from = i, n + 1 end
      if m and not money then money, moneyFrom = m, n + 1 end
      cap = top
    end
  end
  if items then r.items, r.choices = items[1], items[2] end
  if not r.final and (not from or from == 4) then
    local seen = {}
    for _, list in ipairs({ r.items, r.choices }) do for _, e in ipairs(list) do seen[e.itemID or 0] = true end end
    for _, item in ipairs(questItems and questItems[id] or {}) do
      if not seen[item] then r.other[#r.other + 1] = byID(item) end
    end
    r.building = turning
  end
  for _, list in ipairs({ r.items, r.choices, r.other }) do for _, e in ipairs(list) do fill(e) end end
  r.otherTitle = from == 4 and "Other possible rewards:" or "Possible rewards:"
  r.unseen = (not from or from >= 4) and #r.items + #r.choices + #r.other > 0
  r.money = money or 0
  if not r.final and (not moneyFrom or moneyFrom == 4) then r.cap = cap end
  r.xp = num((try(global("GetQuestLogRewardXP"), id))) or 0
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
    s = D.content:CreateFontString(nil, "OVERLAY", font)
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

local function heading(title, gap)   -- a part of the page starts: its name on a bar
  local top = y + gap
  used.bar = (used.bar or 0) + 1
  local bar = D.bars[used.bar]
  if not bar then
    bar = D.content:CreateTexture(nil, "BORDER")
    bar:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
    bar:SetVertexColor(.3, .18, .08)
    D.bars[used.bar] = bar
  end
  bar:ClearAllPoints()
  bar:SetPoint("TOPLEFT", D.content, "TOPLEFT", LEFT - 8, -top)
  bar:SetSize(WIDE + 16, 22)
  bar:Show()
  y = top
  words("GameFontNormal", title, 5)
  y = top + 22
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
  D.bg:SetAtlas(atlas)
  y, used, buttons = 10, {}, 0
  for _, pool in pairs(D.strings) do for _, s in ipairs(pool) do s:Hide() end end
  for _, b in ipairs(D.buttons) do b:Hide() end
  for _, b in ipairs(D.bars) do b:Hide() end

  words("QuestTitleFont", q.title, 0, c.title)
  if q.level > 0 then words("QuestFontNormalSmall", "Level " .. q.level .. (q.need > 0 and " (from " .. q.need .. ")" or ""), 3, c.gray) end
  if q.from then words("QuestFontNormalSmall", "From " .. q.from, 2, c.gray) end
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
  heading(said("QUEST_DESCRIPTION", "Description"), 12)
  if d then words("QuestFont", d, 8, c.text) else words("QuestFontNormalSmall", MISSING, 8, c.gray) end

  local progress = index and api("C_QuestLog", "GetQuestObjectives", id) or {}
  if o or #progress > 0 then
    heading(said("QUEST_OBJECTIVES", "Quest Objectives"), 14)
    if o then words("QuestFont", o, 8, c.text) end
    local gap = 8
    for _, x in ipairs(progress) do
      if str(x.text) then words("QuestFontNormalSmall", "- " .. x.text, gap, x.finished and c.gray or c.text) gap = 2 end
    end
  end
  if q.to then words("QuestFont", "Turn in to " .. q.to, 10, c.text) end

  local r = rewards(id)
  local xp = r.xp > 0 and r.xp or q.xp
  local rep = {}
  for _, x in ipairs(q.rep) do
    local name = faction(x[1])
    local n = x[2] < 0 and math.ceil(x[2]) or math.floor(x[2])   -- the other cities get a share, such as 12.5
    if name and n ~= 0 then rep[#rep + 1] = { (n > 0 and "+" or "") .. n .. " " .. name, n < 0 } end
  end
  local most = num(try(global("GetMaxPlayerLevel")))
  local capped = most and most > 0 and (num(try(global("UnitLevel"), "player")) or 0) >= most
  local cap = capped and r.cap
  local nothing = #r.items + #r.choices + #r.other == 0 and r.money <= 0 and not cap
  local empty = nothing and #r.spells + #r.currencies == 0
  local status
  if empty and not r.final then
    if r.building or not (known(id) or shown.failed) then status = "Loading..." elseif shown.failed then status = FAILED end
  end
  local none = nothing and not (status or r.final or r.building)
  local fixed = #r.items > 0 or #r.spells > 0 or r.money > 0
  if status or none or not empty or (xp or 0) > 0 or #rep > 0 then
    heading(said("QUEST_REWARDS", "Rewards"), 14)
    if status then words("QuestFont", status, 8, c.text) end
    if #r.choices > 0 then
      words("QuestFont", #r.choices == 1 and said("REWARD_ITEMS_ONLY", "You will receive:") or said("REWARD_CHOICES", "You will be able to choose one of these rewards:"), 5, c.text)
      grid(r.choices, 5)
    end
    if fixed or (xp or 0) > 0 or cap then
      words("QuestFont", #r.choices > 0 and said("REWARD_ITEMS", "You will also receive:") or said("REWARD_ITEMS_ONLY", "You will receive:"), 5, c.text)
    end
    grid(r.items, #r.items > 0 and 5 or 0)
    grid(r.spells, #r.spells > 0 and (#r.items > 0 and 2 or 5) or 0)
    local function coins(n) return api("C_CurrencyInfo", "GetCoinTextureString", n) or n .. " copper" end
    if r.money > 0 then words("QuestFont", coins(r.money), 5, c.text) end
    if (xp or 0) > 0 then
      local s = words("QuestFont", said("EXPERIENCE_COLON", "Experience:"), 5, c.text, LEFT, 100)
      local v = beside(s, "NumberFontNormalLarge", tostring(xp), { 1, 1, 1 })
      if capped then beside(v, "QuestFontNormalSmall", "(none at level " .. most .. ")", c.gray) end
    end
    if cap then words("QuestFont", "+ " .. coins(cap) .. " instead of the experience", 5, c.text) end
    local gap = 6
    for _, x in ipairs(rep) do words("QuestFont", x[1], gap, x[2] and c.bad or c.text) gap = 2 end
    grid(r.currencies, #r.currencies > 0 and 6 or 0)
    if #r.other > 0 then
      words("QuestFont", r.otherTitle, 8, c.text)
      grid(r.other, 5)
    end
    if none then words("QuestFontNormalSmall", NONE, 6, c.gray) end
    if r.unseen then words("QuestFontNormalSmall", UNSEEN, 6, c.gray) end
  end
  D.content:SetSize(D.wide, y + 20)
  if over and over:IsShown() then tip(over) end
end

---------------------------------------------------------------------------------------------------
-- on its page in the journal
---------------------------------------------------------------------------------------------------
local function build(parent)
  local wide, high = parent:GetWidth(), parent:GetHeight()
  D = CreateFrame("Frame", nil, parent)
  D:SetAllPoints(parent)
  D.wide = wide - 30   -- the scroll bar is on the right
  WIDE = D.wide - 2 * LEFT
  D.bg = D:CreateTexture(nil, "BACKGROUND")
  D.bg:SetPoint("TOPLEFT", D, "TOPLEFT", 0, 0)
  D.bg:SetPoint("BOTTOMRIGHT", D, "BOTTOMRIGHT", -22, 0)
  D.scroll = CreateFrame("ScrollFrame", nil, D, "ScrollFrameTemplate")
  D.scroll:SetSize(D.wide, high - 12)
  D.scroll:SetPoint("TOPLEFT", D, "TOPLEFT", 4, -6)
  local bar = D.scroll.ScrollBar
  if bar then   -- where the game's quest window has it
    bar:ClearAllPoints()
    bar:SetPoint("TOPLEFT", D.scroll, "TOPRIGHT", 9, -2)
    bar:SetPoint("BOTTOMLEFT", D.scroll, "BOTTOMRIGHT", 9, 2)
  end
  D.content = CreateFrame("Frame", nil, D.scroll)
  D.content:SetSize(D.wide, high - 12)
  D.scroll:SetScrollChild(D.content)
  D.strings, D.buttons, D.bars = {}, {}, {}
end

function ns.detail(parent, id, quiet)   -- show a quest there. The one that's up already stays as it is. quiet: don't ask the group
  if not D then build(parent) end
  if shown and shown.id == id and D:IsShown() then return end
  local this = { id = id, items = {} }
  shown = this
  api("C_QuestLog", "RequestLoadQuestByID", id)
  C_Timer.After(3, function()
    if shown == this and not known(id) then this.failed = true render() end
  end)
  turnItems()
  D:Show()
  render()
  D.scroll:SetVerticalScroll(0)
  if not quiet then ask(id) end
end
function ns.detailClose()
  if not D then return end
  shown = nil
  if over then untip() end
  D:Hide()
end

local again = false
local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, a, b)
  if event == "QUEST_ACCEPTED" then learnSoon()
  elseif event == "QUEST_COMPLETE" then
    inWindow = true
    learnWindow()
  elseif event == "QUEST_ITEM_UPDATE" then
    if inWindow then learnWindow() end
  elseif event == "QUEST_PROGRESS" or event == "QUEST_FINISHED" then inWindow = false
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
for _, e in ipairs({ "QUEST_ACCEPTED", "QUEST_LOG_UPDATE", "QUEST_DATA_LOAD_RESULT", "GET_ITEM_INFO_RECEIVED", "MODIFIER_STATE_CHANGED",
  "QUEST_COMPLETE", "QUEST_ITEM_UPDATE", "QUEST_PROGRESS", "QUEST_FINISHED" }) do events:RegisterEvent(e) end
