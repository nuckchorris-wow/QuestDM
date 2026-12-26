-- Where the big quest chains start, zone by zone: for when we fly somewhere and wonder what to begin there. Only works it out,
-- the page itself is in Matrix.lua. Read from QuestieDB while the game runs, none of its data is in this file.
-- What counts as one chain: all quests that need each other, one way or another. A quest that only sends you somewhere (a breadcrumb,
-- it can be skipped) doesn't tie two chains together: it's the lead of the second one.
-- Dungeons and raids are listed apart from the zones, each with its quests and all that's needed before them. Class quests have a page of
-- their own, class by class.
local ns = select(2, ...)   -- filled by QuestDM.lua

local BIG = 4             -- quests on the longest way, from here on it's a big chain
local MOST_DROP = 60      -- what drops an item: enough to see where that is
local SLICE = 3           -- milliseconds of work at a time, so the game doesn't hitch
-- areas QuestieDB counts as dungeons: these aren't (battlegrounds and the tram), and these are raids
local NOT_DUNGEON = { [2597] = true, [3277] = true, [3358] = true, [2257] = true, [2917] = true, [2918] = true }
local RAIDS = { [1977] = true, [3428] = true, [3429] = true, [2717] = true, [2677] = true, [2159] = true, [3456] = true }
local CLASSES = { { "WARRIOR", 1 }, { "PALADIN", 2 }, { "HUNTER", 3 }, { "ROGUE", 4 }, { "PRIEST", 5 }, { "SHAMAN", 7 }, { "MAGE", 8 },
  { "WARLOCK", 9 }, { "DRUID", 11 } }   -- and the game's number for each

local EMPTY = {}
local function global(name) return rawget(_G, name) end   -- for things that may not exist
local function call(f, ...)   -- nil instead of an error
  if type(f) ~= "function" then return nil end
  local ok, v = pcall(f, ...)
  if ok then return v end
