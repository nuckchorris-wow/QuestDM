-- The quest journal: my quest chains on the left, and the open one as a tree on the right: what's done, where I am, what's next and
-- where it ends. The others in the group show as small class icons on the quest they're on.
-- Which quest comes before which is read from QuestieDB (it comes with Questie) while the game runs. Only one person in the group
-- needs that: their copy sends the links the others are missing. None of its data is in this file.
-- Only shows things: a click does what a left-click on the box does. Class quests never show, and quests for a profession only
-- once I've learned it (or someone here is on one).
-- The tabs at the bottom switch between that page, the big chains by zone (to see where to start, with the dungeons apart), the
-- class quests of every class (Zones.lua works those out), and a search by name.
-- A right-click leads to the last level, one quest (Detail.lua draws its page); the two arrows at the top go one level out or in.
-- An orange "x2" on a quest: another one wants the same mobs, so do them together. Pairs.lua works those out. It turns grey once
-- that's done. Shift or Alt + right-click visits the other quest's chain, over the page I was on, with a button that goes back.
local ns = select(2, ...)   -- filled by QuestDM.lua

local MAX_COLUMNS = 8     -- players shown
local NEXT = 3            -- at most this many next steps after a quest. Some quests open up dozens
local MOST_ASKED = 150    -- quests to ask the others about: goes over a slow channel
local SLICE = 3           -- milliseconds of reading at a time, so the game doesn't hitch
local MOST_SENT = 2500    -- characters of chain links in one answer
local MOST_LEARNED, MOST_AT_ONCE = 1500, 400   -- quests kept from what others sent; and taken from one answer

local W                               -- the window
local over                            -- the card under the mouse
local people, columns = {}, {}        -- everyone in the group; the ones with a column
local home = {}                       -- [questID] = the chain it's shown in
local quests = {}                     -- every quest in anyone's log
local Z = { made = {}, spots = {}, wide = {}, first = 0, view = { mine = { deep = 2 }, zones = { deep = 1 }, class = { deep = 1 }, search = { deep = 1 } }, visits = {} }   -- the pages with the chains by zone and the class quests, see further down
-- Z.real = the index, while the class page is drawn with the class quests' own links in its place
local update, shape
function Z.tab() local tab = (ns.settings or {}).tab return (tab == "zones" or tab == "class" or tab == "search") and tab or "mine" end   -- the page that's open

local EMPTY = {}
local function global(name) return rawget(_G, name) end   -- for things that may not exist
local function options() return ns.settings or {} end
local function taking(s) return s == "on" or s == "ready" or s == "done" end

