-- The quest matrix: one column per player in the group, one row per quest, grouped by quest chain in the order you do them.
-- Which quest comes before which is read from QuestieDB (it comes with Questie) while the game runs. Only one person in the group
-- needs that: their copy sends the links the others are missing. None of its data is in this file.
-- Only shows things: a click does what a left-click on the box does. Class quests never show.
local ns = select(2, ...)   -- filled by QuestDM.lua

local HEAD, NAMES, ROW, LINE, STEP, TITLE, MAX_ROWS, MAX_COLUMNS = 20, 17, 17, 13, 34, 226, 16, 8
local NEXT = 3            -- short view: at most this many next steps after a quest. Some quests open up dozens
local MOST_ASKED = 150    -- quests to ask the others about: goes over a slow channel
local SLICE = 3           -- milliseconds of reading at a time, so the game doesn't hitch
local MOST_SENT = 2500    -- characters of chain links in one answer
local MOST_LEARNED, MOST_AT_ONCE = 1500, 400   -- quests kept from what others sent; and taken from one answer

local W                               -- the window
local list, scroll, over = {}, 0, nil -- what's in it: chain headers and quests; the row under the mouse
local people, columns = {}, {}        -- everyone in the group; the ones with a column
local home = {}                       -- [questID] = the chain it's shown in
local update, shape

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

local function newIndex() return { before = {}, after = {}, gone = {}, only = {}, races = {}, level = {}, zone = {}, class = {}, count = {}, none = {} } end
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
-- One record per quest: "id.level.count.zone.races", then what comes before it, a sign and the ID each (IDs and numbers in base 36).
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
local function always() return true end