end
local function positive(v) return type(v) == "number" and v > 0 and v or nil end
local function sorted(set, by)
  local t = {}
  for x in pairs(set) do t[#t + 1] = x end
  table.sort(t, by)
  return t
end

---------------------------------------------------------------------------------------------------
-- places
---------------------------------------------------------------------------------------------------
-- QuestieDB comes with lists of the zones: which subzone is part of which zone, which map a zone is on, and where the dungeons are.
-- Some are written as text that has to be run first. They never change while the game runs, so they're kept.
local places, placesOf
local function readPlaces(lib)
  if places and placesOf == lib then return places end
  local t = { parent = {}, map = {}, dungeon = {}, alias = {} }
  local ok, all = pcall(function() return lib.Support.Get("ZoneDB").private end)
  local function add(to, name, fix)   -- the second list has corrections, so it goes last
    for _, n in ipairs({ name, name .. "Override" }) do
      local v = ok and type(all) == "table" and all[n]
      if type(v) == "string" then
        local f = call(global("loadstring"), v)
        v = call(f)
      end
      if type(v) == "table" then for id, x in pairs(v) do if type(id) == "number" and fix(x) then to[id] = fix(x) end end end
    end
  end
  add(t.parent, "subZoneToParentZone", positive)
  add(t.map, "areaIdToUiMapId", function(x) return type(x) == "number" and x or nil end)   -- 0 = has no map
  add(t.dungeon, "dungeons", function(x) return type(x) == "table" and x or nil end)   -- { name, other IDs, zone, { { zone, x, y }, ... } }
  for id, d in pairs(t.dungeon) do
    if type(d[2]) == "table" then for _, x in pairs(d[2]) do t.alias[x] = id end end
  end
  places, placesOf = t, lib
  return t
end

local function zoneOf(at, area)   -- the zone or dungeon a subzone is in, and whether it's a dungeon
  area = positive(area)
  if not area then return nil end
  for _ = 1, 5 do
    area = at.alias[area] or area
    if at.dungeon[area] then return area, true end
    local up = at.parent[area]
    if not up or up == area then break end
    area = up
  end
  return area, false
end

local WORLD = { [946] = true, [947] = true, [1414] = true, [1415] = true }   -- the world, and maps of a whole continent
local function nameOf(at, area)   -- in the game's language
  if not area then return nil end
  local map = global("C_Map") or EMPTY
  local name = call(map.GetAreaInfo, area)
  if type(name) ~= "string" or name == "" then
    local m = positive(at.map[area])
    local info = m and not WORLD[m] and not at.dungeon[area] and call(map.GetMapInfo, m)
    name = type(info) == "table" and info.name or at.dungeon[area] and at.dungeon[area][1]
  end
  return type(name) == "string" and name ~= "" and name or nil
end

-- Which continent a zone is on: from its map upwards, as the game has them. A dungeon goes by its entrance, else by the zone around it.
-- Returns the continent's map and name, or nothing when it isn't known.
local function landOf(at, zone)
  local function mapOf(area)
    local m = area and positive(at.map[area])
    return m and not WORLD[m] and m or nil
  end
  local map, d = nil, at.dungeon[zone]
  if d then
    local door = type(d[4]) == "table" and type(d[4][1]) == "table" and positive(d[4][1][1]) or nil
    map = mapOf(door) or mapOf(zoneOf(at, door)) or mapOf(zoneOf(at, d[3]))
  else map = mapOf(zone) end
  local get = (global("C_Map") or EMPTY).GetMapInfo
  local types = (global("Enum") or EMPTY).UIMapType
  local continent = types and types.Continent or 2
  local info = map and call(get, map)
  if type(info) ~= "table" or info.mapType == continent then return nil end   -- a whole continent's map says nothing about where
  for _ = 1, 8 do   -- not for ever, should the maps go in a circle
    local up = positive(info.parentMapID)
    info = up and call(get, up)
    if type(info) ~= "table" then return nil end
    if info.mapType == continent then
      if type(info.name) == "string" and info.name ~= "" then return up, info.name end
      return nil
    end
  end
end

---------------------------------------------------------------------------------------------------
-- where a quest is picked up
---------------------------------------------------------------------------------------------------
local function percent(v) return type(v) == "number" and v > 0 and v <= 100 end   -- -1 = somewhere inside a dungeon
local function read(lib, kind, field, id)
  local t = type(lib) == "table" and lib[kind]
  return type(t) == "table" and call(t[field], id) or nil
end

-- For someone inside a dungeon, map, x and y are its entrance and inside = true. nil = no idea.
local function spotAt(at, area, points, home)
  local z, inside = zoneOf(at, area)
  local map, x, y = positive(at.map[area]), nil, nil
  if map and WORLD[map] then z, map = home, nil end   -- it's only known where on the continent. Then the quest itself says which zone
  if not z then return nil end
  if inside then
    local door = at.dungeon[z][4]
    door = type(door) == "table" and type(door[1]) == "table" and door[1] or EMPTY
    map, x, y = positive(at.map[door[1] or 0]), door[2], door[3]
  else
    for _, p in ipairs(type(points) == "table" and points or EMPTY) do
      if type(p) == "table" and percent(p[1]) and percent(p[2]) then x, y = p[1], p[2] break end
    end
  end
  if not (map and percent(x) and percent(y)) then map, x, y = nil, nil, nil end
  return { zone = z, map = map, x = x, y = y, inside = inside or nil }
end

-- An item that starts a quest is found where most of what drops it lives. Only a single one of those is worth an arrow.
local function dropOf(env, at, item, home)
  local lib, live, all, owners, only = env.lib, {}, 0, 0, nil
  for field, kind in pairs({ npcDrops = "Npc", objectDrops = "Object" }) do
    local list = read(lib, "Item", field, item)
    for i, who in ipairs(type(list) == "table" and list or EMPTY) do
      if i > MOST_DROP then break end
      local spawns = read(lib, kind, "spawns", who)
      owners = owners + 1
      for area, points in pairs(type(spawns) == "table" and spawns or EMPTY) do
        local n = type(points) == "table" and #points or 0
        local s = spotAt(at, area, points, home)
        if s then
          live[s.zone], all = (live[s.zone] or 0) + n, all + n
          s.drops = read(lib, kind, "name", who)
          only = s
        end
      end
    end
  end
  local spot
  for z, n in pairs(live) do if n * 2 > all then spot = { zone = z } end end
  if owners == 1 and spot and only.zone == spot.zone then
    spot = only
    if all > 1 then spot.map, spot.x, spot.y = nil, nil, nil end
  end
  spot = spot or home and { zone = home }
  if spot then spot.name, spot.item = read(lib, "Item", "name", item), true end
  return spot
end

-- Returns { name = who or what gives it, zone, map, x, y }, see spotAt. item = true: it's an item, and drops = the one who has it, if it's
-- only one.
local function spotOf(env, id)
  local lib, at = env.lib, readPlaces(env.lib)
  local by = env.get("startedBy", id)
  if type(by) ~= "table" then return nil end
  local home = zoneOf(at, env.number("zoneOrSort", id))
  local side = global("UnitFactionGroup")
  side = side and call(side, "player") == "Horde" and "H" or "A"
  local best, most
  local function offer(spot, worth)   -- the first one wins a tie
    if spot.zone == home then worth = worth + 2 end
    if not most or worth > most then best, most = spot, worth end
  end
  for i, kind in ipairs({ "Npc", "Object" }) do
    for _, who in ipairs(type(by[i]) == "table" and by[i] or EMPTY) do
      local name, spawns = read(lib, kind, "name", who), read(lib, kind, "spawns", who)
      local friend = kind == "Npc" and read(lib, kind, "friendlyToFaction", who)
      local ours = type(friend) == "string" and not friend:find(side) and -8 or 0   -- the other side has its own giver for some
      for _, area in ipairs(type(spawns) == "table" and sorted(spawns) or EMPTY) do
        local s = spotAt(at, area, spawns[area], home)
        if s then
          s.name = name
          offer(s, ours + (not s.map and 0 or s.inside and 1 or 4))
        end
      end
      if type(spawns) ~= "table" then
        local z = zoneOf(at, read(lib, kind, "zoneID", who))
        if z then offer({ name = name, zone = z }, ours) end
      end
    end
  end
  if not best and type(by[3]) == "table" then
    local item = by[3][1]
    best = dropOf(env, at, item, home)
  end
  return best
end
function ns.questSpot(env, id) return call(spotOf, env, id) end

---------------------------------------------------------------------------------------------------
-- what a quest asks for
---------------------------------------------------------------------------------------------------
local function whole(at, area)   -- the wings of a dungeon have numbers of their own (Dire Maul): they're one dungeon
  local up = area and at.parent[area]
  return up and at.dungeon[up] and up or area
end

-- The one dungeon where everything it asks for is, or nil. Nothing is guessed: a single thing that's also elsewhere, can be bought, or
-- has no known place, and the answer is nil.
local function onlyIn(env, at, id)
  local lib, where, bad = env.lib, nil, false
  local function places(spawns)
    if type(spawns) ~= "table" or not next(spawns) then bad = true return end
    for area in pairs(spawns) do
      local z, inside = zoneOf(at, area)
      z = whole(at, z)
      if not inside or NOT_DUNGEON[z] or where and where ~= z then bad = true else where = z end
    end
  end
  local function each(list, kind)   -- { { ID, text }, ... }
    for _, x in pairs(type(list) == "table" and list or EMPTY) do places(read(lib, kind, "spawns", type(x) == "table" and x[1])) end
  end
  local function some(v) return type(v) == "table" and next(v) ~= nil end
  local want = env.get("objectives", id)
  want = type(want) == "table" and want or EMPTY
  if some(want[4]) or some(want[6]) then return nil end   -- reputation and spells aren't in any one place
  each(want[1], "Npc")
  each(want[2], "Object")
  for _, x in pairs(type(want[5]) == "table" and want[5] or EMPTY) do   -- any of these creatures counts
    for _, who in pairs(type(x) == "table" and type(x[1]) == "table" and x[1] or EMPTY) do places(read(lib, "Npc", "spawns", who)) end
  end
  local given = env.number("sourceItemId", id)   -- what the giver hands me isn't something to go and get
  for _, x in pairs(type(want[3]) == "table" and want[3] or EMPTY) do
    local item = type(x) == "table" and x[1]
    if item ~= given then
      if some(read(lib, "Item", "vendors", item)) or some(read(lib, "Item", "itemDrops", item)) then return nil end
      local found = 0
      for field, kind in pairs({ npcDrops = "Npc", objectDrops = "Object" }) do
        local list = read(lib, "Item", field, item)
        for _, who in pairs(type(list) == "table" and list or EMPTY) do
          found = found + 1
          if found > MOST_DROP then return nil end   -- dropped all over
          places(read(lib, kind, "spawns", who))
        end
      end
      if found == 0 then bad = true end
    end
  end
  local go = env.get("triggerEnd", id)   -- a place to go to
  if type(go) == "table" then places(go[2]) end
  if bad then return nil end
  return where
end

---------------------------------------------------------------------------------------------------
-- the chains
---------------------------------------------------------------------------------------------------
local AGAIN = { 4096, 32768, 65536 }   -- daily, weekly, monthly
local function once(number, id)   -- not one that can be done again and again
  if number("specialFlags", id) % 2 == 1 then return false end   -- 1 = repeatable
  local flags = number("questFlags", id)
  for _, b in ipairs(AGAIN) do if math.floor(flags / b) % 2 == 1 then return false end end
  return true
end
-- does a only send you to b, so that it can be skipped? links = what comes before what
local function onlySends(env, links, a, b)
  if (links[b] or EMPTY)[a] ~= "soft" then return false end
  if env.number("breadcrumbForQuestId", a) == b then return true end
  local list = env.get("breadcrumbs", b)
  for _, x in pairs(type(list) == "table" and list or EMPTY) do if x == a then return true end end
  return false
end

local function find(env, pause)
  local index, at = env.index, readPlaces(env.lib)
  local number, level = env.number, index.level
  local function lower(a, b)
    local x, y = level[a] or 0, level[b] or 0
    if x ~= y then return x < y end
    return a < b
  end

  local known = {}
  local function counts(id)   -- something we can do, and only once
    if known[id] == nil then
      known[id] = level[id] ~= nil and not index.class[id] and env.fits(id) and once(number, id) and true or false
    end
    return known[id]
  end
  local function sends(a, b) return onlySends(env, index.before, a, b) end
  local function step(a, b)   -- b really comes after a in the same chain
    local why = (index.before[b] or EMPTY)[a]
    if why == "soft" then return number("nextQuestInChain", a) == b and not sends(a, b) end
    return why ~= nil and why ~= "order"
  end
  local ups, downs = {}, {}   -- the quests right before and right after one, in the same chain
  local function next_(id, links, made, back)
    if not made[id] then
      local t = {}
      for x in pairs(links[id] or EMPTY) do
        if counts(x) and step(back and x or id, back and id or x) then t[#t + 1] = x end
      end
      table.sort(t, lower)
      made[id] = t
    end
    return made[id]
  end
  local function before(id) return next_(id, index.before, ups, true) end
  local function after(id) return next_(id, index.after, downs, false) end

  local rank = {}   -- the longest way to a quest through everything, also what isn't shown: sorts them
  local function place(id)
    if not rank[id] then
      rank[id] = 1   -- in case the data goes in a circle
      local n = 0
      for x in pairs(index.before[id] or EMPTY) do n = math.max(n, place(x)) end
      rank[id] = n + 1
    end
    return rank[id]
  end
  local function measure(set)   -- how many quests from here to the end, and which one is the end
    local left, goal = {}, {}
    local function go(id)
      if not left[id] then
        left[id], goal[id] = 1, id
        local n, g = 1, id
        for _, x in ipairs(after(id)) do
          if set[x] then
            local m = go(x) + 1
            if m > n or m == n and (level[g] or 0) < (level[goal[x]] or 0) then n, g = m, goal[x] end
          end
        end
        left[id], goal[id] = n, g
      end
      return left[id]
    end
    for id in pairs(set) do go(id) end
    return left, goal
  end
  local function first(set, left)   -- where the longest way begins
    local best
    for id in pairs(set) do
      if not best or left[id] > left[best] or left[id] == left[best] and lower(id, best) then best = id end
    end
    return best, best and left[best] or 0
  end

  -- One group of quests that need each other can still be more than one chain: another way in with a big chain of its own, before it
  -- meets the first one, is listed by itself.
  local function split(all)
    local left = measure(all)
    local roots, taken, out, rest = {}, {}, {}, {}
    for id in pairs(all) do
      local top = true
      for _, x in ipairs(before(id)) do if all[x] then top = false break end end
      if top then roots[#roots + 1] = id end
    end
    table.sort(roots, function(a, b) if left[a] ~= left[b] then return left[a] > left[b] end return lower(a, b) end)
    for _, r in ipairs(roots) do
      local own, todo, i = { [r] = true }, { r }, 1
      while todo[i] do
        for _, x in ipairs(after(todo[i])) do if all[x] and not taken[x] and not own[x] then own[x] = true todo[#todo + 1] = x end end
        i = i + 1
      end
      local _, n = first(own, (measure(own)))
      if n >= BIG then
        out[#out + 1] = own
        for x in pairs(own) do taken[x] = own end
      else rest[#rest + 1] = own end
    end
    for _, own in ipairs(rest) do   -- a short way in: part of the chain it leads to
      local to
      for _, x in ipairs(sorted(own, lower)) do for _, y in ipairs(after(x)) do to = to or taken[y] end end
      to = to or out[1]
      if to then for x in pairs(own) do to[x], taken[x] = true, to end end
    end
    return out
  end

  local function leadOf(set, start)   -- a quest that only sends you to the start
    local lead
    for x in pairs(index.before[start] or EMPTY) do
      if sends(x, start) and counts(x) and not set[x] and (not lead or lower(x, lead)) then lead = x end
    end
    return lead
  end
  local function range(set)   -- levels, and whether it's all holidays and world events
    local low, high, event = nil, 0, true
    for id in pairs(set) do
      local l = level[id] or 0
      if l > 0 then low, high = math.min(low or l, l), math.max(high, l) end
      -- Holidays and world events aren't filed under a zone but under a number below 0 of their own. Professions too, those stay.
      if number("zoneOrSort", id) >= 0 or index.skill[id] then event = false end
    end
    return low or 0, high, event
  end
  local function inOrder(set)
    for id in pairs(set) do place(id) end
    return sorted(set, function(a, b) if rank[a] ~= rank[b] then return rank[a] < rank[b] end return lower(a, b) end)
  end
  local function dungeon(area)
    area = whole(at, area)
    return area and at.dungeon[area] and not NOT_DUNGEON[area] and area or nil
  end

  local zones, begins = {}, {}   -- begins[dungeon] = the big chains that start in it
  local function add(set)
    local off = {}   -- at the end of a chain, one that only sends you to another chain isn't part of it
    for id in pairs(set) do
      local on, away = false, false
      for x in pairs(index.after[id] or EMPTY) do
        if set[x] then on = true elseif sends(id, x) then away = true end
      end
      if away and not on then off[#off + 1] = id end
    end
    for _, id in ipairs(off) do set[id] = nil end
    local left, goal = measure(set)
    local start, steps = first(set, left)
    if steps < BIG then return end
    local low, high, event = range(set)
    if event then return end
    local spot = ns.questSpot(env, start)
    local zone = spot and spot.zone
    local name = nameOf(at, zone)
    if not name then return end
    local lead = leadOf(set, start)
    goal = goal[start]
    local ends = zoneOf(at, number("zoneOrSort", goal))
    local e = { start = start, lead = lead, goal = goal, steps = steps, low = low, high = high, ends = ends ~= zone and nameOf(at, ends) or nil,
      ids = inOrder(set) }
    local home = dungeon(zone)
    if home then   -- starts in a dungeon: whole in that one's list
      begins[home] = begins[home] or {}
      table.insert(begins[home], { entry = e, set = set })
      return
    end
    local z = zones[zone] or { id = zone, name = name, chains = {}, near = at.dungeon[zone] and nameOf(at, positive(at.dungeon[zone][3])) }
    if not zones[zone] then z.continent, z.land = landOf(at, zone) end
    zones[zone] = z
    z.chains[#z.chains + 1] = e
  end

  local seen = {}
  for id in pairs(index.before) do   -- every chain has a quest with something before it
    if not seen[id] and counts(id) then
      local all, todo, i = { [id] = true }, { id }, 1
      while todo[i] do
        for _, links in ipairs({ before(todo[i]), after(todo[i]) }) do
          for _, x in ipairs(links) do if not all[x] then all[x] = true todo[#todo + 1] = x end end
        end
        i = i + 1
        pause()
      end
      for x in pairs(all) do seen[x] = true end
      if #todo >= BIG then
        for _, set in ipairs(split(all)) do pause() add(set) end
      end
    end
    pause()
  end

  local function order(a, b)
    if a.low ~= b.low then return a.low < b.low end
    if a.high ~= b.high then return a.high < b.high end
    return (a.start or a.id) < (b.start or b.id)
  end
  local function finish(list)
    local out = {}
    for _, z in pairs(list) do
      table.sort(z.chains, order)
      z.low, z.high = 0, 0
      for _, c in ipairs(z.chains) do
        if c.low > 0 then z.low = z.low > 0 and math.min(z.low, c.low) or c.low end
        z.high = math.max(z.high, c.high)
      end
      out[#out + 1] = z
    end
    table.sort(out, function(a, b)
      if (a.raid or false) ~= (b.raid or false) then return b.raid or false end   -- raids after the dungeons
      return order(a, b)
    end)
    return out
  end

  -- Dungeons. A quest is a dungeon's when it's filed under it, picked up inside it, or when what it asks for is only there.
  local inside = {}   -- [dungeon] = its quests
  local function join(z, id)
    if z then inside[z] = inside[z] or {} inside[z][id] = true end
  end
  for id in pairs(level) do
    if counts(id) then
      local filed = dungeon(zoneOf(at, number("zoneOrSort", id)))
      local spot = ns.questSpot(env, id)
      local found = spot and dungeon(spot.zone)
      join(filed, id)
      join(found, id)
      if not (filed or found) then join(dungeon(call(onlyIn, env, at, id)), id) end
    end
    pause()
  end

  -- One entry: quests of the dungeon that belong together, with everything needed before them. What comes after them elsewhere isn't in it,
  -- unless it's a big chain that starts in here.
  local function entry(set, mine)
    local low, high, event = range(set)
    if event then return nil end
    local far = {}   -- the longest way to a quest
    local function depth(id)
      if not far[id] then
        far[id] = 1
        local n = 0
        for _, x in ipairs(before(id)) do if set[x] then n = math.max(n, depth(x)) end end
        far[id] = n + 1
      end
      return far[id]
    end
    local goal
    for id in pairs(set) do
      if mine[id] then
        local n, m = depth(id), goal and depth(goal)
        if not goal or n > m or n == m and lower(goal, id) then goal = id end
      end
    end
    local start, seen = goal, {}
    while not seen[start] do   -- back along the longest way
      seen[start] = true
      local best
      for _, x in ipairs(before(start)) do
        if set[x] and (not best or depth(x) > depth(best) or depth(x) == depth(best) and lower(x, best)) then best = x end
      end
      if not best then break end
      start = best
    end
    return { start = start, lead = leadOf(set, start), goal = goal, steps = depth(goal), low = low, high = high, ids = inOrder(set) }
  end

  local dungeons = {}
  for z, mine in pairs(inside) do
    local name = nameOf(at, z)
    local group, groups = {}, {}   -- quest -> the set it's in
    for _, id in ipairs(sorted(mine, lower)) do
      local all, todo, i = { [id] = true }, { id }, 1
      while todo[i] do
        for _, x in ipairs(before(todo[i])) do if not all[x] then all[x] = true todo[#todo + 1] = x end end
        i = i + 1
      end
      local set = {}
      for _, x in ipairs(todo) do
        local other = group[x]
        if other and other ~= set then   -- shares a quest: the same one
          for y in pairs(other) do set[y], group[y] = true, set end
          groups[other] = nil
        end
        set[x], group[x] = true, set
      end
      groups[set] = true
      pause()
    end
    local chains = {}
    for _, b in ipairs(begins[z] or EMPTY) do chains[#chains + 1] = b.entry end
    for set in pairs(groups) do
      local part = false   -- of a big chain that's listed whole
      for _, b in ipairs(begins[z] or EMPTY) do
        local all = true
        for id in pairs(set) do if not b.set[id] then all = false break end end
        part = part or all
      end
      if not part then chains[#chains + 1] = entry(set, mine) end
      pause()
    end
    if name and #chains > 0 then
      dungeons[z] = { id = z, name = name, dungeon = true, raid = RAIDS[z], chains = chains, near = nameOf(at, positive(at.dungeon[z][3])) }
    end
  end
  return finish(zones), finish(dungeons)
end

---------------------------------------------------------------------------------------------------
-- class by class
---------------------------------------------------------------------------------------------------
-- Every class's quests, those that follow each other together. index.own holds their links, which the rest of the journal leaves out.
local function findClass(env, pause)
  local index = env.index
  local own, level, number = index.own, index.level, env.number
  local function lower(a, b)
    local x, y = level[a] or 0, level[b] or 0
    if x ~= y then return x < y end
    return a < b
  end
  local good, name = {}, {}
  for id, mask in pairs(own.mask) do
    local title = env.get("name", id)
    if mask > 0 and level[id] and type(title) == "string" and title ~= "" and title:sub(1, 1) ~= "<"   -- "<NYI> ..." isn't in the game
      and once(number, id) and not env.trade(id) then good[id], name[id] = true, title end
    pause()
  end
  local out = {}
  for _, class in ipairs(CLASSES) do
    local bit, has, count = 2 ^ (class[2] - 1), {}, 0
    for id in pairs(good) do
      if math.floor(own.mask[id] / bit) % 2 == 1 then has[id], count = true, count + 1 end
    end
    local function step(a, b)   -- b really comes after a, as for the zones
      local why = (own.before[b] or EMPTY)[a]
      if why == "soft" then return number("nextQuestInChain", a) == b and not onlySends(env, own.before, a, b) end
      return why ~= nil and why ~= "order"
    end
    local function twins(a, b)   -- versions of one quest for the same races: one box does for them
      return (own.only[a] or EMPTY)[b] and name[a] == name[b] and level[a] == level[b] and own.races[a] == own.races[b]
    end
    local far = {}
    local function depth(id)
      if not far[id] then
        far[id] = 1
        local n = 0
        for x in pairs(own.before[id] or EMPTY) do if has[x] and step(x, id) then n = math.max(n, depth(x)) end end
        far[id] = n + 1
      end
      return far[id]
    end
    local function order(a, b)
      local x, y = depth(a), depth(b)
      if x ~= y then return x < y end
      return lower(a, b)
    end
    local seen, chains, low, high = {}, {}, nil, 0
    for _, id in ipairs(sorted(has, lower)) do
      if not seen[id] then
        local all, todo, i = { [id] = true }, { id }, 1
        seen[id] = true
        local function take(x) if not seen[x] then all[x], seen[x] = true, true todo[#todo + 1] = x end end
        while todo[i] do
          local at = todo[i]
          for x in pairs(own.before[at] or EMPTY) do if has[x] and step(x, at) then take(x) end end
          for x in pairs(own.after[at] or EMPTY) do if has[x] and step(at, x) then take(x) end end
          for x in pairs(own.only[at] or EMPTY) do if has[x] and twins(at, x) then take(x) end end
          i = i + 1
          pause()
        end
        local ids = sorted(all, order)
        local start, goal, from, to = ids[1], ids[#ids], nil, 0
        for _, x in ipairs(ids) do
          local l = level[x] or 0
          if l > 0 then from, to = math.min(from or l, l), math.max(to, l) end
        end
        if from then low, high = math.min(low or from, from), math.max(high, to) end
        local lead
        for x in pairs(own.before[start] or EMPTY) do
          if not all[x] and onlySends(env, own.before, x, start) and level[x] and (not lead or lower(x, lead)) then lead = x end
        end
        chains[#chains + 1] = { start = start, lead = lead, goal = goal, steps = depth(goal), low = from or 0, high = to, ids = ids }
      end
    end
    table.sort(chains, function(a, b)
      if (a.steps > 1) ~= (b.steps > 1) then return a.steps > 1 end   -- chains first, then the single quests
      if a.low ~= b.low then return a.low < b.low end
      if a.high ~= b.high then return a.high < b.high end
      return a.start < b.start
    end)
    out[#out + 1] = { id = class[1], class = class[1], number = class[2], chains = chains, quests = count, low = low or 0, high = high }
  end
  return out
end

-- Runs find a slice at a time, then done() once with what it returns: also when something goes wrong, then with nothing.
local function inSlices(env, find_, done)
  local now, from, count = global("GetTimePreciseSec"), 0, 0
  local function pause()
    count = count + 1
    if now and (now() - from) * 1000 >= SLICE or not now and count >= 20 then coroutine.yield() end
  end
  local work = coroutine.create(function() return find_(env, pause) end)
  local function slice()
    from, count = now and now() or 0, 0
    local ok, a, b = coroutine.resume(work)
    if ok and coroutine.status(work) ~= "dead" then return C_Timer.After(0, slice) end
    done(ok and type(a) == "table" and a or {}, ok and type(b) == "table" and b or {})
  end
  C_Timer.After(0, slice)
end
function ns.findZones(env, done) inSlices(env, find, done) end   -- done(zones, dungeons)
function ns.findClasses(env, done) inSlices(env, findClass, done) end   -- done(classes), the nine of them

function ns.zoneOf(lib, area) return zoneOf(readPlaces(lib), area) end   -- the zone or dungeon a subzone is in, and whether it's a dungeon
