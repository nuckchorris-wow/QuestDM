-- Quests that go together because they want the same mobs: "kill 20 of them" and "bring me what only they carry". The journal shows it
-- as a note. Only works it out, Matrix.lua shows it. Read from QuestieDB while the game runs, none of its data is in this file.
--
-- The rule. A quest wants mobs in one of two ways:
--   kill: it counts them. Talking to someone or using something on them isn't a kill.
--   loot: it needs an item that only those mobs carry, made for quests. Not when it's sold, picked up, found in a chest or used by
--         professions (boar ribs), not when more than MOST_KINDS kinds of mobs have it, and not when they're spread over several zones.
-- Two quests go together when the mobs they share are worth going to for both:
--   a crowd of them (CROWD or more, bosses, rares and dungeons don't count), or at least half of what each of the two could use:
--   the same boss for both. One named mob that also happens to drop a bandana isn't enough. This goes by what each quest wants one at
--   a time, and by places where a mob stands. Mobs nobody has seen anywhere don't count at all.
-- And only when both can be in the log at the same time: none is needed for the other, they don't rule each other out, the levels
-- are close, neither can be repeated or belongs to a holiday, and it isn't the same quest in two versions. Quests for professions are in
-- here: Matrix.lua leaves out what I can't do.
local ns = select(2, ...)   -- filled by QuestDM.lua

local MOST_KINDS = 16      -- kinds of mobs that carry an item, by name
local ONE_ZONE = .8        -- this much of them in the same zone
local CROWD = 8            -- places where the shared mobs stand
local CLOSE = 7            -- levels between the two quests
local QUEST, OTHER = 12, 15   -- what the game files quest items under. Some are under "other"
local AGAIN = { 4096, 32768, 65536 }   -- daily, weekly, monthly
local SLICE = 3            -- milliseconds of work at a time, so the game doesn't hitch

local EMPTY = {}
local function global(name) return rawget(_G, name) end   -- for things that may not exist
local function call(f, ...)   -- nil instead of an error
  if type(f) ~= "function" then return nil end
  local ok, v = pcall(f, ...)
  if ok then return v end
end
local function list(v) return type(v) == "table" and v or EMPTY end
local function some(v) return type(v) == "table" and next(v) ~= nil end
local function sorted(set, by)
  local t = {}
  for x in pairs(set) do t[#t + 1] = x end
  table.sort(t, by)
  return t
end

local function once(index, number, id)   -- a quest you do one time, for any class, not for a holiday: only those are compared
  if index.class[id] or number("specialFlags", id) % 2 == 1 then return false end
  local flags = number("questFlags", id)
  for _, b in ipairs(AGAIN) do if math.floor(flags / b) % 2 == 1 then return false end end
  return number("zoneOrSort", id) >= 0 or index.skill[id] ~= nil
end
ns.canPair = once

local function find(env, pause)
  local index, lib, number = env.index, env.lib, env.number
  local function read(kind, field, id)
    local t = type(lib) == "table" and lib[kind]
    return type(t) == "table" and call(t[field], id) or nil
  end
  local side = global("UnitFactionGroup")
  side = side and call(side, "player") == "Horde" and "H" or "A"

  local mobs = {}   -- { name, all = places it stands, crowd = the ones that count for a crowd, zones }. false = not in the game
  local function mob(id)
    if mobs[id] == nil then
      local name, spawns = read("Npc", "name", id), read("Npc", "spawns", id)
      local rank = read("Npc", "rank", id)
      local m = { name = name, all = 0, crowd = 0, zones = {} }
      for area, points in pairs(list(spawns)) do
        local n = math.max(1, #list(points))
        local zone, dungeon = ns.zoneOf(lib, area)
        m.all = m.all + n
        if zone then m.zones[zone] = (m.zones[zone] or 0) + n end
        if not dungeon and rank ~= 2 and rank ~= 3 and rank ~= 4 then m.crowd = m.crowd + n end   -- a rare elite, a boss, a rare
      end
      mobs[id] = type(name) == "string" and name ~= "" and m.all > 0 and m or false
    end
    return mobs[id]
  end

  local carried = {}
  local function carriers(item)   -- the mobs that carry an item, or false when that says nothing
    if carried[item] == nil then
      carried[item] = false
      local class, from = read("Item", "class", item), read("Item", "npcDrops", item)
      if (class == QUEST or class == OTHER) and some(from) and not some(read("Item", "vendors", item))
        and not some(read("Item", "objectDrops", item)) and not some(read("Item", "itemDrops", item)) then
        local set, kinds, n, zones, all, most = {}, {}, 0, {}, 0, 0
        for _, id in pairs(from) do
          local m = type(id) == "number" and mob(id)
          if m then
            set[id] = true
            if not kinds[m.name] then kinds[m.name] = true n = n + 1 end
            for z, k in pairs(m.zones) do zones[z], all = (zones[z] or 0) + k, all + k end
          end
        end
        for _, k in pairs(zones) do most = math.max(most, k) end
        if n > 0 and n <= MOST_KINDS and most >= all * ONE_ZONE then carried[item] = set end
      end
    end
    return carried[item]
  end

  local function kill(icon, who)   -- the picture Questie shows says what kind it is: none or 1 = kill
    if icon ~= nil and icon ~= 0 and icon ~= 1 then return false end
    local friend = read("Npc", "friendlyToFaction", who)
    return friend ~= side   -- "AH" = neutral, those can be killed
  end
  local function wants(id)   -- { { kill = true or loot = name, mobs } }
    local out, o = {}, list(env.get("objectives", id))
    for _, x in pairs(list(o[1])) do
      if type(x) == "table" and type(x[1]) == "number" and kill(x[3], x[1]) and mob(x[1]) then out[#out + 1] = { kill = true, mobs = { [x[1]] = true } } end
    end
    for _, x in pairs(list(o[5])) do
      if type(x) == "table" and type(x[1]) == "table" then
        local set = {}
        for _, who in pairs(x[1]) do if type(who) == "number" and kill(x[4], who) and mob(who) then set[who] = true end end
        if next(set) then out[#out + 1] = { kill = true, mobs = set } end
      end
    end
    for _, x in pairs(list(o[3])) do
      local set = type(x) == "table" and type(x[1]) == "number" and carriers(x[1])
      if set then out[#out + 1] = { loot = read("Item", "name", x[1]) or "something", mobs = set } end
    end
    return out
  end
  local want, by = {}, {}   -- [quest] = wants(), [mob] = the quests that want it
  for _, id in ipairs(sorted(index.level)) do
    if once(index, number, id) then
      local w = wants(id)
      if #w > 0 then
        want[id] = w
        local had = {}
        for _, x in ipairs(w) do for who in pairs(x.mobs) do
          if not had[who] then had[who] = true by[who] = by[who] or {} table.insert(by[who], id) end
        end end
      end
    end
    pause()
  end

  local needs = {}
  local function before(id)   -- everything that has to come before it, or leads to it
    if not needs[id] then
      local set, todo, i = {}, { id }, 1
      while todo[i] do
        for x, why in pairs(index.before[todo[i]] or EMPTY) do if why ~= "order" and not set[x] then set[x] = true todo[#todo + 1] = x end end
        i = i + 1
      end
      needs[id] = set
    end
    return needs[id]
  end
  local function together(a, b)
    local x, y = index.level[a] or 0, index.level[b] or 0
    if x > 0 and y > 0 and math.abs(x - y) > CLOSE then return false end
    for _, links in ipairs({ index.only, index.gone }) do if (links[a] or EMPTY)[b] or (links[b] or EMPTY)[a] then return false end end
    return env.title(a) ~= env.title(b) and not before(a)[b] and not before(b)[a]
  end

  local function places(set, only)
    local n = 0
    for who in pairs(set) do n = n + mob(who)[only] end
    return n
  end
  local function compare(a, b)   -- what the two share, or nil
    local all, best, most = {}, nil, -1
    for _, x in ipairs(want[a]) do for _, y in ipairs(want[b]) do
      local both = {}
      for who in pairs(x.mobs) do if y.mobs[who] then both[who] = true end end
      if next(both) then
        local crowd, here = places(both, "crowd"), places(both, "all")
        if crowd >= CROWD or here * 2 >= places(x.mobs, "all") and here * 2 >= places(y.mobs, "all") then
          for who in pairs(both) do all[who] = true end
          local worth = crowd + (x.kill and not y.kill and 10000 or y.kill and not x.kill and 10000 or 0)   -- a kill and a drop: the clearest
          if worth > most then best, most = { x, y }, worth end
        end
      end
    end end
    if not best then return nil end
    local names, had = {}, {}
    for _, who in ipairs(sorted(all, function(p, q) local m, n = mob(p).all, mob(q).all if m ~= n then return m > n end return p < q end)) do
      local name = mob(who).name
      if not had[name] then had[name] = true names[#names + 1] = name end
    end
    return names, best[1], best[2], sorted(all)
  end

  local pairs_, done = {}, {}
  local function add(a, b, names, x, y, ids)
    pairs_[a] = pairs_[a] or {}
    table.insert(pairs_[a], { id = b, names = names, mobs = ids, kill = x.kill, loot = x.loot, kill2 = y.kill, loot2 = y.loot })
  end
  for _, who in ipairs(sorted(by)) do
    local quests = by[who]
    for i = 1, #quests do
      for j = i + 1, #quests do
        local a, b = quests[i], quests[j]
        local key = a .. "," .. b
        if not done[key] then
          done[key] = true
          if together(a, b) then
            local names, x, y, ids = compare(a, b)
            if names then add(a, b, names, x, y, ids) add(b, a, names, y, x, ids) end
          end
          pause()
        end
      end
    end
  end
  for id, t in pairs(pairs_) do   -- closest level first
    local l = index.level[id] or 0
    table.sort(t, function(a, b)
      local x, y = math.abs((index.level[a.id] or 0) - l), math.abs((index.level[b.id] or 0) - l)
      if x ~= y then return x < y end
      return a.id < b.id
    end)
  end
  return pairs_
end

-- env = { index, get, number, title, lib }, see Matrix.lua. Calls done(pairs) once, a little later: also when something goes wrong, then
-- with nothing. pairs[questID] = { { id = the other quest, names = the mobs, mobs = their IDs, kill or loot = what this quest wants
-- from them, kill2 or loot2 = what the other one wants } }, both ways round.
function ns.findPairs(env, done)
  local now, from, count = global("GetTimePreciseSec"), 0, 0
  local function pause()
    count = count + 1
    if now and (now() - from) * 1000 >= SLICE or not now and count >= 20 then coroutine.yield() end
  end
  local work = coroutine.create(function() return find(env, pause) end)
  local function slice()
    from, count = now and now() or 0, 0
    local ok, found = coroutine.resume(work)
    if ok and coroutine.status(work) ~= "dead" then return C_Timer.After(0, slice) end
    done(ok and type(found) == "table" and found or {})
  end
  C_Timer.After(0, slice)
end