local function record(id, has)
  if index.class[id] or ns.classOnly(id) then return b36(id) .. "!" end
  if not index.level[id] then return b36(id) end   -- Questie doesn't have it
  local count, rooted, r = 0, true, {}
  for _ in pairs(index.after[id] or EMPTY) do count = count + 1 end
  for _, x in ipairs(sorted(index.before[id])) do
    local why, gone = index.before[id][x], index.gone[x] and index.gone[x][id] or false
    r[#r + 1] = ((why == "soft") == gone and "" or "!") .. SIGN[why] .. b36(x)
    if not index.races[x] then rooted = false end
  end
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
  local head = { b36(id), b36(level(id)), b36(count), zone > 0 and b36(zone) or "", index.races[id] and b36(index.races[id]) or "" }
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
      walk(id, index.before, always, found)
      walk(id, index.after, always, found)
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
    if #x > (#n == 4 and 7 or 5) or #n >= 5 then return nil end   -- the fifth is a race mask
    n[#n + 1] = x ~= "" and tonumber(x, 36) or 0
  end
  local q = { id = n[1], level = n[2] or 0, count = n[3] or 0, zone = n[4] or 0, races = n[5] or 0, links = {}, none = #n == 1 }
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
  if forClass(id) then return false end
  for _, m in ipairs(people) do if can(m, id) then return true end end
  return #people == 0
end

---------------------------------------------------------------------------------------------------
-- which chains, and the order in them
---------------------------------------------------------------------------------------------------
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
      -- A quest's step = the longest way to it. Goes through quests that aren't shown too, so nothing ever stands before what it needs.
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

local function taken(m, id) return taking(ns.state(m.key, id)) end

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
    local s = ns.state(m.key, id)
    if taking(s) then t[id] = s
    elseif not can(m, id) then t[id] = "cant"
    elseif s == "no" then t[id] = covered(m, id) and "skip" or "no"
    else t[id] = sure[m.key][id] and "done" or false end
  end
  return t[id] or nil
end

-- What the window says: a quest nobody has got to yet isn't something anyone is missing.
local function said(m, id)
  local s = state(m, id) or "unknown"
  if s ~= "no" then return s end
  for _, x in ipairs(people) do if taken(x, id) then return s end end
  return "later"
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
-- what goes in the window
---------------------------------------------------------------------------------------------------
local quests = {}
local function titleOf(id)
  local t = not quests[id] and get("name", id)
  return type(t) == "string" and t ~= "" and t or ns.title(id)
end

-- Some quests exist once per town, and you can only do one of them ("Camping 101: Cooking"). As long as nobody took one, one line will do.
local function foldTwins(c)   -- c.list = the quests that get a line, c.twins[id] = how many versions that line stands for
  c.list, c.twins, c.folded = {}, {}, {}
  local first = {}
  local function used(id) for _, m in ipairs(people) do if taken(m, id) then return true end end return false end
  for round = 1, 2 do   -- the ones somebody took come first
    for _, id in ipairs(c.ids) do
      if index.only[id] and used(id) == (round == 1) then
        local t = c.step[id] .. titleOf(id)
        local x = first[t]
        if round == 2 and x and index.only[id][x] then c.folded[id], c.twins[x] = true, (c.twins[x] or 1) + 1
        else first[t] = x or id end
      end
    end
  end
  for _, id in ipairs(c.ids) do if not c.folded[id] then c.list[#c.list + 1] = id end end
end

local function nextSteps(c, id)   -- right after this quest. Not what also comes after another one of these
  local t, out = {}, {}
  for x, why in pairs(index.after[id] or EMPTY) do if c.has[x] and why ~= "order" then t[#t + 1] = x end end
  for _, x in ipairs(t) do
    local later = false
    if #t <= 60 then walk(x, index.before, function(y) return c.has[y] end, function(y) if y ~= x and index.after[id][y] and index.after[id][y] ~= "order" then later = true end end) end
    if not later and not c.folded[x] then out[#out + 1] = x end
  end
  table.sort(out, function(a, b) if c.step[a] ~= c.step[b] then return c.step[a] < c.step[b] end return earlier(a, b) end)
  return out
end

local function settled(id)   -- nobody we know of still has to do it. Second answer: some have and some haven't
  local yes, no, open = false, false, false
  for _, m in ipairs(columns) do
    if m.known then
      local s = state(m, id)
      if s == "done" then yes = true elseif s == "no" then no = true elseif not s then open = true end
    end
  end
  return not no and not open, yes and no
end

local function pick(c)   -- the short view: which steps
  local show = {}
  for id in pairs(c.active) do
    show[id] = true
    local n = 0
    for _, x in ipairs(nextSteps(c, id)) do
      if n < NEXT and not settled(x) then n = n + 1 show[x] = true end
    end
  end
  for _, id in ipairs(c.list) do   -- between two quests people are on
    if c.up[id] and c.down[id] and select(2, settled(id)) then show[id] = true end
  end
  for _, m in ipairs(columns) do   -- someone who isn't on any of it: the first one they still have to do
    if m.known then
      local first
      for _, id in ipairs(c.list) do
        local s = state(m, id)
        if s == "on" or s == "ready" then first = nil break end
        if s == "no" and not first and (c.up[id] or c.active[id]) then first = id end
      end
      if first then show[first] = true end
    end
  end
  return show
end

local function zoneOf(id)
  local zone = lib and number("zoneOrSort", id) or index and index.zone[id] or 0
  if zone <= 0 then return nil end
  local ok, name = pcall(function() return C_Map.GetAreaInfo(zone) end)
  return ok and type(name) == "string" and name ~= "" and name or nil
end

local chains, alone, unknown = {}, {}, {}

local function fill()
  list = {}
  for _, c in ipairs(chains) do
    foldTwins(c)
    local show = not options().whole and pick(c)
    local done, before, later = 0, 0, 0
    if show then
      for _, id in ipairs(c.list) do
        if not show[id] then
          if not c.up[id] then later = later + 1
          elseif settled(id) then done = done + 1
          else before = before + 1 end
        end
      end
    end
    local left = {}
    if done > 0 then left[#left + 1] = "+" .. done .. " done" end
    if before > 0 then left[#left + 1] = "+" .. before .. " earlier" end
    if later > 0 then left[#left + 1] = "+" .. later .. " later" end
    if c.more then left[#left + 1] = "+more" end
    list[#list + 1] = { head = titleOf(c.ids[1]), zone = zoneOf(c.ids[1]), left = table.concat(left, ", "), chain = c }
    for _, id in ipairs(c.list) do
      if not show or show[id] then list[#list + 1] = { id = id, chain = c, step = c.step[id] .. "/" .. c.total[id] .. (c.more and "+" or "") } end
    end
  end
  local function rest(ids, head, about)
    if #ids > 0 and head then list[#list + 1] = { head = head, about = about, left = "" } end
    for _, id in ipairs(ids) do list[#list + 1] = { id = id, step = "" } end
  end
  rest(alone, index and "Single quests", "Quests that aren't part of a chain, as far as Questie knows.")
  rest(unknown, (#chains > 0 or #alone > 0) and "Chain not known", lib and "Questie doesn't have these quests." or "Nobody has sent the chains of these quests yet. That takes someone with Questie in the group.")
end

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
-- the window
---------------------------------------------------------------------------------------------------
-- Every state has its own shape, not only its own colour.
local GRAY = { .6, .6, .6 }
local LOOKS = {
  { "done", "done", "Interface\\RaidFrame\\ReadyCheck-Ready", 13 },
  { "on", "on it", { 1, .82, 0 }, 8, 8 },
  { "ready", "turn in", "Interface\\GossipFrame\\ActiveQuestIcon", 14 },
  { "no", "missing", "Interface\\RaidFrame\\ReadyCheck-NotReady", 13 },
  { "later", "nobody yet", GRAY, 4, 4 },
  { "skip", "not needed", "skip" },
  { "cant", "can't do it", GRAY, 9, 2 },
  { "unknown", "not known", "..." },
}
for _, l in ipairs(LOOKS) do LOOKS[l[1]] = l end

local function text(parent, font, justify)
  local s = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
  s:SetJustifyH(justify or "LEFT")
  s:SetWordWrap(false)
  return s
end
local function newCell(parent) return { icon = parent:CreateTexture(nil, "ARTWORK"), word = text(parent, nil, "CENTER") } end
local function paint(cell, l)   -- a cell = a texture and a text in the same place
  local shape = l and l[3]
  local word = shape and not l[4] and shape or ""
  cell.word:SetText(word)
  cell.word:SetTextColor(GRAY[1], GRAY[2], GRAY[3])
  cell.icon:SetShown(shape ~= nil and word == "")
  if shape and word == "" then
    if type(shape) == "table" then cell.icon:SetColorTexture(shape[1], shape[2], shape[3], 1) else cell.icon:SetTexture(shape) end
    cell.icon:SetSize(l[4], l[5] or l[4])
  end
end
local function wide(s) return #s * 5.3 end   -- about how wide small text is

local function names(who, most)
  local t = {}
  for i = 1, math.min(#who, most) do t[i] = who[i] end
  return table.concat(t, ", ") .. (#who > most and " and " .. #who - most .. " more" or "")
end

local WHO = { { "on", "On it: ", 1, .82, 0 }, { "ready", "Ready to turn in: ", 1, .82, 0 }, { "no", "Missing: ", 1, .4, .4 }, { "later", "Nobody has it yet. Still to do for: ", .7, .7, .7 }, { "done", "Done: ", .4, .87, .4 },
  { "skip", "Not needed (went another way): ", .7, .7, .7 }, { "cant", "Can't do it (race): ", .7, .7, .7 }, { "unknown", "Not known: ", .7, .7, .7 } }
local function questTip(e)
  local id, c = e.id, e.chain
  GameTooltip:SetText(titleOf(id), 1, .82, 0)
  local info, need, zone = {}, number("requiredLevel", id), zoneOf(id)
  if level(id) > 0 then info[1] = "Level " .. level(id) .. (need > 0 and " (from " .. need .. ")" or "") end
  if zone then info[#info + 1] = zone end
  if c then info[#info + 1] = "step " .. c.step[id] .. " of " .. c.total[id] .. (c.more and " or more" or "") end
  if #info > 0 then GameTooltip:AddLine(table.concat(info, ", "), .7, .7, .7) end
  if index then
    local function titles(links, kinds)
      local t = {}
      for _, x in ipairs(sorted(links, earlier)) do if (links[x] == true or kinds[links[x]]) and fits(x) then t[#t + 1] = titleOf(x) end end
      return t
    end
    local b = index.before[id]
    local function line(what, t) if #t > 0 then GameTooltip:AddLine(what .. names(t, 5), 1, 1, 1, true) end end
    line("Needs first: ", titles(b, { all = 1 }))
    local any = titles(b, { any = 1 })
    line(#any > 1 and "Needs one of: " or "Needs first: ", any)
    line("Only while you're on: ", titles(b, { with = 1 }))
    line("There once you take: ", titles(b, { start = 1 }))
    line("Leads here, can be skipped: ", titles(b, { soft = 1 }))
    line("Then: ", titles(index.after[id], { all = 1, any = 1, with = 1, start = 1, soft = 1 }))
    local twins = c and c.twins[id]
    if twins then line("", { "There are " .. twins .. " versions of this quest, one per town. You can only do one of them." })
    else line("Not together with: ", titles(index.only[id])) end
  end
  local who = {}
  for _, m in ipairs(people) do
    local s = said(m, id)
    who[s] = who[s] or {}
    table.insert(who[s], m.me and "you" or m.name)
  end
  for _, l in ipairs(WHO) do if who[l[1]] then GameTooltip:AddLine(l[2] .. names(who[l[1]], 10), l[3], l[4], l[5], true) end end
  local click = ns.clickText(id)
  if click then GameTooltip:AddLine(click, .6, .8, 1) end
end

local function tip(r)
  local e = r.e
  over = r
  if not e then return GameTooltip:Hide() end
  GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
  if e.id then questTip(e)
  else
    GameTooltip:SetText(e.head, 1, .82, 0)
    if e.zone then GameTooltip:AddLine(e.zone, .7, .7, .7) end
    GameTooltip:AddLine(e.about or #e.chain.list .. " quests: the ones your group is on and what comes before and after them. 3/7 = step 3, and that way is 7 long.", 1, 1, 1, true)
    if e.left ~= "" then
      GameTooltip:AddLine("Not shown: " .. e.left .. ".", 1, 1, 1, true)
      GameTooltip:AddLine("Done = nobody here still has to do them. Earlier = someone does, or that isn't known yet.", .7, .7, .7, true)
      if e.chain.more then GameTooltip:AddLine("+more = this chain was too long to send. Someone with Questie sees all of it.", .7, .7, .7, true) end
      if not options().whole then GameTooltip:AddLine("Click \"Whole chains\" at the top to see every step.", .6, .8, 1) end
    end
  end
  GameTooltip:Show()
end
local function untip() over = nil GameTooltip:Hide() end

local draw
local function newRow(i)
  local r = CreateFrame("Button", nil, W)
  r:SetHeight(ROW)
  r:SetPoint("TOPLEFT", W, "TOPLEFT", 0, -HEAD - NAMES - (i - 1) * ROW)
  r:SetPoint("TOPRIGHT", W, "TOPRIGHT", 0, -HEAD - NAMES - (i - 1) * ROW)
  r:RegisterForClicks("LeftButtonUp")
  r.bg = r:CreateTexture(nil, "BORDER")
  r.bg:SetAllPoints(r)
  local hl = r:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints(r)
  hl:SetColorTexture(1, 1, 1, .08)
  r.step = text(r, "GameFontDisableSmall", "RIGHT")
  r.step:SetPoint("RIGHT", r, "LEFT", STEP, 0)
  r.title = text(r)
  r.title:SetPoint("LEFT", r, "LEFT", STEP + 6, 0)
  r.title:SetWidth(TITLE - 10)
  r.left = text(r, "GameFontDisableSmall", "RIGHT")
  r.left:SetPoint("RIGHT", r, "RIGHT", -7, 0)
  r.head = text(r, "GameFontNormalSmall")
  r.head:SetPoint("LEFT", r, "LEFT", 7, 0)
  r.head:SetPoint("RIGHT", r.left, "LEFT", -8, 0)
  r.cells = {}
  r:SetScript("OnEnter", tip)
  r:SetScript("OnLeave", untip)
  r:SetScript("OnClick", function(self)
    if not (self.e and self.e.id) then return end
    local what = ns.click(self.e.id)
    if type(what) == "string" and what ~= "" then
      W.said = what
      draw()
      C_Timer.After(6, function() if W.said == what then W.said = nil draw() end end)
    end
  end)
  return r
end

local function place()
  local pos = options().pos
  W:ClearAllPoints()
  if type(pos) == "table" and pos[1] and pos[2] then W:SetPoint("TOPLEFT", UIParent, "TOPLEFT", pos[1], pos[2])
  else W:SetPoint("CENTER", UIParent, "CENTER", 0, 60) end
end

local function topButton(x, w, label, fn)
  local b = CreateFrame("Button", nil, W)
  b:SetSize(w, HEAD)
  b:SetPoint("TOPRIGHT", W, "TOPRIGHT", x, 0)
  b.text = text(b, "GameFontHighlightSmall", "CENTER")
  b.text:SetPoint("CENTER", b, "CENTER", 0, 0)
  b.text:SetText(label)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints(b)
  hl:SetColorTexture(1, 1, 1, .1)
  b:SetScript("OnClick", fn)
  return b
end

local function build()
  W = CreateFrame("Frame", "QuestDMMatrix", UIParent)
  W:Hide()
  local escape = global("UISpecialFrames")   -- windows the Esc key closes
  if type(escape) == "table" then table.insert(escape, "QuestDMMatrix") end
  W:SetFrameStrata("HIGH")   -- like the game's options window, which can open it. A click brings either to the front
  W:SetToplevel(true)
  W:SetClampedToScreen(true)
  W:SetMovable(true)
  W:EnableMouse(true)
  W:EnableMouseWheel(true)
  W:SetScript("OnMouseWheel", function(_, delta) scroll = scroll - delta * 2 draw() end)
  local bg = W:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(W)
  bg:SetColorTexture(.05, .05, .06, .92)
  W.bar = CreateFrame("Button", nil, W)
  W.bar:SetPoint("TOPLEFT", W, "TOPLEFT", 0, 0)
  W.bar:SetPoint("TOPRIGHT", W, "TOPRIGHT", -126, 0)
  W.bar:SetHeight(HEAD)
  W.bar:RegisterForDrag("LeftButton")
  W.bar:SetScript("OnDragStart", function() W:StartMoving() end)
  W.bar:SetScript("OnDragStop", function()
    W:StopMovingOrSizing()
    W:SetUserPlaced(false)
    options().pos = { W:GetLeft() - UIParent:GetLeft(), W:GetTop() - UIParent:GetTop() }
    place()
  end)
  W.label = text(W.bar, "GameFontNormalSmall")
  W.label:SetPoint("LEFT", W.bar, "LEFT", 7, 0)
  W.label:SetText("Party quest matrix")
  W.close = topButton(0, 18, "x", function() ns.toggleMatrix() end)
  W.whole = topButton(-20, 104, "", function(b)
    options().whole = not options().whole
    scroll, shape = 0, nil
    update()
    if ns.pageChanged then ns.pageChanged("whole") end   -- the same switch in the game's options
    b.tip(b)
  end)
  W.whole.bg = W.whole:CreateTexture(nil, "BORDER")
  W.whole.bg:SetPoint("TOPLEFT", W.whole, "TOPLEFT", 0, -2)
  W.whole.bg:SetPoint("BOTTOMRIGHT", W.whole, "BOTTOMRIGHT", 0, 2)
  W.whole.tip = function(b)
    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
    GameTooltip:SetText("Whole chains", 1, .82, 0)
    GameTooltip:AddLine("On: every step before and after the quests your group is on.", 1, 1, 1, true)
    GameTooltip:AddLine("Off: the quests someone is on, the next steps, and where someone who's behind has to start. The rest is counted on the chain's line.", 1, 1, 1, true)
    GameTooltip:Show()
  end
  W.whole:SetScript("OnEnter", W.whole.tip)
  W.whole:SetScript("OnLeave", function() GameTooltip:Hide() end)
  W.names, W.rows, W.notes, W.legend = {}, {}, {}, {}
  W.more = text(W, "GameFontDisableSmall")
  for i = 1, MAX_ROWS do W.rows[i] = newRow(i) end
  W.thumb = W:CreateTexture(nil, "OVERLAY")
  W.thumb:SetColorTexture(1, .82, 0, .5)
  for i = 1, 3 do W.notes[i] = text(W, i == 3 and "GameFontHighlightSmall" or "GameFontDisableSmall") end
  for i, l in ipairs(LOOKS) do
    local c = newCell(W)
    paint(c, l)
    c.label = text(W, "GameFontDisableSmall")
    c.label:SetText(l[2])
    W.legend[i] = c
  end
  place()
end

local function classColor(m)
  if not m.known then return .55, .55, .55 end
  local all = global("RAID_CLASS_COLORS")
  local c = all and m.class and all[m.class]
  if c then return c.r, c.g, c.b end
  return 1, 1, 1
end

local function column(i)
  local h = CreateFrame("Button", nil, W)
  h:SetHeight(NAMES)
  h.text = text(h, nil, "CENTER")
  h.text:SetPoint("LEFT", h, "LEFT", 2, 0)
  h.text:SetPoint("RIGHT", h, "RIGHT", -2, 0)
  h:SetScript("OnEnter", function(b)
    local m = columns[i]
    if not m then return end
    GameTooltip:SetOwner(b, "ANCHOR_TOP")
    GameTooltip:SetText(m.full or m.name, 1, .82, 0)
    if m.dm then GameTooltip:AddLine("The dungeon master", 1, 1, 1) end
    if not m.addon then GameTooltip:AddLine("Doesn't run Quest DM, so their quests aren't known.", .7, .7, .7, true)
    elseif not m.known then GameTooltip:AddLine("No quest list from them yet.", .7, .7, .7, true)
    elseif m.silent then GameTooltip:AddLine("Which quests they finished isn't known: that needs Quest DM 1.6 on their side.", .7, .7, .7, true) end
    GameTooltip:Show()
  end)
  h:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return h
end

function draw()
  local n, cw = #columns, 46
  for _, m in ipairs(columns) do cw = math.max(cw, math.min(76, math.ceil(wide(m.name)) + 8)) end
  local x0 = STEP + TITLE
  local hidden = #people - n
  local width = x0 + n * cw + (hidden > 0 and 26 or 8)
  for i = 1, math.max(n, #W.names) do
    local m, h = columns[i], W.names[i] or column(i)
    W.names[i] = h
    h:SetShown(m ~= nil)
    if m then
      h:SetWidth(cw)
      h:SetPoint("TOPLEFT", W, "TOPLEFT", x0 + (i - 1) * cw, -HEAD)
      h.text:SetText(m.name)
      h.text:SetTextColor(classColor(m))
    end
  end
  W.more:SetPoint("TOPLEFT", W, "TOPLEFT", x0 + n * cw + 3, -HEAD - 3)
  W.more:SetText(hidden > 0 and "+" .. hidden or "")
  scroll = math.max(0, math.min(scroll, #list - MAX_ROWS))
  local used = math.min(#list, MAX_ROWS)
  for i, r in ipairs(W.rows) do
    local e = i <= used and list[i + scroll] or nil
    r.e = e
    r:SetShown(e ~= nil)
    if e then
      r.bg:SetColorTexture(.22, .22, .25, e.head and .8 or i % 2 == 0 and .22 or .08)
      r.step:SetText(e.step or "")
      local twins = e.chain and e.chain.twins[e.id]
      r.title:SetText(e.id and titleOf(e.id) .. (twins and " (" .. twins .. " versions)" or "") or "")
      r.left:SetText(e.left or "")
      local h = e.head or ""
      if e.zone and wide(h .. e.zone .. e.left) + 40 < width then h = h .. " |cff999999(" .. e.zone .. ")|r" end
      r.head:SetText(h)
      for j = 1, math.max(n, #r.cells) do
        local c = r.cells[j] or newCell(r)
        r.cells[j] = c
        c.icon:SetPoint("CENTER", r, "LEFT", x0 + (j - .5) * cw, 0)
        c.word:SetPoint("CENTER", r, "LEFT", x0 + (j - .5) * cw, 0)
        paint(c, e.id and columns[j] and LOOKS[said(columns[j], e.id)] or nil)
      end
    end
  end
  W.thumb:SetShown(#list > MAX_ROWS)
  if #list > MAX_ROWS then
    local all = MAX_ROWS * ROW
    W.thumb:SetSize(3, all * MAX_ROWS / #list)
    W.thumb:SetPoint("TOPRIGHT", W, "TOPRIGHT", 0, -HEAD - NAMES - all * scroll / #list)
  end
  local y, notes = HEAD + NAMES + used * ROW + 4, {}
  if #people <= 1 then notes[1] = "You're not in a group."
  elseif #list == 0 then notes[1] = "Nobody has a quest we know of." end
  if reading and not index then notes[#notes + 1] = "Reading quest chains... " .. percent .. "%"
  elseif refused then notes[#notes + 1] = "Update Questie and Quest DM to see quest chains."
  elseif not lib and #chains == 0 and #alone == 0 then
    notes[#notes + 1] = #people > 1 and "To see quest chains, one person in the group needs Questie." or "Install Questie (or QuestieDB) to see quest chains."
  end
  if #people > 5 and #notes < 2 then notes[#notes + 1] = "More than 5 people: finished quests aren't asked for." end   -- too many messages
  if #list > MAX_ROWS and #notes < 2 then notes[#notes + 1] = "Scroll for more: " .. scroll + 1 .. "-" .. scroll + used .. " of " .. #list end
  for i, s in ipairs(W.notes) do
    local t = i < 3 and notes[i] or i == 3 and W.said or nil
    s:SetText(t or "")
    if t then
      s:SetPoint("TOPLEFT", W, "TOPLEFT", 7, -y)
      s:SetWidth(width - 14)
      y = y + LINE
    end
  end
  local x = 7
  for i, l in ipairs(LOOKS) do   -- the legend, on as many lines as it needs
    local c = W.legend[i]
    local icon = l[4] and 14 or math.ceil(wide(l[3]))
    local w = icon + 3 + math.ceil(wide(l[2]))
    if x + w > width - 4 then x = 7 y = y + LINE end
    c.icon:SetPoint("CENTER", W, "TOPLEFT", x + icon / 2, -y - LINE / 2)
    c.word:SetPoint("CENTER", W, "TOPLEFT", x + icon / 2, -y - LINE / 2)
    c.label:SetPoint("LEFT", W, "TOPLEFT", x + icon + 3, -y - LINE / 2)
    x = x + w + 9
  end
  W:SetSize(width, y + LINE + 4)
  local on = options().whole
  W.whole.text:SetText("Whole chains: " .. (on and "on" or "off"))
  if on then W.whole.bg:SetColorTexture(.6, .46, 0, 1) else W.whole.bg:SetColorTexture(.22, .22, .25, .9) end
  if over then tip(over) end
end

---------------------------------------------------------------------------------------------------
-- keeping it up to date
---------------------------------------------------------------------------------------------------
-- shape = the group and its quest logs, answers = everyone's state for every quest in the window: what it was drawn from last time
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
    forgetStates(quests)
    askFor()
  end
  local t = {}
  local function add(id) for _, m in ipairs(people) do t[#t + 1] = ns.state(m.key, id) or "?" end end
  for _, id in ipairs(ids) do add(id) end
  for _, c in ipairs(chains) do for _, id in ipairs(c.ids) do add(id) end end
  for _, id in ipairs(sorted(asked)) do add(id) end
  for _, c in ipairs(chains) do for _, id in ipairs(c.ids) do if not lib then t[#t + 1] = ns.title(id) end end end   -- titles the game is still loading
  t = table.concat(t, ",")
  if not new and t == answers and not reading then return end
  if not new then forgetStates(quests) end
  answers = t
  fill()
  draw()
end

function ns.matrixShown() return W ~= nil and W:IsShown() and true or false end

function ns.matrixRefresh(all)   -- all: an option changed, so everything is worked out again
  if all then scroll, shape = 0, nil end
  if W and W:IsShown() then ns.soon("matrix", .2, update) end   -- many changes at once: one time is enough
end

function ns.toggleMatrix()
  if not W then build() end
  if W:IsShown() then
    W:Hide()
    untip()
    asked = {}
    return ns.ask(asked)
  end
  scroll, shape = 0, nil
  W:Show()
  W:Raise()
  if findLib() then
    if not (index and index.owners == owners()) then read() end
  elseif not index then learn() end
  update()
end