---------------------------------------------------------------------------------------------------
-- races: a mask with one bit each. Forever has races above 32 bits, which the game's bit library cuts off
---------------------------------------------------------------------------------------------------
local SIDES = { Alliance = 1 + 4 + 8 + 64 + 2 ^ 32, Horde = 2 + 16 + 32 + 128 + 2 ^ 33 }
local SKYBORNE = { [95] = 2 ^ 32, [96] = 2 ^ 33 }
local function bitsOf(mask)
  local t, b = {}, 1
  while mask > 0 and b < 2 ^ 52 do
    if mask % 2 == 1 then t[#t + 1] = b end
    mask, b = math.floor(mask / 2), b * 2
  end
  return t
end
local function common(mask, bits)
  local n = 0
  for _, b in ipairs(bits) do if math.floor(mask / b) % 2 == 1 then n = n + b end end
  return n
end

---------------------------------------------------------------------------------------------------
-- professions: their quests stay out of the way until I've learned one
---------------------------------------------------------------------------------------------------
local PROFESSIONS = { [129] = "First Aid", [164] = "Blacksmithing", [165] = "Leatherworking", [171] = "Alchemy", [182] = "Herbalism", [185] = "Cooking",
  [186] = "Mining", [197] = "Tailoring", [202] = "Engineering", [333] = "Enchanting", [356] = "Fishing", [393] = "Skinning", [755] = "Jewelcrafting", [773] = "Inscription" }
local SORTS = { [-24] = 182, [-101] = 356, [-121] = 164, [-181] = 171, [-182] = 165, [-201] = 202, [-264] = 197, [-304] = 185, [-324] = 129 }   -- how the game files them
local called            -- [name] = profession, in English and in the game's language
local learned           -- [profession] = true
local function readSkills()
  called, learned = {}, {}
  local api = global("C_SkillInfo")
  for id, name in pairs(PROFESSIONS) do
    called[name] = id
    local ok, x = pcall(function() return api.GetSkillLineInfoByID(id) end)
    if ok and type(x) == "table" then
      if type(x.name) == "string" and x.name ~= "" then called[x.name] = id end
      if (x.rank or 0) > 0 then learned[id] = true end
    end
  end
  pcall(function()   -- the list in the skill window says the same, under the same names
    for i = 1, api.GetNumSkillLines() do
      local x = api.GetSkillLineInfo(i)
      if x and not x.isHeader and (x.rank or 0) > 0 and called[x.name] then learned[called[x.name]] = true end
    end
  end)
end
local function professionIn(title)   -- "Camping 101: Cooking" says it only in its title
  if not called then readSkills() end
  local last = type(title) == "string" and title:match(": ([^:]+)$")
  return last and called[last] or nil
end

---------------------------------------------------------------------------------------------------
-- quest links
---------------------------------------------------------------------------------------------------
-- before[b][a] = why a comes before b: "all" = needed, "any" = one of these is needed, "soft" = leads to it but can be skipped,
-- "with" = b is only there while you're on a, "start" = b is there from the moment you take a, "order" = only for sorting: quests
-- we don't have stand between them. after = the same the other way round. gone[a] = quests that make a unavailable once you take them.
-- only[a] = quests it can't be combined with. races = only when not everyone on our side can. count = how many quests really follow.
local lib, refused, index, reading, percent, received
local RANK = { all = 6, any = 5, with = 4, start = 3, soft = 2, order = 1 }

local function get(field, id)   -- never an error, whatever version is installed
  local f = lib and lib.Quest[field]
  if not f then return nil end
  local ok, v = pcall(f, id)
  return ok and v or nil
end
local function number(field, id) local v = get(field, id) return type(v) == "number" and v or 0 end
local function each(v, fn)   -- a quest ID, a list of them or nothing. A minus sign means "on it is enough"
  if type(v) == "number" then v = { v } end
  if type(v) == "table" then for _, x in pairs(v) do if type(x) == "number" and x ~= 0 then fn(math.abs(x), x < 0) end end end
end

local function newIndex() return { before = {}, after = {}, gone = {}, only = {}, races = {}, level = {}, zone = {}, skill = {}, class = {}, count = {}, none = {} } end
local function link(t, a, b, why)
  if a == b then return end
  local x, y = t.before[b] or {}, t.after[a] or {}
  if RANK[why] > (RANK[x[a]] or 0) then x[a], y[b] = why, why end
  t.before[b], t.after[a] = x, y
end
local function mark(set, a, b)
  if a == b then return end
  set[a] = set[a] or {}
  set[a][b] = true
end

local function findLib()
  if lib then return true end
  local open = global("GetLibQuestieDB")
  if type(open) ~= "function" then return false end
  local ok, l = pcall(open, 6, "QuestDM", function() end)   -- its warnings: ours is the line in the window
  if ok and type(l) == "table" and type(l.Quest) == "table" and type(l.Quest.GetAllIds) == "function" then lib, refused = l, nil else refused = true end
  return lib ~= nil
end

local function owners()   -- who changed the data. Questie adds corrections of its own a while after login
  local ok, t = pcall(function() return table.concat(lib.GetOwners(), ",") end)
  return ok and t or ""
end

local CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
local function everyClass(mask)
  local keys = type(lib.Enum) == "table" and lib.Enum.classKeys
  if type(keys) ~= "table" then return false end
  for _, c in ipairs(CLASSES) do if type(keys[c]) == "number" and common(mask, { keys[c] }) == 0 then return false end end
  return true
end

local waiting = {}   -- to run when the reading is done
local function finished()
  local t = waiting
  waiting = {}
  for _, f in ipairs(t) do f() end
end

-- Links are often written down on one side only, so every quest is read once and both directions are kept.
local function read()
  if reading or not lib then return end
  local ok, ids = pcall(lib.Quest.GetAllIds)
  local ok2, real = pcall(lib.Quest.GetAllIds, true)
  if not (ok and ok2 and type(ids) == "table" and type(real) == "table") then lib, refused = nil, true return finished() end
  local new, ours = newIndex(), {}
  new.owners = owners()
  local side = global("UnitFactionGroup")
  side = SIDES[side and side("player") or ""]
  local bits = side and bitsOf(side)
  local function mine(id)   -- the other faction's quests are left out
    if ours[id] == nil then
      ours[id] = real[id] or false
      local mask = number("requiredRaces", id)
      if real[id] and mask > 0 then
        if bits then mask = common(mask, bits) end
        if mask == 0 then ours[id] = false elseif mask ~= side then new.races[id] = mask end
      end
    end
    return ours[id]
  end
  local function add(a, b, why) if mine(a) and mine(b) then link(new, a, b, why) end end
  local function leads(a, b)   -- taking b makes a unavailable
    if mine(a) and mine(b) then link(new, a, b, "soft") mark(new.gone, a, b) end
  end
  reading, percent = true, 0
  local i, now, classes = 0, global("GetTimePreciseSec"), {}
  local function slice()
    local from, did = now and now(), 0
    while i < #ids do
      i, did = i + 1, did + 1
      local id = ids[i]
      if mine(id) then
        local mask, level = number("requiredClasses", id), number("questLevel", id)
        if ns.classOnly(id) or mask > 0 and not everyClass(mask) then new.class[id] = true classes[#classes + 1] = id end
        new.level[id] = level > 0 and level or number("requiredLevel", id)
        local skill = get("requiredSkill", id)
        skill = type(skill) == "table" and skill[1]
        new.skill[id] = PROFESSIONS[skill] and skill or SORTS[number("zoneOrSort", id)] or professionIn(get("name", id))
        each(get("preQuestGroup", id), function(x, onIt) add(x, id, onIt and "start" or "all") end)
        each(get("preQuestSingle", id), function(x) add(x, id, "any") end)
        each(get("nextQuestInChain", id), function(x) leads(id, x) end)
        each(get("breadcrumbForQuestId", id), function(x) leads(id, x) end)
        each(get("breadcrumbs", id), function(x) leads(x, id) end)
        each(get("parentQuest", id), function(x) add(x, id, "with") end)
        each(get("childQuests", id), function(x) add(id, x, "with") end)
        each(get("availableStartingWith", id), function(x) add(x, id, "start") end)
        each(get("exclusiveTo", id), function(x) if mine(x) then mark(new.only, id, x) end end)
      end
      if did % 5 == 0 and (now and (now() - from) * 1000 >= SLICE or not now and did >= 40) then break end
    end
    percent = math.floor(100 * i / math.max(1, #ids))
    if i < #ids then C_Timer.After(0, slice)
    else
      -- The class page wants them as they were: their own links and classes are kept apart first.
      local own = { before = {}, after = {}, mask = {}, only = {}, gone = {}, races = new.races, level = new.level, skill = new.skill,
        zone = {}, count = {}, none = {}, class = {} }
      local function copy(t) if not t then return nil end local c = {} for k, v in pairs(t) do c[k] = v end return c end
      for _, id in ipairs(classes) do
        own.mask[id] = number("requiredClasses", id)
        own.before[id], own.after[id] = copy(new.before[id]), copy(new.after[id])
        own.only[id], own.gone[id] = copy(new.only[id]), copy(new.gone[id])
      end
      new.own = own
      -- Class quests are taken out. What stands before one comes before what stands after it, so no chain falls apart.
      for _, id in ipairs(classes) do
        for a, x in pairs(new.before[id] or EMPTY) do
          for b, y in pairs(new.after[id] or EMPTY) do link(new, a, b, RANK[x] >= RANK.any and RANK[y] >= RANK.any and "any" or "soft") end
        end
        for a in pairs(new.before[id] or EMPTY) do new.after[a][id] = nil end
        for b in pairs(new.after[id] or EMPTY) do new.before[b][id] = nil end
        new.before[id], new.after[id] = nil, nil
      end
      for _, t in ipairs({ new.gone, new.only }) do
        for _, set in pairs(t) do for x in pairs(set) do if new.class[x] then set[x] = nil end end end
      end
      reading, received, index, shape = false, false, new, nil
      finished()
    end
    if W and W:IsShown() then update() end
  end
  C_Timer.After(0, slice)
end

---------------------------------------------------------------------------------------------------
-- sending links to someone without QuestieDB, and receiving them
---------------------------------------------------------------------------------------------------
-- One record per quest: "id.level.count.zone.races.profession", then what comes before it, a sign and the ID each (IDs and numbers in base 36).
-- "id!" = a class quest, "id" = Questie doesn't have it. count = how many quests follow, so the other side can tell when something is missing.
local SIGNS = { ["+"] = "all", ["/"] = "any", [">"] = "soft", ["<"] = "with", ["="] = "start", ["!;"] = "order",
  ["!+"] = "all", ["!/"] = "any", ["!>"] = "soft", ["!<"] = "with", ["!="] = "start" }   -- ! = it's gone when you take this one. For > the other way round
local SIGN = { all = "+", any = "/", soft = ">", with = "<", start = "=" }
local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"
local function b36(n)
  local s = ""
  repeat local d = n % 36 s = DIGITS:sub(d + 1, d + 1) .. s n = (n - d) / 36 until n < 1
  return s
end
local function sorted(set, by)
  local t = {}
  for x in pairs(set or EMPTY) do t[#t + 1] = x end
  table.sort(t, by)
  return t
end

local function level(id) return index and index.level[id] or 0 end
local function earlier(a, b)
  local x, y = level(a), level(b)
  if x ~= y then return x < y end
  return a < b
end

local function trade(id)   -- a quest for a profession I don't have, and nobody here is on it
  if quests[id] then return false end
  local p = index and index.skill[id] or received and professionIn(ns.title(id))
  if not p then return false end
  if not learned then readSkills() end
  return not learned[p]
end

local function walk(id, links, fits, found)   -- everything before or after a quest: found(id, how many steps away)
  local todo, far, at = { id }, { [id] = 0 }, 1
  while todo[at] do
    local x = todo[at]
    at = at + 1
    for y, why in pairs(links[x] or EMPTY) do
      if not far[y] and why ~= "order" and fits(y) then
        far[y] = far[x] + 1
        todo[#todo + 1] = y
        found(y, far[y])
      end
    end
  end
end

local function record(id, has)
  if index.class[id] or ns.classOnly(id) then return b36(id) .. "!" end
  if not index.level[id] then return b36(id) end   -- Questie doesn't have it
  local count, rooted, r = 0, true, {}
  local function sent(x) return has[x] or not index.skill[x] end   -- quests for a profession aren't sent, there are too many
  for x in pairs(index.after[id] or EMPTY) do if sent(x) then count = count + 1 end end
  for _, x in ipairs(sorted(index.before[id])) do if sent(x) then
    local why, gone = index.before[id][x], index.gone[x] and index.gone[x][id] or false
    r[#r + 1] = ((why == "soft") == gone and "" or "!") .. SIGN[why] .. b36(x)
    if not index.races[x] then rooted = false end
  end end
  -- a quest that isn't sent can stand between two that are: then say which one goes first
  local reach
  for x in pairs(index.before[id] or EMPTY) do
    if not has[x] then
      if not reach then
        reach = {}
        walk(id, index.before, function(y) return has[y] end, function(y) reach[y] = true end)
      end
      local through = {}
      walk(x, index.before, function(y) if has[y] then through[y] = true end return not has[y] end, function() end)
      for _, y in ipairs(sorted(through)) do if not reach[y] then reach[y] = true r[#r + 1] = "!;" .. b36(y) end end
    end
  end
  for _, x in ipairs(sorted(index.gone[id])) do if not has[x] then r[#r + 1] = "!!" .. b36(x) end end
  for _, x in ipairs(sorted(index.only[id])) do r[#r + 1] = ";" .. b36(x) end
  local zone = rooted and number("zoneOrSort", id) or 0
  local head = { b36(id), b36(level(id)), b36(count), zone > 0 and b36(zone) or "", index.races[id] and b36(index.races[id]) or "", index.skill[id] and b36(index.skill[id]) or "" }
  local text = table.concat(head, "."):gsub("%.+$", "")
  for _, x in ipairs(r) do if #text + #x <= 200 then text = text .. x end end
  return text
end

function ns.hasChains() return findLib() end   -- the index itself is made when it's first needed

function ns.exportChains(ids, done)
  if not findLib() then return done({}) end
  if not index or reading or index.owners ~= owners() then
    waiting[#waiting + 1] = function() if index and lib then ns.exportChains(ids, done) else done({}) end end
    return read()
  end
  local far, had = {}, {}
  for k, v in pairs(ids) do
    local id = v == true and k or v
    if type(id) == "number" and not had[id] then
      had[id], far[id] = true, 0
    end
  end
  for id in pairs(had) do
    local function found(x, n) far[x] = math.min(far[x] or n, n) end
    if not index.class[id] then
      local function useful(x) return had[x] or not index.skill[x] end
      walk(id, index.before, useful, found)
      walk(id, index.after, useful, found)
    end
  end
  local out, size = {}, 0
  for _, id in ipairs(sorted(far, function(a, b) if far[a] ~= far[b] then return far[a] < far[b] end return a < b end)) do
    local r = record(id, far)
    size = size + #r + 1
    if size > MOST_SENT then break end   -- the farthest ones. The counts of the others say that something is missing
    out[#out + 1] = r
  end
  done(out)
end

local BIGGEST = 36 ^ 5   -- quest IDs are far below this
local function parse(r)   -- comes from other players, so nothing in it is taken for granted
  if type(r) ~= "string" or #r > 200 or r:find("[^a-z0-9./+><=;!]") then return nil end
  local head, rest = r:match("^([a-z0-9.]+)(.*)$")
  if not head then return nil end
  local n = {}
  for x in (head .. "."):gmatch("([^.]*)%.") do
    if #x > (#n == 4 and 7 or 5) or #n >= 6 then return nil end   -- the fifth is a race mask
    n[#n + 1] = x ~= "" and tonumber(x, 36) or 0
  end
  local q = { id = n[1], level = n[2] or 0, count = n[3] or 0, zone = n[4] or 0, races = n[5] or 0, skill = n[6] or 0, links = {}, none = #n == 1 }
  if q.id < 1 then return nil end
  if rest == "!" then q.class = true return q end
  local at = 1
  while at <= #rest do
    local sign, x, to = rest:match("^([/+><=;!]+)([a-z0-9]+)()", at)
    local id = x and #x <= 5 and tonumber(x, 36)
    if not id or id < 1 or id >= BIGGEST or not (SIGNS[sign] or sign == ";" or sign == "!!") then return nil end
    q.links[#q.links + 1] = { sign, id }
    at = to
  end
  return q
end

local function learn()   -- make the index from everything others sent
  local t = newIndex()
  for _, r in ipairs(type(options().learned) == "table" and options().learned or EMPTY) do
    local q = parse(r)
    if q and q.class then t.class[q.id] = true
    elseif q then
      local id = q.id
      t.level[id], t.count[id], t.none[id] = q.level, q.count, q.none or nil
      if q.zone > 0 then t.zone[id] = q.zone end
      if q.races > 0 then t.races[id] = q.races end
      if PROFESSIONS[q.skill] then t.skill[id] = q.skill end
      for _, l in ipairs(q.links) do
        local sign, x = l[1], l[2]
        if ns.classOnly(x) then   -- never shows
        elseif sign == ";" then mark(t.only, id, x)
        elseif sign == "!!" then mark(t.gone, id, x)
        else
          link(t, x, id, SIGNS[sign])
          if sign == ">" or sign ~= "!;" and sign ~= "!>" and sign:sub(1, 1) == "!" then mark(t.gone, x, id) end
        end
      end
    end
  end
  received, index, shape = true, t, nil
end

function ns.importChains(records)
  if findLib() or type(records) ~= "table" or not ns.settings then return end   -- our own data is better
  local new, had, all = {}, {}, {}
  for i = 1, MOST_AT_ONCE do
    local q = parse(records[i])
    if q and not had[q.id] then had[q.id] = true new[#new + 1] = records[i] end
  end
  if #new == 0 then return end
  for _, r in ipairs(type(options().learned) == "table" and options().learned or EMPTY) do
    local q = parse(r)
    if q and not had[q.id] then had[q.id] = true all[#all + 1] = r end
  end
  for _, r in ipairs(new) do all[#all + 1] = r end
  local kept = {}
  for i = math.max(1, #all - MOST_LEARNED + 1), #all do kept[#kept + 1] = all[i] end   -- the oldest go first
  options().learned = kept
  learn()
end

-- Is the whole way before / after this quest known? Only received links can have holes.
local function hole(id, back)
  if not received then return false end
  if not index.level[id] then return true end
  if back then
    for x, why in pairs(index.before[id] or EMPTY) do if why ~= "order" and not index.level[x] then return true end end
    return false
  end
  local n = 0
  for _, why in pairs(index.after[id] or EMPTY) do if why ~= "order" then n = n + 1 end end
  return n < (index.count[id] or 0)
end

---------------------------------------------------------------------------------------------------
-- who can do a quest
---------------------------------------------------------------------------------------------------
local function raceBits(m)   -- nil = no idea, so nothing is ruled out
  local race, side, secret = global("UnitRace"), global("UnitFactionGroup"), global("issecretvalue")
  local id = race and m.unit and select(3, race(m.unit))
  if type(id) ~= "number" or secret and secret(id) then id = nil end
  local mask = id and (SKYBORNE[id] or id >= 1 and id <= 32 and 2 ^ (id - 1))
  mask = mask or side and SIDES[side("player") or ""]   -- a group is one faction
  return mask and bitsOf(mask) or nil
end
local function can(m, id)
  local mask = index and index.races[id]
  return not mask or not m.races or common(mask, m.races) > 0
end
local function forClass(id) return ns.classOnly(id) or index and index.class[id] or false end
local function fits(id)   -- somebody here can do it
  if forClass(id) or trade(id) then return false end
  for _, m in ipairs(people) do if can(m, id) then return true end end
  return #people == 0
end

---------------------------------------------------------------------------------------------------
-- which chains, and the order in them
---------------------------------------------------------------------------------------------------
-- A quest's step = the longest way to it. Goes through quests that aren't shown too, so nothing ever stands before what it needs.
local function measure(c)
  local function depth(links)
    local len = {}
    local function go(id)
      if len[id] then return len[id] end
      len[id] = 0   -- also the way out if the data ever runs in a circle
      local n = 0
      for x in pairs(links[id] or EMPTY) do n = math.max(n, go(x)) end
      len[id] = n + (c.has[id] and 1 or 0)
      return len[id]
    end
    return go
  end
  local from, to = depth(index.before), depth(index.after)
  c.step, c.total = {}, {}
  c.ids = sorted(c.has)
  for _, id in ipairs(c.ids) do c.step[id] = from(id) c.total[id] = c.step[id] + to(id) - 1 end
  table.sort(c.ids, function(a, b)
    if c.step[a] ~= c.step[b] then return c.step[a] < c.step[b] end
    return earlier(a, b)
  end)
end

-- active = { [questID] = true }. Returns the chains, each { ids in order, step, total, active, up, down, far }, the quests in no chain,
-- and the ones we know nothing about. up / down = comes before / after a quest someone is on. What is neither isn't in it.
local function chainsOf(active)
  local ids, owner, chains, alone, unknown = {}, {}, {}, {}, {}
  for id in pairs(active) do if not forClass(id) then ids[#ids + 1] = id end end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local c = { has = {}, active = {}, up = {}, down = {}, far = {} }
    c.active[id], c.has[id], c.far[id] = true, true, 0
    local function add(dir) return function(x, n) dir[x], c.has[x] = true, true c.far[x] = math.min(c.far[x] or n, n) end end
    if index then
      walk(id, index.before, fits, add(c.up))
      walk(id, index.after, fits, add(c.down))
    end
    local same = {}   -- shares a quest with a chain we already have: the same chain
    for x in pairs(c.has) do if owner[x] then same[owner[x]] = true end end
    for o in pairs(same) do
      for _, f in ipairs({ "has", "active", "up", "down" }) do for y in pairs(o[f]) do c[f][y] = true end end
      for y, n in pairs(o.far) do c.far[y] = math.min(c.far[y] or n, n) end
      o.dead = true
    end
    for x in pairs(c.has) do owner[x] = c end
    chains[#chains + 1] = c
  end
  local out = {}
  for _, c in ipairs(chains) do
    if not c.dead and index then
      for id in pairs(c.has) do
        if (c.up[id] or c.active[id]) and hole(id, true) or (c.down[id] or c.active[id]) and hole(id, false) then c.more = true break end
      end
    end
    if c.dead then
    elseif not next(c.has, next(c.has)) and (not c.more or not index.level[next(c.has)]) then
      local id = next(c.has)
      if index and (not index.level[id] or index.none[id]) then unknown[#unknown + 1] = id else alone[#alone + 1] = id end
    else
      measure(c)
      out[#out + 1] = c
    end
  end
  table.sort(out, function(a, b) return earlier(a.ids[1], b.ids[1]) end)
  table.sort(alone, earlier)
  return out, alone, unknown
end

---------------------------------------------------------------------------------------------------
-- everyone's state
---------------------------------------------------------------------------------------------------
-- on, ready, done, no, skip = took another way, so it isn't missing, cant = wrong race, nil = not known yet
local states, sure = {}, {}   -- per player; sure = done, because they're on a quest that needs it

-- The addon keeps class quests out of my log, so for the class page the game is asked whether I'm on one.
function Z.status(m, id)
  local log = Z.real and m.me and global("C_QuestLog")
  if log and log.IsOnQuest(id) then return (log.IsComplete(id) or log.ReadyForTurnIn(id)) and "ready" or "on" end
  return ns.state(m.key, id)
end
local function taken(m, id) return taking(Z.status(m, id)) end

local function covered(m, id)   -- they don't have it and never did: is that fine?
  local memo, c = m.skips, home[id]
  if not index then return false end
  if memo[id] ~= nil then return memo[id] end
  memo[id] = false
  local fine = false
  for x in pairs(index.gone[id] or EMPTY) do fine = fine or taken(m, x) end
  for x in pairs(index.only[id] or EMPTY) do fine = fine or taken(m, x) end
  for x, why in pairs(index.before[id] or EMPTY) do fine = fine or why == "with" and ns.state(m.key, x) == "done" end
  if not fine and c then   -- everything it leads to here is taken, or they went there another way
    local n, open = 0, false
    for x, why in pairs(index.after[id] or EMPTY) do
      if c.has[x] and (why == "any" or why == "all") and can(m, x) then
        n = n + 1
        local ok = taken(m, x)
        if not ok and why == "any" then
          for y, w in pairs(index.before[x]) do ok = ok or w == "any" and y ~= id and ns.state(m.key, y) == "done" end
        end
        if not (ok or covered(m, x)) then open = true break end
      end
    end
    fine = n > 0 and not open
  end
  memo[id] = fine
  return fine
end

local function state(m, id)
  local t = states[m.key]
  if t[id] == nil then
    local s = Z.status(m, id)
    if taking(s) then t[id] = s
    elseif not can(m, id) then t[id] = "cant"
    elseif s == "no" then t[id] = covered(m, id) and "skip" or "no"
    else t[id] = sure[m.key][id] and "done" or false end
  end
  return t[id] or nil
end

local function forgetStates(quests)
  for _, m in ipairs(people) do
    states[m.key], sure[m.key], m.skips = {}, {}, {}
    if index and m.known then
      local s = sure[m.key]
      local function back(id)
        local only, n = nil, 0
        for x, why in pairs(index.before[id] or EMPTY) do
          if why == "all" and not s[x] then s[x] = true back(x) end
          if why == "any" and can(m, x) then only, n = x, n + 1 end
        end
        if n == 1 and not s[only] then s[only] = true back(only) end
      end
      for id in pairs(quests) do local x = ns.state(m.key, id) if x == "on" or x == "ready" then back(id) end end
    end
  end
end

---------------------------------------------------------------------------------------------------
-- what a quest is called, and where it is
---------------------------------------------------------------------------------------------------
local function titleOf(id)
  local t = not quests[id] and get("name", id)
  return type(t) == "string" and t ~= "" and t or ns.title(id)
end

-- Some quests exist once per town, and you can only do one of them ("Camping 101: Cooking"). As long as nobody took one, one line will do.
local function foldTwins(c)   -- c.list = the quests that get a line, c.twins[id] = how many versions that line stands for
  c.list, c.twins, c.folded, c.rep, c.same = {}, {}, {}, {}, {}   -- rep = the version that stands for this one, same = all it stands for
  local first = {}
  local function used(id) for _, m in ipairs(people) do if taken(m, id) then return true end end return false end
  for round = 1, 2 do   -- the ones somebody took come first
    for _, id in ipairs(c.ids) do
      if index.only[id] and used(id) == (round == 1) then
        local t = c.step[id] .. titleOf(id)
        local x = first[t]
        if round == 2 and x and index.only[id][x] then 
          c.folded[id], c.twins[x], c.rep[id] = true, (c.twins[x] or 1) + 1, x
          c.same[x] = c.same[x] or { x }
          table.insert(c.same[x], id)
        else first[t] = x or id end
      end
    end
  end
  for _, id in ipairs(c.ids) do if not c.folded[id] then c.list[#c.list + 1] = id end end
end

local function zoneOf(id)
  local zone = lib and number("zoneOrSort", id) or index and index.zone[id] or 0
  if zone <= 0 then return nil end
  local ok, name = pcall(function() return C_Map.GetAreaInfo(zone) end)
  return ok and type(name) == "string" and name ~= "" and name or nil
end

local chains, alone, unknown = {}, {}, {}
local P = { list = {} }   -- quests that want the same mobs as another one

local asked, pestered = {}, {}
-- Doesn't look at the answers, only at everyone's quest log, so the question doesn't change with each answer.
local function askFor()
  local others, want, ids = {}, {}, {}
  for _, m in ipairs(people) do if m.addon and m.known and not m.me then others[#others + 1] = m end end
  local function add(id, far)
    if want[id] and want[id] <= far then return end
    local open, unsure = false, false
    for _, m in ipairs(others) do
      local s = ns.state(m.key, id)
      if s ~= "on" and s ~= "ready" and can(m, id) then
        open = true
        if not sure[m.key][id] then unsure = true end
      end
    end
    if not open then return end
    if not want[id] then ids[#ids + 1] = id end
    want[id] = far + (unsure and 0 or 1000)   -- follows from what they're on: only if there's room
  end
  local function instead(id, far) for x in pairs(index and index.only[id] or EMPTY) do if fits(x) then add(x, far + 50) end end end
  for _, t in ipairs({ alone, unknown }) do for _, id in ipairs(t) do add(id, 0) instead(id, 0) end end
  for _, c in ipairs(chains) do
    for _, id in ipairs(c.ids) do
      local far = c.far[id]
      if c.up[id] or far <= 1 or options().whole then
        add(id, far)
        if c.up[id] or far == 0 then   -- did they take another way?
          instead(id, far)
          for x in pairs(index.after[id] or EMPTY) do if c.has[x] then add(x, far + 50) end end
        end
      end
    end
  end
  for _, id in ipairs(Z.ids or EMPTY) do add(id, 100) end   -- the zone I'm looking at
  for _, id in ipairs(Z.vids or EMPTY) do add(id, 1) end   -- the chain I'm visiting
  table.sort(ids, function(a, b) if want[a] ~= want[b] then return want[a] < want[b] end return a < b end)
  asked = {}
  for i = 1, math.min(#ids, MOST_ASKED) do asked[ids[i]] = true end
  ns.ask(asked)
  if lib or not ns.askChains then return end
  local missing = {}
  for id in pairs(quests) do if not forClass(id) and not index.level[id] then missing[#missing + 1] = id end end
  for _, c in ipairs(chains) do   -- sent before, but some of it was left out or has been dropped here: ask once more
    if c.more then for id in pairs(c.active) do if index.level[id] and not pestered[id] then pestered[id] = true missing[#missing + 1] = id end end end
  end
  table.sort(missing)
  ns.askChains(#others > 0 and missing or {})
end

---------------------------------------------------------------------------------------------------
-- the journal: what a chain looks like from where I am
---------------------------------------------------------------------------------------------------
-- on, ready, done, skip and cant come from state(). For the rest: open = I can pick it up now, next = right after something I'm
-- doing or can pick up, later = further on.
local CARD_W, CARD_H, GAP, STEP_Y, BEND = 204, 48, 22, 76, 14   -- a card, the space next to it, from row to row, a line passing a row
local MOST_CARDS, MOST_LINES = 200, 600   -- in one tree. No real chain comes close: this is for made-up or broken data from someone else
local FITS = 6             -- rows on the page. A taller tree gets its long stretches folded: "4 steps done", "5 more steps"
local unfolded = {}        -- cards I clicked open, this session

local function beside(c, links, id)   -- what comes right before / after a quest here. Versions of the same quest count as one
  local t = {}
  for _, v in ipairs(c.same and c.same[id] or { id }) do
    for x, why in pairs(links[v] or EMPTY) do
      x = c.rep and c.rep[x] or x
      if c.has[x] and why ~= "order" and x ~= id then t[x] = why end
    end
  end
  return t
end
local function dead(s) return s == "skip" or s == "cant" end

local function open(m, c, id)   -- as far as the chain goes, could this player pick it up now?
  local any, got = false, false
  for x, why in pairs(index and beside(c, index.before, id) or EMPTY) do
    if can(m, x) then
      local s = state(m, x)
      if why == "any" then any, got = true, got or s == "done"
      elseif why == "with" or why == "start" then if not (s == "on" or s == "ready" or why == "start" and s == "done") then return false end
      elseif why == "all" then if s ~= "done" then return false end
      elseif s ~= "done" and s ~= "skip" then return false end   -- a quest that leads here: that one first
    end
  end
  return got or not any
end

local function me() for _, m in ipairs(people) do if m.me then return m end end end
local BUSY = { ready = 1, on = 2, open = 3 }

-- A class quest can need a quest that isn't in its box: the first one of those I still have to do
function Z.missing(m, c, id)
  local one, met
  for x, why in pairs(index.before[id] or EMPTY) do
    if why ~= "soft" and why ~= "order" and can(m, x) then
      local s = not c.has[x] and Z.status(m, x)
      if why == "any" then
        if c.has[x] or s == "done" then met = true elseif not one or earlier(x, one) then one = x end
      elseif not c.has[x] and s ~= "done" and not ((why == "with" or why == "start") and taking(s)) then return x end
    end
  end
  return not met and one or nil
end

local function look(c)   -- c.mark[id] = one of the words above, c.now = what I can do now
  local m = me()
  c.mark, c.now, c.need = {}, {}, nil
  for _, id in ipairs(c.list) do
    local s = c.other and "later" or m and state(m, id) or "no"   -- another class: there's no progress of mine to show
    if s == "no" then s = not c.class and P.twin(m, id) and "done" or open(m or EMPTY, c, id) and "open" or "later" end
    if s == "open" and c.class and m then
      local need = Z.missing(m, c, id)
      if need then s = "later" if id == c.first then c.need = need end end
    end
    c.mark[id] = s
    if BUSY[s] then c.now[#c.now + 1] = id end
  end
  for _, id in ipairs(c.now) do
    for x in pairs(index and beside(c, index.after, id) or EMPTY) do if c.mark[x] == "later" then c.mark[x] = "next" end end
  end
  table.sort(c.now, function(a, b)
    if c.mark[a] ~= c.mark[b] then return BUSY[c.mark[a]] < BUSY[c.mark[b]] end
    return c.step[a] < c.step[b] or c.step[a] == c.step[b] and earlier(a, b)
  end)
  -- The end goal: the end of the longest way from here, or from the start if there is nothing left to do. As long: the higher level
  c.left, c.via = {}, {}
  local ends = {}
  local function left(id)   -- how many steps still follow, and which one leads furthest
    if c.left[id] then return c.left[id] end
    c.left[id], ends[id] = 0, level(id)
    local n, best = 0, nil
    for _, x in ipairs(sorted(index and beside(c, index.after, id) or EMPTY, earlier)) do
      if not dead(c.mark[x]) then
        local k = 1 + left(x)
        if k > n or k == n and ends[x] > ends[best] then n, best = k, x end
      end
    end
    c.left[id], c.via[id] = n, best
    if best then ends[id] = ends[best] end
    return n
  end
  for _, id in ipairs(c.list) do left(id) end
  local from
  for _, id in ipairs(#c.now > 0 and c.now or c.list) do
    if not dead(c.mark[id]) and (not from or c.left[id] > c.left[from] or c.left[id] == c.left[from] and ends[id] > ends[from]) then from = id end
  end
  c.way, c.togo = {}, from and c.left[from] or 0
  local n = 0
  from = from or c.list[#c.list]
  while from and n <= #c.list do
    c.goal, c.way[from], n = from, true, n + 1
    from = c.via[from]
  end
end

local function choose(c)   -- which quests get a card. The rest is counted
  local show, n = {}, 0
  local function add(id) if c.mark[id] and not show[id] then show[id] = true n = n + 1 end end
  if options().whole then for _, id in ipairs(c.list) do add(id) end return show, 0 end
  local from, more = {}, {}
  for _, id in ipairs(c.list) do   -- where I am, and where the others are
    local here = c.mark[id] == "on" or c.mark[id] == "ready"
    for _, m in ipairs(columns) do local s = ns.state(m.key, id) here = here or s == "on" or s == "ready" end
    if here then from[#from + 1] = id elseif c.mark[id] == "open" then more[#more + 1] = id end
  end
  table.sort(more, function(a, b) if c.left[a] ~= c.left[b] then return c.left[a] > c.left[b] end return earlier(a, b) end)
  for i = 1, math.min(#more, NEXT) do from[#from + 1] = more[i] end   -- what I can pick up: the ones that lead furthest
  for id in pairs(c.way) do add(id) end
  if c.pin then from[#from + 1] = c.pin end   -- the quest I came to see
  for _, id in ipairs(from) do
    add(id)
    local after = {}
    for x in pairs(beside(c, index.after, id)) do if not dead(c.mark[x]) then after[#after + 1] = x end end
    table.sort(after, function(a, b) if c.left[a] ~= c.left[b] then return c.left[a] > c.left[b] end return earlier(a, b) end)
    for i = 1, math.min(#after, NEXT) do add(after[i]) end
  end
  local todo = sorted(show)
  for _, id in ipairs(todo) do   -- and everything on the way there
    for x in pairs(beside(c, index.before, id)) do if not show[x] and not dead(c.mark[x]) then add(x) todo[#todo + 1] = x end end
  end
  local others = {}
  for _, id in ipairs(c.list) do if not show[id] and not dead(c.mark[id]) then others[#others + 1] = id end end
  if #others <= 3 then for _, id in ipairs(others) do add(id) end return show, 0 end   -- not worth hiding
  return show, #others
end

-- The tree: a list of cards { id or more or done, layer, x }, and lines { from card, to card, bends }.
local function plan(c, tight)
  local show, hidden = choose(c)
  local ids, pre = {}, {}
  for _, id in ipairs(c.list) do if show[id] then ids[#ids + 1] = id end end   -- in an order where nothing stands before what it needs
  local cards, card = {}, {}
  local function new(e) cards[#cards + 1], e.pre = e, {} return e end

  -- steps that are done: only the last ones, right before what's still to do, and not even those if it's tight. The others become one card
  local keep, gone = {}, {}
  for _, id in ipairs(ids) do
    if c.mark[id] ~= "done" and not tight then
      for x in pairs(beside(c, index.before, id)) do keep[x] = true end
    end
  end
  if c.pin then   -- never fold the quest I came to see, nor what follows it (the folded card would stand both before and after it)
    local todo, i = { c.pin }, 1
    keep[c.pin] = true
    while todo[i] do
      for x in pairs(beside(c, index.after, todo[i])) do if not keep[x] then keep[x] = true todo[#todo + 1] = x end end
      i = i + 1
    end
  end
  for _, id in ipairs(ids) do if c.mark[id] == "done" and not keep[id] then gone[#gone + 1] = id end end
  if #gone < 2 or options().whole or #gone == #ids or unfolded[gone[1]] then gone = {} end
  if #gone > 0 then
    local top = new({ done = #gone, first = gone[1] })
    for _, id in ipairs(gone) do card[id] = top end
  end
  for _, id in ipairs(ids) do if not card[id] then card[id] = new({ id = id }) end end

  -- what comes right before each card, looking through quests that aren't shown, and without short cuts (a > c when there is a > b > c)
  local function shownBefore(id, found, seen)
    for x in pairs(beside(c, index.before, id)) do
      if not seen[x] then
        seen[x] = true
        if card[x] then found[card[x]] = true else shownBefore(x, found, seen) end
      end
    end
  end
  for i, e in ipairs(cards) do e.no = i end
  for _, e in ipairs(cards) do
    e.above = {}
    if e.id then
      local found = {}
      shownBefore(e.id, found, {})
      for p in pairs(found) do
        if p.no < e.no then e.pre[p] = true for a in pairs(p.above) do e.above[a] = true end end   -- always so, unless the data runs in a circle
      end
      for a in pairs(e.above) do e.pre[a] = nil end
      for p in pairs(e.pre) do e.above[p] = true end
    end
  end
  local function kidsOf() for _, e in ipairs(cards) do e.kids = {} end for _, e in ipairs(cards) do for p in pairs(e.pre) do table.insert(p.kids, e) end end end
  kidsOf()

  local function layers()
    local most = 0
    for _, e in ipairs(cards) do e.layer = nil end
    local function at(e)
      if e.layer then return e.layer end
      e.layer = 1
      local n = 0
      for p in pairs(e.pre) do n = math.max(n, at(p)) end
      e.layer = n + 1
      return e.layer
    end
    for _, e in ipairs(cards) do most = math.max(most, at(e)) end
    for _, e in ipairs(cards) do   -- a side entrance stands right above what it leads to
      if not next(e.pre) and #e.kids > 0 then
        local n = most
        for _, k in ipairs(e.kids) do n = math.min(n, k.layer - 1) end
        e.layer = n
      end
    end
    return most
  end

  local high = layers()
  if high > FITS and not tight and not options().whole then return plan(c, true) end
  if high > FITS and tight then   -- later steps in a row become one card
    local used = {}
    local function plain(e)
      if not e.id or used[e] or c.mark[e.id] ~= "later" or e.id == c.goal or e.id == c.pin or #e.kids ~= 1 then return false end
      local n = 0
      for _ in pairs(e.pre) do n = n + 1 end
      if n ~= 1 then return false end
      for _, m in ipairs(columns) do local s = ns.state(m.key, e.id) if s == "on" or s == "ready" then return false end end
      return true
    end
    for _, e in ipairs(cards) do
      if plain(e) then
        local run = { e }
        while plain(run[#run].kids[1]) do run[#run + 1] = run[#run].kids[1] end
        for _, x in ipairs(run) do used[x] = true end
        if #run > 1 and not unfolded[e.id] then
          e.more, e.first, e.id = run, e.id, nil
          local last = run[#run].kids[1]
          for i = 2, #run do run[i].drop = true end
          e.kids = { last }
          last.pre[run[#run]], last.pre[e] = nil, true
        end
      end
    end
    for i = #cards, 1, -1 do if cards[i].drop then table.remove(cards, i) end end
    layers()
  end

  -- where everything goes: each row in the order of what's above it, as close under it as it fits. A line that skips a row gets a place in it
  local rows, lines, deep, drawn = {}, {}, 0, 0
  for _, e in ipairs(cards) do
    e.w, deep = CARD_W, math.max(deep, e.layer)
    rows[e.layer] = rows[e.layer] or {}
    table.insert(rows[e.layer], e)
  end
  for i = 1, deep do rows[i] = rows[i] or {} end
  for i, e in ipairs(cards) do e.no = i end
  for _, e in ipairs(cards) do
    for _, p in ipairs(sorted(e.pre, function(a, b) return a.no < b.no end)) do
      drawn = drawn + 4 * (e.layer - p.layer) - 1   -- up to three lines per row it goes down, and one past each row in between
      if drawn > MOST_LINES then break end
      local way, last = {}, p
      for y = p.layer + 1, e.layer - 1 do
        local bend = { w = BEND, layer = y, up = { last }, no = p.no + y / 100 }
        table.insert(rows[y], bend)
        way[#way + 1], last = bend, bend
      end
      e.up = e.up or {}
      table.insert(e.up, last)
      lines[#lines + 1] = { p, e, way }
    end
  end
  for y, row in ipairs(rows) do
    for _, e in ipairs(row) do
      local sum = 0
      for _, p in ipairs(e.up or EMPTY) do sum = sum + p.x end
      e.want = e.up and sum / #e.up or 0
    end
    table.sort(row, function(a, b) if a.want ~= b.want then return a.want < b.want end return a.no < b.no end)
    local at, off = nil, 0
    for _, e in ipairs(row) do
      local x = at and math.max(e.want, at + e.w / 2) or e.want
      e.x, off, at = x, off + e.want - x, x + e.w / 2 + GAP
    end
    for _, e in ipairs(row) do e.x = e.x + off / #row end
  end
  local left, right = 0, 0
  for _, row in ipairs(rows) do for _, e in ipairs(row) do left, right = math.min(left, e.x - e.w / 2), math.max(right, e.x + e.w / 2) end end
  return { cards = cards, lines = lines, left = left, width = right - left, rows = deep, hidden = hidden }
end

---------------------------------------------------------------------------------------------------
-- words
---------------------------------------------------------------------------------------------------
local function text(parent, font, justify)
  local s = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
  s:SetJustifyH(justify or "LEFT")
  s:SetWordWrap(false)
  return s
end
local function names(who, most)
  local t = {}
  for i = 1, math.min(#who, most) do t[i] = who[i] end
  return table.concat(t, ", ") .. (#who > most and " and " .. #who - most .. " more" or "")
end
local function npc(field, id)   -- who gives it, who takes it
  local who = get(field, id)
  local x = type(who) == "table" and type(who[1]) == "table" and who[1][1]
  if type(x) ~= "number" or type(lib.Npc) ~= "table" then return nil end
  local ok, name = pcall(function() return lib.Npc.name(x) end)
  return ok and type(name) == "string" and name ~= "" and name or nil
end
local function objectives(id)   -- of a quest in my own log
  local ok, list = pcall(C_QuestLog.GetQuestObjectives, id)
  local t = {}
  for _, o in ipairs(ok and type(list) == "table" and list or EMPTY) do if type(o.text) == "string" and o.text ~= "" then t[#t + 1] = { o.text, o.finished } end end
  return t
end
local function progress(id) for _, o in ipairs(objectives(id)) do if not o[2] then return o[1] end end end
local function under(c, id)   -- the small line on a card
  local s, lvl = c.mark[id], level(id) > 0 and "Level " .. level(id) or nil
  if s == "ready" then local who = npc("finishedBy", id) return who and "Turn in to " .. who or "Ready to turn in"
  elseif s == "on" then return progress(id) or "On it"
  elseif s == "open" then local who = npc("startedBy", id) return who and "Pick up from " .. who or "You can pick this up"
  elseif s == "done" then return "Done"
  elseif s == "skip" then return "Not needed"
  elseif s == "cant" then return "Not for your race"
  elseif c.left[id] == 0 and id ~= c.goal and not c.lone then return "Another way it can end" .. (lvl and ", " .. lvl:lower() or "")
  elseif id == c.goal then return "End goal" .. (lvl and ", " .. lvl:lower() or "")
  elseif s == "next" then return "Next" .. (lvl and ", " .. lvl:lower() or "") end
  local who = npc("startedBy", id)   -- further on: many steps have the same name, so say who gives them
  return (lvl or "Later") .. (who and ", from " .. who or "")
end
local function now(c)   -- the line at the top of the page
  if c.other then
    local who = npc("startedBy", c.first)
    return "Starts with |cffffd100" .. titleOf(c.first) .. "|r" .. (who and ", from " .. who or "") .. "."
  end
  if c.need then return "First do |cffffd100" .. titleOf(c.need) .. "|r." end
  local t = {}
  for i = 1, math.min(2, #c.now) do
    local id = c.now[i]
    local s, name = c.mark[id], "|cffffd100" .. titleOf(id) .. "|r"
    if s == "ready" then local who = npc("finishedBy", id) t[i] = "turn in " .. name .. (who and " to " .. who or "")
    elseif s == "on" then t[i] = "finish " .. name
    else local who = npc("startedBy", id) t[i] = "pick up " .. name .. (who and " from " .. who or "") end
  end
  if #t == 0 then return c.mark[c.goal or c.lone or 0] == "done" and "You finished this chain." or "Nothing you can do here right now." end
  return "Now: " .. table.concat(t, ", then ") .. (#c.now > 2 and ", and " .. #c.now - 2 .. " more" or "") .. "."
end

---------------------------------------------------------------------------------------------------
-- two quests, the same mobs
---------------------------------------------------------------------------------------------------
do
local ANY = { has = setmetatable({}, { __index = function() return true end }) }   -- a chain with every quest in it, for open()
local ORDER = { ready = 1, on = 2, open = 3, wait = 4, later = 5, done = 6 }

function P.look()   -- worked out once, and again only when the data changes. Needs QuestieDB on this PC: the others don't send mobs
  if not (lib and index) or reading or P.index == index then return end
  P.index, P.list = index, {}
  local from = index
  ns.findPairs({ index = index, get = get, number = number, title = titleOf, lib = lib }, function(found)
    if P.index ~= from then return end
    P.list, P.ready = found, from
    ns.matrixRefresh(true)
  end)
end

-- Versions of one quest: the same name, only one of them can be done, and neither leads to the other
local twins, twinsOf = {}, nil
local function versions(id)
  if twinsOf ~= index then
    twins, twinsOf = {}, index
    local function name(x) return get("name", x) or titleOf(x) end
    for _, set in ipairs({ index.only, index.gone }) do
      for a, others in pairs(set) do
        for b in pairs(others) do
          if not (index.before[a] or EMPTY)[b] and not (index.before[b] or EMPTY)[a] and name(a) == name(b) then
            twins[a], twins[b] = twins[a] or {}, twins[b] or {}
            twins[a][b], twins[b][a] = true, true
          end
        end
      end
    end
  end
  return twins[id] or EMPTY
end
P.versions = versions
function P.twin(m, id)   -- did they do another version of it?
  if not (m and index) then return false end
  for x in pairs(versions(id)) do if Z.status(m, x) == "done" then return true end end
  return false
end
function P.done(id)
  local m = me()
  if not (m and index) then return false end
  local s = state(m, id)
  return s == "done" or s ~= "on" and s ~= "ready" and P.twin(m, id)
end
function P.watch(m, id, t)   -- for update(): whatever can turn the tag on this quest gray
  for _, x in ipairs(P.list[id] or EMPTY) do
    t[#t + 1] = ns.state(m.key, x.id) or "?"
    if index then for y in pairs(versions(x.id)) do t[#t + 1] = ns.state(m.key, y) or "?" end end
  end
end

function P.how(m, id)   -- ready, on, open, wait (not my level yet), later, done, skip or cant
  local s = P.done(id) and "done" or state(m, id)
  if s and s ~= "no" then return s end
  return open(m, ANY, id) and (number("requiredLevel", id) > Z.level() and Z.level() > 0 and "wait" or "open") or "later"
end
function P.of(id)   -- the quests that want the same mobs, for me: { pair, how }. how = ready, on, open, wait (not my level yet), later, done
  local m, all, out, had = me(), {}, {}, {}
  if not (m and P.index == index and P.list[id]) or dead(state(m, id)) and not P.done(id) then return out end
  for _, x in ipairs(P.list[id]) do
    local s = P.how(m, x.id)
    if fits(x.id) and can(m, x.id) and not dead(s) then
      all[#all + 1] = { x, s, #all + (s == "done" and state(m, x.id) ~= "done" and 1000 or 0) }   -- of two done versions: the one I did
    end
  end
  table.sort(all, function(a, b) if ORDER[a[2]] ~= ORDER[b[2]] then return ORDER[a[2]] < ORDER[b[2]] end return a[3] < b[3] end)
  for _, p in ipairs(all) do   -- one line per name, a live one before a done one
    local name = titleOf(p[1].id)
    if not had[name] then had[name] = true out[#out + 1] = p end
  end
  return out
end

function P.pick(id)   -- Shift or Alt held: the quest to go to, the first or the second one
  local i = IsShiftKeyDown() and 1 or IsAltKeyDown() and 2
  if not i then return nil end
  local all = P.of(id)
  local p = all[i] or all[1]
  return p and p[1].id
end

local function when(x, s)
  if s == "ready" then return "Ready to turn in" elseif s == "on" then return "You're on it"
  elseif s == "wait" then return "From level " .. number("requiredLevel", x.id)
  elseif s == "later" then return "Not open to you yet" end
  local at = Z.where(x.id)
  return "Pick it up from " .. (at and at.text or npc("startedBy", x.id) or "its quest giver")
end

function P.what(x, alone_)   -- what the other quest wants of them. alone_ = it isn't about both anymore
  return (x.loot2 and "loot " .. x.loot2 .. " from " or "kill ") .. names(x.names, 3) .. "." .. (not alone_ and x.loot and x.loot == x.loot2 and " Get enough for both." or "")
end
function P.tips(id)   -- under a quest in the tooltip
  local all = P.of(id)
  if #all == 0 then return end
  local mine = P.done(id)
  if all[1][2] == "done" then GameTooltip:AddLine("Same mobs, already done:", .6, .6, .6)
  elseif mine then GameTooltip:AddLine("Same mobs, this one is already done:", .6, .6, .6)
  else GameTooltip:AddLine("Same mobs, do them together:", 1, .6, .2) end
  for i = 1, math.min(#all, 4) do
    local x, s = all[i][1], all[i][2]
    local what = P.what(x, mine or s == "done")
    if s == "done" then GameTooltip:AddLine(titleOf(x.id) .. ": " .. what .. " Done.", .55, .55, .55, true)
    else GameTooltip:AddLine("|cffffd100" .. titleOf(x.id) .. "|r: " .. what .. " " .. when(x, s) .. ".", .9, .9, .9, true) end
  end
  if #all > 4 then GameTooltip:AddLine("and " .. #all - 4 .. " more", .7, .7, .7) end
  GameTooltip:AddLine("Shift + right-click: go to " .. titleOf(all[1][1].id), .6, .8, 1)
  if all[2] then GameTooltip:AddLine("Alt + right-click: go to " .. titleOf(all[2][1].id), .6, .8, 1) end
end

function P.line(ids)   -- for the top of the page: the first of these quests that has company I can take on now
  for _, id in ipairs(ids) do
    local p
    for _, x in ipairs(P.done(id) and EMPTY or P.of(id)) do if not (x[1].loot and x[1].loot == x[1].loot2) then p = p or x end end   -- the same item for both isn't two at once
    if p and ORDER[p[2]] <= 3 then
      return "Two at once: " .. titleOf(id) .. " and " .. titleOf(p[1].id) .. " both need " .. names(p[1].names, 2) .. (p[2] == "open" and ". " .. when(p[1], "open") or "") .. "."
    end
  end
  return ""
end

function P.tag(parent)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(22, 14)
  f.back = f:CreateTexture(nil, "ARTWORK")
  f.back:SetAllPoints(f)
  f.back:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
  f.back:SetVertexColor(1, .6, .1)
  f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.text:SetPoint("CENTER", f, "CENTER", 0, 0)
  f.text:SetTextColor(0, 0, 0)
  f.text:SetShadowOffset(0, 0)
  f.text:SetText("x2")
  return f
end
function P.show(tag, id)   -- bright: the other one can be done now. Gray: this one or all the others are done
  local p = id and P.of(id)[1]
  tag:SetShown(p ~= nil)
  if p then
    local gray = p[2] == "done" or P.done(id)
    if gray then tag.back:SetVertexColor(.55, .55, .55) else tag.back:SetVertexColor(1, .6, .1) end
    tag:SetAlpha((gray or ORDER[p[2]] <= 3) and 1 or .45)
  end
  return p ~= nil
end
end

---------------------------------------------------------------------------------------------------
-- the window: the game's own frame with two pages, my chains on the left and the tree on the right
---------------------------------------------------------------------------------------------------
local WIDTH, HEIGHT, TOP, BOTTOM, LEFT_W, HEAD_H, BLOCK_H = 940, 656, 62, 36, 246, 82, 62
local MOST_BLOCKS = 8
local ICONS = { ready = "Interface\\GossipFrame\\ActiveQuestIcon", open = "Interface\\GossipFrame\\AvailableQuestIcon", done = "Interface\\RaidFrame\\ReadyCheck-Ready" }
ICONS.on, ICONS.next = ICONS.ready, ICONS.open   -- gray, the way the game shows them
local STYLE = {   -- the bar, title, small line
  ready = { { 1, .82, 0 }, { 1, .82, 0 }, { 1, 1, 1 } },
  on = { { .85, .62, .15 }, { 1, .82, 0 }, { 1, 1, 1 } },
  open = { { .3, .46, .7 }, { 1, .82, 0 }, { .74, .85, 1 } },
  next = { { .52, .42, .26 }, { .95, .88, .7 }, { .65, .62, .55 } },
  later = { { .32, .29, .25 }, { .72, .69, .63 }, { .62, .59, .54 } },
  done = { { .24, .26, .27 }, { .66, .7, .66 }, { .56, .6, .56 } },
  goal = { { .72, .45, .9 }, { .93, .78, 1 }, { .75, .65, .82 } },
}
STYLE.skip, STYLE.cant = STYLE.later, STYLE.later
local RING = { on = { 1, .82, 0 }, ready = { .3, .95, .3 }, next = { .55, .55, .55 } }
-- Every block is one of the game's own bars: the texture of its health and cast bars in the color of the state, in its metal border.
local BAR, METAL = "Interface\\TargetingFrame\\UI-StatusBar", "Interface\\Tooltips\\UI-Tooltip-Border"
local DARK = "Interface\\Tooltips\\UI-Tooltip-Background"
local PANEL = { bgFile = DARK, edgeFile = METAL, tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } }
local GAUGE = { bgFile = DARK, edgeFile = METAL, tile = true, tileSize = 16, edgeSize = 6, insets = { left = 2, right = 2, top = 2, bottom = 2 } }
local picked, first = nil, 0      -- a quest of the chain that's open; the first block on the left
local tree                        -- plan() of that chain
local draw

local function skin(t, r, g, b)   -- the bar texture in a color
  t:SetTexture(BAR)
  t:SetVertexColor(r, g, b)
end
local function paint(b, style, strong)
  local c, k = style[1], strong and .48 or .38
  b:SetBackdropColor(0, 0, 0, 1)
  b.fill:SetVertexColor(c[1] * k, c[2] * k, c[3] * k)
  k = strong and 1 or .75
  b:SetBackdropBorderColor(.25 + c[1] * .75 * k, .25 + c[2] * .75 * k, .25 + c[3] * .75 * k, 1)   -- metal with a tint
end
local function panel(parent)
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  b:SetBackdrop(PANEL)
  b.fill = b:CreateTexture(nil, "BACKGROUND", nil, 1)   -- over the dark back, under the border
  b.fill:SetPoint("TOPLEFT", b, "TOPLEFT", 3, -3)
  b.fill:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -3, 3)
  b.fill:SetTexture(BAR)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetPoint("TOPLEFT", b, "TOPLEFT", 3, -3)
  hl:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -3, 3)
  hl:SetTexture(BAR)
  hl:SetBlendMode("ADD")
  hl:SetAlpha(.18)
  return b
end
local function gauge(b, x, y, w)   -- how far a chain is
  local g = CreateFrame("Frame", nil, b, "BackdropTemplate")
  g:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", x, y)
  g:SetSize(w, 12)
  g:SetBackdrop(GAUGE)
  g:SetBackdropColor(0, 0, 0, .8)
  g:SetBackdropBorderColor(.7, .65, .55, 1)
  g.bar = g:CreateTexture(nil, "BACKGROUND", nil, 1)
  g.bar:SetPoint("TOPLEFT", g, "TOPLEFT", 2, -2)
  skin(g.bar, 1, .7, .1)
  g.wide = w - 4
  return g
end
local function setGauge(g, done, all)
  g.bar:SetShown(done > 0)
  g.bar:SetSize(math.max(1, g.wide * done / math.max(1, all)), 8)
  if done >= all then skin(g.bar, .2, .75, .2) else skin(g.bar, 1, .7, .1) end
end
local function setIcon(t, s)
  t:SetShown(ICONS[s] ~= nil)
  if ICONS[s] then
    t:SetTexture(ICONS[s])
    t:SetDesaturated(s == "on" or s == "next")
  end
end
local function face(parent, size)   -- a player: the class in a ring
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(size, size)
  f.ring = f:CreateTexture(nil, "BORDER")
  f.ring:SetAllPoints(f)
  f.ring:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
  f.icon = f:CreateTexture(nil, "ARTWORK")
  f.icon:SetSize(size - 4, size - 4)
  f.icon:SetPoint("CENTER", f, "CENTER", 0, 0)
  return f
end
local function setFace(f, m, how)
  local c, at = RING[how], global("CLASS_ICON_TCOORDS")
  at = at and m.class and at[m.class]
  f.ring:SetVertexColor(c[1], c[2], c[3])
  if at then
    f.icon:SetTexture("Interface\\TargetingFrame\\UI-Classes-Circles")
    f.icon:SetTexCoord(at[1], at[2], at[3], at[4])
  else
    f.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
    f.icon:SetTexCoord(0, 1, 0, 1)
  end
  f.icon:SetDesaturated(how == "next")
  f.icon:SetAlpha(how == "next" and .7 or 1)
end
local function classColor(m)
  local all = global("RAID_CLASS_COLORS")
  local c = m.known and all and m.class and all[m.class]
  if c then return c.r, c.g, c.b end
  if not m.known then return .55, .55, .55 end
  return 1, 1, 1
end

local WHERE = { { "ready", "Ready to turn in: ", .3, .95, .3 }, { "on", "On it: ", 1, .82, 0 }, { "done", "Done: ", .6, .7, .6 }, { "no", "Doesn't have it: ", .75, .75, .75 } }
local RIGHT = "Right-click: quest text and rewards"
local function cardTip(e, c)
  if e.done then
    GameTooltip:SetText(e.done .. " steps done", .6, .8, .6)
    GameTooltip:AddLine("Click to see them.", .6, .8, 1)
    return
  elseif e.more then
    GameTooltip:SetText(#e.more .. " more steps", 1, .82, 0)
    local t = {}
    for i, x in ipairs(e.more) do t[i] = titleOf(x.id or e.first) end
    GameTooltip:AddLine(names(t, 8), 1, 1, 1, true)
    GameTooltip:AddLine("Click to see them in the tree.", .6, .8, 1)
    return
  end
  local id, s = e.id, c.mark[e.id]
  GameTooltip:SetText(titleOf(id), 1, .82, 0)
  local info, need, zone = {}, number("requiredLevel", id), zoneOf(id)
  if level(id) > 0 then info[1] = "Level " .. level(id) .. (need > 0 and " (from " .. need .. ")" or "") end
  if zone then info[#info + 1] = zone end
  if #info > 0 then GameTooltip:AddLine(table.concat(info, ", "), .7, .7, .7) end
  if id == c.goal then GameTooltip:AddLine("This is where the chain ends.", .93, .78, 1) end
  if s == "on" or s == "ready" then for _, o in ipairs(objectives(id)) do GameTooltip:AddLine(o[1], o[2] and .5 or 1, o[2] and .8 or 1, o[2] and .5 or 1, true) end end
  local from, to = npc("startedBy", id), npc("finishedBy", id)
  if from and s ~= "done" and s ~= "on" and s ~= "ready" then GameTooltip:AddLine("From " .. from, 1, 1, 1) end
  if to and s ~= "done" then GameTooltip:AddLine("Turn in to " .. to, 1, 1, 1) end
  local twins = c.twins and c.twins[id]
  if twins then GameTooltip:AddLine("There are " .. twins .. " versions of this quest. You can only do one of them.", .7, .7, .7, true) end
  P.tips(id)
  if #people > 1 and not c.class then
    local who = {}
    for _, m in ipairs(people) do
      local x = state(m, id)
      if x then who[x] = who[x] or {} table.insert(who[x], m.me and "you" or m.name) end
    end
    for _, l in ipairs(WHERE) do if who[l[1]] then GameTooltip:AddLine(l[2] .. names(who[l[1]], 8), l[3], l[4], l[5], true) end end
    local click = not (Z.chain and Z.start(id, s)) and ns.clickText(id)
    if click then GameTooltip:AddLine(click, .6, .8, 1) return GameTooltip:AddLine(RIGHT, .6, .8, 1) end
  end
  local where = Z.start(id, s)
  if where then GameTooltip:AddLine("Click: " .. (options().map ~= false and "map and arrow to " or "arrow to ") .. where.text, .6, .8, 1) end
  GameTooltip:AddLine(RIGHT, .6, .8, 1)
end
local function tip(b)
  over = b
  local c = tree and tree.chain
  if not (b.e and c) then return GameTooltip:Hide() end
  GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
  cardTip(b.e, c)
  GameTooltip:Show()
end
local function untip() over = nil GameTooltip:Hide() end
local function tell(what)   -- a line at the bottom, for a moment
  if type(what) ~= "string" or what == "" then return end
  W.said = what
  draw()
  C_Timer.After(6, function() if W.said == what then W.said = nil draw() end end)
end

local function newCard()
  local b = panel(W.inside)
  b:SetSize(CARD_W, CARD_H)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(18, 18)
  b.icon:SetPoint("LEFT", b, "LEFT", 12, 0)
  b.mark = text(b, "GameFontNormalLarge", "CENTER")
  b.mark:SetPoint("CENTER", b, "LEFT", 21, 0)
  b.title = text(b, "GameFontNormal")
  b.title:SetPoint("TOPLEFT", b, "TOPLEFT", 35, -9)
  b.title:SetPoint("TOPRIGHT", b, "TOPRIGHT", -8, -9)
  b.sub = text(b)
  b.sub:SetPoint("TOPLEFT", b, "TOPLEFT", 35, -27)
  b.sub:SetPoint("TOPRIGHT", b, "TOPRIGHT", -8, -27)
  b.pair = P.tag(b)
  b.pair:SetPoint("TOPRIGHT", b, "TOPRIGHT", -4, -4)
  b.faces = {}
  b:SetScript("OnEnter", tip)
  b:SetScript("OnLeave", untip)
  b:SetScript("OnMouseDown", function(self, button) Z.T.grab(self, button) end)
  b:SetScript("OnClick", function(self, button)
    local e = self.e
    if not e or Z.T.dragged then return end   -- he moved the tree
    local class = tree.chain and tree.chain.class   -- class quests: the group is never asked about them
    if button == "RightButton" and e.id and not e.first then
      local to = P.pick(e.id)
      if to then return Z.jump(to) end
      return Z.read(e.id)
    end
    if e.first then
      unfolded[e.first] = true
      return ns.matrixRefresh(true)
    end
    local s, said, map, x = tree.chain and tree.chain.mark[e.id], nil, nil, nil
    if not (class or Z.chain and Z.start(e.id, s)) then said, map, x = ns.click(e.id) end   -- by zone it's about where to begin: the arrow goes first
    if not said and Z.start(e.id, s) then said, map, x = Z.go(e.id) end
    tell(said)
    Z.map(map, x)
  end)
  return b
end

local function newBlock(i)
  local b = panel(W.left)
  b:SetPoint("TOPLEFT", W.left, "TOPLEFT", 6, -6 - (i - 1) * (BLOCK_H + 4))
  b:SetSize(LEFT_W - 12, BLOCK_H)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(18, 18)
  b.icon:SetPoint("TOPLEFT", b, "TOPLEFT", 13, -8)
  b.title = text(b, "GameFontNormal")
  b.title:SetPoint("TOPLEFT", b, "TOPLEFT", 36, -9)
  b.title:SetPoint("TOPRIGHT", b, "TOPRIGHT", -8, -9)
  b.sub = text(b)
  b.sub:SetPoint("TOPLEFT", b, "TOPLEFT", 36, -26)
  b.sub:SetPoint("TOPRIGHT", b, "TOPRIGHT", -8, -26)
  b.sub:SetTextColor(.7, .68, .62)
  b.gauge = gauge(b, 12, 7, LEFT_W - 72)
  b.count = text(b, "GameFontDisableSmall", "RIGHT")
  b.count:SetTextColor(.78, .75, .68)
  b.count:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -9, 6)
  b:SetScript("OnClick", function(self, button)
    local c = self.chain
    if not c then return end
    Z.visits, Z.want = {}, nil
    picked, W.moved = c.ids[1], nil
    if button == "RightButton" then
      local id = c.now[1] or c.goal or c.ids[1]
      return id and Z.read(id)
    end
    Z.view.mine.deep = 2
    untip()
    ns.matrixRefresh(true)
  end)
  return b
end

local function moveTo(x, y)   -- the tree under its page. Never further than its edges
  local w, h = W.canvas:GetWidth() / Z.T.zoom, W.canvas:GetHeight() / Z.T.zoom   -- how much of it is in sight
  W.x = math.max(0, math.min(x, W.inside:GetWidth() - w))
  W.y = math.max(0, math.min(y, W.inside:GetHeight() - h))
  W.inside:SetPoint("TOPLEFT", W.canvas, "TOPLEFT", -W.x, W.y)
end

local function size() if not Z.beside then W:SetScale(options().book or 1) end end   -- next to the map it has its own size
local function place()
  local pos = options().place
  W:ClearAllPoints()
  if type(pos) == "table" and pos[1] and pos[2] then W:SetPoint("TOPLEFT", UIParent, "TOPLEFT", pos[1], pos[2])
  else W:SetPoint("CENTER", UIParent, "CENTER", 0, 20) end
end

local function page(x, y, w, h)   -- a dark sheet in the game's own inset border
  local f = CreateFrame("Frame", nil, W, "InsetFrameTemplate")
  f:SetPoint("TOPLEFT", W, "TOPLEFT", x, -y)
  f:SetSize(w, h)
  local shade = f:CreateTexture(nil, "BORDER")
  shade:SetPoint("TOPLEFT", f, "TOPLEFT", 3, -3)
  shade:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -3, 3)
  shade:SetColorTexture(.03, .025, .02, .72)
  return f
end

local function build()
  W = CreateFrame("Frame", "QuestDMMatrix", UIParent, "PortraitFrameTemplate")
  W:Hide()
  local escape = global("UISpecialFrames")   -- windows the Esc key closes
  if type(escape) == "table" then table.insert(escape, "QuestDMMatrix") end
  W:SetSize(WIDTH, HEIGHT)
  W:SetFrameStrata("HIGH")   -- like the game's options window, which can open it. A click brings either to the front
  W:SetToplevel(true)
  W:SetClampedToScreen(true)
  W:SetMovable(true)
  W:EnableMouse(true)
  W:SetTitle("Quest journal")
  W:SetPortraitToAsset("Interface\\QuestFrame\\UI-QuestLog-BookIcon")
  W.CloseButton:SetScript("OnClick", function() ns.toggleMatrix() end)
  W:HookScript("OnHide", function()
    if W:IsShown() then return end   -- only the whole UI is hidden
    Z.want = nil
    if ns.detailClose then ns.detailClose() end
  end)
  W.grip = CreateFrame("Frame", nil, W)
  W.grip:SetPoint("TOPLEFT", W, "TOPLEFT", 58, 0)
  W.grip:SetPoint("TOPRIGHT", W, "TOPRIGHT", -26, 0)
  W.grip:SetHeight(24)
  W.grip:EnableMouse(true)
  W.grip:RegisterForDrag("LeftButton")
  W.grip:SetScript("OnDragStart", function() W:StartMoving() end)
  W.grip:SetScript("OnDragStop", function()
    W:StopMovingOrSizing()
    W:SetUserPlaced(false)
    if Z.beside then Z.beside = "moved" return end   -- only for as long as the map is open
    local k = W:GetScale()
    options().place = { W:GetLeft() - UIParent:GetLeft() / k, W:GetTop() - UIParent:GetTop() / k }
    place()
  end)
  local h = HEIGHT - TOP - BOTTOM
  W.count = text(W, "GameFontNormal")
  W.count:SetPoint("TOPLEFT", W, "TOPLEFT", 126, -36)   -- right of the two arrows
  W.party = {}
  W.left = page(8, TOP, LEFT_W, h)
  W.left:EnableMouseWheel(true)
  W.left:SetScript("OnMouseWheel", function(_, delta)
    local tab = Z.tab()
    if tab == "class" then return end   -- all nine are there
    if tab == "zones" then Z.first = Z.first - delta * 2 elseif tab == "search" then Z.S.first = Z.S.first - delta * 2 else first = first - delta end
    draw()
  end)
  W.blocks = {}
  for i = 1, MOST_BLOCKS do W.blocks[i] = newBlock(i) end
  W.right = page(12 + LEFT_W, TOP, WIDTH - LEFT_W - 20, h)
  W.title = text(W.right, "GameFontNormalHuge")
  W.title:SetPoint("TOPLEFT", W.right, "TOPLEFT", 16, -11)
  W.title:SetPoint("TOPRIGHT", W.right, "TOPRIGHT", -240, -11)
  W.about = text(W.right, "GameFontDisableSmall", "RIGHT")
  W.about:SetPoint("TOPRIGHT", W.right, "TOPRIGHT", -16, -17)
  W.now = text(W.right, "GameFontHighlight")
  W.now:SetPoint("TOPLEFT", W.right, "TOPLEFT", 16, -36)
  W.now:SetPoint("TOPRIGHT", W.right, "TOPRIGHT", -16, -36)
  W.goal = text(W.right)
  W.goal:SetPoint("TOPLEFT", W.right, "TOPLEFT", 16, -52)
  W.goal:SetPoint("TOPRIGHT", W.right, "TOPRIGHT", -16, -52)
  W.goal:SetTextColor(.88, .72, .97)
  W.pair = text(W.right)   -- two quests at once
  W.pair:SetPoint("TOPLEFT", W.right, "TOPLEFT", 16, -67)
  W.pair:SetPoint("TOPRIGHT", W.right, "TOPRIGHT", -16, -67)
  W.pair:SetTextColor(1, .6, .2)
  local rule = W.right:CreateTexture(nil, "ARTWORK")
  rule:SetPoint("TOPLEFT", W.right, "TOPLEFT", 12, -HEAD_H - 4)
  rule:SetPoint("TOPRIGHT", W.right, "TOPRIGHT", -12, -HEAD_H - 4)
  rule:SetHeight(4)
  skin(rule, .75, .58, .25)
  W.rule = rule
  W.canvas = CreateFrame("Frame", nil, W.right)
  W.canvas:SetPoint("TOPLEFT", W.right, "TOPLEFT", 4, -HEAD_H - 6)
  W.canvas:SetSize(WIDTH - LEFT_W - 28, h - HEAD_H - 10)
  W.canvas:SetClipsChildren(true)
  W.canvas:EnableMouse(true)
  W.canvas:EnableMouseWheel(true)
  W.canvas:SetScript("OnMouseWheel", Z.T.wheel)
  W.inside = CreateFrame("Frame", nil, W.canvas)
  W.canvas:SetScript("OnMouseDown", Z.T.grab)
  W.canvas:SetScript("OnMouseUp", function()
    W.canvas:SetScript("OnUpdate", nil)
    Z.T.dragged = false
  end)
  W.canvas:SetScript("OnHide", function() W.canvas:SetScript("OnUpdate", nil) end)
  W.empty = text(W.right, "GameFontHighlight", "CENTER")
  W.empty:SetPoint("CENTER", W.canvas, "CENTER", 0, 20)
  W.cards, W.lines = {}, {}
  W.x, W.y = 0, 0
  W.legend = {}
  for i, l in ipairs({ { "on", "on it" }, { "ready", "turning it in" }, { "next", "their next step" } }) do
    local ring = W:CreateTexture(nil, "ARTWORK")
    ring:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
    ring:SetVertexColor(RING[l[1]][1], RING[l[1]][2], RING[l[1]][3])
    ring:SetSize(11, 11)
    ring:SetPoint("BOTTOMLEFT", W, "BOTTOMLEFT", 268 + (i - 1) * 92, 13)
    local s = text(W, "GameFontDisableSmall")
    s:SetPoint("LEFT", ring, "RIGHT", 4, 0)
    s:SetText(l[2])
    W.legend[i] = { ring, s }
  end
  W.twice = P.tag(W)
  W.twice:SetPoint("BOTTOMLEFT", W, "BOTTOMLEFT", 556, 11)
  W.twice.says = text(W, "GameFontDisableSmall")
  W.twice.says:SetPoint("LEFT", W.twice, "RIGHT", 4, 0)
  W.twice.says:SetText("same mobs")
  W.note = text(W, "GameFontHighlightSmall")
  W.note:SetPoint("BOTTOMLEFT", W, "BOTTOMLEFT", 268, 13)
  W.hint = text(W, "GameFontDisableSmall")
  W.hint:SetPoint("BOTTOMLEFT", W, "BOTTOMLEFT", 16, 13)
  W.whole = CreateFrame("Button", nil, W, "UIPanelButtonTemplate")
  W.whole:SetSize(150, 22)
  W.whole:SetPoint("BOTTOMRIGHT", W, "BOTTOMRIGHT", -10, 8)
  W.whole:SetScript("OnClick", function()
    options().whole, W.moved = not options().whole, nil
    if not options().whole then unfolded = {} end
    if ns.pageChanged then ns.pageChanged("whole") end   -- the same switch in the game's options
    ns.matrixRefresh(true)
  end)
  Z.T.build()
  Z.build()
  size()
  place()
end

---------------------------------------------------------------------------------------------------
-- drawing it
---------------------------------------------------------------------------------------------------
local book = {}   -- the blocks: chains, and what's left over

local function sortBook()
  book = {}
  for _, c in ipairs(chains) do
    if #c.ids > MOST_CARDS then   -- no real chain is this long: made up by someone, or broken data
      local near = sorted(c.has, function(a, b) if c.far[a] ~= c.far[b] then return c.far[a] < c.far[b] end return a < b end)
      c.has = {}
      for i = 1, MOST_CARDS do c.has[near[i]] = true end
      for i = #c.ids, 1, -1 do if not c.has[c.ids[i]] then table.remove(c.ids, i) end end
    end
    foldTwins(c)
    look(c)
    book[#book + 1] = c
  end
  local function rank(c) return c.now[1] and BUSY[c.mark[c.now[1]]] or 9 end
  table.sort(book, function(a, b)   -- mine first
    if (rank(a) < 3) ~= (rank(b) < 3) then return rank(a) < 3 end
    return earlier(a.ids[1], b.ids[1])
  end)
  local rest = {}
  for _, t in ipairs({ alone, unknown }) do for _, id in ipairs(t) do rest[#rest + 1] = id end end
  if #rest > 0 then
    local c = { ids = rest, list = rest, has = {}, step = {}, rest = true }
    for i, id in ipairs(rest) do c.has[id], c.step[id] = true, 1 end
    local real = index
    index = nil   -- no links between these
    look(c)
    index = real
    c.goal = nil
    book[#book + 1] = c
  end
end

local function shelf(c)   -- quests without a chain: just cards, three next to each other
  local cards, n = {}, 3
  for i, id in ipairs(c.list) do cards[i] = { id = id, w = CARD_W, layer = math.floor((i - 1) / n) + 1, x = ((i - 1) % n - 1) * (CARD_W + GAP), pre = {}, no = i } end
  return { cards = cards, lines = {}, left = -1.5 * CARD_W - GAP, width = 3 * CARD_W + 2 * GAP, rows = math.ceil(#cards / n), hidden = 0 }
end

local function drawBlocks()
  first = math.max(0, math.min(first, #book - MOST_BLOCKS))
  for i, b in ipairs(W.blocks) do
    local c = book[i + first]
    b.chain = c
    b:SetShown(c ~= nil)
    if c then
      local mine, done, all = c == tree.chain, 0, 0
      for _, id in ipairs(c.list) do
        local s = c.mark[id]
        if not dead(s) then all = all + 1 if s == "done" then done = done + 1 end end
      end
      local s = c.now[1] and c.mark[c.now[1]]
      paint(b, mine and STYLE.on or STYLE.next, mine)
      setIcon(b.icon, s or done == all and "done" or nil)
      b.title:SetText(c.rest and "Other quests" or titleOf(c.ids[1]))
      b.sub:SetText(c.rest and "Not part of a chain" or c.goal and "Ends with " .. titleOf(c.goal) or "")
      b.gauge:SetShown(not c.rest)
      setGauge(b.gauge, done, all)
      b.count:SetText(c.rest and #c.list .. "" or done .. "/" .. all)
    end
  end
  W.hint:SetText(#book > MOST_BLOCKS and "Scroll for more: " .. first + 1 .. "-" .. first + MOST_BLOCKS .. " of " .. #book or "")
end

local function drawParty()
  local many = #people > 5
  local w = many and 26 or 92
  for i = 1, math.max(#columns, #W.party) do
    local m, f = columns[i], W.party[i]
    if m and not f then
      f = face(W, 24)
      f.name = text(f)
      f.name:SetPoint("LEFT", f, "RIGHT", 4, 0)
      f.name:SetWidth(62)
      f:EnableMouse(true)
      f:SetScript("OnEnter", function()
        local p = columns[i]
        if not p then return end
        GameTooltip:SetOwner(f, "ANCHOR_BOTTOM")
        GameTooltip:SetText(p.full or p.name, 1, .82, 0)
        if p.dm then GameTooltip:AddLine("The dungeon master", 1, 1, 1) end
        if not p.addon then GameTooltip:AddLine("Doesn't run Quest DM, so where they are isn't known.", .7, .7, .7, true)
        elseif not p.known then GameTooltip:AddLine("No quest list from them yet.", .7, .7, .7, true) end
        GameTooltip:Show()
      end)
      f:SetScript("OnLeave", function() GameTooltip:Hide() end)
      W.party[i] = f
    end
    if f then f:SetShown(m ~= nil and #people > 1) end
    if m then
      f:SetPoint("TOPRIGHT", W, "TOPRIGHT", -16 - (#columns - i) * w - (many and 0 or 66), -31)
      setFace(f, m, m.known and "on" or "next")
      f.name:SetText(many and "" or m.name)
      f.name:SetTextColor(classColor(m))
    end
  end
end

local function crowd()   -- who stands where: [card] = { { member, how } }
  local t, c = {}, tree.chain
  for _, m in ipairs(columns) do
    local there, before = false, nil
    for _, e in ipairs(tree.cards) do
      if e.id then
        local s = state(m, e.id)
        if s == "on" or s == "ready" then
          t[e], there = t[e] or {}, true
          table.insert(t[e], { m, s })
        elseif s == "no" and not c.rest and m.known and (not before or e.layer < before.layer) and open(m, c, e.id) then before = e end
      end
    end
    if not there and before then t[before] = t[before] or {} table.insert(t[before], { m, "next" }) end
  end
  return t
end

local function folded(e)   -- the names in a card that stands for several steps
  local t, had = {}, {}
  for _, x in ipairs(e.more) do
    local name = titleOf(x.id or e.first)
    if not had[name] then had[name] = true t[#t + 1] = name end
  end
  return table.concat(t, ", ")
end

local function drawTree()
  local c, wide, high = tree.chain, tree.width + 40, tree.rows * STEP_Y - (STEP_Y - CARD_H) + 40
  Z.T.wide, Z.T.high = wide, math.max(1, high)
  if not W.moved then Z.T.zoom = Z.T.start() end
  local k = Z.T.zoom
  local w, h = W.canvas:GetWidth() / k, W.canvas:GetHeight() / k
  W.inside:SetScale(k)
  W.inside:SetSize(math.max(w, wide), math.max(h, high))
  local shiftX = (math.max(w, wide) - tree.width) / 2 - tree.left
  Z.T.shift = shiftX
  local function top(e) return 22 + (e.layer - 1) * STEP_Y end
  local where, focus, sought = #people > 1 and crowd() or EMPTY, nil, nil
  for i = 1, math.max(#tree.cards, #W.cards) do
    local e, b = tree.cards[i], W.cards[i]
    if e and not b then b = newCard() W.cards[i] = b end
    b.e = e
    b:SetShown(e ~= nil)
    if e then
      local s, goal = e.id and c.mark[e.id] or e.done and "done" or "later", e.id ~= nil and e.id == c.goal
      local far = goal and (s == "later" or s == "next")
      paint(b, far and STYLE.goal or STYLE[s], BUSY[s] or goal)
      b:SetPoint("TOPLEFT", W.inside, "TOPLEFT", e.x + shiftX - CARD_W / 2, -top(e))
      setIcon(b.icon, e.id and not far and s or e.done and "done" or nil)
      b.mark:SetText(e.more and "+" or far and "*" or "")
      local st = far and STYLE.goal or STYLE[s]
      b.mark:SetTextColor(st[2][1], st[2][2], st[2][3])
      b.title:SetText(e.done and e.done .. " steps done" or e.more and #e.more .. " more steps" or titleOf(e.id))
      b.title:SetTextColor(st[2][1], st[2][2], st[2][3])
      b.sub:SetText(e.done and "Click to see them" or e.more and folded(e) or under(c, e.id))
      b.sub:SetTextColor(st[3][1], st[3][2], st[3][3])
      b.title:SetPoint("TOPRIGHT", b, "TOPRIGHT", P.show(b.pair, e.id) and -30 or -8, -9)
      if BUSY[s] and (not focus or e.layer < focus.layer) then focus = e end
      local here = c.pin ~= nil and e.id == c.pin
      if here then sought = e end
      Z.ring(b, here)
      local who = where[e] or EMPTY
      for j = 1, math.max(#who, #b.faces) do
        local f = b.faces[j] or face(b, 22)
        b.faces[j] = f
        f:SetShown(who[j] ~= nil)
        if who[j] then
          f:SetPoint("CENTER", b, "BOTTOMRIGHT", -16 - (#who - j) * 20, 1)
          setFace(f, who[j][1], who[j][2])
        end
      end
    end
  end
  local n = 0
  local function line(x1, y1, x2, y2, lit)
    n = n + 1
    local l = W.lines[n] or W.inside:CreateLine(nil, "BACKGROUND")
    W.lines[n] = l
    l:SetThickness((lit and 4 or 3) * math.max(1, .5 / k))   -- far out they'd get too thin to see
    if lit then l:SetColorTexture(.8, .62, .2, 1) else l:SetColorTexture(.34, .31, .27, 1) end
    l:SetStartPoint("TOPLEFT", W.inside, x1, -y1)
    l:SetEndPoint("TOPLEFT", W.inside, x2, -y2)
    l:Show()
  end
  local function bend(x1, y1, x2, y2, lit)   -- from one row to the next, with square corners
    if math.abs(x1 - x2) < 1 then return line(x1, y1, x1, y2, lit) end
    local y, k = (y1 + y2) / 2, (lit and 2 or 1.5) * (x1 < x2 and 1 or -1)
    line(x1, y1, x1, y, lit)
    line(x1 - k, y, x2 + k, y, lit)
    line(x2, y, x2, y2, lit)
  end
  for _, l in ipairs(tree.lines) do
    local a, b, way = l[1], l[2], l[3]
    local lit = (a.done or a.id and (c.mark[a.id] == "done" or BUSY[c.mark[a.id]])) and b.id and (BUSY[c.mark[b.id]] or c.mark[b.id] == "next" or c.mark[b.id] == "done") and true or false
    local x, y = a.x + shiftX, top(a) + CARD_H
    for _, p in ipairs(way) do   -- straight past the rows in between
      bend(x, y, p.x + shiftX, top(p), lit)
      line(p.x + shiftX, top(p), p.x + shiftX, top(p) + CARD_H, lit)
      x, y = p.x + shiftX, top(p) + CARD_H
    end
    bend(x, y, b.x + shiftX, top(b), lit)
  end
  for i = n + 1, #W.lines do W.lines[i]:Hide() end
  if W.moved then moveTo(W.x, W.y)   -- where he left it
  else
    focus = sought or focus or tree.cards[1]
    moveTo(focus and focus.x + shiftX - w / 2 or 0, focus and top(focus) - h * .3 or 0)
  end
end

---------------------------------------------------------------------------------------------------
-- Zooming and moving the tree. The wheel zooms in on the mouse, holding the left button moves it, also from on top of a card.
-- Z.T.zoom = how big it's drawn. A chain that opens is made small enough to fit, down to AUTO, unless a size was picked by hand
-- (options().zoom). "Fit" forgets that again and shows all of it, down to LOW.
---------------------------------------------------------------------------------------------------
Z.T = { zoom = 1, shift = 0, wide = 1, high = 1, LOW = .3, AUTO = .6, STEP = 1.15 }
function Z.T.fit(low) return math.max(low, math.min(1, W.canvas:GetWidth() / Z.T.wide, W.canvas:GetHeight() / Z.T.high)) end
function Z.T.start()   -- the size a chain opens with
  local k = options().zoom
  return type(k) == "number" and k == k and math.max(Z.T.LOW, math.min(1, k)) or Z.T.fit(Z.T.AUTO)
end
function Z.T.by(steps, x, y)   -- x, y = what stays in its place, from the top left corner of the page. The middle if left out
  local old = Z.T.zoom
  local k = math.max(Z.T.LOW, math.min(1, old * Z.T.STEP ^ steps))
  if k > .97 then k = 1 end
  if k == old or not (tree and tree.cards[1]) then return end
  x, y = x or W.canvas:GetWidth() / 2, y or W.canvas:GetHeight() / 2
  local atX, atY = W.x + x / old - Z.T.shift, W.y + y / old
  untip()
  options().zoom, Z.T.zoom, W.moved = k, k, true
  drawTree()
  moveTo(atX + Z.T.shift - x / k, atY - y / k)
  Z.T.buttons()
end
function Z.T.all()
  if not (tree and tree.cards[1]) then return end
  options().zoom, Z.T.zoom, W.moved = nil, Z.T.fit(Z.T.LOW), true
  drawTree()
  moveTo((W.inside:GetWidth() - W.canvas:GetWidth() / Z.T.zoom) / 2, 0)
  Z.T.buttons()
end
function Z.T.wheel(_, delta)
  if IsShiftKeyDown() then
    W.moved = true
    return moveTo(W.x - delta * 80 / Z.T.zoom, W.y)
  end
  local k, left, top = W.canvas:GetEffectiveScale(), W.canvas:GetLeft(), W.canvas:GetTop()
  local x, y = GetCursorPosition()
  if left and top then x, y = x / k - left, top - y / k else x, y = nil, nil end
  Z.T.by(delta, x, y)
end
function Z.T.grab(_, button)   -- hold and move, like a map. A small wobble is still a click
  Z.T.dragged = false
  if button == "RightButton" then return end
  local k = W.inside:GetEffectiveScale()
  local x, y = GetCursorPosition()
  local fromX, fromY = W.x + x / k, W.y - y / k
  W.canvas:SetScript("OnUpdate", function()
    if not IsMouseButtonDown("LeftButton") then return W.canvas:SetScript("OnUpdate", nil) end
    local a, b = GetCursorPosition()
    if not Z.T.dragged then
      if math.abs(a - x) + math.abs(b - y) < 6 then return end
      Z.T.dragged = true
      untip()
    end
    W.moved = true
    moveTo(fromX - a / k, fromY + b / k)
  end)
end
function Z.T.build()
  W.zoom = {}
  for i, t in ipairs({ { "-", 24, 678, "Zoom out", function() Z.T.by(-2) end }, { "+", 24, 706, "Zoom in", function() Z.T.by(2) end }, { "Fit", 42, 734, "Show the whole chain", function() Z.T.all() end } }) do
    local b = CreateFrame("Button", nil, W, "UIPanelButtonTemplate")
    b:SetSize(t[2], 22)
    b:SetPoint("BOTTOMLEFT", W, "BOTTOMLEFT", t[3], 8)
    b:SetText(t[1])
    b:SetScript("OnClick", t[5])
    b:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText(t[4], 1, .82, 0)
      GameTooltip:AddLine("The mouse wheel zooms too. Hold the left button to move the chain around.", 1, 1, 1, true)
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    W.zoom[i] = b
  end
end
function Z.T.buttons()   -- only with a tree, and not under a long line at the bottom
  local on = Z.Q.view().deep == 2 and tree ~= nil and tree.cards[1] ~= nil and W.note:GetUnboundedStringWidth() < 400
  for _, b in ipairs(W.zoom) do b:SetShown(on) end
  W.zoom[1]:SetEnabled(Z.T.zoom > Z.T.LOW)
  W.zoom[2]:SetEnabled(Z.T.zoom < 1)
end

function Z.ring(b, on)   -- a thin bright edge around the card of the quest I came to see
  if not (on or b.ring) then return end
  if not b.ring then
    b.ring = {}
    for i, p in ipairs({ { "TOPLEFT", -3, 3, CARD_W + 6, 2 }, { "BOTTOMLEFT", -3, -3, CARD_W + 6, 2 },
      { "TOPLEFT", -3, 3, 2, CARD_H + 6 }, { "TOPRIGHT", 3, 3, 2, CARD_H + 6 } }) do
      local t = b:CreateTexture(nil, "OVERLAY")
      t:SetColorTexture(1, .93, .65, 1)
      t:SetPoint(p[1], b, p[1], p[2], p[3])
      t:SetSize(p[4], p[5])
      b.ring[i] = t
    end
  end
  for _, t in ipairs(b.ring) do t:SetShown(on) end
end

local function head(c)   -- the top of the page for a chain
  for _, s in ipairs({ W.title, W.about, W.now, W.goal, W.pair }) do s:SetText("") end
  if not c then return end
  W.pair:SetText(P.line(c.now))
  local low, high = nil, 0
  for _, id in ipairs(c.list) do local l = level(id) if l > 0 then low, high = math.min(low or l, l), math.max(high, l) end end
  W.title:SetText(c.rest and "Other quests" or titleOf(c.start or c.ids[1]))
  local about = { zoneOf(c.start or c.ids[1]) }
  about[#about + 1] = #c.list == 1 and "1 quest" or #c.list .. " quests"
  if low then about[#about + 1] = low == high and "level " .. low or "levels " .. low .. "-" .. high end
  W.about:SetText(c.rest and "" or table.concat(about, "  ·  "))
  local early = c.entry and c.now[1] and c.mark[c.now[1]] == "open" and number("requiredLevel", c.now[1]) or 0   -- on the page by zone
  W.now:SetText(not c.rest and now(c) .. (early > Z.level() and " You can from level " .. early .. "." or "") or #alone > 0 and "These don't lead to other quests, as far as Questie knows." or "Nobody here knows if these lead to other quests.")
  if c.goal then
    local s = c.mark[c.goal]
    W.goal:SetText("End goal: " .. titleOf(c.goal) .. (c.other and "" or s == "done" and ", done" or c.togo > 0 and (c.togo == 1 and ", 1 step away" or ", " .. c.togo .. " steps away") or ", you're there") .. (c.more and " (the chain may be longer)" or ""))
  end
end
local function foot()
  local v, tab = Z.Q.view()
  local deep = v.deep
  for _, l in ipairs(W.legend) do
    local on = #people > 1 and not W.said and (deep == 1 and tab ~= "search" or deep == 2)
    l[1]:SetShown(on)
    l[2]:SetShown(on)
  end
  local twice = false
  for _, e in ipairs(tree.cards) do twice = twice or e.id and #P.of(e.id) > 0 end
  twice = twice and not W.said and deep == 2
  W.twice:SetShown(twice)
  W.twice.says:SetShown(twice)
  W.note:SetText(W.said or "")
  Z.T.buttons()
  W.whole:SetText(options().whole and "Show less" or tree.hidden > 0 and "Show all (" .. tree.hidden .. " more)" or "Show every step")
  if over then tip(over) end
end

---------------------------------------------------------------------------------------------------
-- the second page: the big chains, zone by zone. Zones on the left, the chains that start there on the right, and a click opens one
-- as a tree. Needs QuestieDB on this PC: what others send is only about quests somebody already has
---------------------------------------------------------------------------------------------------
do
local ROW_H, MOST_ROWS = 32, 14            -- zones on the left, under the buttons for the continents
local BOX_W, BOX_H, BOX_GAP = 316, 42, 7    -- chains on the right, two next to each other. "Read more" makes one taller
Z.K = { H = 46, ONLY = 13 }               -- the class page: a class on the left, the line under a box only some races can do
local TABS = { { "mine", "My chains", "The chains of the quests you and your group are on." },
  { "zones", "Chains by zone", "The big quest chains, by the zone they start in. Look up where you're going to see where to begin." },
  { "class", "Class quests", "The quests of every class, one class at a time. Yours show how far you are." },
  { "search", "Search", "Look up any quest by its name. It also shows which other quests want the same mobs." } }
Z.K.NAME = { WARRIOR = "Warrior", PALADIN = "Paladin", HUNTER = "Hunter", ROGUE = "Rogue", PRIEST = "Priest", SHAMAN = "Shaman",
  MAGE = "Mage", WARLOCK = "Warlock", DRUID = "Druid" }   -- if the game doesn't say
Z.K.BITS = { [2 ^ 32] = 95, [2 ^ 33] = 96 }   -- the two Skyborne
local env = { get = get, number = number, title = titleOf, fits = fits }

function Z.here() local f = global("GetRealZoneText") return f and f() or "" end
function Z.level() local f = global("UnitLevel") return f and f("player") or 0 end
local function hard(low, high)   -- for my level: 1 = too high for now, -1 = way below me
  local l = Z.level()
  if l < 1 or low < 1 then return 0 end
  return low > l + 3 and 1 or high < l - 6 and -1 or 0
end
local function levels(low, high) return low < 1 and "" or low == high and "Level " .. low or "Levels " .. low .. "-" .. high end
local function nudge(low, high)   -- the color of a level: like the game's, red = too high, gray = too low
  local h = hard(low, high)
  if h == 1 then return .95, .4, .3 elseif h == -1 then return .55, .55, .55 end
  return .55, .85, .4
end

local function find()   -- worked out again only when the data, the races in the group or my professions change
  if not learned then readSkills() end
  local key = {}
  for _, m in ipairs(people) do key[#key + 1] = m.races and table.concat(m.races, ".") or "?" end
  for _, p in ipairs(sorted(learned)) do key[#key + 1] = p end
  key = table.concat(key, ",")
  if Z.index == index and Z.key == key then return end
  Z.index, Z.key, Z.list, Z.dungeons, Z.made, Z.spots = index, key, nil, nil, {}, {}
  env.index, env.lib = index, lib
  local run = {}
  Z.run = run
  ns.findZones(env, function(list, dungeons)
    if Z.run ~= run then return end   -- things changed in the meantime: another one is on its way
    Z.list, Z.dungeons = list, dungeons
    ns.matrixRefresh(true)
  end)
end

local function chosen()   -- what's picked on the left: a zone, a dungeon or a class
  if options().tab == "search" then return nil end
  if options().tab == "class" then
    for _, z in ipairs(Z.classes or EMPTY) do if z.id == Z.class then return z end end
    return nil
  end
  for _, list in ipairs({ Z.list or EMPTY, Z.dungeons or EMPTY }) do
    for _, z in ipairs(list) do if z.id == Z.zone then return z end end
  end
end
local function guess(land)   -- the zone or dungeon I'm in, or else one for my level. land: only there
  local best, far
  if not land then for _, z in ipairs(Z.dungeons or EMPTY) do if z.name == Z.here() then return z.id end end end
  for _, z in ipairs(land == "dungeons" and Z.dungeons or Z.list) do
    if not land or land == "dungeons" or (z.continent or 0) == land then
      if z.name == Z.here() then return z.id end
      for _, e in ipairs(z.chains) do
        local d = math.abs(e.low - Z.level())
        if not far or d < far then best, far = z.id, d end
      end
    end
  end
  return best
end
local function lands()   -- the continents there are zones for. 0 = the game doesn't say which one
  local t, had = {}, {}
  for _, z in ipairs(Z.list or EMPTY) do
    local id = z.continent or 0
    if not had[id] then had[id] = true t[#t + 1] = { id = id, name = z.land or "Other" } end
  end
  table.sort(t, function(a, b) if (a.id == 0) ~= (b.id == 0) then return b.id == 0 end return a.id < b.id end)
  if Z.dungeons and Z.dungeons[1] then t[#t + 1] = { id = "dungeons", name = "Dungeons" } end   -- always the last one
  return t
end

function Z.open()   -- the journal opens: if I'm somewhere else than last time, show me that zone
  if Z.at == Z.here() then return end   -- the same place: what was open still is
  Z.at, Z.zone, Z.land, Z.seen, Z.class = Z.here(), nil, nil, nil, nil   -- the class page opens on mine
  Z.view.zones, Z.view.class = { deep = 1 }, { deep = 1 }
end

local function chain(e)   -- an entry of Zones.lua as a chain, the way the first page has them
  local c = Z.made[e]
  if not c then
    c = { has = {}, active = {}, up = {}, down = {}, far = {}, start = e.start, entry = e }
    for _, id in ipairs(e.ids) do c.has[id] = true end
    measure(c)
    Z.made[e] = c
  end
  return c
end

function Z.K.find()   -- worked out again only when the data or my professions change
  if not learned then readSkills() end
  local key = table.concat(sorted(learned), ",")
  if Z.cindex == index and Z.ckey == key then return end
  Z.cindex, Z.ckey, Z.classes, Z.spots = index, key, nil, {}
  env.index, env.lib, env.trade = index, lib, trade
  local run = {}
  Z.crun = run
  ns.findClasses(env, function(list)
    if Z.crun ~= run then return end
    for _, z in ipairs(list) do
      local info = global("C_CreatureInfo")
      local ok, x = pcall(function() return info.GetClassInfo(z.number) end)
      z.name = ok and type(x) == "table" and type(x.className) == "string" and x.className ~= "" and x.className or Z.K.NAME[z.id]
    end
    Z.classes = list
    ns.matrixRefresh(true)
  end)
end

function Z.K.mine() local m = me() return m and m.class end

function Z.look()   -- the group or the page changed: which zone is it, and which quests is it about
  Z.ids, Z.own = nil, nil
  local tab = options().tab
  if (tab ~= "zones" and tab ~= "class") or not (lib and index) or reading then return end
  if tab == "class" then
    Z.K.find()
    if not Z.classes then return end
    if not chosen() then Z.class = Z.K.NAME[Z.K.mine() or ""] and Z.K.mine() or "WARRIOR" end
    local z = chosen()
    if z and z.id == Z.K.mine() then   -- my own progress, to see when it changes. Nobody is asked about these
      Z.own = {}
      for _, e in ipairs(z.chains) do for _, id in ipairs(e.ids) do Z.own[#Z.own + 1] = id end end
    end
    return
  end
  find()
  if not Z.list then return end
  if not chosen() then Z.zone = guess(Z.view.zones.deep == 0 and Z.land or nil) end
  local z = chosen()
  if not z then return end
  Z.ids = {}
  for _, e in ipairs(z.chains) do
    local c = chain(e)
    for _, id in ipairs(c.ids) do
      Z.ids[#Z.ids + 1] = id
      home[id] = home[id] or c   -- for covered(): which quests were skipped on purpose
    end
  end
end

function Z.where(id)   -- where a quest is picked up, in words, and whether an arrow can go there
  if env.index ~= (Z.real or index) then env.index, env.lib, Z.spots = Z.real or index, lib, {} end
  if Z.spots[id] == nil then
    local s = lib and ns.questSpot(env, id)
    if s then
      local at = s.map and s.x and s.y and math.floor(s.x + .5) .. ", " .. math.floor(s.y + .5)
      local how = {}
      if s.item then how[1] = s.drops and "item from " .. s.drops or "item" end
      if s.inside then how[#how + 1] = at and "inside, entrance at" or "inside" end
      s.text = (s.name or "someone") .. (#how > 0 and " (" .. table.concat(how, ", ") .. (at and (s.inside and " " or ", ") .. at or "") .. ")" or at and " (" .. at .. ")" or "")
      s.point = at and ns.canPoint and ns.canPoint(s.map) or false
    end
    Z.spots[id] = s or false
  end
  return Z.spots[id] or nil
end
function Z.start(id, s)   -- a quest I don't have yet: where it starts, if an arrow can go there
  if s ~= "open" and s ~= "next" and s ~= "later" then return nil end
  local at = Z.where(id)
  return at and at.point and at or nil
end
function Z.go(id)   -- an arrow of my own, for nobody else. Returns what to say, and the map it's on
  local s = Z.where(id)
  if not (s and s.point) then return nil end
  if not ns.pointTo(id, { n = s.name or titleOf(id), m = s.map, x = s.x / 100, y = s.y / 100 }) then return "That spot can't be marked on the map." end
  return "Your arrow goes to " .. s.text .. ".", s.map, s.x / 100
end

-- Open the game's map on the zone of a new arrow, with the journal next to it. Where there's no room for both the journal gets
-- smaller, down to SMALL. It goes back to its own place and size when the map closes.
-- The game doesn't let addons open the map in combat.
local SMALL = .6
function Z.aside(frame, x)   -- x = where on the map the arrow is, 0 to 1
  if Z.beside == "moved" or not W:IsShown() then return end
  Z.x = x or Z.x
  local ui, k = UIParent:GetEffectiveScale(), frame:GetEffectiveScale()
  local left, right, top, bottom = frame:GetLeft(), frame:GetRight(), frame:GetTop(), frame:GetBottom()
  if not (left and right and top and bottom) then return end
  left, right, top, bottom, k = left * k / ui, right * k / ui, top * k / ui, bottom * k / ui, options().book or 1
  if not Z.beside then   -- its own place, in the units of the screen
    local l, t = W:GetLeft(), W:GetTop()
    if not (l and t) then return end
    if l * k >= right or (l + WIDTH) * k <= left or t * k <= bottom or (t - HEIGHT) * k >= top then return end   -- they aren't in each other's way
    Z.top = t * k
  end
  local wide = UIParent:GetWidth()
  local small = math.min(k, math.max(SMALL, (wide - right - 10) / WIDTH))
  local at = math.min(right + 6, wide - WIDTH * small - 4)
  local ok, full = pcall(function() return frame:IsMaximized() end)
  if ok and full and (Z.x or 0) > .5 then at = 4 end   -- the big map fills the screen: stay away from the arrow
  Z.beside = true
  W:SetScale(small)
  W:ClearAllPoints()
  W:SetPoint("TOPLEFT", UIParent, "TOPLEFT", at / small, (Z.top - UIParent:GetHeight()) / small)
  W:Raise()
end
function Z.map(map, x)
  if not map or options().map == false then return end
  if InCombatLockdown() then return tell(W.said .. " The map can't open in combat.") end
  local show, frame = C_Map.OpenWorldMap or global("OpenWorldMap"), global("WorldMapFrame")
  if type(show) ~= "function" or not frame then return end
  if not Z.hooked then
    Z.hooked = true
    frame:HookScript("OnSizeChanged", function()   -- the big map, or its quest list
      if Z.mapped then C_Timer.After(0, function() if Z.mapped and frame:IsShown() then Z.aside(frame) end end) end
    end)
    frame:HookScript("OnHide", function()
      C_Timer.After(0, function()
        if frame:IsShown() then return end   -- it can also close and open again to change its size
        Z.mapped = nil
        if not Z.beside then return end
        Z.beside = nil
        size()
        place()
      end)
    end)
  end
  pcall(show, map)
  C_Timer.After(0, function()
    local old = global("OpenWorldMap")   -- in case the game didn't let us: the older way in
    if not frame:IsShown() and old and not InCombatLockdown() then pcall(old, map) end
    if not frame:IsShown() then return end
    Z.mapped = true
    Z.aside(frame, x)
  end)
end

local function areaName(area)
  local ok, name = pcall(function() return C_Map.GetAreaInfo(area) end)
  return ok and type(name) == "string" and name ~= "" and name or nil
end

-- What to say about a chain: how, quest, line, level. how = ready, on, open, wait (not my level yet), done, race (not for mine) or stuck.
local function where(c, z)
  if c.other or c.need then   -- another class: just where it starts. Or a quest has to be done before
    local spot = Z.where(c.first)
    local text = "Start: " .. (spot and spot.text or titleOf(c.first))
    local far = spot and spot.zone and areaName(spot.zone)
    if far then text = text .. ", " .. far end
    if c.need then return "first", c.first, "First: " .. titleOf(c.need) .. ". " .. text end
    return "other", c.first, text
  end
  local id = c.now[1]
  local s = id and c.mark[id]
  if s == "open" and c.mark[c.first] == "open" then id = c.first end
  if not id then
    if c.goal and c.mark[c.goal] == "done" then return "done" end
    for _, x in ipairs(c.list) do if c.mark[x] ~= "cant" then return "stuck" end end
    return "race"
  end
  if s == "ready" then return s, id, "Turn in: " .. titleOf(id) elseif s == "on" then return s, id, "You're on: " .. titleOf(id) end
  local spot, need = Z.where(id), number("requiredLevel", id)
  local text = (id == c.first and "Start: " or "Next: " .. titleOf(id) .. ", ") .. (spot and spot.text or titleOf(id))
  local other = spot and spot.zone and spot.zone ~= z.id and areaName(spot.zone)
  if other then text = text .. ", " .. other end
  return need > Z.level() and Z.level() > 0 and "wait" or "open", id, text, need
end
local function counted(c)   -- how far I am: done, all
  local done, all = 0, 0
  for _, id in ipairs(c.list) do
    local s = c.mark[id]
    if not dead(s) then all = all + 1 if s == "done" then done = done + 1 end end
  end
  return done, all
end

local function ending(c)
  local last, e = c.goal and titleOf(c.goal), c.entry
  return last and last ~= titleOf(c.start) and "Ends with " .. last .. (e.ends and ", " .. e.ends or "") or e.ends and "Ends in " .. e.ends or ""
end

local function before(c, z, id)   -- a quest from somewhere else that leads here
  if c.pre and id == c.first then   -- a class quest that needs another one
    local s, t = Z.where(c.pre[1]), {}
    for i = 1, math.min(#c.pre, 3) do t[i] = titleOf(c.pre[i]) end
    return "Before that: " .. table.concat(t, c.pre.any and " or " or " and ") .. (s and #c.pre == 1 and ", from " .. s.text .. (s.zone and areaName(s.zone) and " in " .. areaName(s.zone) or "") or "") .. "."
  end
  local lead = c.entry.lead
  if not lead or id ~= c.first or ns.state(me().key, lead) ~= "no" then return nil end
  local s = Z.where(lead)
  return "Optional before that: " .. titleOf(lead) .. (s and ", from " .. s.text .. (s.zone and s.zone ~= z.id and areaName(s.zone) and " in " .. areaName(s.zone) or "") or "") .. ". It sends you here."
end
local function task(how, id)   -- what the quest wants, in its own words
  if how == "ready" then
    local to = npc("finishedBy", id)
    return to and "Turn it in to " .. to .. "." or ""
  end
  local t = id and get("objectivesText", id)
  local out = {}
  for _, x in ipairs(type(t) == "table" and t or { t }) do if type(x) == "string" and x ~= "" then out[#out + 1] = x end end
  return (table.concat(out, " "):gsub("<[Nn]ame>", function() return me().name end))
end
local function boxTip(b)
  local c = b.chain
  if not c then return end
  local e, z = c.entry, chosen()
  local how, id, line, need = where(c, z)
  GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
  GameTooltip:SetText(titleOf(c.start), 1, .82, 0)
  GameTooltip:AddLine((e.low > 0 and levels(e.low, e.high) .. ", " or "") .. (e.steps == 1 and "1 step" or e.steps .. " steps") .. (#c.list > e.steps and ", " .. #c.list .. " quests with the side quests" or ""), .7, .7, .7)
  if line then GameTooltip:AddLine(line, 1, 1, 1, true) end
  if c.only then GameTooltip:AddLine(c.only, .9, .8, .6, true) end
  if how == "wait" then GameTooltip:AddLine("You can pick it up from level " .. need .. ".", .95, .4, .3, true) end
  local lead = before(c, z, id)
  if lead then GameTooltip:AddLine(lead, .7, .7, .7, true) end
  if ending(c) ~= "" then GameTooltip:AddLine(ending(c), .93, .78, 1, true) end
  if id then P.tips(id) end
  if #people > 1 and not c.class then
    for _, m in ipairs(columns) do
      if m.known then
        local n, unsure, on = 0, false, nil
        for _, x in ipairs(c.list) do
          local s = state(m, x)
          if s == "done" then n = n + 1 elseif s == nil then unsure = true elseif s == "on" or s == "ready" then on = on or x end
        end
        GameTooltip:AddLine((m.me and "You" or m.name) .. ": " .. n .. " done" .. (unsure and " or more" or "") .. (on and ", on " .. titleOf(on) or ""), .8, .8, .8, true)
      end
    end
  end
  GameTooltip:AddLine("Click to see every step.", .6, .8, 1)
  GameTooltip:AddLine("Right-click: quest text and rewards", .6, .8, 1)
  GameTooltip:Show()
end

local function moveBoxes(y)
  Z.y = math.max(0, math.min(y, W.zoneInside:GetHeight() - W.zoneCanvas:GetHeight()))
  W.zoneInside:SetPoint("TOPLEFT", W.zoneCanvas, "TOPLEFT", 0, Z.y)
end

local function newBox()
  local b = panel(W.zoneInside)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(18, 18)
  b.icon:SetPoint("TOPLEFT", b, "TOPLEFT", 10, -12)
  b.title = text(b, "GameFontNormal")
  b.title:SetPoint("TOPLEFT", b, "TOPLEFT", 34, -8)
  b.info = text(b)
  b.info:SetPoint("TOPLEFT", b, "TOPLEFT", 34, -24)
  b.info:SetWidth(BOX_W - 106)
  b.only = text(b)
  b.only:SetPoint("TOPLEFT", b, "TOPLEFT", 34, -37)
  b.only:SetWidth(BOX_W - 44)
  b.only:SetTextColor(.9, .8, .6)
  b.long = {}   -- what "Read more" shows: whole sentences, one under the other
  for k, f in ipairs({ { "sub", .92, .9, .85 }, { "task", .78, .76, .7 }, { "ends", .88, .72, .97 }, { "note", .7, .7, .7 } }) do
    local t = text(b)
    t:SetWordWrap(true)
    t:SetWidth(BOX_W - 28)
    t:SetTextColor(f[2], f[3], f[4])
    b[f[1]], b.long[k] = t, t
  end
  b.gauge = gauge(b, 13, 9, 114)
  b.count = text(b, "GameFontDisableSmall")
  b.count:SetTextColor(.78, .75, .68)
  b.count:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 132, 9)
  b.faces = {}
  b.more = CreateFrame("Button", nil, b)   -- faint, until the mouse is on it
  b.more:SetSize(58, 15)
  b.more:SetPoint("TOPRIGHT", b, "TOPRIGHT", -7, -23)
  b.more:SetAlpha(.5)
  b.more.text = text(b.more, "GameFontHighlightSmall", "RIGHT")
  b.more.text:SetPoint("RIGHT", b.more, "RIGHT", -2, 0)
  b.more:SetScript("OnEnter", function(self) self:SetAlpha(1) end)
  b.more:SetScript("OnLeave", function(self) self:SetAlpha(.5) end)
  b.more:SetScript("OnClick", function()
    local id = b.chain and b.chain.start
    if not id then return end
    Z.wide[id] = not Z.wide[id] or nil
    draw()
    local low = b.low + 8 - W.zoneCanvas:GetHeight()   -- all of it in sight
    if Z.wide[id] and low > Z.y then moveBoxes(math.min(low, b.top)) end
  end)
  b.arrow = CreateFrame("Button", nil, b, "UIPanelButtonTemplate")
  b.arrow:SetSize(54, 17)
  b.arrow:SetPoint("TOPRIGHT", b, "TOPRIGHT", -6, -5)
  b.arrow:SetText("Arrow")
  b.arrow:SetScript("OnClick", function()
    if not b.quest then return end
    local said, map, x = Z.go(b.quest)
    tell(said)
    Z.map(map, x)
  end)
  b.arrow:SetScript("OnEnter", function(self)
    local s = b.quest and Z.where(b.quest)
    if not s then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Arrow to " .. s.text, 1, .82, 0)
    GameTooltip:AddLine("Only for you. With TomTom it's an arrow, without it a pin on your map. It goes away when you take the quest.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  b.arrow:SetScript("OnLeave", function() GameTooltip:Hide() end)
  b:SetScript("OnEnter", boxTip)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  b:SetScript("OnClick", function(self, button)
    if not self.chain then return end
    if button == "RightButton" then   -- the quest its line is about
      local c = self.chain
      local _, id = where(c, chosen())
      local to = id and P.pick(id)
      if to then return Z.jump(to) end
      id = id or c.goal or c.start
      Z.view[options().tab].begin = c.start
      return id and Z.read(id)
    end
    local v = Z.view[options().tab]
    v.begin, v.deep, W.moved, Z.want = self.chain.start, 2, nil, nil
    GameTooltip:Hide()
    draw()
  end)
  return b
end

local function newRow(i)
  local b = panel(W.left)
  b:SetPoint("TOPLEFT", W.left, "TOPLEFT", 6, -35 - (i - 1) * (ROW_H + 3))
  b:SetSize(LEFT_W - 12, ROW_H)
  b:RegisterForClicks("LeftButtonUp")
  b.title = text(b, "GameFontNormal")
  b.title:SetPoint("TOPLEFT", b, "TOPLEFT", 12, -4)
  b.here = text(b, "GameFontHighlightSmall", "RIGHT")
  b.here:SetPoint("TOPRIGHT", b, "TOPRIGHT", -9, -5)
  b.sub = text(b)
  b.sub:SetPoint("TOPLEFT", b, "TOPLEFT", 12, -17)
  b.count = text(b, "GameFontDisableSmall", "RIGHT")
  b.count:SetTextColor(.78, .75, .68)
  b.count:SetPoint("TOPRIGHT", b, "TOPRIGHT", -9, -17)
  b:SetScript("OnClick", function(self)
    if not self.zone then return end
    Z.visits = {}
    Z.zone, Z.view.zones.deep, Z.y, W.moved = self.zone, 1, 0, nil
    ns.matrixRefresh(true)   -- the others are asked about this zone
  end)
  return b
end

function Z.K.row(i)
  local b = panel(W.left)
  b:SetPoint("TOPLEFT", W.left, "TOPLEFT", 6, -6 - (i - 1) * (Z.K.H + 4))
  b:SetSize(LEFT_W - 12, Z.K.H)
  b:RegisterForClicks("LeftButtonUp")
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(30, 30)
  b.icon:SetPoint("LEFT", b, "LEFT", 9, 0)
  b.title = text(b, "GameFontNormal")
  b.title:SetPoint("TOPLEFT", b, "TOPLEFT", 47, -9)
  b.you = text(b, "GameFontHighlightSmall", "RIGHT")
  b.you:SetPoint("TOPRIGHT", b, "TOPRIGHT", -9, -10)
  b.sub = text(b)
  b.sub:SetPoint("TOPLEFT", b, "TOPLEFT", 47, -26)
  b.sub:SetTextColor(.7, .68, .62)
  b.count = text(b, "GameFontDisableSmall", "RIGHT")
  b.count:SetTextColor(.78, .75, .68)
  b.count:SetPoint("TOPRIGHT", b, "TOPRIGHT", -9, -26)
  b:SetScript("OnClick", function(self)
    if not self.class then return end
    Z.visits, Z.want = {}, nil
    Z.class, Z.view.class.deep, Z.y, W.moved = self.class, 1, 0, nil
    ns.matrixRefresh(true)
  end)
  return b
end
function Z.K.draw()
  local mine, all, at = Z.K.mine(), global("RAID_CLASS_COLORS"), global("CLASS_ICON_TCOORDS")
  for i, b in ipairs(W.classRows) do
    local z = Z.classes and Z.classes[i]
    b.class = z and z.id
    b:SetShown(z ~= nil)
    if z then
      local picked_ = Z.view.class.deep > 0 and z.id == Z.class
      paint(b, picked_ and STYLE.on or STYLE.next, picked_)
      local xy, c = at and at[z.id], all and all[z.id]
      b.icon:SetTexture(xy and "Interface\\TargetingFrame\\UI-Classes-Circles" or "Interface\\Icons\\INV_Misc_QuestionMark")
      if xy then b.icon:SetTexCoord(xy[1], xy[2], xy[3], xy[4]) else b.icon:SetTexCoord(0, 1, 0, 1) end
      b.title:SetText(z.name)
      if c then b.title:SetTextColor(c.r, c.g, c.b) else b.title:SetTextColor(1, .82, 0) end
      b.you:SetText(z.id == mine and "You" or "")
      b.sub:SetText(levels(z.low, z.high))
      b.count:SetText(z.quests == 1 and "1 quest" or z.quests .. " quests")
    end
  end
  local z = Z.view.class.deep > 0 and chosen()
  W.hint:SetText("")
  W.count:SetText(z and "Class quests: " .. z.name or Z.classes and "Class quests" or "")
end

local function newLand()
  local b = panel(W.left)
  b:SetHeight(25)
  b:RegisterForClicks("LeftButtonUp")
  b.name = text(b, "GameFontNormalSmall", "CENTER")
  b.name:SetPoint("LEFT", b, "LEFT", 9, 0)
  b.name:SetPoint("RIGHT", b, "RIGHT", -2, 0)
  b:SetScript("OnClick", function(self)
    if not self.land then return end
    Z.visits, Z.want = {}, nil
    Z.land, Z.y, W.moved = self.land, 0, nil
    if Z.view.zones.deep == 0 then Z.first = 0   -- only the list changes
    else Z.zone, Z.view.zones.deep = guess(self.land), 1 end
    ns.matrixRefresh(true)
  end)
  return b
end
local function drawLands(now)
  local all, wide = lands(), 0
  local continents = #all - (Z.dungeons and Z.dungeons[1] and 1 or 0)
  for i = 1, math.max(#all, #W.lands) do
    local l, b = all[i], W.lands[i]
    if l and not b then b = newLand() W.lands[i] = b end
    b.land = l and l.id
    b:SetShown(l ~= nil)
    if l then
      b.name:SetText(continents == 1 and l.id == 0 and "All zones" or l.name)
      wide = wide + b.name:GetUnboundedStringWidth()
    end
  end
  -- one row of buttons if there's room to read them, else two
  local rows = { {} }
  if wide + #all * 14 + (#all - 1) * 4 > LEFT_W - 12 and #all > 2 then
    for i = 1, #all do
      if i > math.ceil(#all / 2) then rows[2] = rows[2] or {} table.insert(rows[2], i) else rows[1][i] = i end
    end
  else for i = 1, #all do rows[1][i] = i end end
  for y, row in ipairs(rows) do
    local width = 0
    for _, i in ipairs(row) do width = width + W.lands[i].name:GetUnboundedStringWidth() end
    local x, spare = 6, (LEFT_W - 12 - (#row - 1) * 4 - width) / math.max(1, #row)   -- a long name gets a wider button
    for _, i in ipairs(row) do
      local l, b = all[i], W.lands[i]
      local st = l.id == now and STYLE.on or STYLE.next
      local w = math.max(30, b.name:GetUnboundedStringWidth() + spare)
      b:SetPoint("TOPLEFT", W.left, "TOPLEFT", x, -6 - (y - 1) * 28)
      b:SetWidth(w)
      paint(b, st, l.id == now)
      b.name:SetTextColor(st[2][1], st[2][2], st[2][3])
      x = x + w + 4
    end
  end
  for i, b in ipairs(W.zoneRows) do   -- the list starts under the buttons
    b:SetPoint("TOPLEFT", W.left, "TOPLEFT", 6, -35 - (#rows - 1) * 28 - (i - 1) * (ROW_H + 3))
  end
end

function Z.build()
  W.zoneRows, W.boxes, W.tabs, W.lands, W.classRows = {}, {}, {}, {}, {}
  for i = 1, MOST_ROWS do W.zoneRows[i] = newRow(i) end
  for i = 1, 9 do W.classRows[i] = Z.K.row(i) end
  W.zoneCanvas = CreateFrame("Frame", nil, W.right)
  W.zoneCanvas:SetPoint("TOPLEFT", W.canvas, "TOPLEFT", 0, 0)
  W.zoneCanvas:SetSize(W.canvas:GetWidth(), W.canvas:GetHeight())
  W.zoneCanvas:SetClipsChildren(true)
  W.zoneCanvas:EnableMouseWheel(true)
  W.zoneCanvas:SetScript("OnMouseWheel", function(_, delta) moveBoxes(Z.y - delta * 60) end)
  W.zoneInside = CreateFrame("Frame", nil, W.zoneCanvas)
  W.zoneInside:SetSize(W.canvas:GetWidth(), W.canvas:GetHeight())
  W.heads = {}   -- "Chains" and "Single quests" on the class page
  for i, t in ipairs({ "Chains", "Single quests" }) do
    W.heads[i] = text(W.zoneInside, "GameFontNormal")
    W.heads[i]:SetText(t)
  end
  Z.y = 0
  Z.arrows()
  Z.sheet()
  Z.S.build()
  for i, t in ipairs(TABS) do
    local b = CreateFrame("Button", nil, W, "PanelTabButtonTemplate")   -- the game's own tabs, like on the friends window
    if i == 1 then b:SetPoint("TOPLEFT", W, "BOTTOMLEFT", 16, 2) else b:SetPoint("TOPLEFT", W.tabs[i - 1], "TOPRIGHT", 3, 0) end
    b:SetText(t[2])
    b:SetScript("OnClick", function()
      options().tab, W.moved, Z.visits, Z.want = t[1], nil, {}, nil
      untip()
      ns.matrixRefresh(true)
      if t[1] == "search" then   -- ready to type
        draw()
        Z.S.focus()
      end
    end)
    b:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:SetText(t[2], 1, .82, 0)
      GameTooltip:AddLine(t[3], 1, 1, 1, true)
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    W.tabs[i] = b
  end
end

function Z.turn()   -- show what belongs to this page and hide the other ones
  local tab = Z.tab()
  local pick, drop = global("PanelTemplates_SelectTab"), global("PanelTemplates_DeselectTab")
  if Z.shown ~= tab then
    for i, t in ipairs(TABS) do
      if t[1] == tab then pick(W.tabs[i]) else drop(W.tabs[i]) end
    end
    if Z.shown then Z.y = 0 end
    Z.shown = tab
  end
  if tab ~= "zones" then
    for _, b in ipairs(W.zoneRows) do b:SetShown(false) end
    for _, b in ipairs(W.lands) do b:SetShown(false) end
  end
  if tab ~= "class" then for _, b in ipairs(W.classRows) do b:SetShown(false) end end
  if tab ~= "search" then
    for _, b in ipairs(W.foundRows) do b:SetShown(false) end
    W.search:SetShown(false)
  end
  W.find:SetShown(false)
  if tab == "mine" then
    Z.chain = nil
    W.zoneCanvas:SetShown(false)
  else for _, b in ipairs(W.blocks) do b:SetShown(false) end end
end

function Z.landOf(z) return z and (z.dungeon and "dungeons" or z.continent or 0) end
local function drawRows()
  local list, now = {}, not Z.visits[1] and Z.view.zones.deep > 0 and chosen() or nil   -- visiting: no zone is marked
  Z.land = now and Z.landOf(now) or Z.land or Z.landOf(chosen())   -- with nothing picked the list still shows one continent
  local land = Z.land
  if land == "dungeons" then list = Z.dungeons or {}
  else for _, z in ipairs(Z.list or EMPTY) do if (z.continent or 0) == land then list[#list + 1] = z end end end
  drawLands(land)
  if Z.zone and Z.seen ~= Z.zone then   -- another zone: scroll to it
    for i, z in ipairs(list) do
      if z.id == Z.zone and (i <= Z.first or i > Z.first + MOST_ROWS) then Z.first = i - 5 end
    end
    Z.seen = Z.zone
  end
  Z.first = math.max(0, math.min(Z.first, #list - MOST_ROWS))
  for i, b in ipairs(W.zoneRows) do
    local z = list[i + Z.first]
    b.zone = z and z.id
    b:SetShown(z ~= nil)
    if z then
      local mine, off = now ~= nil and z.id == Z.zone, hard(z.low, z.high) ~= 0
      local done, all = 0, #z.chains
      if z.dungeon then   -- by quests: a single one isn't a chain
        all = 0
        for _, e in ipairs(z.chains) do
          for _, id in ipairs(e.ids) do
            all = all + 1
            if ns.state(me().key, id) == "done" then done = done + 1 end
          end
        end
      else for _, e in ipairs(z.chains) do if ns.state(me().key, e.goal) == "done" then done = done + 1 end end end
      paint(b, mine and STYLE.on or off and STYLE.later or STYLE.next, mine)
      local st = mine and STYLE.on or off and STYLE.later or STYLE.next
      b.title:SetText(z.name)
      b.title:SetWidth(z.name == Z.here() and LEFT_W - 104 or LEFT_W - 36)
      b.title:SetTextColor(st[2][1], st[2][2], st[2][3])
      b.here:SetText(z.name == Z.here() and "You're here" or "")
      b.sub:SetText((z.raid and "Raid  ·  " or "") .. levels(z.low, z.high))
      b.sub:SetTextColor(nudge(z.low, z.high))
      local one, more = z.dungeon and "1 quest" or "1 chain", z.dungeon and " quests" or " chains"
      b.count:SetText(done > 0 and done .. "/" .. all .. " done" or all == 1 and one or all .. more)
    end
  end
  W.hint:SetText(#list > MOST_ROWS and "Scroll for more: " .. Z.first + 1 .. "-" .. Z.first + MOST_ROWS .. " of " .. #list or "")
  if land == "dungeons" then W.count:SetText("Dungeons: quests in " .. #list .. (#list == 1 and " dungeon" or " dungeons and raids"))
  else W.count:SetText(#list == 0 and "" or (list[1].land and list[1].land .. ": " or "") .. "big chains in " .. #list .. (#list == 1 and " zone" or " zones")) end
end

local function best(z, open)   -- where to start: what I'm on, else the one closest to my level that I can pick up now, else one that needs another quest first
  local pick, worth
  for _, c in ipairs(open) do
    local how, _, line = where(c, z)
    if line and how ~= "wait" and hard(c.entry.low, c.entry.high) < 1 then
      local n = (how == "ready" and 300 or how == "on" and 200 or how == "first" and -1000 or 100) - (hard(c.entry.low, c.entry.high) == -1 and 80 or 0) - math.abs(c.entry.low - Z.level())
      if not worth or n > worth then pick, worth = c, n end
    end
  end
  return pick
end

local LAST = { done = 2, race = 3 }   -- the others keep their order, by level
local IDLE = { done = "Done", race = "Not for your race", stuck = "Nothing you can do here right now" }
local SHORT = { ready = "turn one in", on = "you're on it", done = "done", race = "not for your race", stuck = "nothing to do now", first = "another quest first" }
local SAY = { ready = "Next here: ", on = "Next here: ", open = "Start here: ", first = "After another quest: " }
function Z.K.race(bit)
  local id = Z.K.BITS[bit]
  if not id then id = 1 while 2 ^ (id - 1) < bit do id = id + 1 end end
  local info = global("C_CreatureInfo")
  local ok, x = pcall(function() return info.GetRaceInfo(id) end)
  return ok and type(x) == "table" and type(x.raceName) == "string" and x.raceName ~= "" and x.raceName or nil
end
function Z.K.only(c)   -- when every way into a class chain is for some races only
  local mask = 0
  for _, id in ipairs(c.list) do
    if not next(beside(c, index.before, id)) then
      local races = index.races[id]
      if not races then return nil end
      for _, v in ipairs(c.same[id] or { id }) do mask = mask + (index.races[v] or 0) - common(mask, bitsOf(index.races[v] or 0)) end
    end
  end
  local t, had = {}, {}
  for _, bit in ipairs(bitsOf(mask)) do
    local name = Z.K.race(bit)
    if not name then return nil end
    if not had[name] then had[name] = true t[#t + 1] = name end
  end
  return #t > 0 and "Only for " .. table.concat(t, ", ") or nil
end
function Z.K.needed(c)   -- quests outside the box that the first one needs
  local t, any = {}, true
  for x, why in pairs(index.before[c.first] or EMPTY) do
    if why ~= "soft" and why ~= "order" and not c.has[x] then t[#t + 1], any = x, any and why == "any" end
  end
  table.sort(t, earlier)
  t.any = any
  return #t > 0 and t or nil
end

local function drawBoxes(z)
  local list, open = {}, {}
  local class = z and z.class
  for i, e in ipairs(z and z.chains or EMPTY) do
    local c = chain(e)
    local how = where(c, z)
    c.no = i + (class and 0 or 1000 * (LAST[how] or 1))   -- by class they stay by level
    list[i] = c
    if not LAST[how] and not c.other then open[#open + 1] = c end
  end
  table.sort(list, function(a, b) return a.no < b.no end)
  for _, s in ipairs({ W.title, W.about, W.now, W.goal, W.pair }) do s:SetText("") end
  local pick
  if z then
    pick = best(z, open)
    W.title:SetText(z.name)
    local range = z.low > 0 and "  ·  " .. levels(z.low, z.high):lower() or ""
    if class then
      local many = 0
      for _, c in ipairs(list) do if c.entry.steps > 1 then many = many + 1 end end
      W.about:SetText((many == 1 and "1 chain" or many .. " chains") .. "  ·  " .. (z.quests == 1 and "1 quest" or z.quests .. " quests") .. range)
    elseif z.dungeon then
      local n = 0
      for _, e in ipairs(z.chains) do n = n + #e.ids end
      W.about:SetText((z.raid and "Raid  ·  " or "") .. (z.near and "in " .. z.near .. "  ·  " or "") .. (n == 1 and "1 quest" or n .. " quests") .. range)
    else W.about:SetText((z.near and "in " .. z.near .. "  ·  " or "") .. (#list == 1 and "1 big chain" or #list .. " big chains") .. range) end
    local where_ = class and "of this class" or z.dungeon and "for this place" or "that starts here"
    if class and class ~= Z.K.mine() then W.now:SetText("Another class's quests. Arrows show where they start.")
    elseif pick then
      local how, first, line = where(pick, z)
      W.now:SetText((SAY[how] or "") .. "|cffffd100" .. titleOf(pick.start) .. "|r. " .. line)
      W.pair:SetText(P.line({ first }))
    else
      local soon, from
      for _, c in ipairs(open) do
        local how, _, _, need = where(c, z)
        if how == "wait" and (not from or need < from) then soon, from = c, need end
      end
      W.now:SetText(#open == 0 and "You finished every " .. ((class or z.dungeon) and "quest " or "big chain ") .. where_ .. "." or soon and "Too early for you. The first one opens at level " .. from .. ": |cffffd100" .. titleOf(soon.start) .. "|r." or "Nothing for you to start here right now.")
    end
    W.goal:SetText((class or z.dungeon) and "Click a box to see every step." or "Click a chain to see every step.")
  end
  Z.next = list[1] and (pick or list[1]).start   -- where the right arrow goes
  local down, no, group = { 10, 10 }, 0, nil   -- where the next box goes, left and right
  for _, h in ipairs(W.heads) do h:SetShown(false) end
  for i = 1, math.max(#list, #W.boxes) do
    local c, b = list[i], W.boxes[i]
    if c and not b then b = newBox() W.boxes[i] = b end
    b.chain = c
    b:SetShown(c ~= nil)
    if c then
      local e = c.entry
      local how, id, line, need = where(c, z)
      local style = STYLE[how] or STYLE.later
      if how == "open" and hard(e.low, e.high) ~= 0 or how == "other" or how == "first" then style = STYLE.next end
      no = no + 1
      if class then   -- a heading over the chains, and one over the single quests
        local g = e.steps > 1 and 1 or 2
        if g ~= group then
          group, no = g, 1
          local y = math.max(down[1], down[2])
          W.heads[g]:SetPoint("TOPLEFT", W.zoneInside, "TOPLEFT", 16, -y)
          W.heads[g]:SetShown(true)
          down = { y + 20, y + 20 }
        end
      end
      paint(b, style, c == pick or how == "on" or how == "ready")
      setIcon(b.icon, (how == "wait" or style == STYLE.next) and "next" or how)
      b.title:SetText(titleOf(c.start))
      b.title:SetTextColor(style[2][1], style[2][2], style[2][3])
      local done, all = counted(c)
      local steps = e.steps == 1 and (#c.list == 1 and "1 quest" or #c.list .. " quests") or e.steps .. " steps"
      b.info:SetText((e.low > 0 and levels(e.low, e.high) .. "  ·  " or "") .. (SHORT[how] or (done > 0 and done .. " of " .. all .. " done" or steps) .. (how == "wait" and "  ·  from level " .. need or "")))
      if c.other then b.info:SetTextColor(.78, .75, .68) else b.info:SetTextColor(nudge(e.low, e.high)) end
      local spot = (how == "open" or how == "wait" or how == "other" or how == "first") and Z.where(id)
      b.quest = spot and spot.point and id or nil
      b.arrow:SetShown(b.quest ~= nil)
      local who = {}
      if #people > 1 then
        for _, m in ipairs(columns) do
          for _, x in ipairs(c.list) do
            local s = state(m, x)
            if s == "on" or s == "ready" then who[#who + 1] = { m, s } break end
          end
        end
      end
      local right = b.quest and 64 or 10
      for j = 1, math.max(#who, #b.faces) do
        local f = b.faces[j] or face(b, 18)
        b.faces[j] = f
        f:SetShown(who[j] ~= nil)
        if who[j] then
          f:SetPoint("CENTER", b, "TOPRIGHT", -right - 9 - (#who - j) * 16, -14)
          setFace(f, who[j][1], who[j][2])
        end
      end
      b.title:SetWidth(BOX_W - 38 - right - (#who > 0 and 6 + #who * 16 or 0))
      local extra = c.only and Z.K.ONLY or 0
      b.only:SetText(c.only or "")
      b.only:SetShown(c.only ~= nil)
      local wide, side, y = Z.wide[c.start], (no - 1) % 2 + 1, BOX_H + 2 + extra
      b.more.text:SetText(wide and "Show less" or "Read more")
      setGauge(b.gauge, done, all)
      b.count:SetText(done .. "/" .. all)
      b.gauge:SetShown(wide and not c.other or false)
      b.count:SetShown(wide and not c.other or false)
      local says = { line or IDLE[how], wide and task(how, id) or "", ending(c), wide and before(c, z, id) or "" }
      for k, t in ipairs(b.long) do
        local on = wide and says[k] ~= ""
        t:SetText(says[k])
        t:SetShown(on or false)
        if on then
          t:SetPoint("TOPLEFT", b, "TOPLEFT", 14, -y)
          y = y + t:GetStringHeight() + 5
        end
      end
      b.top, b.low = down[side], down[side] + (wide and y + (c.other and 4 or 26) or BOX_H + extra)
      b:SetPoint("TOPLEFT", W.zoneInside, "TOPLEFT", 12 + (side - 1) * (BOX_W + BOX_GAP), -b.top)
      b:SetSize(BOX_W, b.low - b.top)
      down[side] = b.low + BOX_GAP
    end
  end
  W.zoneInside:SetSize(W.zoneCanvas:GetWidth(), math.max(W.zoneCanvas:GetHeight(), 10 + math.max(down[1], down[2])))
  moveBoxes(Z.y)
end

function Z.K.page()
  local z, tab = chosen(), options().tab
  local v, class = Z.view[tab], z and z.class
  local at, list = nil, {}
  Z.chain = nil
  for i, e in ipairs(z and z.chains or EMPTY) do
    local c = chain(e)
    if class then
      c.class, c.other = class, class ~= Z.K.mine()
      if not c.other then for _, id in ipairs(c.ids) do home[id] = c end end
    end
    foldTwins(c)
    c.first = c.rep[c.start] or c.start   -- someone took another version of it
    look(c)
    if class then c.only, c.pre = Z.K.only(c), Z.K.needed(c) end
    if c.start == v.begin then at = c end
    list[i] = c
  end
  if z and v.deep == 3 then   -- stay on the quest, in whichever box has it now
    if not Z.holds(at, v.quest) then
      for _, c in ipairs(list) do if Z.holds(c, v.quest) then at, v.begin = c, c.start break end end
    end
    if not Z.holds(at, v.quest) then v.deep = 2 end
  end
  if z and v.deep == 2 and not at then v.deep = 1 end
  if v.deep > 1 then Z.chain = at end
  tree = Z.chain and plan(Z.chain) or { cards = {}, lines = {}, left = 0, width = 0, rows = 0, hidden = 0 }
  tree.chain = Z.chain
  if tab == "class" then Z.K.draw() else drawRows() end
  W.canvas:SetShown(v.deep == 2 and Z.chain ~= nil)
  W.zoneCanvas:SetShown(v.deep == 1 and z ~= nil)
  W.whole:SetShown(v.deep == 2 and Z.chain ~= nil)
  if Z.chain then
    head(Z.chain)
    drawTree()
  elseif v.deep == 1 then drawBoxes(z)
  else drawBoxes(nil) end   -- nothing picked: the main field is empty
  local none = ""
  if not z then
    local class_ = tab == "class"
    if refused then none = "Update Questie and Quest DM to see " .. (class_ and "the class quests." or "the chains by zone.")
    elseif not lib then none = "This page needs Questie (or QuestieDB) on your own PC."
    elseif reading then none = "Reading quest chains... " .. percent .. "%"
    elseif class_ then none = "Looking for the class quests..."
    elseif not Z.list then none = "Looking for the big chains..."
    else none = "No big chains found." end
  end
  W.empty:SetText(none)
  W.empty:SetPoint("CENTER", W.canvas, "CENTER", 0, 20)
  foot()
end

function Z.draw()
  drawParty()
  local z = chosen()
  if not (z and z.class and index and index.own) then return Z.K.page() end
  -- A class page: the class quests' own links stand in for the usual ones, and only I count. Put back whatever happens.
  local all, group, shown, m = index, people, columns, me()
  Z.real, index, people, columns = all, all.own, { m }, {}
  local ok, err = pcall(Z.K.page)
  index, people, columns, Z.real = all, group, shown, nil
  if not ok then error(err, 0) end
end

---------------------------------------------------------------------------------------------------
-- How far in the journal is. 0 = only the list on the left, 1 = the boxes of a zone, dungeon or class, 2 = a chain as a tree,
-- 3 = one quest, with the quests of its chain next to it. My chains has 2 and 3 only. Each page keeps its own level and what
-- was open (Z.view), and the two arrows at the top go one level out or in.
---------------------------------------------------------------------------------------------------
Z.Q = { W = 214, H = 36, MOST = 12, first = 0 }   -- the quests of the chain
function Z.Q.view() local tab = Z.tab() return Z.visits[#Z.visits] or Z.view[tab], tab end
function Z.Q.name(c) return c.rest and "Other quests" or titleOf(c.start or c.ids[1]) end

function Z.holds(c, id)   -- the quest as this chain lists it, or nil
  if not (c and id) then return nil end
  id = c.rep and c.rep[id] or id
  for _, x in ipairs(c.list) do if x == id then return x end end
end

function Z.read(id)   -- all the way in: one quest of the chain that's open
  local v = Z.Q.view()
  v.quest, v.deep, Z.want = id, 3, nil
  untip()
  draw()
end

function Z.Q.into()   -- one level in: what it's called, and how to get there. nil = there's nothing further
  local v, tab = Z.Q.view()
  if v.deep == 2 then
    local c = tree and tree.chain
    local id = c and (Z.holds(c, v.quest) or c.now[1] or Z.holds(c, c.first) or c.list[1])
    if id then return titleOf(id), function() Z.read(id) end end
  elseif tab == "search" then
    local id = v.deep == 1 and lib and index and Z.S.pick
    if id then return titleOf(id), function() Z.S.open(id, 2) end end
  elseif v.deep == 1 then
    local z, start = chosen(), nil
    for _, e in ipairs(z and z.chains or EMPTY) do if e.start == v.begin then start = e.start end end
    start = start or z and Z.next
    if start then return titleOf(start), function() v.begin, v.deep, W.moved = start, 2, v.begin == start and W.moved or nil end end
  elseif v.deep == 0 then
    local z = chosen()
    if tab == "zones" and Z.list and (not z or Z.landOf(z) ~= Z.land) then
      local id = guess(Z.land)
      for _, list in ipairs({ Z.list, Z.dungeons or EMPTY }) do for _, x in ipairs(list) do if x.id == id then z = x end end end
    end
    if z then
      return z.class and "the " .. z.name .. " quests" or "the chains in " .. z.name, function()
        if tab == "zones" then Z.zone = z.id end
        v.deep, Z.y = 1, 0
      end
    end
  end
end
function Z.Q.out()   -- one level out, the same way
  local v, tab = Z.Q.view()
  if v.deep == 3 then
    local c = tree and tree.chain
    if c then return Z.Q.name(c), function() v.deep = 2 end end
  elseif v.deep == 2 and tab ~= "mine" and not Z.visits[1] then
    local z = chosen()
    if z then return z.class and "the " .. z.name .. " quests" or "the chains in " .. z.name, function() v.deep = 1 end end
  elseif v.deep == 1 and tab ~= "search" then
    return "the list of " .. (tab == "class" and "classes" or Z.land == "dungeons" and "dungeons" or "zones"), function() v.deep = 0 end
  end
end

---------------------------------------------------------------------------------------------------
-- A visit: the chain of a quest that wants the same mobs, shown over the page I was on. That page is left as it is (Z.view), and
-- each visit has a level and a quest of its own. Z.visits = the way here, the last one is what's shown.
---------------------------------------------------------------------------------------------------
function Z.reach(id)   -- the whole chain of a quest: all before and after it, and what those need or open up
  local has, todo, i = { [id] = true }, { id }, 1
  local function add(x) if not has[x] and #todo < MOST_CARDS then has[x] = true todo[#todo + 1] = x end end
  walk(id, index.before, fits, add)
  walk(id, index.after, fits, add)
  while todo[i] do
    for _, links in ipairs({ index.before, index.after }) do
      for x, why in pairs(links[todo[i]] or EMPTY) do if why ~= "soft" and why ~= "order" and fits(x) then add(x) end end
    end
    i = i + 1
  end
  return has, todo
end

function Z.Q.visit(id)   -- made again for every drawing, so it's never out of date
  local has = Z.reach(id)
  local c = { has = has, active = { [id] = true }, up = {}, down = {}, far = {} }
  measure(c)
  for _, x in ipairs(c.ids) do
    home[x] = home[x] or c
    if hole(x, true) or hole(x, false) then c.more = true end
  end
  c.lone = not next(has, next(has)) and id or nil
  if c.lone and not index.level[id] then c.more = nil end
  foldTwins(c)
  look(c)
  if c.lone then c.goal = nil end
  c.pin = Z.holds(c, id)
  if c.pin == id and c.mark[id] ~= "on" and c.mark[id] ~= "ready" and P.done(id) then c.mark[id] = "done" end
  return c
end

function Z.Q.page()   -- instead of the usual right side
  local v, tab = Z.Q.view()
  local c = Z.Q.visit(v.id)
  if v.deep == 3 and not Z.holds(c, v.quest) then v.deep = 2 end
  Z.chain = (tab == "zones" or tab == "search") and c or nil   -- there a click is about where to begin
  tree = plan(c)
  tree.chain = c
  drawParty()
  if tab == "zones" then drawRows() elseif tab == "class" then Z.K.draw() elseif tab == "search" then Z.S.side() else drawBlocks() end
  W.canvas:SetShown(v.deep == 2)
  W.zoneCanvas:SetShown(false)
  W.whole:SetShown(v.deep == 2)
  W.empty:SetText("")
  head(c)
  drawTree()
  foot()
end

-- A new visit: the quest, what to call the page I'm leaving, and where I was on it
function Z.Q.from(id, deep)
  local v, tab = Z.Q.view()
  local c, z = tree and tree.chain, chosen()
  local name = v.deep > 1 and c and Z.Q.name(c) or z and z.name or tab == "zones" and "Chains by zone" or tab == "class" and "Class quests" or tab == "search" and "the search" or "My chains"
  return { id = id, quest = id, deep = deep, name = name, search = tab == "search" and not Z.visits[1], x = W.x, y = W.y, zoom = Z.T.zoom, moved = W.moved, first = first, rows = Z.first, boxes = Z.y }
end

-- The quest the box asked for (Alt + click), now that there's an index: its page, as a visit. There's only ever one of those:
-- the next one takes its place, and whatever I went on to from it, so the way back doesn't pile up.
function Z.Q.box()
  local t = Z.Q.from(Z.want, 3)
  Z.want = nil
  for i, old in ipairs(Z.visits) do
    if old.box then
      t.name, t.search, t.x, t.y, t.zoom, t.moved, t.first, t.rows, t.boxes = old.name, old.search, old.x, old.y, old.zoom, old.moved, old.first, old.rows, old.boxes
      while Z.visits[i] do table.remove(Z.visits) end
      break
    end
  end
  t.box = true
  Z.visits[#Z.visits + 1] = t
  W.moved = nil
  untip()
  ns.matrixRefresh(true)   -- the others are asked about this chain
end

function Z.jump(id, deep)
  Z.want = nil
  Z.visits[#Z.visits + 1] = Z.Q.from(id, deep or 2)
  W.moved = nil
  untip()
  draw()
  ns.matrixRefresh(true)   -- the others are asked about this chain
end

function Z.back()
  local t = table.remove(Z.visits)
  if not t then return end
  W.x, W.y, Z.T.zoom, W.moved, first, Z.first, Z.y = t.x, t.y, t.zoom, t.moved, t.first, t.rows, t.boxes
  untip()
  draw()
  ns.matrixRefresh(true)
end

function Z.Q.header()   -- the button next to the arrows. The count moves along, or goes where there's no room for it
  local t = Z.visits[#Z.visits]
  W.back:SetShown(t ~= nil)
  if t then W.back:SetText(t.search and "Go back to the search" or "Go back to previous chain") end
  local at = t and 126 + W.back:GetWidth() + 8 or 126
  local edge = WIDTH - 10
  if #columns > 0 and #people > 1 then edge = WIDTH - 16 - (#people > 5 and (#columns - 1) * 26 or (#columns - 1) * 92 + 66) - 24 - 8 end
  W.count:SetPoint("TOPLEFT", W, "TOPLEFT", at, -36)
  W.count:SetShown(not t or at + W.count:GetUnboundedStringWidth() <= edge)
end

function Z.arrows()   -- the spellbook's page buttons, at the top left
  W.arrows = {}
  for i, a in ipairs({ { "PrevPage", Z.Q.out, "Back to " }, { "NextPage", Z.Q.into, "To " } }) do
    local b = CreateFrame("Button", nil, W)
    b:SetSize(28, 28)
    b:SetPoint("TOPLEFT", W, "TOPLEFT", 64 + (i - 1) * 29, -29)
    local art = "Interface\\Buttons\\UI-SpellbookIcon-" .. a[1] .. "-"
    b:SetNormalTexture(art .. "Up")
    b:SetPushedTexture(art .. "Down")
    b:SetDisabledTexture(art .. "Disabled")
    b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    local function hint(self)
      local where = a[2]()
      if not where then return GameTooltip:Hide() end
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
      GameTooltip:SetText(a[3] .. where, 1, .82, 0)
      GameTooltip:Show()
    end
    b:SetScript("OnEnter", function(self) Z.Q.over = self hint(self) end)
    b:SetScript("OnLeave", function() Z.Q.over = nil GameTooltip:Hide() end)
    b:SetScript("OnClick", function(self)
      local _, go = a[2]()
      if not go then return end
      Z.want = nil
      untip()
      go()
      draw()
      if Z.Q.over == self then hint(self) end   -- the mouse is still on it: it goes somewhere else now
    end)
    b.hint = hint
    W.arrows[i] = b
  end
  W.back = CreateFrame("Button", nil, W, "UIPanelButtonTemplate")
  W.back:SetSize(184, 22)
  W.back:SetPoint("TOPLEFT", W, "TOPLEFT", 126, -32)
  W.back:SetText("Go back to previous chain")
  W.back:SetScript("OnClick", function() Z.back() end)
  W.back:SetScript("OnEnter", function(self)
    local t = Z.visits[#Z.visits]
    if not t then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
    GameTooltip:SetText("Back to " .. t.name, 1, .82, 0)
    GameTooltip:Show()
  end)
  W.back:SetScript("OnLeave", function() GameTooltip:Hide() end)
  W.back:Hide()
end

function Z.Q.row(i)
  local b = panel(W.quest)
  b:SetPoint("TOPLEFT", W.quest, "TOPLEFT", 2, -(i - 1) * (Z.Q.H + 3))
  b:SetSize(Z.Q.W - 4, Z.Q.H)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(16, 16)
  b.icon:SetPoint("LEFT", b, "LEFT", 8, 0)
  b.mark = text(b, "GameFontNormalLarge", "CENTER")
  b.mark:SetPoint("CENTER", b, "LEFT", 16, 0)
  b.title = text(b, "GameFontNormalSmall")
  b.title:SetPoint("TOPLEFT", b, "TOPLEFT", 29, -6)
  b.title:SetPoint("TOPRIGHT", b, "TOPRIGHT", -7, -6)
  b.sub = text(b)
  b.sub:SetPoint("TOPLEFT", b, "TOPLEFT", 29, -20)
  b.sub:SetPoint("TOPRIGHT", b, "TOPRIGHT", -7, -20)
  b:SetScript("OnClick", function(self, button)
    if not self.id then return end
    local v = Z.Q.view()
    if button == "RightButton" and self.id == Z.Q.id then
      v.deep = 2
      untip()
      return draw()
    end
    Z.read(self.id)
  end)
  b:SetScript("OnEnter", function(self)
    if not self.id then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(titleOf(self.id), 1, .82, 0)
    GameTooltip:AddLine(self.id == Z.Q.id and "Right-click: back to the chain." or "Click to read it.", .6, .8, 1)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return b
end

function Z.Q.list(c)   -- the list, from Z.Q.first on
  Z.Q.first = math.max(0, math.min(Z.Q.first, #c.list - Z.Q.MOST))
  for i, b in ipairs(W.questRows) do
    local id = c.list[i + Z.Q.first]
    b.id = id
    b:SetShown(id ~= nil)
    if id then
      local s = c.mark[id]
      local far = id == c.goal and (s == "later" or s == "next")
      local st = far and STYLE.goal or STYLE[s]
      paint(b, id == Z.Q.id and STYLE.on or st, id == Z.Q.id)
      setIcon(b.icon, not far and s or nil)
      b.mark:SetText(far and "*" or "")
      b.mark:SetTextColor(st[2][1], st[2][2], st[2][3])
      b.title:SetText(titleOf(id))
      b.title:SetTextColor(st[2][1], st[2][2], st[2][3])
      b.sub:SetText(level(id) > 0 and "Level " .. level(id) or "")
      b.sub:SetTextColor(st[3][1], st[3][2], st[3][3])
    end
  end
  W.questMore:SetText(#c.list > Z.Q.MOST and "Scroll for more: " .. Z.Q.first + 1 .. "-" .. Z.Q.first + Z.Q.MOST .. " of " .. #c.list or "")
end

function Z.sheet()   -- built once: the list of quests, and the page next to it
  local wide, high = W.canvas:GetWidth(), HEIGHT - TOP - BOTTOM - 68
  W.quest = CreateFrame("Frame", nil, W.right)
  W.quest:SetPoint("TOPLEFT", W.right, "TOPLEFT", 4, -62)
  W.quest:SetSize(wide, high)
  W.quest:EnableMouseWheel(true)
  W.quest:SetScript("OnMouseWheel", function(_, delta)
    local c = tree and tree.chain
    if not c then return end
    Z.Q.first = Z.Q.first - delta * 2
    Z.Q.list(c)
  end)
  W.questRows = {}
  for i = 1, Z.Q.MOST do W.questRows[i] = Z.Q.row(i) end
  W.questMore = text(W.quest, "GameFontDisableSmall", "CENTER")
  W.questMore:SetPoint("BOTTOM", W.quest, "BOTTOMLEFT", Z.Q.W / 2, 4)
  W.page = CreateFrame("Frame", nil, W.quest)
  W.page:SetPoint("TOPLEFT", W.quest, "TOPLEFT", Z.Q.W + 4, 0)
  W.page:SetSize(wide - Z.Q.W - 4, high)
  W.quest:Hide()
end

function Z.level3()   -- after every redraw: the quest level, the header's shape and the arrows
  local v = Z.Q.view()
  local c = tree and tree.chain
  local id = v.deep == 3 and Z.holds(c, v.quest) or nil
  local deep = id ~= nil
  W.rule:SetShown(v.deep > 0 and (Z.tab() ~= "search" or Z.visits[1] ~= nil or W.find:IsShown()))
  W.rule:SetPoint("TOPLEFT", W.right, "TOPLEFT", 12, deep and -54 or -HEAD_H - 4)
  W.rule:SetPoint("TOPRIGHT", W.right, "TOPRIGHT", -12, deep and -54 or -HEAD_H - 4)
  W.goal:SetPoint("TOPLEFT", W.right, "TOPLEFT", 16, deep and -37 or -52)
  W.goal:SetPoint("TOPRIGHT", W.right, "TOPRIGHT", -16, deep and -37 or -52)
  W.quest:SetShown(deep)
  if deep then
    W.now:SetText("")
    W.pair:SetText("")
    W.empty:SetText("")
    if Z.Q.id ~= id or Z.Q.chain ~= c.ids[1] then   -- another quest: have it in sight
      for i, x in ipairs(c.list) do
        if x == id and (i <= Z.Q.first or i > Z.Q.first + Z.Q.MOST) then Z.Q.first = i - math.ceil(Z.Q.MOST / 2) end
      end
    end
    Z.Q.id, Z.Q.chain = id, c.ids[1]
    Z.Q.list(c)
    if ns.detail then ns.detail(W.page, id, c.class ~= nil) end
  else
    Z.Q.id = nil
    if ns.detailClose then ns.detailClose() end
  end
  for i, f in ipairs({ Z.Q.out, Z.Q.into }) do W.arrows[i]:SetEnabled(f() ~= nil) end
  Z.Q.header()
end

---------------------------------------------------------------------------------------------------
-- The last page: look up a quest by its name. What's found is on the left, the picked one on the right with the other quests that
-- want the same mobs. From there on it's a visit, or the class page for a class quest. Needs QuestieDB on this PC.
---------------------------------------------------------------------------------------------------
Z.S = { H = 36, MOST = 13, BOX = 70, text = "", list = {}, names = {}, first = 0, y = 0 }

function Z.S.plain(s)   -- how names are compared: without capitals and punctuation
  s = s:lower():gsub("\226\128\153", ""):gsub("['`]", ""):gsub("[^%w\128-\255]+", " ")
  return (s:match("^%s*(.-)%s*$"))
end

function Z.S.read()   -- the names of all quests for my side, once, a few milliseconds at a time
  if Z.S.index == index or not (lib and index) or reading then return end
  local from, ids, i, now = index, sorted(index.level), 0, global("GetTimePreciseSec")
  local names_ = {}
  Z.S.index, Z.S.ready = index, nil
  local function slice()
    if Z.S.index ~= from then return end
    local start, n = now and now(), 0
    while i < #ids do
      i, n = i + 1, n + 1
      local name = get("name", ids[i])
      if type(name) == "string" and name ~= "" and name:sub(1, 1) ~= "<" then names_[#names_ + 1] = { ids[i], " " .. Z.S.plain(name) .. " " } end
      if n % 10 == 0 and (now and (now() - start) * 1000 >= SLICE or not now and n >= 100) then break end
    end
    if i < #ids then return C_Timer.After(0, slice) end
    Z.S.names, Z.S.ready = names_, true
    Z.S.find(true)
    if W:IsShown() then draw() end
  end
  C_Timer.After(0, slice)
end

function Z.S.find(keep)   -- the quests with all of these words in their name, the best match first. keep = stay on the picked one
  local q, m, was, first_ = Z.S.plain(Z.S.text), me(), keep and Z.S.pick, keep and Z.S.first or 0
  local list, rank, words, no = {}, {}, {}, tonumber(q)
  Z.S.list, Z.S.pick, Z.S.first = {}, nil, first_
  if #q < 2 or not Z.S.ready then return end
  for w in q:gmatch("%S+") do words[#words + 1] = w end
  for _, n in ipairs(Z.S.names) do
    local id, name, hit = n[1], n[2], true
    for _, w in ipairs(words) do if not name:find(w, 1, true) then hit = false break end end
    if hit or id == no then
      list[#list + 1] = id
      rank[id] = (id == no and 0 or name == " " .. q .. " " and 1 or name:sub(2, #q + 1) == q and 2 or name:find(" " .. q, 1, true) and 3 or 4) + (m and not can(m, id) and .5 or 0)
    end
  end
  table.sort(list, function(a, b)
    if rank[a] ~= rank[b] then return rank[a] < rank[b] end
    return earlier(a, b)
  end)
  local had = {}
  for _, id in ipairs(list) do   -- of the versions of one quest only the first
    local twin = false
    for x in pairs(P.versions(id)) do twin = twin or had[x] end
    if not twin then
      had[id] = true
      Z.S.list[#Z.S.list + 1] = id
      if id == was then Z.S.pick = id end
    end
  end
  if Z.S.pick or not Z.S.list[1] then return end
  local top, best_ = titleOf(Z.S.list[1]), nil   -- several steps of a chain can have one name: the one I'm on, or can pick up
  for _, id in ipairs(Z.S.list) do
    if rank[id] ~= rank[Z.S.list[1]] or titleOf(id) ~= top then break end
    local s = BUSY[Z.S.how(id)] or 9
    if not best_ or s < best_ then Z.S.pick, best_ = id, s end
  end
end

function Z.S.type(what)   -- the text in the box changed
  if what == Z.S.text then return end
  Z.S.text, Z.S.y, Z.S.want, Z.visits = what, 0, nil, {}
  Z.S.find()
  untip()
  draw()
end
function Z.S.focus() if W.search:IsVisible() then W.search:SetFocus() W.search:HighlightText() end end

function Z.S.classes(id)   -- whose class quest it is: "Rogue", and whether that's me
  if not index.class[id] then return nil end
  local keys, mask, t, mine = type(lib.Enum) == "table" and lib.Enum.classKeys, number("requiredClasses", id), {}, false
  for _, c in ipairs(type(keys) == "table" and CLASSES or EMPTY) do
    if type(keys[c]) == "number" and common(mask, { keys[c] }) > 0 then t[#t + 1], mine = Z.K.NAME[c], mine or c == Z.K.mine() end
  end
  if #t == 0 then return nil end
  return #t > 3 and "Several classes" or table.concat(t, ", "), mine
end
function Z.S.about(id, from)   -- from: who gives it instead of where, to tell quests with one name apart
  local t = { level(id) > 0 and "Level " .. level(id) or nil }
  local who = from and npc("startedBy", id)
  t[#t + 1] = who and "from " .. who or Z.S.classes(id) or zoneOf(id)
  return table.concat(t, "  ·  ")
end
function Z.S.needs(id)   -- the quest that has to be done first, for a class quest from their own links
  local real = index
  if index.class[id] then index = index.own end
  local ok, need = pcall(Z.missing, me(), { has = {} }, id)
  index = real
  return ok and need or nil
end
function Z.S.how(id)   -- on, ready, done, open, wait (not my level yet), later, skip, cant (wrong race) or other (another class)
  local m = me()
  if not m then return "later" end
  if not index.class[id] then return P.how(m, id) end
  local _, mine = Z.S.classes(id)
  if not mine then return "other" end
  local log = global("C_QuestLog")
  if log and log.IsOnQuest(id) then return (log.IsComplete(id) or log.ReadyForTurnIn(id)) and "ready" or "on" end
  if ns.state(m.key, id) == "done" then return "done" elseif not can(m, id) then return "cant" elseif Z.S.needs(id) then return "later" end
  return number("requiredLevel", id) > Z.level() and Z.level() > 0 and "wait" or "open"
end
function Z.S.line(id, s)   -- where I am with it, and where it starts. Second: whether an arrow can go there
  if s == "ready" then local who = npc("finishedBy", id) return "Ready to turn in" .. (who and " to " .. who or "") .. "."
  elseif s == "on" then return "You're on it" .. (progress(id) and ": " .. progress(id) or "") .. "."
  elseif s == "done" then return "You've done this one."
  elseif s == "cant" then return "Not for your race."
  elseif s == "skip" then return "You don't need this one anymore." end
  local at, need = Z.where(id), s == "later" and Z.S.needs(id)
  local far = at and at.zone and areaName(at.zone)
  local start = (at and at.text or npc("startedBy", id) or "its quest giver") .. (far and ", " .. far or "") .. "."
  local before_ = s == "wait" and "From level " .. number("requiredLevel", id) .. ". " or need and "First do |cffffd100" .. titleOf(need) .. "|r. " or s == "later" and "Not open to you yet. " or ""
  return before_ .. (s == "open" and "Pick it up from " or "Starts at ") .. start, at and at.point or false
end

function Z.S.open(id, deep)   -- its chain (2) or its page (3)
  if index.class[id] then
    if not Z.classes then   -- still to be worked out: draw() goes there when it's done
      Z.S.want = { id, deep }
      return Z.K.find()
    end
    local at, chain_
    for _, z in ipairs(Z.classes) do
      for _, e in ipairs(z.chains) do
        for _, x in ipairs(e.ids) do if x == id and (not at or z.id == Z.K.mine()) then at, chain_ = z, e end end
      end
    end
    if at then
      options().tab, Z.class, Z.visits, W.moved = "class", at.id, {}, nil
      Z.view.class = { deep = deep, begin = chain_.start, quest = id }
      untip()
      return ns.matrixRefresh(true)
    end
  end
  Z.jump(id, deep)
end
function Z.S.arrow(id)
  local said, map, x = Z.go(id)
  tell(said)
  Z.map(map, x)
end
function Z.S.tip(b, id)
  GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
  GameTooltip:SetText(titleOf(id), 1, .82, 0)
  local need = number("requiredLevel", id)
  GameTooltip:AddLine(Z.S.about(id) .. (need > 0 and "  ·  from level " .. need or ""), .7, .7, .7)
  if b.chain then GameTooltip:AddLine("Click: see its chain", .6, .8, 1) end
  GameTooltip:AddLine(RIGHT, .6, .8, 1)
  GameTooltip:Show()
end

function Z.S.row(i)   -- a quest that was found
  local b = panel(W.left)
  b:SetPoint("TOPLEFT", W.left, "TOPLEFT", 6, -38 - (i - 1) * (Z.S.H + 3))
  b:SetSize(LEFT_W - 12, Z.S.H)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(16, 16)
  b.icon:SetPoint("LEFT", b, "LEFT", 8, 0)
  b.title = text(b, "GameFontNormalSmall")
  b.title:SetPoint("TOPLEFT", b, "TOPLEFT", 29, -6)
  b.title:SetPoint("TOPRIGHT", b, "TOPRIGHT", -30, -6)
  b.sub = text(b)
  b.sub:SetPoint("TOPLEFT", b, "TOPLEFT", 29, -20)
  b.sub:SetPoint("TOPRIGHT", b, "TOPRIGHT", -7, -20)
  b.pair = P.tag(b)
  b.pair:SetPoint("TOPRIGHT", b, "TOPRIGHT", -4, -4)
  b:SetScript("OnClick", function(self, button)
    if not self.id then return end
    W.search:ClearFocus()
    Z.S.pick, Z.S.y, Z.S.want, Z.visits = self.id, 0, nil, {}
    if button == "RightButton" then return Z.S.open(self.id, 3) end
    draw()
  end)
  b:SetScript("OnEnter", function(self) if self.id then Z.S.tip(self, self.id) end end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return b
end
function Z.S.box(i)   -- a quest that wants the same mobs
  local b = panel(W.findInside)
  b:SetPoint("TOPLEFT", W.findInside, "TOPLEFT", 12, -66 - (i - 1) * (Z.S.BOX + 6))
  b:SetSize(W.find:GetWidth() - 24, Z.S.BOX)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b.chain = true
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(18, 18)
  b.icon:SetPoint("TOPLEFT", b, "TOPLEFT", 10, -10)
  for k, f in ipairs({ { "title", 1, .82, 0 }, { "info", .7, .68, .62 }, { "what", 1, .6, .2 }, { "line", .92, .9, .85 } }) do
    local t = text(b, k == 1 and "GameFontNormal" or nil)
    t:SetPoint("TOPLEFT", b, "TOPLEFT", 36, k == 1 and -8 or 4 - 14 * k)
    t:SetPoint("TOPRIGHT", b, "TOPRIGHT", k < 3 and -72 or -10, k == 1 and -8 or 4 - 14 * k)
    t:SetTextColor(f[2], f[3], f[4])
    b[f[1]] = t
  end
  b.arrow = CreateFrame("Button", nil, b, "UIPanelButtonTemplate")
  b.arrow:SetSize(54, 17)
  b.arrow:SetPoint("TOPRIGHT", b, "TOPRIGHT", -6, -6)
  b.arrow:SetText("Arrow")
  b.arrow:SetScript("OnClick", function() if b.id then Z.S.arrow(b.id) end end)
  b:SetScript("OnClick", function(self, button) if self.id then Z.S.open(self.id, button == "RightButton" and 3 or 2) end end)
  b:SetScript("OnEnter", function(self) if self.id then Z.S.tip(self, self.id) end end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return b
end
function Z.S.build()
  W.search = CreateFrame("EditBox", "QuestDMSearch", W.left, "SearchBoxTemplate")   -- the game's own, like in the auction house
  W.search:SetSize(LEFT_W - 26, 20)
  W.search:SetPoint("TOPLEFT", W.left, "TOPLEFT", 14, -10)
  W.search:SetMaxLetters(60)
  if W.search.Instructions then W.search.Instructions:SetText("Quest name") end
  W.search:HookScript("OnTextChanged", function(self) Z.S.type(self:GetText()) end)
  W.foundRows, W.pairBoxes = {}, {}
  for i = 1, Z.S.MOST do W.foundRows[i] = Z.S.row(i) end
  W.find = CreateFrame("Frame", nil, W.right)
  W.find:SetPoint("TOPLEFT", W.canvas, "TOPLEFT", 0, 0)
  W.find:SetSize(W.canvas:GetWidth(), W.canvas:GetHeight())
  W.find:SetClipsChildren(true)
  W.find:EnableMouseWheel(true)
  W.find:SetScript("OnMouseWheel", function(_, delta) Z.S.move(Z.S.y - delta * 60) end)
  W.findInside = CreateFrame("Frame", nil, W.find)
  W.findInside:SetSize(W.find:GetWidth(), W.find:GetHeight())
  W.findHead = text(W.findInside, "GameFontNormal")
  W.findHead:SetPoint("TOPLEFT", W.findInside, "TOPLEFT", 14, -46)
  W.findButtons = {}
  for i, t in ipairs({ { "See the chain", 110, function(id) Z.S.open(id, 2) end }, { "Text and rewards", 126, function(id) Z.S.open(id, 3) end }, { "Arrow", 70, Z.S.arrow } }) do
    local b = CreateFrame("Button", nil, W.findInside, "UIPanelButtonTemplate")
    b:SetSize(t[2], 22)
    b:SetText(t[1])
    b:SetScript("OnClick", function() if Z.S.pick then t[3](Z.S.pick) end end)
    W.findButtons[i] = b
  end
end
function Z.S.move(y)
  Z.S.y = math.max(0, math.min(y, W.findInside:GetHeight() - W.find:GetHeight()))
  W.findInside:SetPoint("TOPLEFT", W.find, "TOPLEFT", 0, Z.S.y)
end

function Z.S.side()   -- the left: the box to type in, and what's found
  local list = Z.S.list
  Z.S.first = math.max(0, math.min(Z.S.first, #list - Z.S.MOST))
  W.search:SetShown(true)
  local many = {}
  for _, id in ipairs(list) do local name = titleOf(id) many[name] = (many[name] or 0) + 1 end
  for i, b in ipairs(W.foundRows) do
    local id = list[i + Z.S.first]
    b.id = id
    b:SetShown(id ~= nil)
    if id then
      local s, on = Z.S.how(id), id == Z.S.pick
      local st = on and STYLE.on or (s == "open" or s == "wait" or s == "other") and STYLE.next or STYLE[s]
      paint(b, st, on)
      setIcon(b.icon, (s == "wait" or s == "other") and "next" or s)
      b.title:SetText(titleOf(id))
      b.title:SetTextColor(st[2][1], st[2][2], st[2][3])
      b.sub:SetText(Z.S.about(id, many[titleOf(id)] > 1))
      b.sub:SetTextColor(st[3][1], st[3][2], st[3][3])
      P.show(b.pair, id)
    end
  end
  W.hint:SetText(#list > Z.S.MOST and "Scroll for more: " .. Z.S.first + 1 .. "-" .. Z.S.first + Z.S.MOST .. " of " .. #list or "")
  W.count:SetText(#list == 0 and "Search" or #list == 1 and "1 quest found" or #list .. " quests found")
end

function Z.S.show(id)   -- the right: the picked quest, and its company
  local s = Z.S.how(id)
  local line, point = Z.S.line(id, s)
  W.title:SetText(titleOf(id))
  W.about:SetText(Z.S.about(id))
  W.now:SetText(line)
  local links = index.class[id] and index.own or index
  W.goal:SetText(ns.questInfo(id).objective or "")
  local x = 12
  for i, b in ipairs(W.findButtons) do
    local on = i == 2 or i == 1 and (next(links.before[id] or EMPTY) or next(links.after[id] or EMPTY)) ~= nil or i == 3 and point == true
    b:SetShown(on)
    if on then
      b:SetPoint("TOPLEFT", W.findInside, "TOPLEFT", x, -10)
      x = x + b:GetWidth() + 6
    end
  end
  local all = P.of(id)
  local mine, what = s == "done", nil
  if all[1] then what = all[1][2] == "done" and "Same mobs, already done" or mine and "Same mobs, but you've done this one" or "Same mobs, do them together"
  elseif s == "cant" or s == "skip" then what = ""
  elseif P.ready ~= index then what = "Looking for quests with the same mobs..."
  elseif index.class[id] then what = "Class quests aren't checked for the same mobs."
  elseif not ns.canPair(index, number, id) then what = "Quests you can repeat and holiday quests aren't checked for the same mobs."
  else what = "No other quest you can do wants the same mobs." end
  W.findHead:SetText(what)
  if all[1] and all[1][2] ~= "done" and not mine then W.findHead:SetTextColor(1, .6, .2) else W.findHead:SetTextColor(.7, .68, .62) end
  for i = 1, math.max(#all, #W.pairBoxes) do
    local p, b = all[i], W.pairBoxes[i]
    if p and not b then b = Z.S.box(i) W.pairBoxes[i] = b end
    b.id = p and p[1].id
    b:SetShown(p ~= nil)
    if p then
      local how = p[2]
      local says, at = Z.S.line(b.id, how)
      local st = how == "wait" and STYLE.next or STYLE[how]
      paint(b, st, how == "on" or how == "ready")
      setIcon(b.icon, how == "wait" and "next" or how)
      b.title:SetText(titleOf(b.id))
      b.title:SetTextColor(st[2][1], st[2][2], st[2][3])
      b.info:SetText(Z.S.about(b.id))
      b.what:SetText((P.what(p[1], mine or how == "done"):gsub("^%l", string.upper)))
      b.line:SetText(says)
      b.arrow:SetShown(at == true)
    end
  end
  W.findInside:SetSize(W.find:GetWidth(), math.max(W.find:GetHeight(), 66 + #all * (Z.S.BOX + 6) + 6))
  Z.S.move(Z.S.y)
end

function Z.S.draw()
  Z.S.read()
  if Z.S.want and Z.classes and index then   -- the class quests are known now
    local t = Z.S.want
    Z.S.want = nil
    Z.S.open(t[1], t[2])
    if Z.tab() ~= "search" then return draw() end
  end
  local id = lib and index and Z.S.pick
  tree, Z.chain = { cards = {}, lines = {}, left = 0, width = 0, rows = 0, hidden = 0 }, nil
  drawParty()
  Z.S.side()
  for _, s in ipairs({ W.title, W.about, W.now, W.goal, W.pair }) do s:SetText("") end
  for _, f in ipairs({ W.canvas, W.zoneCanvas, W.whole }) do f:SetShown(false) end
  W.find:SetShown(id ~= nil and id ~= false)
  if id then Z.S.show(id) end
  local none = ""
  if id then
  elseif refused then none = "Update Questie and Quest DM to search."
  elseif not lib then none = "The search needs Questie (or QuestieDB) on your own PC."
  elseif reading or not index then none = "Reading quest chains... " .. (percent or 0) .. "%"
  elseif not Z.S.ready then none = "Reading quest names..."
  elseif #Z.S.plain(Z.S.text) < 2 then none = "Type part of a quest's name on the left."
  else none = "No quest for your faction has \"" .. Z.S.text:gsub("|", "||") .. "\" in its name." end
  W.empty:SetText(none)
  W.empty:SetPoint("CENTER", W.canvas, "CENTER", 0, 20)
  foot()
end

function Z.S.watch(m, t)   -- for update(): what this page is drawn from
  local log = global("C_QuestLog")
  local function add(id)
    t[#t + 1] = log and log.IsOnQuest(id) and (log.IsComplete(id) and "r" or progress(id) or "o") or ns.state(m.key, id) or "?"
    P.watch(m, id, t)
  end
  for i = Z.S.first + 1, Z.S.first + Z.S.MOST do if Z.S.list[i] then add(Z.S.list[i]) end end
  if Z.S.pick then
    add(Z.S.pick)
    for _, x in ipairs(P.list[Z.S.pick] or EMPTY) do add(x.id) end
  end
end
end

---------------------------------------------------------------------------------------------------
-- drawing the page that's open
---------------------------------------------------------------------------------------------------
function draw()
  Z.turn()
  if not index then Z.visits = {} end
  -- with no quest data at all (no Questie, nothing from the others) there's nothing to show yet: the page says what's needed
  if refused then Z.want = nil elseif Z.want and index and (lib or options().learned and options().learned[1]) then Z.Q.box() end
  if Z.visits[1] then
    Z.Q.page()
    return Z.level3()
  end
  local tab = Z.tab()
  if tab == "search" then Z.S.draw() return Z.level3() end
  if tab ~= "mine" then
    Z.draw()
    return Z.level3()
  end
  local v, c = Z.view.mine, nil
  if v.deep == 3 then   -- stay on the quest, in whichever chain has it now
    for _, x in ipairs(book) do if Z.holds(x, v.quest) then c = x break end end
    if not c and not reading then v.deep = 2 end
  end
  if not c then for _, x in ipairs(book) do if picked and x.has[picked] then c = x break end end end
  c = c or book[1]
  if c then
    picked = c.now[1] or c.ids[1]
    tree = c.rest and shelf(c) or plan(c)
    tree.chain = c
  else tree = { cards = {}, lines = {}, left = 0, width = 0, rows = 0, hidden = 0 } end
  W.count:SetText(#book == 0 and "" or #chains == 1 and "1 quest chain" or #chains .. " quest chains")
  W.canvas:SetShown(v.deep == 2)
  W.whole:SetShown(v.deep == 2)
  drawBlocks()
  drawParty()
  head(c)
  drawTree()
  local none = ""
  if reading and not index then none = "Reading quest chains... " .. percent .. "%"
  elseif refused then none = "Update Questie and Quest DM to see quest chains."
  elseif Z.want and not lib then none = "Install Questie (or QuestieDB) to see quest chains."   -- the box asked for a quest
  elseif #book == 0 then none = "No quests yet. Pick one up and its chain shows here."
  elseif not index or not lib and #chains == 0 and #alone == 0 then none = #people > 1 and "To see quest chains, one person in the group needs Questie." or "Install Questie (or QuestieDB) to see quest chains." end
  W.empty:SetText(#chains == 0 and none or "")
  W.empty:SetPoint("CENTER", W.canvas, "CENTER", 0, #book > 0 and -120 or 20)
  foot()
  Z.level3()
end

---------------------------------------------------------------------------------------------------
-- keeping it up to date
---------------------------------------------------------------------------------------------------
-- shape = the group and its quest logs, answers = everyone's state for every quest in the journal: what it was drawn from last time
local answers

function update()
  if not (W and W:IsShown()) then return end
  local group, now, ids = ns.members(), {}, {}
  quests = ns.quests()
  for _, m in ipairs(group) do
    m.races = raceBits(m)
    now[#now + 1] = table.concat({ m.key, m.name, m.class or "", m.dm and "d" or "", m.known and "k" or "", m.addon and "a" or "", m.silent and "s" or "", m.races and #m.races .. "." .. m.races[1] or "" }, ",")
  end
  for id in pairs(quests) do ids[#ids + 1] = id end
  table.sort(ids)
  for _, id in ipairs(ids) do
    now[#now + 1] = id .. ns.title(id)
    for _, m in ipairs(group) do local s = ns.state(m.key, id) now[#now + 1] = (s == "on" or s == "ready") and "1" or "0" end
  end
  now = table.concat(now, ";")
  local new = now ~= shape
  if new then
    shape, people, columns, home = now, group, {}, {}
    for i = 1, math.min(#people, MAX_COLUMNS) do columns[i] = people[i] end
    chains, alone, unknown = chainsOf(quests)
    for _, c in ipairs(chains) do for id in pairs(c.has) do home[id] = c end end
    P.look()
    Z.look()
    local visit = index and Z.visits[#Z.visits]
    Z.vids = nil
    if visit then
      local has, reached = Z.reach(visit.id)
      Z.vids = reached
      for _, id in ipairs(reached) do home[id] = home[id] or { has = has } end
    end
    forgetStates(quests)
    askFor()
  end
  local t = {}
  local function add(id) for _, m in ipairs(people) do t[#t + 1] = ns.state(m.key, id) or "?" end end
  for _, id in ipairs(ids) do
    add(id)
    if ns.state(me().key, id) == "on" then t[#t + 1] = progress(id) or "" end   -- "3/8" on the card
  end
  for _, c in ipairs(chains) do for _, id in ipairs(c.ids) do add(id) end end
  for _, id in ipairs(sorted(asked)) do add(id) end
  for _, c in ipairs(chains) do for _, id in ipairs(c.ids) do if not lib then t[#t + 1] = ns.title(id) end end end   -- titles the game is still loading
  for _, id in ipairs(Z.ids or EMPTY) do add(id) end
  for _, id in ipairs(Z.vids or EMPTY) do add(id) end
  local mine = me()   -- a tag turns gray when I finish its partner, which may be in none of the lists above
  for _, list in ipairs({ ids, Z.ids or EMPTY, Z.vids or EMPTY }) do for _, id in ipairs(list) do P.watch(mine, id, t) end end
  for _, c in ipairs(chains) do for _, id in ipairs(c.ids) do P.watch(mine, id, t) end end
  if Z.tab() ~= "mine" then t[#t + 1] = Z.here() .. "/" .. Z.level() end
  if Z.tab() == "search" and mine then Z.S.watch(mine, t) end
  local log = Z.own and global("C_QuestLog")
  for _, id in ipairs(Z.own or EMPTY) do
    t[#t + 1] = log and log.IsOnQuest(id) and (log.IsComplete(id) and "r" or progress(id) or "o") or ns.state(me().key, id) or "?"
  end
  t = table.concat(t, ",")
  if not new and t == answers and not reading then return end
  if not new then forgetStates(quests) end
  answers = t
  sortBook()
  draw()
end

function ns.matrixShown() return W ~= nil and W:IsShown() and true or false end
function ns.journal() return W end

function ns.questieLib() if findLib() then return lib end end   -- for Detail.lua

function ns.questInfo(id)   -- what Detail.lua shows that comes from QuestieDB
  findLib()
  local q = { title = titleOf(id), from = npc("startedBy", id), to = npc("finishedBy", id),
    level = lib and number("questLevel", id) or level(id), need = number("requiredLevel", id), rep = {} }
  if not q.from then   -- a poster or the like
    local who = get("startedBy", id)
    local x = type(who) == "table" and type(who[2]) == "table" and who[2][1]
    local ok, name = pcall(function() return lib.Object.name(x) end)
    q.from = ok and type(name) == "string" and name ~= "" and name or nil
  end
  local t, out = get("objectivesText", id), {}
  for _, x in ipairs(type(t) == "table" and t or { t }) do if type(x) == "string" and x ~= "" then out[#out + 1] = x end end
  local who = global("UnitName")
  if #out > 0 then q.objective = table.concat(out, " "):gsub("<[Nn]ame>", function() return who and who("player") or "" end) end
  local ok, xp = pcall(function() return lib.Support.Get("QuestXP").db[id][2] end)
  if ok and type(xp) == "number" and xp > 0 then q.xp = xp end
  local rep = get("reputationReward", id)
  for _, x in ipairs(type(rep) == "table" and rep or EMPTY) do
    if type(x) == "table" and type(x[1]) == "number" and type(x[2]) == "number" then q.rep[#q.rep + 1] = x end
  end
  return q
end

function ns.matrixRefresh(all)   -- all: an option changed, so everything is worked out again
  if all then shape = nil if W then size() end end
  if W and W:IsShown() then ns.soon("matrix", .2, update) end   -- many changes at once: one time is enough
end

function ns.skillsChanged()   -- learned a profession, or dropped one
  if not learned then return end
  local had = learned
  readSkills()
  for id in pairs(PROFESSIONS) do if had[id] ~= learned[id] then return ns.matrixRefresh(true) end end
end

function ns.toggleMatrix(tab)   -- tab: open it on that page
  if not W then build() end
  Z.want = nil
  if tab and (options().tab or "mine") ~= tab then
    options().tab, W.moved, Z.visits = tab, nil, {}
    if W:IsShown() then return ns.matrixRefresh(true) end
  end
  if W:IsShown() then
    W:Hide()
    untip()
    asked, Z.visits, Z.vids = {}, {}, nil
    return ns.ask(asked)
  end
  shape, W.moved, Z.visits = nil, nil, {}
  Z.open()
  W:Show()
  W:Raise()
  if findLib() then
    if not (index and index.owners == owners()) then read() end
  elseif not index then learn() end
  update()
end

function ns.findQuest(what)   -- /qdm search: the last page, with these words filled in. Without words it opens or closes it
  if what == "" or not (W and W:IsShown() and Z.tab() == "search") then ns.toggleMatrix("search") end
  if not W:IsShown() then return end
  draw()
  if what == "" then return C_Timer.After(0, Z.S.focus) end   -- not before the chat is done with the keyboard
  W.search:SetText(what)
  Z.S.type(what)
end

function ns.preview(id)   -- Alt + click on the box: see what a quest is, before asking for it. Opens the journal, never closes it
  if not (W and W:IsShown()) then ns.toggleMatrix() else W:Raise() end
  Z.want = id   -- still being read? Then draw() goes there when it's done
  draw()
end
