-- Quest DM 1.4.0 (WoW Forever): keeps the party's quests in step with one main player, the dungeon master (DM).
-- Everyone in the group runs it. The copies talk through hidden addon messages, and only while grouped.
--   DM's screen:     quests someone in the party is on and she isn't, and quests she is on that someone is missing.
--   Everyone else's: the same against the DM: quests she has that you don't, and quests you have that she doesn't.
-- A quest that can't be shared gets a skull button: one click targets the quest giver and puts a skull on them.
-- (Blizzard doesn't let addons place markers by themselves, so it needs that click.)
-- A line goes away by itself once the quests match. Left-click shares the quest, right-click hides the line.
-- On a quest the DM abandoned, right-click abandons yours too (shift + right-click hides the line).
-- That click is the only thing that ever abandons a quest. It never accepts or turns one in, and never types in chat.
-- Quests only some classes can do never show, for anyone. Visual only: no sound.
-- Changes go out the moment they happen; on top of that the whole group is compared again every so often (the DM picks how often).
-- Commands: /qdm

local PREFIX, PROTO = "QuestDM", "1"
local VERSION, PAGE = "1.4.0", "github.com/nuckchorris-wow/QuestDM"   -- the only place updates come from
local WAIT = 15        -- seconds everyone gets to pick a new quest up too before a line shows
local NOTE = 20        -- seconds a line stays when there is nothing left to fix
local FAST = 0.5       -- "in town": everything shows within half a second, nobody gets time to catch up first
local RATES, RATE = { FAST, 10, 300 }, 10   -- seconds between checks: the DM's choices, and the default
local WIDTH, HEAD, ROW, FOOT, MAX_ROWS = 240, 20, 32, 17, 6

-- Quests that need a certain class (Wowhead's WoW Forever list, Dec 23, 2026: 1,056 quests). Left out of everything.
local CLASS_QUESTS = [[
  26-31 63 96 100 220 272 397 972 987 1103 1442 1462-1464 1470-1474 1476 1478 1485 1498-1499 1501-1513 1515-1537 1598-1599 1638-1655
  1659-1667 1678-1686 1688-1689 1692-1693 1698-1706 1708-1719 1738-1740 1758 1778-1781 1783-1796 1798-1799 1801-1806 1818-1825 1838-1848
  1858-1861 1879-1886 1898-1899 1919-1921 1938-1963 1978 1998-1999 2058 2205-2206 2218 2238-2239 2241-2242 2259-2260 2281-2282 2298-2300
  2359-2360 2378-2383 2458 2460 2478-2480 2607-2609 2754 2758-2765 2771-2773 2983-2986 2996-3001 3023 3065 3082-3110 3112-3120 3321 3631
  3681 4485-4490 4736-4739 4781-4786 4961-4965 4967-4969 4975-4976 5061 5103 5126-5127 5283 5301 5621-5680 5685-5687 5691-5693 5698-5700
  5704-5709 5921-5932 6001-6002 6061-6076 6081-6089 6101-6103 6121-6130 6681 6701 7463 7509 7562-7564 7581-7583 7601-7603 7621-7648
  7666-7670 8053-8079 8151 8153 8231-8236 8249-8259 8410-8425 8544 8556-8562 8592-8594 8596 8602-8603 8621-8634 8637-8641 8655-8669
  8689-8694 8696-8712 8905-8920 8926-8927 8931-8944 8951-8959 8962-8964 8966-8968 8985 8987 8990-8991 8999-9014 9016-9022 9034 9036-9042
  9051-9053 9055 9057-9061 9063 9082-9084 9097 9106-9107 9109 9112-9114 9116-9118 9362 9364 65593 65597 65601-65604 65610 65616
  78088-78093 78261 78270 78307 78676 78699 79358 79360-79361 79364-79366 79442 79731 79939-79940 79945-79946 79963 79970 80411
  80453-80455 80526 81762 81764-81766 81790 81885 81924 81944 82084 82135 82657 84124 84147-84210 84318-84319 84330 84332 84414 90789
  90902 91208-91209 91282 91285 91294 91316-91317 91858-91862 92189 92466-92468 92479 92481-92485 92532 93030 93791 93797 94003
  94006-94007 94013 94049-94050 94373-94375 94427 94434-94436 94438 94440-94441 94449 94465-94468 94472-94473 94494-94495 94497
  94499-94503 94505 94616 94638 94773-94779 94789 94792-94793 94817-94826 94863-94864 94911-94914 94971 94978-94979 95034 95036 95042
  95111 95125-95126 95140 95751 95753 95803 96016 96020 96135-96136 96204 96243 96264 96438 96449 96476 96779 96781-96786 97022
  97168-97169 97174-97180 97182-97186 97243-97245 97257 97286 97411-97414 97447-97450 97916 97928 97946 97952 97973 98340-98342 98362
  98393-98394 98396-98397 98404-98405 98517 98529 98574-98576 98581 98601 98731 98738-98739 99187 100282 ]]
local classOnly = {}
for a, b in CLASS_QUESTS:gmatch("(%d+)%-?(%d*)") do
  for id = tonumber(a), tonumber(b) or tonumber(a) do classOnly[id] = true end
end

local db, char               -- saved settings; this character's open lines
local me, myClass, className -- "first last", "WARRIOR", "Warrior"
local dm                     -- key of the DM in this group (may be me), nil = nobody here is the DM
local ready = false          -- quest log has loaded
local grouped, joinedAt = false, 0
local mine = {}              -- my quest log: [questID] = { title, level }
local myDone = {}            -- turned in this session (repeatable quests are never flagged completed)
local peers = {}             -- others running the addon: [key] = { name, class, log, q = { [questID] = flags }, done = {} }
local roster = {}            -- everyone else in the group: [key] = { name, unit }

---------------------------------------------------------------------------------------------------
-- small helpers
---------------------------------------------------------------------------------------------------
local secret = issecretvalue or function() return false end   -- the client hides some names in instances

local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffffd100Quest DM:|r " .. msg) end

-- Names are "First Last" on Forever. One spelling to compare with: lower case, no realm.
local function key(name)
  if secret(name) or type(name) ~= "string" or name == "" then return nil end
  name = name:match("^([^%-]+ [^%-]+)%-") or name
  return (name:gsub("[%s%-]+", " "):lower())
end

local function nameOf(unit)
  local first, last = UnitName(unit)
  if secret(first) or secret(last) or not first or first == UNKNOWNOBJECT then return nil end
  return last and last ~= "" and (first .. " " .. last) or first
end

-- First name only, unless two people in the group share it.
local function short(name)
  local first, same = name:match("^%S+"), 0
  if key(first) == me:match("^%S+") then same = 1 end
  for k in pairs(roster) do if k:match("^%S+") == key(first) then same = same + 1 end end
  return same > 1 and name or first
end

local function count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end

-- Run fn once, `delay` seconds from now. Asking again while it waits keeps the earlier time.
local timers = {}
local function soon(id, delay, fn)
  local at, t = GetTime() + delay, timers[id]
  if t then
    if t.at <= at then return end
    t.handle:Cancel()
  end
  timers[id] = { at = at, handle = C_Timer.NewTimer(delay, function() timers[id] = nil fn() end) }
end

-- Last things that happened, saved with the settings, so a problem can be looked up after a /reload.
local function trace(what, id, more)
  local t = db.trace
  t[#t + 1] = date("%H:%M:%S ") .. what .. " " .. tostring(id) .. (more and " " .. more or "")
  if #t > 120 then table.remove(t, 1) end
end

local function flagged(id) return C_QuestLog.IsQuestFlaggedCompleted(id) end

---------------------------------------------------------------------------------------------------
-- sending: a small queue under the game's limit (a short burst, then about one message a second)
---------------------------------------------------------------------------------------------------
local queue, tokens, filledAt, held = {}, 8, 0, false
local RESULT = Enum and Enum.SendAddonMessageResult or {}

local function channel()
  if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
  if IsInRaid() then return "RAID" end
  return IsInGroup() and "PARTY" or nil
end

local hello
local function pump()
  local now, chan = GetTime(), channel()
  tokens, filledAt = math.min(8, tokens + (now - filledAt)), now
  if not chan then wipe(queue) return end
  if held and not C_ChatInfo.InChatMessagingLockdown() then   -- fights over: we may have missed things
    held = false
    hello("*")
    return
  end
  while queue[1] do
    if C_ChatInfo.InChatMessagingLockdown() then held = true break end
    if tokens < 1 then break end
    local r = C_ChatInfo.SendAddonMessage(PREFIX, queue[1], chan)
    if r == (RESULT.AddOnMessageLockdown or 11) then held = true break end
    if r == (RESULT.AddonMessageThrottle or 3) or r == (RESULT.ChannelThrottle or 8) then tokens = 0 break end
    tokens = tokens - 1
    table.remove(queue, 1)
  end
  if queue[1] or held then soon("pump", held and 5 or 1.2, pump) end
end

local function send(kind, body)
  if not channel() then return end
  local at = #queue + 1
  if kind == "A" or kind == "R" then   -- quest changes go ahead of the less urgent things still waiting
    while at > 1 and queue[at - 1]:sub(2, 2):find("[WDV]") do at = at - 1 end
  end
  table.insert(queue, at, PROTO .. kind .. ":" .. body)
  pump()
end

-- A newer copy replaces one still waiting to go out.
local function unqueue(kind)
  for i = #queue, 1, -1 do if queue[i]:sub(2, 2) == kind then table.remove(queue, i) end end
end

local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"
local function b36(n)
  local s = ""
  repeat local d = n % 36 s = DIGITS:sub(d + 1, d + 1) .. s n = (n - d) / 36 until n == 0
  return s
end

-- "4wN": quest ID in base 36, then N = the game won't let it be shared (C = class quest, from versions before 1.4).
local function pack(id) return b36(id) .. (C_QuestLog.IsPushableQuest(id) and "" or "N") end
local function unpackID(s)
  local n, flags = s:match("^(%w-)([CN]*)$")
  return n and tonumber(n, 36), flags
end

local function sendList(kind, items)
  unqueue(kind)
  local parts, cur = {}, ""
  for _, x in ipairs(items) do
    if #cur + #x > 215 then parts[#parts + 1] = cur cur = "" end
    cur = cur == "" and x or cur .. "," .. x
  end
  parts[#parts + 1] = cur
  for i, p in ipairs(parts) do send(kind, i .. ":" .. #parts .. ":" .. p) end
end

-- Who gave a quest and where, for quests the game won't let us share. Kept in the settings, shared with the group.
local told = {}
local function tellGiver(id)
  local g = db.npc[id]
  if g and dm and not told[id] and not C_QuestLog.IsPushableQuest(id) then
    told[id] = true
    send("W", b36(id) .. ":" .. g.w .. ":" .. g.n)
  end
end

local sentAt, leaving, recent = -100, {}, {}   -- recent: quests that left my log in the last minute
local function sendLog()
  if not (ready and dm) then return end
  for id, r in pairs(recent) do   -- say it again: whoever got it the first time ignores this
    if GetTime() - r.at > 60 then recent[id] = nil else send("R", r.text) end
  end
  local ids = {}
  for id in pairs(mine) do ids[#ids + 1] = pack(id) end
  sentAt = GetTime()
  sendList("L", ids)
  for id in pairs(mine) do tellGiver(id) end
end

-- Tell the other side which of their quests I already finished, so neither list calls those missing.
local lastDone
local function sendDone()
  if not (ready and dm) then return end
  local ids, had = {}, {}
  for k, p in pairs(peers) do
    if dm == me or k == dm then
      for id in pairs(p.q) do
        if not had[id] and not mine[id] and (myDone[id] or flagged(id)) then had[id] = true ids[#ids + 1] = b36(id) end
      end
    end
  end
  table.sort(ids)
  local text = table.concat(ids, ",")
  if text ~= lastDone then lastDone = text sendList("D", ids) end
end

local toldVersion = false
local checkAt, waiting = nil, {}   -- when the last full check started, and who still has to answer
local function rate() return dm ~= me and dm and peers[dm] and peers[dm].rate or db.rate end   -- hers counts for everyone
local function fast() return rate() < 1 end
local function full() return math.max(rate(), 10) end   -- comparing whole quest logs: messages are limited to about one a second
local function rateText(n) return n >= 300 and n / 60 .. " min" or n .. "s" end
local function online(k)
  local r = roster[k]
  return r and UnitIsConnected(r.unit)
end

-- want: "*" = everyone answer with your quest log, a name = only that player, "" = nobody
function hello(want)
  if not ready then return end
  if dm and (want == "*" and dm == me or want == dm) then   -- a full check of what I need
    checkAt = GetTime()
    for k in pairs(want == dm and { [dm] = 1 } or peers) do if peers[k] and online(k) then waiting[k] = true end end
  end
  unqueue("H")
  local d = db.dm
  send("H", want .. ":" .. myClass .. ":" .. (d and d.stamp or 0) .. ":" .. (d and table.concat(d.names, ";") or ""))
  if dm == me then
    unqueue("C")
    send("C", db.rate)
  end
  if not toldVersion then
    toldVersion = true
    send("V", VERSION)
  end
  sendLog()
end

---------------------------------------------------------------------------------------------------
-- the list: what doesn't match right now
---------------------------------------------------------------------------------------------------
local since, waits, loud, shown = {}, {}, {}, {}   -- per line: first seen, delay before showing, new alert (glows, sorts first), shown at
local notes, titles, asked, clicked = {}, {}, {}, {}
local testing = false
local draw, refresh, reopen

local function expect(k, wait, alert)
  if not since[k] then waits[k], loud[k] = wait, alert or nil end
end

local function titleOf(id)
  local t = mine[id] and mine[id].title or titles[id] or C_QuestLog.GetTitleForQuestID(id)
  if t and t ~= "" then return t end
  if not asked[id] then asked[id] = true C_QuestLog.RequestLoadQuestByID(id) end
  return "Quest " .. id
end

local function forClass(id, flags) return classOnly[id] or flags:find("C") end   -- someone's class quest

local function collect(add)
  if dm == me then
    local have, miss = {}, {}
    for k, p in pairs(peers) do
      if p.log and online(k) then
        for id, flags in pairs(p.q) do
          if not (mine[id] or leaving[id] or myDone[id] or forClass(id, flags) or flagged(id)) then
            have[id] = have[id] or {}
            table.insert(have[id], k)
          end
        end
        for id in pairs(mine) do
          if not (p.q[id] or p.done[id]) then
            miss[id] = miss[id] or {}
            table.insert(miss[id], k)
          end
        end
      end
    end
    for id, who in pairs(have) do add("theirs", id, who) end
    for id, who in pairs(miss) do add("mine", id, who) end
  elseif dm and peers[dm] and peers[dm].log then
    local p = peers[dm]
    for id, flags in pairs(p.q) do
      if not (mine[id] or leaving[id] or myDone[id] or forClass(id, flags) or flagged(id)) then add("took", id, { dm }) end
    end
    for id in pairs(mine) do
      if not (p.q[id] or p.done[id]) then add("dropped", id, { dm }) end
    end
    for id in pairs(char.took) do if mine[id] or not p.q[id] then char.took[id] = nil end end   -- these only change the wording
    for id in pairs(char.dropped) do if p.q[id] or not mine[id] then char.dropped[id] = nil end end
  end
  for id, n in pairs(notes) do
    if n.till > GetTime() then add("note", id, { n.who }, n.text) else notes[id] = nil end
  end
end

local function update()
  local now, list, seen, nextAt = GetTime(), {}, {}, nil
  local function later(at) nextAt = math.min(nextAt or at, at) end
  collect(function(kind, id, who, text)
    local k = kind .. ":" .. id
    seen[k] = true
    since[k] = since[k] or now
    local at = since[k] + math.min(waits[k] or 3, fast() and FAST or WAIT)
    if at > now then return later(at) end
    if not shown[k] then
      shown[k] = now
      if loud[k] then reopen() end
    end
    if kind == "note" then later(notes[id].till) end
    if not char.hidden[k] then
      table.sort(who)
      list[#list + 1] = { key = k, kind = kind, id = id, who = who, text = text, title = titleOf(id) }
    end
  end)
  for _, t in ipairs({ since, waits, loud, shown, clicked }) do
    for k in pairs(t) do if not seen[k] then t[k] = nil end end
  end
  local p = dm and dm ~= me and peers[dm]
  if dm and now - joinedAt > 15 and ((p and p.log) or (dm == me and next(peers))) then
    for k in pairs(char.hidden) do if not seen[k] then char.hidden[k] = nil end end   -- it matched again: forget the hide
  end
  for k, c in pairs(clicked) do if c.till > now then later(c.till) else clicked[k] = nil end end
  table.sort(list, function(a, b)   -- newest alerts first, then the quests most people share
    local x, y = loud[a.key] and shown[a.key] or 0, loud[b.key] and shown[b.key] or 0
    if x ~= y then return x > y end
    if #a.who ~= #b.who then return #a.who > #b.who end
    if a.title ~= b.title then return a.title < b.title end
    return a.key < b.key
  end)
  if nextAt then soon("refresh", math.max(0.1, nextAt - now), update) end
  draw(list)
end
function refresh() soon("refresh", 0.1, update) end

---------------------------------------------------------------------------------------------------
-- who is the DM
---------------------------------------------------------------------------------------------------
local function isEntry(k, entry)   -- entry is "first last", or just "first"
  return k == entry or (not entry:find(" ") and k:match("^%S+") == entry)
end

local function findDM()
  if not (db.dm and IsInGroup()) then return nil end
  for _, name in ipairs(db.dm.names) do
    local entry = key(name)
    if entry and isEntry(me, entry) then return me end
    for k in pairs(roster) do if entry and isEntry(k, entry) then return k end end
  end
end

local function updateDM()
  local was = dm
  dm = findDM()
  if dm == was then return end
  wipe(since) wipe(waits) wipe(loud) wipe(shown) wipe(notes)
  if was then wipe(char.took) wipe(char.dropped) wipe(char.hidden) end
  lastDone = nil
  if dm then soon("hello", 0.5, function() hello("*") end) end
  refresh()
end

local function dmNames() return db.dm and #db.dm.names > 0 and table.concat(db.dm.names, ", ") or nil end

local function saveDM(names, by, stamp)
  db.dm = { names = names, stamp = stamp or math.max(GetServerTime(), (db.dm and db.dm.stamp or 0) + 1) }
  say((dmNames() and "dungeon master is now " .. dmNames() or "dungeon master cleared") .. (by and " (by " .. by .. ")" or "") .. ".")
  updateDM()
end

---------------------------------------------------------------------------------------------------
-- receiving
---------------------------------------------------------------------------------------------------
local on = {}

function on.H(p, k, body)
  local want, class, stamp, names = body:match("^([^:]*):(%u*):(%d+):(.*)$")
  if not want then return end
  p.class = class
  stamp = tonumber(stamp)
  if stamp > (db.dm and db.dm.stamp or 0) then
    local list = {}
    for n in names:gmatch("[^;]+") do list[#list + 1] = n end
    saveDM(list, short(p.name), stamp)
  end
  if k == dm and want == "*" then checkAt = GetTime() end   -- she is checking everyone
  if want == "*" then lastDone = nil soon("done", 2, sendDone) end
  if want == "*" or want == me then soon("reply", 0.3 + math.random() * 1.2, function() hello("") end) end
end

-- Someone runs a newer version: say so once. The link is fixed above and never taken from a message.
local noticed = false
local function number(v)
  local a, b, c = v:match("^(%d%d?)%.(%d%d?)%.(%d%d?)$")
  return a and a * 10000 + b * 100 + c
end
function on.V(p, k, body)
  local theirs = number(body)
  if theirs and theirs > number(VERSION) and not noticed then
    noticed = true
    say("version " .. body .. " is out, you have " .. VERSION .. ". Get it at " .. PAGE)
  end
end

function on.C(p, k, body)   -- how often this player, as DM, wants a check
  local n = tonumber(body)
  if n and n >= FAST and n <= 3600 then p.rate = n refresh() end
end

function on.W(p, k, body)   -- who gives a quest that can't be shared
  local code, w, n = body:match("^(%w+):([^:]*):([^:|]+)$")
  local id = tonumber(code or "", 36)
  if id then db.npc[id] = { n = n:sub(1, 60), w = w:sub(1, 60) } end
end

local function readParts(p, slot, body, each)   -- lists can come in several messages
  local i, n, items = body:match("^(%d+):(%d+):(.*)$")
  i, n = tonumber(i), tonumber(n)
  if not i then return end
  if i == 1 then p[slot] = { got = 0, t = {} } end
  local b = p[slot]
  if not b or b.got ~= i - 1 then p[slot] = nil return end
  b.got = i
  for x in items:gmatch("[^,]+") do each(b.t, x) end
  if i == n then p[slot] = nil return b.t end
end

function on.L(p, k, body)
  local log = readParts(p, "partL", body, function(t, x)
    local id, flags = unpackID(x)
    if id then t[id] = flags end
  end)
  if not log then return end
  p.q, p.log, waiting[k] = log, true, nil
  if k == dm or dm == me then soon("done", 1, sendDone) end
end

function on.D(p, k, body)
  p.done = readParts(p, "partD", body, function(t, x)
    local id = tonumber(x, 36)
    if id then t[id] = true end
  end) or p.done
end

-- Every change carries the sender's quest count. If ours differs, a message got lost: ask for the whole log.
local function checkCount(p, k, n)
  if p.log and count(p.q) ~= tonumber(n) and GetTime() - (p.askedAt or -100) > 20 then
    p.askedAt = GetTime()
    soon("resync", 2, function() hello(k) end)
  end
end

function on.A(p, k, body)   -- took a quest
  local n, code, level, title = body:match("^(%d+):(%w+):(%-?%d+):(.*)$")
  local id, flags = unpackID(code or "")
  if not id then return end
  p.q[id], p.done[id], titles[id] = flags, nil, title
  checkCount(p, k, n)
  if forClass(id, flags) then return end
  if dm == me then
    if mine[id] then return end
    if flagged(id) or myDone[id] then
      soon("done", 0.5, sendDone)
      notes[id] = { who = k, till = GetTime() + NOTE, text = "took it. You already did this one." }
      expect("note:" .. id, 0)
    else expect("theirs:" .. id, WAIT, true) end
  elseif k == dm then
    char.dropped[id] = nil
    notes[id] = nil
    if mine[id] or flagged(id) then soon("done", 1, sendDone) return end
    char.took[id] = title
    expect("took:" .. id, WAIT, true)
  end
end

function on.R(p, k, body)   -- quest left the log: a = abandoned, t = turned in
  local n, code, why, title = body:match("^(%d+):(%w+):(%l):(.*)$")
  local id = tonumber(code or "", 36)
  if not id or p.log and not p.q[id] then return end   -- already know
  local class = forClass(id, p.q[id] or "")
  trace("got", id, k .. (why == "a" and " abandoned" or " turned in"))
  p.q[id], titles[id] = nil, title
  p.done[id] = why == "t" or nil
  checkCount(p, k, n)
  if class then return end
  if dm == me then
    if mine[id] then expect("mine:" .. id, 0) end
  elseif k == dm then
    char.took[id] = nil
    if why ~= "a" then return end
    if mine[id] then
      char.dropped[id] = title
      expect("dropped:" .. id, 0, true)
    else
      notes[id] = { who = k, till = GetTime() + NOTE, text = "abandoned it. You don't have it." }
      expect("note:" .. id, 0, true)
    end
  end
end

---------------------------------------------------------------------------------------------------
-- sharing
---------------------------------------------------------------------------------------------------
local shareLater, sharedAt = {}, -100

local share
local function shareNext()
  local id = next(shareLater)
  if id then shareLater[id] = nil share(id) end
end

function share(id)   -- offer one of my quests to the party (the game blocks this in combat)
  if not mine[id] or not IsInGroup() then return end
  if InCombatLockdown() then shareLater[id] = true return end
  if not C_QuestLog.IsPushableQuest(id) then return end
  local wait = sharedAt + 3 - GetTime()   -- one at a time: a second offer while the first is open fails
  if wait > 0 then shareLater[id] = true soon("share", wait, shareNext) return end
  sharedAt = GetTime()
  local index, selected = C_QuestLog.GetLogIndexForQuestID(id), C_QuestLog.GetSelectedQuest()
  if index then
    C_QuestLog.SetSelectedQuest(id)
    QuestLogPushQuest(index)
    C_QuestLog.SetSelectedQuest(selected)
  end
  if next(shareLater) then soon("share", 3, shareNext) end
end

function on.S(p, k, body)   -- someone clicked a line and wants a quest I have
  local code, who = body:match("^(%w+):(.*)$")
  local id = tonumber(code or "", 36)
  if id and who == me then share(id) end
end

-- The DM abandoned this one and I still have it.
local function droppedByDM(e) return e.kind == "dropped" and char.dropped[e.id] and mine[e.id] and true end

local turn = 0
local function clickRow(e)
  local text
  if e.kind == "note" or testing then return end
  if mine[e.id] then
    text = not C_QuestLog.IsPushableQuest(e.id) and (droppedByDM(e) and "This one can't be shared." or "Can't be shared. Use the skull by the quest giver.")
      or InCombatLockdown() and "Will offer it after combat." or "Offered to the party."
    share(e.id)
  else
    local can = {}
    for _, k in ipairs(e.who) do
      local p = peers[k]
      if p and p.q[e.id] and not p.q[e.id]:find("N") then can[#can + 1] = k end
    end
    turn = turn + 1
    local k = can[turn % math.max(1, #can) + 1]
    text = k and "Asked " .. short(peers[k].name) .. " to share it." or "This one can't be shared."
    if k then send("S", b36(e.id) .. ":" .. k) end
  end
  clicked[e.key] = { text = text, till = GetTime() + 6 }
  refresh()
end

local function abandonToo(e)   -- same steps as the game's own Abandon button. The line goes once the quest has left my log.
  local id, selected = e.id, C_QuestLog.GetSelectedQuest()
  if not C_QuestLog.CanAbandonQuest(id) then
    clicked[e.key] = { text = "The game won't let you abandon this one.", till = GetTime() + 6 }
    return refresh()
  end
  C_QuestLog.SetSelectedQuest(id)
  C_QuestLog.SetAbandonQuest()
  if C_QuestLog.GetAbandonQuest() == id then C_QuestLog.AbandonQuest() end   -- never a different quest
  C_QuestLog.SetSelectedQuest(selected)
end

---------------------------------------------------------------------------------------------------
-- my own quest log
---------------------------------------------------------------------------------------------------
local giver   -- the quest window that is open: { id, n = NPC, w = where }
local fresh, gone, abandoned, turnedIn, doneBefore, missing = {}, {}, {}, {}, {}, {}

local function byButton(id) return abandoned[id] and GetTime() - abandoned[id] < 10 end   -- I clicked Abandon just now

local function readQuests()
  local log, header = {}, nil
  for i = 1, (C_QuestLog.GetNumQuestLogEntries()) do
    local q = C_QuestLog.GetInfo(i)
    if q and q.isHeader then header = q.title
    elseif q and q.questID > 0 and not (q.isHidden or q.isTask or q.isBounty or q.isInternalOnly)
      and not (classOnly[q.questID] or header == className) then   -- class quests new since the list was made sit under the class name
      log[q.questID] = { title = q.title, level = q.level }
    end
  end
  return log
end

local function took(id)
  local q = mine[id]
  fresh[id], myDone[id], turnedIn[id], abandoned[id], recent[id] = nil, nil, nil, nil, nil
  doneBefore[id] = flagged(id) or nil
  trace("took", id)
  if giver and giver.id == id then db.npc[id], told[id] = { n = giver.n, w = giver.w }, nil end
  if dm then
    send("A", count(mine) + count(leaving) .. ":" .. pack(id) .. ":" .. q.level .. ":" .. q.title:sub(1, 150))
    tellGiver(id)
    if dm == me then expect("mine:" .. id, C_QuestLog.IsPushableQuest(id) and WAIT or 2, true)   -- can't share: show the skull while she's still there
    else expect("dropped:" .. id, WAIT) end
  end
end

-- The game can report a turn-in late or not at all, so: abandoned if the abandon button was used,
-- otherwise turned in if the quest is flagged completed now (or was before, for repeatable quests).
local function settle(id)
  local q = leaving[id]
  if not q then return end
  leaving[id] = nil
  local dropped = byButton(id) or not (turnedIn[id] or doneBefore[id] or flagged(id))
  trace(dropped and "abandoned" or "turned in", id, byButton(id) and "button" or "")
  myDone[id] = not dropped or nil
  abandoned[id], turnedIn[id], doneBefore[id] = nil, nil, nil
  if dm then
    local text = count(mine) + count(leaving) .. ":" .. b36(id) .. ":" .. (dropped and "a" or "t") .. ":" .. q.title:sub(1, 150)
    recent[id] = { at = GetTime(), text = text }
    send("R", text)
    expect((dm == me and "theirs:" or "took:") .. id, 0)
  end
  refresh()
end

local function lose(id)   -- a quest left my log. Known abandon: tell everyone now. Otherwise wait a second for a turn-in.
  local q = mine[id]
  if not q then return end
  mine[id], missing[id], fresh[id], gone[id], leaving[id] = nil, nil, nil, GetTime(), q
  if byButton(id) then settle(id)
  else C_Timer.After(1, function() if leaving[id] == q then settle(id) end end) end
  refresh()
end

local function rescan()
  local now, log, changed, resend = GetTime(), readQuests(), false, false
  for id, at in pairs(gone) do   -- the game can still list a quest for a moment after it is gone
    if now - at > 5 then gone[id] = nil else log[id] = nil end
  end
  for id, q in pairs(log) do
    missing[id] = nil
    if mine[id] then mine[id] = q
    else
      changed = true
      settle(id)
      mine[id] = q
      if fresh[id] then took(id) else doneBefore[id] = flagged(id) or nil resend = true end
    end
  end
  for id, at in pairs(fresh) do if now - at > 8 then fresh[id] = nil end end   -- bonus areas never reach the log
  local out, again = {}, next(fresh) ~= nil
  for id in pairs(mine) do
    if not log[id] and not C_QuestLog.IsOnQuest(id) then
      missing[id] = missing[id] or now
      out[#out + 1] = id
    end
    if byButton(id) then again = true end
  end
  for _, id in ipairs(out) do   -- gone without the game saying so
    local age = now - missing[id]
    if byButton(id) or (#out <= 3 and next(log) and age >= 1) then lose(id)
    elseif age > 15 then mine[id], missing[id], resend = nil, nil, true   -- many at once = a loading screen, unless it lasts
    else again = true end
  end
  if again then soon("scan", 0.3, rescan) end
  if resend then soon("log", 1, sendLog) end
  if changed or resend then
    soon("done", 1, sendDone)
    refresh()
  end
end

local function start()   -- the quest log is there: read it and say hello
  if ready then return end
  ready = true
  mine = readQuests()
  for id in pairs(mine) do doneBefore[id] = flagged(id) or nil end
  wipe(fresh)
  if IsInGroup() then hello("*") end
  refresh()
end

-- Every second while grouped (twice a second in town): compare my log with what I told the others, and start the full check when it is due.
local foot
local function tick()
  if not grouped then return end
  soon("tick", fast() and FAST or 1, tick)
  if ready then rescan() end
  if ready and dm and not held then
    local since = GetTime() - (checkAt or -100)
    if dm == me then if since >= full() then hello("*") end
    elseif since >= full() + 5 and online(dm) and peers[dm] then hello(dm) end   -- she leads; this is the backup
  end
  foot()
end

---------------------------------------------------------------------------------------------------
-- the group
---------------------------------------------------------------------------------------------------
local function readGroup()
  local now, new, unknown = GetTime(), {}, false
  if not IsInGroup() then
    if grouped or now - joinedAt > 20 then wipe(char.took) wipe(char.dropped) wipe(char.hidden) end
    grouped, dm, lastDone, held, checkAt = false, nil, nil, false, nil
    for _, t in ipairs({ peers, waiting, recent, roster, queue, since, waits, loud, shown, notes, clicked, shareLater }) do wipe(t) end
    return refresh()
  end
  local raid, n = IsInRaid(), GetNumGroupMembers()
  for i = 1, raid and n or n - 1 do
    local unit = (raid and "raid" or "party") .. i
    if UnitExists(unit) then
      local name = nameOf(unit)
      if not name then unknown = true
      elseif key(name) ~= me then new[key(name)] = { name = name, unit = unit } end
    end
  end
  local joined = false
  for k in pairs(new) do if not roster[k] then joined = true end end
  if unknown then   -- names still loading, or hidden by the client: keep who we knew
    for k, r in pairs(roster) do new[k] = new[k] or r end
    soon("group", 3, readGroup)
  else
    for k in pairs(peers) do if not new[k] then peers[k], waiting[k] = nil, nil end end
  end
  roster = new
  if joined then wipe(told) toldVersion = false end
  if not grouped then
    grouped, joinedAt = true, now
    soon("tick", 1, tick)
    soon("hello", 1, function() hello("*") end)
    soon("nodm", 30, function()
      if dm and dm ~= me and not peers[dm] and online(dm) then
        say(short(roster[dm].name) .. " isn't running Quest DM, so nobody gets alerts.")
      end
    end)
  elseif joined and dm then   -- in case the newcomer's hello got lost
    soon("late", 4 + math.random() * 2, function() if GetTime() - sentAt > 5 then hello("") end end)
  end
  updateDM()
  refresh()
end

---------------------------------------------------------------------------------------------------
-- the list on screen
---------------------------------------------------------------------------------------------------
local F, rows, scroll, entries, closed = nil, {}, 0, {}, false
function reopen() closed = false end   -- a new alert brings a closed box back
local COLOR = { theirs = { .9, .3, .25 }, mine = { 1, .82, 0 }, took = { .3, .65, 1 }, dropped = { 1, .5, .1 }, note = { .6, .6, .6 } }

local function people(who)
  local t = {}
  for i, k in ipairs(who) do
    if i > 3 then t[#t + 1] = "+" .. (#who - 3) break end
    t[#t + 1] = testing and k or short((roster[k] or peers[k] or { name = k }).name)
  end
  return table.concat(t, ", ")
end

-- Nobody on this line can share the quest.
local function locked(e)
  if e.kind == "note" or testing or droppedByDM(e) then return false end
  if mine[e.id] then return not C_QuestLog.IsPushableQuest(e.id) end
  for _, k in ipairs(e.who) do
    local flags = peers[k] and peers[k].q[e.id]
    if flags and not flags:find("N") then return false end
  end
  return true
end

local function describe(e, full)
  if clicked[e.key] and not full then return clicked[e.key].text end
  local who, g = people(e.who), db.npc[e.id]
  if not full and locked(e) then
    if not mine[e.id] then return g and "Get it from " .. g.n .. ", " .. g.w or who .. " has it. Can't be shared." end
    if not char.dropped[e.id] then return (e.kind == "mine" and "Missing: " .. who or who .. " doesn't have it") .. ". Can't be shared." end
  end
  if e.kind == "theirs" then return who .. (#e.who > 1 and " have it. You don't." or " has it. You don't.")
  elseif e.kind == "mine" then return "Missing: " .. who
  elseif e.kind == "took" then return who .. (char.took[e.id] and " took it. You don't have it." or " has it. You don't.")
  elseif e.kind == "dropped" then return (char.dropped[e.id] or testing) and who .. " dropped it. Right-click: abandon" or "You have it. " .. who .. " doesn't."
  end
  return who .. " " .. e.text
end

local function tip(row)
  local e = row.e
  if not e then return end
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  GameTooltip:SetText(e.title, 1, .82, 0)
  GameTooltip:AddLine(describe(e, true), 1, 1, 1, true)
  if locked(e) then
    local g = db.npc[e.id]
    GameTooltip:AddLine("Can't be shared." .. (g and " Quest giver: " .. g.n .. ", " .. g.w or ""), 1, .6, .4, true)
  elseif e.kind ~= "note" then
    local ask = not mine[e.id] and people(e.who) or nil
    GameTooltip:AddLine("Left-click: " .. (ask and "ask " .. ask .. " to share it" or "share it with the party"), .6, .8, 1)
  end
  if droppedByDM(e) then
    GameTooltip:AddLine("Right-click: abandon it too", 1, .5, .3)
    GameTooltip:AddLine("Shift + right-click: hide this line", .6, .8, 1)
  else GameTooltip:AddLine("Right-click: hide this line", .6, .8, 1) end
  GameTooltip:Show()
end

local function hide(e)
  char.hidden[e.key] = true
  if e.kind == "note" then notes[e.id] = nil end
end

local function newRow(i)
  local r = CreateFrame("Button", nil, F)
  r:SetHeight(ROW)
  r:SetPoint("TOPLEFT", F, "TOPLEFT", 0, -HEAD - (i - 1) * ROW)
  r:SetPoint("TOPRIGHT", F, "TOPRIGHT", 0, -HEAD - (i - 1) * ROW)
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r.strip = r:CreateTexture(nil, "ARTWORK")
  r.strip:SetPoint("TOPLEFT", r, "TOPLEFT", 0, -1)
  r.strip:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, 1)
  r.strip:SetWidth(3)
  r.title = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  r.title:SetPoint("TOPLEFT", r, "TOPLEFT", 9, -3)
  r.title:SetPoint("TOPRIGHT", r, "TOPRIGHT", -6, -3)
  r.sub = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.sub:SetPoint("TOPLEFT", r, "TOPLEFT", 9, -18)
  r.sub:SetPoint("TOPRIGHT", r, "TOPRIGHT", -6, -18)
  for _, s in ipairs({ r.title, r.sub }) do s:SetJustifyH("LEFT") s:SetWordWrap(false) end
  local hl = r:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints(r)
  hl:SetColorTexture(1, 1, 1, .08)
  r.glow = r:CreateTexture(nil, "BORDER")
  r.glow:SetAllPoints(r)
  r.glow:SetColorTexture(1, .82, 0, .22)
  r.glow:SetAlpha(0)
  r.fade = r.glow:CreateAnimationGroup()
  local a = r.fade:CreateAnimation("Alpha")
  a:SetFromAlpha(1)
  a:SetToAlpha(0)
  a:SetDuration(4)
  r:SetScript("OnClick", function(self, button)
    if button == "RightButton" then
      if testing then return end
      if droppedByDM(self.e) and not IsShiftKeyDown() then abandonToo(self.e) else hide(self.e) refresh() end
    else clickRow(self.e) end
  end)
  r:SetScript("OnEnter", tip)
  r:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return r
end

-- Skull buttons. The game only lets a real click on a "secure" button place a marker, and it locks such buttons in combat,
-- so they float over the rows instead of being part of the box, and are put away while fighting.
local skulls, dragging = {}, false
local function placeSkulls()
  if InCombatLockdown() then return end
  for i, r in ipairs(rows) do
    local b = skulls[i]
    if F:IsShown() and r:IsShown() and r.locked and not dragging then
      local g = db.npc[r.e.id]
      b.e, b.npc = r.e, g and g.n
      b:SetAttribute("macrotext", g and "/cleartarget\n/targetexact " .. g.n .. "\n/tm !8" or "/tm !8")
      b:ClearAllPoints()
      b:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", r:GetRight() - UIParent:GetLeft() - 28, r:GetBottom() - UIParent:GetBottom() + 5)
      b:Show()
    else b:Hide() end
  end
end

local function newSkull()
  local b = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
  b:SetSize(22, 22)
  b:SetFrameStrata("MEDIUM")
  b:RegisterForClicks("AnyUp", "AnyDown")
  b:SetAttribute("type", "macro")
  local icon = b:CreateTexture(nil, "ARTWORK")
  icon:SetAllPoints(b)
  icon:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_8")
  b:SetScript("PostClick", function(self, _, down)
    if down then return end
    local target = nameOf("target")
    clicked[self.e.key] = { till = GetTime() + 6, text = not target and (self.npc and "Too far from " .. self.npc .. "." or "Target the quest giver first.")
      or "Skull is on " .. target .. "." }
    refresh()
  end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Mark the quest giver", 1, .82, 0)
    GameTooltip:AddLine(self.npc and "Click near " .. self.npc .. " to put a skull on them." or "Target the quest giver, then click to put a skull on them.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  b:Hide()
  return b
end

local function headButton(text, x, fn)
  local b = CreateFrame("Button", nil, F)
  b:SetSize(18, HEAD)
  b:SetPoint("TOPRIGHT", F, "TOPRIGHT", x, 0)
  b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  b.text:SetPoint("CENTER", b, "CENTER", 0, 0)
  b.text:SetText(text)
  b:SetScript("OnClick", fn)
  return b
end

local function place()
  F:ClearAllPoints()
  if db.pos then F:SetPoint("TOPLEFT", UIParent, "TOPLEFT", db.pos[1], db.pos[2])
  else F:SetPoint("LEFT", UIParent, "LEFT", 20, 80) end
end

-- Bottom line: a spinner while checking, otherwise when the next check is.
function foot()
  if not F or not F:IsShown() then return end
  local now, text, spin = GetTime(), nil, false
  if testing then text = "Next check in " .. rateText(rate())
  elseif held then text = "Paused during the boss fight"
  elseif dm ~= me and not (peers[dm] and peers[dm].log) then text, spin = "Waiting for " .. short(roster[dm] and roster[dm].name or "her"), true
  elseif fast() then text, spin = "In town: checking twice a second", true
  elseif checkAt and (now - checkAt < 1.5 or (next(waiting) and now - checkAt < math.min(6, rate() - 1))) then text, spin = "Checking quests...", true
  else
    wipe(waiting)
    local left = math.max(1, math.ceil((checkAt or now) + rate() - now))
    text = "Next check in " .. (left > 90 and math.ceil(left / 60) .. " min" or left .. "s")
  end
  F.status:SetText(text)
  F.spinner:SetShown(spin)
  if spin ~= F.spinning then
    F.spinning = spin
    if spin then F.spin:Play() else F.spin:Stop() end
  end
  F.status:SetPoint("LEFT", F.foot, "LEFT", spin and 24 or 9, 0)
end

local settings
local function build()
  F = CreateFrame("Frame", "QuestDMFrame", UIParent)
  F:SetSize(WIDTH, HEAD)
  F:SetFrameStrata("LOW")
  F:SetClampedToScreen(true)
  F:SetMovable(true)
  F:EnableMouse(true)
  F:EnableMouseWheel(true)
  F:SetScript("OnMouseWheel", function(_, delta) scroll = scroll - delta draw(entries) end)
  local bg = F:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(F)
  bg:SetColorTexture(.05, .05, .06, .72)
  F.head = CreateFrame("Button", nil, F)
  F.head:SetPoint("TOPLEFT", F, "TOPLEFT", 0, 0)
  F.head:SetPoint("TOPRIGHT", F, "TOPRIGHT", -54, 0)
  F.head:SetHeight(HEAD)
  F.head:RegisterForDrag("LeftButton")
  F.head:SetScript("OnDragStart", function()
    dragging = true
    placeSkulls()
    F:StartMoving()
  end)
  F.head:SetScript("OnDragStop", function()
    F:StopMovingOrSizing()
    F:SetUserPlaced(false)
    db.pos = { F:GetLeft() - UIParent:GetLeft(), F:GetTop() - UIParent:GetTop() }
    place()
    dragging = false
    placeSkulls()
  end)
  F.label = F.head:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  F.label:SetPoint("LEFT", F.head, "LEFT", 7, 0)
  F.fold = headButton("-", -18, function() db.folded = not db.folded draw(entries) end)
  F.gear = headButton("", -36, function() settings() end)
  F.gear.icon = F.gear:CreateTexture(nil, "ARTWORK")
  F.gear.icon:SetTexture("Interface\\WorldMap\\GEAR_64GREY")
  F.gear.icon:SetSize(12, 12)
  F.gear.icon:SetPoint("CENTER", F.gear, "CENTER", 0, 0)
  F.close = headButton("x", 0, function()
    if testing then testing = false
    else
      closed = true
      say("box closed. It comes back with the next alert, or type /qdm show")
    end
    refresh()
  end)
  F.foot = CreateFrame("Button", nil, F)   -- click = check now
  F.foot:SetHeight(FOOT)
  F.foot:SetPoint("BOTTOMLEFT", F, "BOTTOMLEFT", 0, 0)
  F.foot:SetPoint("BOTTOMRIGHT", F, "BOTTOMRIGHT", 0, 0)
  F.foot:SetScript("OnClick", function()
    if dm and not testing and GetTime() - (checkAt or -100) > 5 then hello(dm == me and "*" or dm) foot() end
  end)
  F.spinner = F.foot:CreateTexture(nil, "ARTWORK")
  F.spinner:SetTexture("Interface\\Buttons\\UI-RefreshButton")
  F.spinner:SetSize(13, 13)
  F.spinner:SetPoint("LEFT", F.foot, "LEFT", 7, 0)
  F.spin = F.spinner:CreateAnimationGroup()
  F.spin:SetLooping("REPEAT")
  local turnAround = F.spin:CreateAnimation("Rotation")
  turnAround:SetDegrees(-360)
  turnAround:SetDuration(1)
  F.status = F.foot:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  F.more = F.foot:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  F.more:SetPoint("RIGHT", F.foot, "RIGHT", -7, 0)
  for i = 1, MAX_ROWS do rows[i], skulls[i] = newRow(i), newSkull() end
  place()
  F:Hide()
end

-- Settings window: the gear on the box, or /qdm options
local S
local function drawSettings()
  if not S or not S:IsShown() then return end
  local allowed = dm == me or not dm
  for n, b in pairs(S.rates) do
    local on = n == rate()
    if on then b.bg:SetColorTexture(.6, .46, 0, 1) else b.bg:SetColorTexture(.22, .22, .25, .9) end
    b:SetAlpha((allowed or on) and 1 or .35)
  end
  S.note:SetText(allowed and (fast() and "For town. New quests show right away." or "0.5s is for picking up quests in town.") or short(roster[dm].name) .. " picks this for the group.")
end

function settings()
  if S and S:IsShown() then S:Hide() return end
  if not S then
    S = CreateFrame("Frame", nil, UIParent)
    S:SetSize(WIDTH, 92)
    S:SetFrameStrata("DIALOG")
    S:SetClampedToScreen(true)
    S:EnableMouse(true)
    local bg = S:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(S)
    bg:SetColorTexture(.05, .05, .06, .95)
    local title = S:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    title:SetPoint("TOPLEFT", S, "TOPLEFT", 8, -6)
    title:SetText("Quest DM settings")
    local ask = S:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ask:SetPoint("TOPLEFT", S, "TOPLEFT", 8, -26)
    ask:SetText("Check everyone's quests every:")
    local x = CreateFrame("Button", nil, S)
    x:SetSize(18, HEAD)
    x:SetPoint("TOPRIGHT", S, "TOPRIGHT", 0, 0)
    x.text = x:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    x.text:SetPoint("CENTER", x, "CENTER", 0, 0)
    x.text:SetText("x")
    x:SetScript("OnClick", function() S:Hide() end)
    S.rates = {}
    for i, n in ipairs(RATES) do
      local b = CreateFrame("Button", nil, S)
      b:SetSize(71, 20)
      b:SetPoint("TOPLEFT", S, "TOPLEFT", 8 + (i - 1) * 76, -43)
      b.bg = b:CreateTexture(nil, "ARTWORK")
      b.bg:SetAllPoints(b)
      b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      b.text:SetPoint("CENTER", b, "CENTER", 0, 0)
      b.text:SetText(rateText(n))
      b:SetScript("OnClick", function()
        if dm and dm ~= me then return end
        db.rate = n
        if dm then hello("*") end   -- tells the group, and starts the first one now
        soon("tick", FAST, tick)
        refresh()
        drawSettings()
        foot()
      end)
      S.rates[n] = b
    end
    S.note = S:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    S.note:SetPoint("BOTTOMLEFT", S, "BOTTOMLEFT", 8, 8)
  end
  S:ClearAllPoints()
  if F:IsShown() then S:SetPoint("TOPLEFT", F, "TOPRIGHT", 4, 0) else S:SetPoint("CENTER", UIParent, "CENTER", 0, 100) end
  S:Show()
  drawSettings()
end

local SAMPLE = {
  { key = "t1", kind = "theirs", id = 1, who = { "Anna", "Ben" }, title = "The Defias Brotherhood" },
  { key = "t2", kind = "mine", id = 2, who = { "Ben" }, title = "Red Silk Bandanas" },
  { key = "t3", kind = "took", id = 3, who = { "Clara" }, title = "Collecting Memories" },
  { key = "t4", kind = "dropped", id = 4, who = { "Clara" }, title = "Underground Assault" },
}

function draw(list)
  if testing then list = SAMPLE end
  entries = list
  local n, open = #list, not db.folded
  scroll = math.max(0, math.min(scroll, n - MAX_ROWS))
  if not testing and (closed or not dm) then F:Hide() placeSkulls() return end   -- up the whole time while grouped with the DM
  local hidden = count(char.hidden)
  if testing then F.label:SetText("Quest DM test: " .. n)
  elseif n > 0 then F.label:SetText("Quests out of sync: " .. n)
  elseif dm == me and not next(peers) then F.label:SetText("No one else has Quest DM on")
  elseif dm ~= me and not (peers[dm] and peers[dm].log) then F.label:SetText("No quest list from " .. short(roster[dm] and roster[dm].name or "her") .. " yet")
  else F.label:SetText("|cff66dd66Quests in sync|r" .. (hidden > 0 and " (" .. hidden .. " hidden)" or "")) end
  F.fold.text:SetText(open and "-" or "+")
  for i, r in ipairs(rows) do
    local e = open and list[i + scroll] or nil
    r.e = e
    if e then
      r.locked = locked(e)
      r.title:SetPoint("TOPRIGHT", r, "TOPRIGHT", r.locked and -32 or -6, -3)   -- room for the skull
      r.sub:SetPoint("TOPRIGHT", r, "TOPRIGHT", r.locked and -32 or -6, -18)
      r.title:SetText(e.title)
      r.sub:SetText(describe(e))
      r.strip:SetColorTexture(unpack(COLOR[e.kind]))
      if r.key ~= e.key then r.fade:Stop() end
      if loud[e.key] and GetTime() - shown[e.key] < .5 then r.fade:Play() end
      r.key = e.key
      r:Show()
    else r.key = nil r:Hide() end
  end
  local extra = open and n - MAX_ROWS or 0
  F.more:SetText(extra > 0 and extra .. " more, scroll" or "")
  F:SetHeight(HEAD + (open and math.min(n, MAX_ROWS) * ROW or 0) + FOOT)
  F:Show()
  foot()
  drawSettings()
  placeSkulls()
end

---------------------------------------------------------------------------------------------------
-- commands
---------------------------------------------------------------------------------------------------
local function status()
  local names = dmNames()
  say(names and "dungeon master: " .. (dm == me and "you" or dm and roster[dm].name .. " (here)" or names .. (IsInGroup() and " (not in this group)" or ""))
    or "no dungeon master yet. Target her and type /qdm set")
  if IsInGroup() then
    local yes, no = {}, {}
    for k, r in pairs(roster) do table.insert(peers[k] and yes or no, short(r.name)) end
    table.sort(yes) table.sort(no)
    if #yes > 0 then say("running it: " .. table.concat(yes, ", ")) end
    if #no > 0 then say("not running it: " .. table.concat(no, ", ")) end
  end
  say("version " .. VERSION .. ", updates: " .. PAGE)
  say("/qdm set (target or name), /qdm alt (add her alt), /qdm clear, /qdm options, /qdm show, /qdm test, /qdm reset")
end

local function pick(text)   -- a typed name, or the target
  if text:lower() == "me" then return nameOf("player") end
  if text ~= "" then
    for k, r in pairs(roster) do if isEntry(k, key(text)) then return r.name end end
    return (text:gsub("[:;|]", ""):sub(1, 40))
  end
  return UnitIsPlayer("target") and nameOf("target") or nil
end

local function command(input)
  local word, rest = strtrim(input or ""):match("^(%S*)%s*(.-)$")
  word = word:lower()
  if word == "set" or word == "alt" then
    local name = pick(rest)
    if not name then return say("target her first, or type her name: /qdm " .. word .. " First Last") end
    local names = {}
    if word == "alt" and db.dm then
      for _, n in ipairs(db.dm.names) do if key(n) ~= key(name) then names[#names + 1] = n end end
    end
    names[#names + 1] = name
    if #table.concat(names, ";") > 205 then return say("her list is full, no room for " .. name .. ".") end   -- must fit in one message
    saveDM(names)
    soon("hello", 0.5, function() hello("*") end)
  elseif word == "clear" then
    saveDM({})
    soon("hello", 0.5, function() hello("*") end)
  elseif word == "test" then
    testing = not testing
    if testing then db.folded = false say("sample list on. Drag it by the top bar. /qdm test again to close it.") end
    update()
  elseif word == "options" or word == "settings" then settings()
  elseif word == "show" then
    closed, db.folded = false, false
    wipe(char.hidden)
    refresh()
    if not dm then say("the box shows when you're grouped with the dungeon master. /qdm test to see it now.") end
  elseif word == "reset" then
    db.pos = nil
    place()
  else status() end
end

---------------------------------------------------------------------------------------------------
-- events
---------------------------------------------------------------------------------------------------
local events = CreateFrame("Frame")
local E = {}

function E.PLAYER_LOGIN()
  QuestDMDB, QuestDMChar = QuestDMDB or {}, QuestDMChar or {}
  db, char = QuestDMDB, QuestDMChar
  db.sound, db.trace = nil, db.trace or {}
  if db.rate ~= FAST and db.rate ~= 300 then db.rate = RATE end   -- the choices before 1.4 were different
  db.npc = db.npc or {}
  for _, t in ipairs({ "took", "dropped", "hidden" }) do char[t] = char[t] or {} end
  local stamp = tonumber(QuestDM_PresetStamp) or 1
  if type(QuestDM_Preset) == "table" and QuestDM_Preset[1] and (not db.dm or db.dm.stamp <= stamp) then
    db.dm = { names = { unpack(QuestDM_Preset) }, stamp = stamp }
  end
  me, joinedAt = key(nameOf("player")), GetTime()
  className, myClass = UnitClass("player")
  C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
  hooksecurefunc(C_QuestLog, "SetAbandonQuest", function() abandoned.next = C_QuestLog.GetAbandonQuest() end)
  hooksecurefunc(C_QuestLog, "AbandonQuest", function()
    local id = abandoned.next
    if id then
      abandoned[id], abandoned.next = GetTime(), nil
      soon("scan", 0.3, rescan)   -- keeps looking until it is really gone, even if the game sends no event
    end
  end)
  build()
  SLASH_QUESTDM1 = "/qdm"
  SlashCmdList.QUESTDM = command
  soon("group", 2, readGroup)
  C_Timer.After(8, start)   -- an empty quest log never sends an update
end

function E.GROUP_ROSTER_UPDATE() soon("group", 0.5, readGroup) end
function E.GROUP_LEFT() soon("group", 0.5, readGroup) end
function E.UNIT_CONNECTION() refresh() end
function E.PLAYER_REGEN_DISABLED() for _, b in ipairs(skulls) do b:Hide() end end   -- last moment they can be touched
function E.PLAYER_REGEN_ENABLED()
  shareNext()
  refresh()
end
function E.QUEST_DETAIL()   -- a quest is being offered: remember by whom
  local name = UnitExists("questnpc") and not UnitIsPlayer("questnpc") and nameOf("questnpc")
  if not name then giver = nil return end
  local map = C_Map.GetBestMapForUnit("player")
  local pos = map and C_Map.GetPlayerMapPosition(map, "player")
  local w = GetZoneText()
  if pos then
    local x, y = pos:GetXY()
    w = ("%s %d, %d"):format(w, x * 100, y * 100)
  end
  giver = { id = GetQuestID(), n = name:gsub("[:|]", ""), w = w:gsub("[:|]", "") }
end
function E.ADDON_RESTRICTION_STATE_CHANGED()   -- fires around boss fights; addon messages may stop, both ways
  soon("lock", 1, function()
    if grouped and C_ChatInfo.InChatMessagingLockdown() then held = true end
    pump()
  end)
end
function E.QUEST_DATA_LOAD_RESULT(id) if asked[id] then refresh() end end

function E.QUEST_LOG_UPDATE()
  if ready then soon("scan", 0.3, rescan)
  elseif C_QuestLog.GetNumQuestLogEntries() > 0 then soon("start", 1.5, start) end
end
function E.QUEST_ACCEPTED(id)
  if not ready or classOnly[id] then return end
  if mine[id] then settle(id) end
  fresh[id], gone[id] = GetTime(), nil
  soon("scan", 0.1, rescan)
end
function E.QUEST_REMOVED(id) if ready then lose(id) end end   -- the game says it is gone: no need to look at the log
function E.QUEST_TURNED_IN(id) turnedIn[id], abandoned[id] = true, nil end

local GROUP_CHANNELS = { PARTY = true, RAID = true, INSTANCE_CHAT = true }
function E.CHAT_MSG_ADDON(prefix, text, chan, sender)
  if secret(prefix) or prefix ~= PREFIX or secret(text) or not GROUP_CHANNELS[chan] then return end
  local k = key(sender)
  if not (k and me) or k == me then return end
  local proto, kind, body = text:match("^(%d+)(%u):(.*)$")
  if proto ~= PROTO or not on[kind] then return end
  peers[k] = peers[k] or { name = roster[k] and roster[k].name or sender, class = "", q = {}, done = {} }
  on[kind](peers[k], k, body)
  refresh()
end

events:SetScript("OnEvent", function(_, event, ...) E[event](...) end)
for event in pairs(E) do events:RegisterEvent(event) end
