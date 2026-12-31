-- Quest DM (WoW Forever): keeps the party's quests in step with one main player, the dungeon master (DM).
-- Everyone in the group runs it. The copies talk through hidden addon messages, and only while grouped.
--   DM's screen:     quests someone in the party is on and she isn't, and quests she is on that someone is missing.
--   Everyone else's: the same against the DM: quests she has that you don't, and quests you have that she doesn't.
-- Only the DM hands out arrows: she clicks a quest, and whoever can't get it by sharing (can't be shared, an earlier quest is
-- missing, too far away) gets a numbered TomTom waypoint to the quest giver, with the arrow on the first. Without TomTom: the
-- game's own map pin. Arrow messages from anyone else are ignored, and the group's markers are never used.
-- One entry per quest, with the names of everyone it's about underneath. It goes away by itself once the quests match. Left-click shares the quest, right-click hides the line.
-- Alt + click only looks: it opens the quest in the journal, to see what it is before asking for it. It does nothing else.
-- The box stretches by its bottom right corner (width, and how many quests show), scrolls with a bar or the mouse wheel, and can
-- stay at full height or show one line per quest.
-- On a quest the DM abandoned, right-click abandons yours too (shift + right-click hides the line).
-- That click is the only thing that ever abandons a quest. It never turns one in, and never types in chat.
-- Everyone but the DM accepts quests she has by themselves, from an NPC or a share (settings or /qdm auto; hold Shift to skip).
-- Quests only some classes can do never show, for anyone. Visual only: no sound.
-- Changes go out the moment they happen; on top of that whole quest logs are compared every so often. Everyone picks how often for
-- their own box. When the DM checks, everyone answers right away, whatever they picked.
-- Every switch and command is under Options > AddOns, the main ones also in the gear on the box, explained when you hover over them. Typed: /qdm
-- The quest journal (my quest chains as trees) is in Matrix.lua, and the quest page a right-click leads to in Detail.lua.
-- Keys for the main actions: Bindings.xml, set under Keys on the options page.

local ns = select(2, ...)   -- shared with Matrix.lua
local PREFIX, PROTO = "QuestDM", "1"
local VERSION, PAGE = "1.13.0", "github.com/nuckchorris-wow/QuestDM"   -- the only place updates come from
local WAIT = 15        -- seconds everyone gets to pick a new quest up too before a line shows
local NOTE = 20        -- seconds a line stays when there is nothing left to fix
local FAST = 1         -- "in town": everything shows within about a second, nobody gets time to catch up first
local RATES, RATE = { FAST, 10, 60 }, 10   -- seconds between checks: the choices, and the default
local WIDTH, HEAD, ROW, LINE, FOOT, MOST_ROWS = 240, 20, 32, 12, 17, 30
-- The box: a one-line row, fewest quests, widest, what the scroll bar takes. Its sizing code hangs on here too (200 locals).
-- Box.drag = the corner is being dragged; Box.sliding = draw() is setting the scroll bar; Box.held = how tall
-- the box is while the scroll bar is held.
local Box = { SLIM = 17, FEWEST = 3, WIDEST = 500, BAR = 13 }

-- Quests that need a certain class (Wowhead's WoW Forever list, Dec 23, 2026: 1,056 quests). Left out of everything.
local classOnly = {}
do local CLASS_QUESTS = [[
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
for a, b in CLASS_QUESTS:gmatch("(%d+)%-?(%d*)") do
  for id = tonumber(a), tonumber(b) or tonumber(a) do classOnly[id] = true end
end end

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
  if kind:find("[ARPHL]") then   -- quest changes, checks and the answers to them go ahead of the less urgent things still waiting
    while at > 1 and queue[at - 1]:sub(2, 2):find("[WDVNQKGJTX]") do at = at - 1 end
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

local function sendParts(kind, items)
  local parts, cur = {}, ""
  for _, x in ipairs(items) do
    if #cur + #x > 215 then parts[#parts + 1] = cur cur = "" end
    cur = cur == "" and x or cur .. "," .. x
  end
  parts[#parts + 1] = cur
  for i, p in ipairs(parts) do send(kind, i .. ":" .. #parts .. ":" .. p) end
end
local function sendList(kind, items) unqueue(kind) sendParts(kind, items) end

-- Who gave a quest and where, for quests someone can't get by sharing. Kept in the settings, shared with the group.
local told = {}
local go, offered = {}, {}   -- this session: quests sharing can't get me; quests somebody's share put on my screen, and when
local refused = {}   -- quests I offered that someone couldn't take
local function spotOf(g) return g.m and ("%d.%d.%d:"):format(g.m, g.x * 10000 + .5, g.y * 10000 + .5) or "" end
local function tellGiver(id)
  local g = db.npc[id]
  if g and dm and not told[id] and (refused[id] or not C_QuestLog.IsPushableQuest(id)) then
    told[id] = true
    send("W", b36(id) .. ":" .. spotOf(g) .. g.w .. ":" .. g.n)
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
local function fast() return db.rate <= FAST end   -- everyone picks for their own box only
local function full() return math.max(db.rate, 10) end   -- comparing whole quest logs: messages are limited to about one a second
local function rateText(n) return n >= 60 and n / 60 .. " min" or n .. "s" end
local function online(k)
  local r = roster[k]
  return r and UnitIsConnected(r.unit)
end

-- The DM's characters, for everyone in the group. A short list rides along in every H. A long one doesn't fit in one message:
-- H then only says how new mine is ("=stamp"; versions before 1.5.1 skip that), and the names go out in parts (N) after a change
-- and to whoever is behind.
local ONE_MESSAGE, MOST_NAMES = 205, 40
local namesAt = {}   -- [stamp] = when that whole list last went round
local newest = 0     -- the newest list anyone has mentioned
local function longList(d) return d and #table.concat(d.names, ";") > ONE_MESSAGE end

local function sendNames()
  local d = db.dm
  if not longList(d) or GetTime() - (namesAt[d.stamp] or -100) < 5 then return end   -- somebody else was quicker
  namesAt[d.stamp] = GetTime()
  unqueue("N")
  local parts, cur = {}, ""
  for _, n in ipairs(d.names) do
    if #cur + #n > ONE_MESSAGE then parts[#parts + 1] = cur cur = "" end
    cur = cur == "" and n or cur .. ";" .. n
  end
  parts[#parts + 1] = cur
  for i, x in ipairs(parts) do send("N", i .. ":" .. #parts .. ":" .. d.stamp .. ":" .. x) end
end

local function sendH(want)
  unqueue("H")
  local d = db.dm
  if longList(d) then send("H", want .. ":" .. myClass .. ":0:=" .. d.stamp)
  else send("H", want .. ":" .. myClass .. ":" .. (d and d.stamp or 0) .. ":" .. (d and table.concat(d.names, ";") or "")) end
end

-- want: "*" = everyone answer with your quest log, a name = only that player, "" = nobody
function hello(want)
  if not ready then return end
  if dm and (want == "*" or want == dm) then   -- a full check of what I need: the DM everyone's quests, the others hers
    checkAt = GetTime()
    for k in pairs(dm == me and peers or { [dm] = 1 }) do if peers[k] and online(k) then waiting[k] = true end end
  end
  sendH(want)
  if dm == me then
    unqueue("C")
    send("C", db.rate)   -- only versions before 1.6 use this: hers was everyone's timer then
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
local testing, muted = false, 0   -- muted: lines of a kind that is switched off
local draw, refresh, reopen, checkRoute, walkTo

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
    if n.till > GetTime() then add("note", id, n.who, n.text) else notes[id] = nil end
  end
end

local SWITCH = { theirs = "lack", took = "lack", mine = "extra", dropped = "extra", note = "notes" }
local function update()
  local now, list, seen, nextAt = GetTime(), {}, {}, nil
  local function later(at) nextAt = math.min(nextAt or at, at) end
  muted = 0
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
    if not db[SWITCH[kind]] then muted = muted + 1
    elseif not char.hidden[k] then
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
  checkRoute()
  draw(list)
  if ns.matrixRefresh then ns.matrixRefresh() end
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
  if was then wipe(char.took) wipe(char.dropped) wipe(char.hidden) wipe(go) wipe(refused) end
  lastDone = nil
  if dm then soon("hello", 0.5, function() hello("*") end) end
  refresh()
end

local function dmNames() return db.dm and #db.dm.names > 0 and table.concat(db.dm.names, ", ") or nil end

local function saveDM(names, by, stamp)
  local n = #names
  db.dm = { names = names, stamp = stamp or math.max(GetServerTime(), (db.dm and db.dm.stamp or 0) + 1) }
  unqueue("N")
  say((n > 4 and "dungeon master is now " .. names[n] .. " and " .. n - 1 .. " other characters"
    or dmNames() and "dungeon master is now " .. dmNames() or "dungeon master cleared") .. (by and " (by " .. by .. ")" or "") .. ".")
  updateDM()
end

---------------------------------------------------------------------------------------------------
-- accepting the DM's quests by itself
---------------------------------------------------------------------------------------------------
local window, tried = nil, {}   -- the quest being offered on my screen; what I did by itself, and when

local function wantIt(id)   -- she has it, I don't, and I didn't hide it
  local p = db.auto and dm and dm ~= me and peers[dm]
  return p and p.log and p.q[id] and not mine[id] and not forClass(id, p.q[id]) and not (char.hidden["took:" .. id] or char.hidden["theirs:" .. id])
    and not IsShiftKeyDown() and not C_QuestLog.IsOnQuest(id)
end

local function once(what)   -- a full quest log must not make it go round in circles
  if GetTime() - (tried[what] or -100) < 10 then return false end
  tried[what] = GetTime()
  return true
end

local function autoAccept()
  if not db[UnitExists("questnpc") and UnitIsPlayer("questnpc") and "fromShare" or "fromNPC"] then return end
  if not window or window ~= GetQuestID() or not wantIt(window) or QuestFlagsPVP() or QuestGetAutoAccept() or not once("accept" .. window) then return end
  trace("auto", window)
  AcceptQuest()
end

---------------------------------------------------------------------------------------------------
-- receiving
---------------------------------------------------------------------------------------------------
local on = {}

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

do   -- Lua allows 200 locals in one place, so helpers only used in here stay in here

local function believable(stamp) return stamp < GetServerTime() + 86400 end

local function takeNames(p, list, stamp)
  local d = db.dm
  if not believable(stamp) or #list > 60 then return end
  for _, n in ipairs(list) do if #n > 60 then return end end
  if stamp > (d and d.stamp or 0) or d and stamp == d.stamp and table.concat(list, ";") > table.concat(d.names, ";") then   -- two changes in the same second: everyone picks the same one
    saveDM(list, short(p.name), stamp)
  end
end

function on.H(p, k, body)
  local want, class, stamp, names = body:match("^([^:]*):(%u*):(%d+):(.*)$")
  if not want then return end
  p.class = class
  stamp = tonumber(stamp)
  local mark = tonumber(names:match("^=(%d+)$"))   -- a long list: this is how new it is
  if mark then
    if believable(mark) and mark > newest then newest = mark end
    if believable(mark) and mark > (db.dm and db.dm.stamp or 0) then soon("behind", 1, function() sendH("") end) end   -- so they hear that I need it
  else
    local list = {}
    for n in names:gmatch("[^;]+") do list[#list + 1] = n end
    takeNames(p, list, stamp)
  end
  local d = db.dm
  if longList(d) and (mark or stamp) < d.stamp then
    if p.toldStamp ~= d.stamp then p.toldStamp, p.told = d.stamp, 0 end
    if p.told < 3 and not timers.names and GetTime() - (namesAt[d.stamp] or -100) >= 5 then   -- three tries each: an old version never learns it
      p.told = p.told + 1
      soon("names", .5 + math.random() * (IsInRaid() and 4.5 or 1.5), sendNames)
    end
  end
  if want == "*" then lastDone = nil soon("done", 2, sendDone) end
  if want == "*" or want == me then soon("reply", 0.3 + math.random() * 1.2, function() hello("") end) end
end

-- Someone runs a newer version: say so once. The link is fixed above and never taken from a message.
local noticed = false
local function number(v)
  local a, b, c = v:match("^(%d%d?)%.(%d%d?)%.(%d%d?)$")
  return a and a * 10000 + b * 100 + c
end
function on.N(p, k, body)   -- one part of a long list. The stamp is in every part, so two lists can't get mixed up
  local i, n, stamp, names = body:match("^(%d+):(%d+):(%d+):(.*)$")
  i, n, stamp = tonumber(i), tonumber(n), tonumber(stamp)
  if not i then return end
  if i == 1 then p.partN = { got = 0, stamp = stamp, t = {} } end
  local b = p.partN
  if not b or b.stamp ~= stamp or b.got ~= i - 1 then p.partN = nil return end
  b.got = i
  for x in names:gmatch("[^;]+") do b.t[#b.t + 1] = x end
  if i < n then return end
  p.partN = nil
  takeNames(p, b.t, stamp)
  local d = db.dm
  if d and d.stamp == stamp and table.concat(d.names, ";") == table.concat(b.t, ";") then namesAt[stamp] = GetTime() end   -- only if it's really my list that went round
end
function on.V(p, k, body)
  local theirs = number(body)
  p.deaf = nil   -- worth asking (again): see Q
  if theirs and theirs > number(VERSION) and not noticed and db.news then
    noticed = true
    say("version " .. body .. " is out, you have " .. VERSION .. ". Get it at " .. PAGE)
  end
end

local function learnGiver(id, m, x, y, w, n)
  local old = db.npc[id]
  m, x, y = tonumber(m), tonumber(x), tonumber(y)
  if m and m > 0 and m < 100000 and x <= 10000 and y <= 10000 then
    db.npc[id] = { n = n:sub(1, 60), w = w:sub(1, 60), m = m, x = x / 10000, y = y / 10000 }
    return true
  elseif not (old and old.m) then db.npc[id] = { n = n:sub(1, 60), w = w:sub(1, 60) } end
end

local function offerOpen(id) return GetTime() - (offered[id] or -100) < 90 end   -- a share is on my screen: I can still just accept

function on.W(p, k, body)   -- who gives a quest. Only words on the list: this never makes an arrow
  local code, m, x, y, w, n = body:match("^(%w+):(%d+)%.(%d+)%.(%d+):([^:|]*):([^:|]+)$")
  if not code then code, w, n = body:match("^(%w+):([^:|]*):([^:|]+)$") end   -- without a spot on the map
  local id = tonumber(code or "", 36)
  if not id then return end
  learnGiver(id, m, x, y, w, n)
  if dm == me and not mine[id] and not offerOpen(id) then go[id] = true end   -- the DM may click it for an arrow of her own
end

function on.P(p, k, body)   -- the DM points people to a quest giver. From anyone else: ignored
  if k ~= dm or not db.arrows then return end
  local code, m, x, y, who, w, n = body:match("^(%w+):(%d+)%.(%d+)%.(%d+):([^:|]+):([^:|]*):([^:|]+)$")
  local id = tonumber(code or "", 36)
  if not id or not p.q[id] or mine[id] or myDone[id] or flagged(id) or classOnly[id] or offerOpen(id) then return end
  if who ~= "*" and not (";" .. who .. ";"):find(";" .. me .. ";", 1, true) then return end
  if not learnGiver(id, m, x, y, w, n) then return end
  trace("sent to", id, n)
  go[id], char.hidden["took:" .. id], waits["took:" .. id] = true, nil, 0
  walkTo({ { id = id } }, id, true)
end

function on.L(p, k, body)
  local log = readParts(p, "partL", body, function(t, x)
    local id, flags = unpackID(x)
    if id then t[id] = flags end
  end)
  if not log then return end
  if p.sure then for id in pairs(p.q) do if not log[id] then p.sure[id] = nil end end end   -- turned in or abandoned? Ask again
  p.q, p.log, p.logAt, waiting[k] = log, true, GetTime(), nil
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
  if p.ready then p.ready[id] = nil end
  checkCount(p, k, n)
  if forClass(id, flags) then return end
  if dm == me then
    if mine[id] then return end
    if flagged(id) or myDone[id] then
      soon("done", 0.5, sendDone)
      local who = notes[id] and notes[id].who or {}
      if not tContains(who, k) then who[#who + 1] = k end
      notes[id] = { who = who, till = GetTime() + NOTE, text = "took it. You already did this one." }
      expect("note:" .. id, 0)
    else expect("theirs:" .. id, WAIT, true) end
  elseif k == dm then
    char.dropped[id] = nil
    notes[id] = nil
    if mine[id] or flagged(id) then soon("done", 1, sendDone) return end
    char.took[id] = title
    expect("took:" .. id, WAIT, true)
    if window == id then autoAccept() end   -- we were both at the NPC, she was first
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
  p.fin, p.sure = p.fin or {}, p.sure or {}
  p.fin[id], p.sure[id] = p.done[id], true
  if p.ready then p.ready[id] = nil end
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
      notes[id] = { who = { k }, till = GetTime() + NOTE, text = "abandoned it. You don't have it." }
      expect("note:" .. id, 0, true)
    end
  end
end

end

---------------------------------------------------------------------------------------------------
-- sharing
---------------------------------------------------------------------------------------------------
local shareLater = {}   -- shareLater[id] = true, or { [player who asked for it] = true }
local readReplies, missingIt, sendArrow, shareReply, share, shareNext
do
local sharedAt = -100
local offer               -- my latest share: { id, at, no = { who said no }, who = only for these players }
local replies = {}        -- the game's own answers to a share: { pattern, true = the quest giver may help, false = no use }

-- Read from the client's own texts, so it works in any language. Declined, busy, full log and the like get no arrow.
local HELPS = { "INVALID", "PREREQ", "LEVEL", "FACTION", "REPUTATION", "FAR", "RANGE", "DISTANCE" }
function readReplies()
  for name, s in pairs(_G) do
    if type(name) == "string" and type(s) == "string" and name:find("^ERR_QUEST_PUSH_") and s:find("%a") and s:find("%%")
      and not (name:find("SUCCESS") or name:find("ACCEPTED") or name:find("RECIPIENT")) then
      local helps = false
      for _, word in ipairs(HELPS) do if name:find(word) then helps = true end end
      s = s:gsub("%%%d?%$?s", "\1"):gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"):gsub("\1", ".+")
      replies[#replies + 1] = { "^" .. s .. "$", helps }
    end
  end
end

-- Who should have this quest and doesn't: { [key] = true }
function missingIt(id)
  local t = {}
  for k, p in pairs(peers) do
    if (dm == me or k == dm) and p.log and online(k) and not (p.q[id] or p.done[id]) then t[k] = true end
  end
  return t
end

-- The DM's click ends here for whoever can't get the quest by sharing: an arrow in their own TomTom.
function sendArrow(id, who)
  local g, list = db.npc[id], {}
  if dm ~= me or not (g and g.m) then return nil end
  for k in pairs(who) do list[#list + 1] = k end
  if #list == 0 then return nil end
  table.sort(list)
  local names = table.concat(list, ";")
  if #names > 90 then names = "*" end   -- a raid: everyone who lacks it
  send("P", b36(id) .. ":" .. spotOf(g) .. names .. ":" .. g.w .. ":" .. g.n)
  return list
end

local function notTaken(o, who)   -- this share didn't get the quest to everyone it was for (who: only look at these)
  if not mine[o.id] then return end
  local left = missingIt(o.id)
  for k in pairs(left) do if o.no[k] or (who and not who[k]) then left[k] = nil end end
  if not next(left) then return end
  refused[o.id], told[o.id] = true, nil
  if dm == me then sendArrow(o.id, left) else tellGiver(o.id) end
  refresh()
end

function shareReply(text)
  local o = offer
  if not o or GetTime() - o.at > 12 or secret(text) or type(text) ~= "string" then return end
  for _, r in ipairs(replies) do
    if text:find(r[1]) then
      if o.said == text then return end   -- the same answer on both events
      o.said = text
      trace(r[2] and "refused" or "no", o.id, text)
      clicked[(dm == me and "mine:" or "dropped:") .. o.id] = { text = text, till = GetTime() + 8 }
      local who
      for k, x in pairs(roster) do if text:find(x.name, 1, true) then who = k end end
      if not who then
        for k, x in pairs(roster) do if text:find(x.name:match("^%S+"), 1, true) then who = k end end
      end
      if r[2] and not (o.who and who and not o.who[who]) then   -- when a player asked for it, only that player gets an arrow
        notTaken(o, who and { [who] = true } or o.who)
      end
      if who then o.no[who] = true end   -- answered: the 12 second check is for the others
      return refresh()
    end
  end
end

function shareNext()
  local id, who = next(shareLater)
  if id then
    shareLater[id] = nil
    share(id, who ~= true and who or nil)
  end
end

local function shareSoon(id, who)   -- my own click counts for everyone, so a player asking for the same quest doesn't narrow it
  local q = shareLater[id]
  if q == true or not who then shareLater[id] = true return end
  shareLater[id] = q or {}
  for k in pairs(who) do shareLater[id][k] = true end
end

function share(id, who)   -- offer one of my quests to the party (the game blocks this in combat). who: { [player who asked] = true }
  if not mine[id] or not IsInGroup() then return end
  if InCombatLockdown() then return shareSoon(id, who) end
  if not C_QuestLog.IsPushableQuest(id) then return end
  local wait = sharedAt + 3 - GetTime()   -- one at a time: a second offer while the first is open fails
  if wait > 0 then shareSoon(id, who) soon("share", wait, shareNext) return end
  sharedAt, refused[id] = GetTime(), nil
  local index, selected = C_QuestLog.GetLogIndexForQuestID(id), C_QuestLog.GetSelectedQuest()
  if index then
    local o = { id = id, at = sharedAt, no = {}, who = who }
    offer = o
    C_Timer.After(12, function() notTaken(o, o.who) end)   -- no word from the game: whoever still lacks it needs the quest giver
    C_QuestLog.SetSelectedQuest(id)
    QuestLogPushQuest(index)
    C_QuestLog.SetSelectedQuest(selected)
  end
  if next(shareLater) then soon("share", 3, shareNext) end
end

function on.S(p, k, body)   -- someone clicked a line and wants a quest I have
  local code, who = body:match("^(%w+):(.*)$")
  local id = tonumber(code or "", 36)
  if id and who == me then share(id, { [k] = true }) end
end
end

---------------------------------------------------------------------------------------------------
-- my own arrows to quest givers
---------------------------------------------------------------------------------------------------
local route = {}   -- stops in walking order: { no, n = NPC, m, x, y, quests = { [questID] = true }, uid = TomTom waypoint }
local canPoint, stopFor, clearPin, dropStop, watchTomTom
do
local hisArrow            -- what he had TomTom pointing at himself: gets it back when my stops are done
local function tomtom() return rawget(_G, "TomTom") end

function canPoint(g) return g and g.m and (tomtom() or C_Map.CanSetUserWaypointOnMap(g.m)) and true or false end

function stopFor(id)
  for i, s in ipairs(route) do if s.quests[id] then return s, i end end
end

local function world(m, x, y)
  if not m then return nil end
  local continent, pos = C_Map.GetWorldPosFromMapPos(m, CreateVector2D(x, y))
  if not pos then return nil end
  return continent, pos:GetXY()
end

local function myPin()   -- the game's map pin is still the one I set
  local at, pin = C_Map.GetUserWaypoint(), char.pin
  if not (at and pin) then return false end
  local x, y = at.position:GetXY()
  return at.uiMapID == pin.m and math.abs(x - pin.x) < .001 and math.abs(y - pin.y) < .001
end

function clearPin()
  if char.pin and myPin() then C_Map.ClearUserWaypoint() end
  char.pin = nil
end

local function pointAt(s, sent)
  local T = tomtom()
  if T then
    if s.uid then T:SetCrazyArrow(s.uid, 15, s.uid.title) end
  elseif sent and C_Map.GetUserWaypoint() and not myPin() then return   -- there is only one pin and it is his: he can click the line
  elseif C_Map.CanSetUserWaypointOnMap(s.m) and C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(s.m, s.x, s.y)) then
    char.pin = { m = s.m, x = s.x, y = s.y }
    C_SuperTrack.SetSuperTrackedUserWaypoint(true)
  end
end

-- Take one stop off. If the arrow was on it, it moves to the lowest number left. Arrows I didn't make are left alone.
function dropStop(i)
  local s, T, wasOn = table.remove(route, i), tomtom(), false
  if T then
    if s.uid and T:IsValidWaypoint(s.uid) then
      local on = not T:IsCrazyArrowEmpty()
      T:RemoveWaypoint(s.uid)
      wasOn = on and T:IsCrazyArrowEmpty()
    end
  elseif char.pin and char.pin.x == s.x and char.pin.y == s.y then
    wasOn = myPin()
    clearPin()
  end
  if wasOn and route[1] then pointAt(route[1])
  elseif wasOn and T and hisArrow and T:IsValidWaypoint(hisArrow) then T:SetCrazyArrow(hisArrow, 15, hisArrow.title) end
end

local function got(id) return mine[id] or myDone[id] or flagged(id) or C_QuestLog.IsOnQuest(id) end   -- class quests aren't in mine

local function stillNeeded(id)
  if got(id) then return false end
  if route.own == id then return true end   -- I picked it in the journal: until I have it
  if char.hidden["took:" .. id] or char.hidden["theirs:" .. id] then return false end
  for k, p in pairs(peers) do if (dm == me or k == dm) and (not p.log or p.q[id]) then return true end end
  return false
end

function checkRoute()
  local own = route.own
  if own and got(own) then route.own = nil end   -- got it: from here on it's a quest like any other
  for i = #route, 1, -1 do
    local s, T = route[i], tomtom()
    for id in pairs(s.quests) do if not stillNeeded(id) then s.quests[id] = nil end end
    if not next(s.quests) or (T and not (s.uid and T:IsValidWaypoint(s.uid))) then dropStop(i) end   -- done, or he cleared it himself
  end
end

-- Put a stop on TomTom's map under this number. A new number means a new waypoint; the arrow stays on it if it was there.
local function number(s, no)
  local T, wasOn = tomtom(), false
  if s.no == no and s.uid then return end
  s.no = no
  if not T then return end
  if s.uid then
    local on = not T:IsCrazyArrowEmpty()
    T:RemoveWaypoint(s.uid)
    wasOn = on and T:IsCrazyArrowEmpty()
  end
  local callbacks = T:DefaultCallbacks()
  callbacks.distance = {}   -- no arrival sound, and it stays until the quest is taken
  s.uid = T:AddWaypoint(s.m, s.x, s.y, { title = no .. " " .. s.n, from = "Quest DM", persistent = false, silent = true, crazy = false, callbacks = callbacks })
  if wasOn then pointAt(s) end
end

-- Everyone who gives a quest I need gets one stop. The first stop stays first, the others are walked nearest next.
-- sent: the DM did this, so an arrow already on one of her stops stays where it is.
function walkTo(list, id, sent)
  checkRoute()
  local new, first = {}, not route[1]
  for _, e in ipairs(list) do
    local g = e.spot or db.npc[e.id]
    if canPoint(g) and not stopFor(e.id) then
      local s
      for _, set in ipairs({ route, new }) do
        for _, x in ipairs(set) do if x.n == g.n and x.m == g.m then s = x end end
      end
      if not s then
        s = { n = g.n, m = g.m, x = g.x, y = g.y, quests = {} }
        new[#new + 1] = s
      end
      s.quests[e.id] = true
    end
  end
  local added = #new > 0
  if added then
    local c, x, y
    if first then
      local m = C_Map.GetBestMapForUnit("player")
      local pos = m and C_Map.GetPlayerMapPosition(m, "player")
      if pos then c, x, y = world(m, pos:GetXY()) end
    else c, x, y = world(route[1].m, route[1].x, route[1].y) end
    while route[2] do new[#new + 1] = table.remove(route, 2) end
    while new[1] do
      local best, bestAt, bc, bx, by
      for i, s in ipairs(new) do
        local sc, sx, sy = world(s.m, s.x, s.y)
        local far = c and sc == c and (sx - x) ^ 2 + (sy - y) ^ 2 or math.huge
        if not best or far < best then best, bestAt, bc, bx, by = far, i, sc, sx, sy end
      end
      route[#route + 1] = table.remove(new, bestAt)
      if bc then c, x, y = bc, bx, by end
    end
    for i, s in ipairs(route) do number(s, i == 1 and (s.no or 1) or route[i - 1].no + 1) end
  end
  local s = added and not sent and route[1] or stopFor(id)   -- nothing new to add: the arrow goes to the line that was clicked
  local T = tomtom()
  local free = first or T and T:IsCrazyArrowEmpty()   -- nothing on the arrow
  if sent and free then s = route[1] end
  if s and (free or not sent) then pointAt(s, sent) end
  return s
end

-- The journal's own arrow: where a chain starts. Only for me, and only one at a time: the last one goes when I pick another.
function ns.canPoint(m) return canPoint({ m = m }) end
function ns.pointTo(id, spot)
  if not canPoint(spot) then return false end   -- class quests too: nobody else sees this one
  route.own = id
  walkTo({ { id = id, spot = spot } }, id)
  local s = stopFor(id)
  if s then pointAt(s) end
  return s ~= nil
end

function watchTomTom()   -- remember where he points the arrow himself
  local T = tomtom()
  if not T then return end
  hooksecurefunc(T, "SetCrazyArrow", function(_, uid)
    for _, s in ipairs(route) do if s.uid == uid then return end end
    if type(uid) == "table" then hisArrow = uid end
  end)
end
end

---------------------------------------------------------------------------------------------------
-- clicks on the list
---------------------------------------------------------------------------------------------------
-- The DM abandoned this one and I still have it.
local function droppedByDM(e) return db.abandon and e.kind == "dropped" and char.dropped[e.id] and mine[e.id] and true end

local needGiver, people
local turn = 0
local function clickRow(e, list)
  local text, map
  if e.kind == "note" or testing then return end
  if not db.click then return "Left-click is switched off (gear)" end
  if needGiver(e) then
    local need = {}
    for _, x in ipairs(list) do if needGiver(x) then need[#need + 1] = x end end
    local s, g = walkTo(need, e.id), db.npc[e.id]
    text = s and "Arrow is on " .. s.no .. " " .. s.n .. (#route > 1 and " (" .. #route .. " stops)" or "") or "Get it from " .. g.n .. ", " .. g.w
    map = s and s.m
  elseif mine[e.id] then
    local arrows = not C_QuestLog.IsPushableQuest(e.id) and sendArrow(e.id, missingIt(e.id))
    text = arrows and "Sent an arrow to " .. people(arrows) .. "."
      or not C_QuestLog.IsPushableQuest(e.id) and "This one can't be shared."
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
  return text, map   -- map: I got an arrow, and that's where it is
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
local givers = {}   -- quest windows I had open: [questID] = { n = NPC, w = where, m, x, y }. By quest, for when I click through them fast.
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
  go[id], offered[id], refused[id] = nil, nil, nil
  if givers[id] then db.npc[id], givers[id], told[id] = givers[id], nil, nil end
  if dm then
    send("A", count(mine) + count(leaving) .. ":" .. pack(id) .. ":" .. q.level .. ":" .. q.title:sub(1, 150))
    tellGiver(id)
    if dm == me then expect("mine:" .. id, C_QuestLog.IsPushableQuest(id) and WAIT or 2, true)   -- can't share: show it while she's still there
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
  mine[id], missing[id], fresh[id], refused[id], gone[id], leaving[id] = nil, nil, nil, nil, GetTime(), q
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
  ns.checkReady()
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

-- Every second while grouped: compare my log with what I told the others, and start the full check when it is due.
local foot
local function tick()
  if not grouped then return end
  soon("tick", 1, tick)
  if ready then rescan() end
  if ready and dm and not held then
    local since = GetTime() - (checkAt or -100)
    local p = peers[dm]
    if since < full() then
    elseif dm == me then hello("*")
    elseif p and p.logAt and checkAt and p.logAt > checkAt then checkAt = GetTime() refresh()   -- her whole log came in since my last check: no need to ask her
    elseif p and online(dm) then hello(dm) end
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
    for _, t in ipairs({ peers, waiting, recent, roster, queue, since, waits, loud, shown, notes, clicked, shareLater, go, offered, refused }) do wipe(t) end
    newest = 0
    ns.forget()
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
    for k in pairs(peers) do if not new[k] then peers[k], waiting[k], newest = nil, nil, 0 end end   -- whoever had the newer list may be gone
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
function reopen() if db.reopen then closed = false end end   -- a new alert brings a closed box back
local COLOR = { theirs = { .9, .3, .25 }, mine = { 1, .82, 0 }, took = { .3, .65, 1 }, dropped = { 1, .5, .1 }, note = { .6, .6, .6 } }

local function nameFor(k) return testing and k or short((roster[k] or peers[k] or { name = k }).name) end
function people(who, all)
  local t = {}
  for i, k in ipairs(who) do
    if i > 3 and not all then t[#t + 1] = "+" .. (#who - 3) break end
    t[#t + 1] = nameFor(k)
  end
  return table.concat(t, ", ")
end

-- Several people on one quest: one entry, everyone's name underneath. Two lines hold a full party; a raid ends in "+12" (hover for all).
local function nameLines(e, width)   -- width of the row: the wider, the more names fit on a line
  if #e.who < 2 then return {} end
  local lines = { e.kind == "mine" and "Missing: " or e.kind == "note" and "" or "On it: " }
  local empty, room = true, (width - 15) / (WIDTH - 15)   -- 38 letters in a box of the normal width
  local most, last = math.floor(33 * room), math.floor(38 * room)
  for i, k in ipairs(e.who) do
    local n = nameFor(k)
    if not empty and #lines[#lines] + #n > (#lines == 2 and i < #e.who and most or last) then   -- room for the "+12"
      if #lines == 2 then lines[2] = lines[2] .. "+" .. #e.who - i + 1 break end
      lines[2], empty = "", true
    end
    lines[#lines], empty = lines[#lines] .. n .. (i < #e.who and ", " or ""), false
  end
  return lines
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

function needGiver(e)   -- I lack it, sharing won't get it to me, and we know who gives it
  return e.kind ~= "note" and not testing and not mine[e.id] and db.npc[e.id] ~= nil and (go[e.id] or locked(e)) and true or false
end

local function describe(e, full)
  if clicked[e.key] and not full then return clicked[e.key].text end
  local who, g = people(e.who, full), db.npc[e.id]
  local many = #e.who > 1 and not full   -- the names are underneath
  if not full and needGiver(e) then
    local s = stopFor(e.id)
    if s then return "Stop " .. s.no .. ": " .. g.n .. ", " .. g.w end
    return db.click and canPoint(g) and "Click: arrow to " .. g.n or "Get it from " .. g.n .. ", " .. g.w
  end
  if not full and e.kind == "mine" and refused[e.id] and not locked(e) then
    return (many and "" or "Missing: " .. who .. ". ") .. (g and g.m and "Sent an arrow." or "Couldn't take it.")
  end
  if not full and locked(e) then
    if many then return "Can't be shared." end
    if not mine[e.id] then return who .. " has it. Can't be shared." end
    if not char.dropped[e.id] then return (e.kind == "mine" and "Missing: " .. who or who .. " doesn't have it") .. ". Can't be shared." end
  end
  if many then
    return e.kind == "theirs" and "You don't have it." or e.kind == "mine" and "You have it. They don't." or (e.text:gsub("^%l", string.upper))
  end
  if e.kind == "theirs" then return who .. (#e.who > 1 and " have it. You don't." or " has it. You don't.")
  elseif e.kind == "mine" then return "Missing: " .. who
  elseif e.kind == "took" then return who .. (char.took[e.id] and " took it. You don't have it." or " has it. You don't.")
  elseif e.kind == "dropped" then
    if not (char.dropped[e.id] or testing) then return "You have it. " .. who .. " doesn't." end
    return who .. (db.abandon and " dropped it. Right-click: abandon" or " dropped it. You still have it.")
  end
  return who .. " " .. e.text
end

local function tip(row)
  local e = row.e
  if not e then return end
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  GameTooltip:SetText(e.title, 1, .82, 0)
  GameTooltip:AddLine(describe(e, true), 1, 1, 1, true)
  local g = db.npc[e.id]
  if g and (needGiver(e) or locked(e)) then GameTooltip:AddLine("Quest giver: " .. g.n .. ", " .. g.w, 1, 1, 1, true) end
  if not db.click then GameTooltip:AddLine("Left-click is switched off (gear)", .6, .6, .6, true)
  elseif needGiver(e) then
    if canPoint(g) then GameTooltip:AddLine("Left-click: your own arrow to every quest giver you need", .6, .8, 1, true) end
  elseif locked(e) then
    GameTooltip:AddLine("Can't be shared.", 1, .6, .4, true)
    if e.kind == "mine" and g and g.m then GameTooltip:AddLine("Left-click: send them an arrow to " .. g.n, .6, .8, 1, true) end
  elseif e.kind ~= "note" then
    local ask = not mine[e.id] and (#e.who > 1 and "one of them" or people(e.who)) or nil
    GameTooltip:AddLine("Left-click: " .. (ask and "ask " .. ask .. " to share it" or "share it with the party"), .6, .8, 1)
    if e.kind == "mine" and g and g.m then GameTooltip:AddLine("Whoever can't take it gets an arrow to " .. g.n, .6, .8, 1, true) end
  end
  GameTooltip:AddLine("Alt + click: see the quest in the journal", .6, .8, 1, true)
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

local function newRow()   -- draw() gives it its place and height
  local r = CreateFrame("Button", nil, F)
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
  r.who = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")   -- the names, when a quest gets one line
  r.who:SetPoint("TOPRIGHT", r, "TOPRIGHT", -6, -4)
  r.who:SetJustifyH("RIGHT")
  r.who:SetWordWrap(false)
  r.names = {}
  for i = 1, 2 do
    local s = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    s:SetPoint("TOPLEFT", r, "TOPLEFT", 9, -18 - i * LINE)
    s:SetPoint("TOPRIGHT", r, "TOPRIGHT", -6, -18 - i * LINE)
    s:SetTextColor(.65, .82, 1)
    r.names[i] = s
  end
  for _, s in ipairs({ r.title, r.sub, r.names[1], r.names[2] }) do s:SetJustifyH("LEFT") s:SetWordWrap(false) end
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
    if IsAltKeyDown() then   -- either button, and nothing but a look. The made-up lines point at a real quest
      GameTooltip:Hide()
      ns.preview(self.e.quest or self.e.id)
    elseif button == "RightButton" then
      if testing then return end
      if droppedByDM(self.e) and not IsShiftKeyDown() then abandonToo(self.e) else hide(self.e) refresh() end
    else clickRow(self.e, entries) end
  end)
  r:SetScript("OnEnter", tip)
  r:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return r
end

local function headButton(text, x, hint, fn)
  local b = CreateFrame("Button", nil, F)
  b:SetSize(18, HEAD)
  b:SetPoint("TOPRIGHT", F, "TOPRIGHT", x, 0)
  b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  b.text:SetPoint("CENTER", b, "CENTER", 0, 0)
  b.text:SetText(text)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints(b)
  hl:SetColorTexture(1, 1, 1, .12)
  b:SetScript("OnClick", fn)
  b:SetScript("OnEnter", function()
    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
    GameTooltip:SetText(hint, 1, 1, 1)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return b
end

local function place()
  F:ClearAllPoints()
  if db.pos then F:SetPoint("TOPLEFT", UIParent, "TOPLEFT", db.pos[1], db.pos[2])
  else F:SetPoint("LEFT", UIParent, "LEFT", 20, 80) end
end
function Box.keep()   -- where the box is now, by its top left corner
  db.pos = { F:GetLeft() - UIParent:GetLeft() / db.scale, F:GetTop() - UIParent:GetTop() / db.scale }
end
local function dress()   -- size and background, from the options
  F:SetScale(db.scale)
  F.bg:SetColorTexture(.05, .05, .06, db.dark)
  place()
end

-- Bottom line: a spinner while checking, otherwise when the next check is.
function foot()
  if not F or not F:IsShown() then return end
  local now, text, spin = GetTime(), nil, false
  if Box.drag then text = "Room for " .. Box.drag.room .. " quests"
  elseif testing then text = "Next check in " .. rateText(db.rate)
  elseif held then text = "Paused during the boss fight"
  elseif dm ~= me and not (peers[dm] and peers[dm].log) then text, spin = "Waiting for " .. short(roster[dm] and roster[dm].name or "her"), true
  elseif fast() then text, spin = "In town: checking every second", true
  elseif checkAt and (now - checkAt < 1.5 or (next(waiting) and now - checkAt < math.min(6, db.rate - 1))) then text, spin = "Checking quests...", true
  else
    wipe(waiting)
    local left = math.max(1, math.ceil((checkAt or now) + db.rate - now))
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

local function checkNow()
  if dm and not testing and GetTime() - (checkAt or -100) > 5 then hello(dm == me and "*" or dm) foot() end
end

local settings, drawSettings, settingsOpen, gameOptions, openOptions, command

-- The box's bottom right corner. Not the game's own StartSizing: the number of quests is what gets saved, and rows are of different heights.
do
local function cursor()
  local x, y = GetCursorPosition()
  local s = F:GetEffectiveScale()
  return x / s, y / s
end
function Box.stop()   -- keeps what the mouse did. The caller draws
  if not Box.drag then return end
  local d = Box.drag
  Box.drag = nil
  F.grip:SetScript("OnUpdate", nil)
  if d.tall then db.lines = d.room end
  if d.wide then db.width = math.max(WIDTH, math.min(Box.WIDEST, math.floor(d.w / 10 + .5) * 10)) end   -- the steps of the slider on the options page
  if ns.pageChanged then ns.pageChanged("lines") ns.pageChanged("width") end
  foot()
end
local function pull()   -- only while dragging
  if not IsMouseButtonDown("LeftButton") then Box.stop() return draw(entries) end
  local d = Box.drag
  local x, y = cursor()
  local dx, dy = x - d.x, d.y - y
  local unit = db.slim and Box.SLIM or ROW
  d.wide = math.abs(dx) >= 1
  d.tall = math.abs(dy) >= unit / 2   -- less is a shaky hand: the number of quests stays
  local w = math.max(WIDTH, math.min(d.maxW, d.w0 + dx))
  local h = math.max(math.min(d.h0, HEAD + Box.FEWEST * unit + FOOT), math.min(d.maxH, d.h0 + dy))
  if w == d.w and h == d.h then return end
  d.w, d.h = w, h
  draw(entries)
end
local function startDrag(_, button)
  if button ~= "LeftButton" or db.locked or db.folded then return end
  Box.keep()   -- from here on it grows to the right and down only
  place()
  local x, y = cursor()
  local w, h = db.width, F:GetHeight() + (F.foot:IsShown() and 0 or FOOT - 3)   -- the bottom line shows while dragging
  Box.drag = { x = x, y = y, w0 = w, h0 = h, w = w, h = h, room = db.lines,
    maxW = math.max(WIDTH, math.min(Box.WIDEST, UIParent:GetWidth() / db.scale - db.pos[1])),
    maxH = UIParent:GetHeight() / db.scale + db.pos[2] }   -- the screen's edges
  F.grip:SetScript("OnUpdate", pull)
  draw(entries)
end

function Box.build()
  F.grip = CreateFrame("Button", nil, F)
  F.grip:SetSize(16, 16)
  F.grip:SetPoint("BOTTOMRIGHT", F, "BOTTOMRIGHT", 0, 0)
  F.grip:SetFrameLevel(F:GetFrameLevel() + 10)   -- above the rows and the bottom line
  F.grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  F.grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  F.grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
  F.grip:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  F.grip:SetScript("OnMouseDown", startDrag)
  F.grip:SetScript("OnMouseUp", function(_, button)
    if button == "LeftButton" and Box.drag then Box.stop() draw(entries) end
  end)
  F.grip:SetScript("OnClick", function(_, button) if button == "RightButton" then GameTooltip:Hide() openOptions() end end)
  F.grip:SetScript("OnHide", function() if Box.drag then Box.stop() refresh() end end)   -- the box went away under the mouse
  F.grip:SetScript("OnEnter", function(b)
    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
    GameTooltip:SetText("Drag: make the box bigger or smaller", 1, 1, 1)
    GameTooltip:AddLine("Right-click: more display options", .6, .8, 1)
    GameTooltip:Show()
  end)
  F.grip:SetScript("OnLeave", function() GameTooltip:Hide() end)

  F.bar = CreateFrame("Slider", nil, F)
  F.bar:Hide()
  F.bar:SetOrientation("VERTICAL")
  F.bar:SetWidth(12)
  F.bar:SetPoint("TOPRIGHT", F, "TOPRIGHT", -1, -HEAD - 1)
  F.bar:SetPoint("BOTTOMRIGHT", F, "BOTTOMRIGHT", -1, FOOT + 1)
  F.bar:EnableMouse(true)
  local track = F.bar:CreateTexture(nil, "BACKGROUND")
  track:SetAllPoints(F.bar)
  track:SetColorTexture(0, 0, 0, .45)
  F.bar:SetThumbTexture("Interface\\Buttons\\UI-ScrollBar-Knob")
  local knob = F.bar:GetThumbTexture()
  knob:SetSize(12, 18)
  knob:SetTexCoord(.2, .8, .125, .875)   -- as in Blizzard's own scroll bars
  F.bar:SetMinMaxValues(0, 1)
  F.bar:SetValueStep(1)
  F.bar:SetObeyStepOnDrag(true)
  F.bar:SetValue(0)
  F.bar:SetScript("OnValueChanged", function(_, value)
    local to = math.floor(value + .5)
    if Box.sliding or to == scroll then return end   -- draw() putting the thumb where the list is
    scroll = to
    draw(entries)
  end)
  -- Rows differ in height. While the bar is held the box can only grow, or the bar would shift under the mouse and jump
  F.bar:SetScript("OnMouseDown", function() Box.held = F:GetHeight() end)
  F.bar:SetScript("OnMouseUp", function() Box.held = nil draw(entries) end)
end
end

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
  F.bg = bg
  F.head = CreateFrame("Button", nil, F)
  F.head:SetPoint("TOPLEFT", F, "TOPLEFT", 0, 0)
  F.head:SetPoint("TOPRIGHT", F, "TOPRIGHT", -72, 0)
  F.head:SetHeight(HEAD)
  F.head:RegisterForDrag("LeftButton")
  F.head:SetScript("OnDragStart", function()
    if db.locked then return end
    F:StartMoving()
  end)
  F.head:SetScript("OnDragStop", function()
    if db.locked then return end
    F:StopMovingOrSizing()
    F:SetUserPlaced(false)
    Box.keep()
    place()
  end)
  F.label = F.head:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  F.label:SetPoint("LEFT", F.head, "LEFT", 7, 0)
  F.hid = CreateFrame("Button", nil, F.head)   -- "(2 hidden)": click to get those back
  F.hid:SetSize(58, HEAD)
  F.hid:SetPoint("LEFT", F.label, "RIGHT", 4, 0)
  F.hid.text = F.hid:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  F.hid.text:SetPoint("LEFT", F.hid, "LEFT", 0, 0)
  F.hid:SetScript("OnClick", function()
    wipe(char.hidden)
    db.folded = false
    GameTooltip:Hide()
    refresh()
  end)
  F.hid:SetScript("OnEnter", function(b)
    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
    GameTooltip:SetText("Click: put the hidden quests back on the list", .6, .8, 1)
    GameTooltip:Show()
  end)
  F.hid:SetScript("OnLeave", function() GameTooltip:Hide() end)
  F.fold = headButton("-", -18, "Fold or unfold the list", function() db.folded = not db.folded draw(entries) end)
  F.gear = headButton("", -36, "Settings and commands", function() settings() end)
  F.gear.icon = F.gear:CreateTexture(nil, "ARTWORK")
  F.gear.icon:SetTexture("Interface\\WorldMap\\GEAR_64GREY")
  F.gear.icon:SetSize(12, 12)
  F.gear.icon:SetPoint("CENTER", F.gear, "CENTER", 0, 0)
  F.grid = headButton("", -54, "Quest journal: what's next in your quest chains, and where they end", function() ns.toggleMatrix() end)
  for i = 0, 3 do   -- four little squares
    local s = F.grid:CreateTexture(nil, "ARTWORK")
    s:SetSize(4, 4)
    s:SetPoint("CENTER", F.grid, "CENTER", i % 2 * 6 - 3, i < 2 and 3 or -3)
    s:SetColorTexture(.62, .62, .62, 1)
  end
  F.close = headButton("x", 0, "Close until the next alert", function()
    if testing then testing = false
    else
      closed = true
      say("box closed. " .. (db.reopen and "It comes back with the next alert, or type" or "To get it back, type") .. " /qdm show")
    end
    refresh()
  end)
  F.foot = CreateFrame("Button", nil, F)   -- click = check now
  F.foot:SetHeight(FOOT)
  F.foot:SetPoint("BOTTOMLEFT", F, "BOTTOMLEFT", 0, 0)
  F.foot:SetPoint("BOTTOMRIGHT", F, "BOTTOMRIGHT", 0, 0)
  F.foot:SetScript("OnClick", checkNow)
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
  Box.build()
  dress()
  F:Hide()
end

-- Settings: the gear on the box or /qdm options, and more of them in the game's own Options > AddOns.
-- Everything is explained when you hover over it. HERS and HER in these texts become the DM's name.
local TOGGLES = {   -- on = the normal way for all of them. others = means nothing for the DM herself. off = the setting is stored the other way round.
  -- page = only on the page in the game's options, the gear stays short
  { key = "auto", word = "auto", sect = "follow", text = "Accept HERS quests for me", others = true, tip = {
    "When an NPC or a player offers you a quest HER already has, it's accepted for you. If the NPC has several of those, they are taken one after another.",
    "Never accepted: quests HER doesn't have, class quests, PvP quests and quests you hid from the list. Escort quests still ask you.",
    "Hold Shift to skip it for a moment." } },
  { key = "arrows", word = "arrows", sect = "follow", text = "Arrows from HERS clicks", others = true, tip = {
    "When HER clicks a quest you can't get by sharing (it can't be shared, you miss an earlier quest, or you're too far away), you get your own numbered TomTom arrow to the quest giver. Without TomTom: a pin on your map.",
    "Only the dungeon master can send these. Group markers are never used.",
    "Off: arrows that are up now go away too. Clicking a quest yourself still gives you an arrow." } },
  { key = "click", word = "click", sect = "list", text = "Left-click a quest to share it", tip = {
    "Left-click a quest on the list. If you have it, it's offered to the party. If you don't, someone who has it is asked to share it.",
    "If it can't be shared, the click gives you an arrow to the quest giver. The dungeon master's click sends that arrow to whoever needs the quest.",
    "Alt + click only shows you the quest in the journal. That works for everyone, also with this off.",
    "Off: left-clicking the list does nothing, so you can't share by accident." } },
  { key = "abandon", word = "abandon", sect = "follow", text = "Right-click to abandon with HER", others = true, tip = {
    "When HER abandons a quest you still have, the list says so. Right-click it to abandon yours too. Nothing else ever abandons a quest.",
    "Shift + right-click hides the line instead.",
    "Off: right-click only hides lines." } },
  { key = "quiet", word = "stay", sect = "box", text = "Keep the box up all the time", off = true, tip = {
    "On: the box stays up while you're grouped with the dungeon master, with a countdown to the next check.",
    "Off: it only shows when a quest doesn't match." } },
  { key = "locked", word = "drag", sect = "box", text = "Let me drag the box", off = true, tip = {
    "On: drag the box by its top bar to move it, and by its bottom right corner to make it bigger or smaller.",
    "Off: it's locked in place and size, and the corner is gone." } },
  { key = "fromNPC", word = "npc", page = true, sect = "follow", text = "From quest givers", others = true, tip = {
    "Part of the switch above: accepts quests HER has when an NPC, a poster or an item offers them. If the switch above is off, this does nothing." } },
  { key = "fromShare", word = "shares", page = true, sect = "follow", text = "From other players", others = true, tip = {
    "Part of the switch above: accepts quests HER has when a player shares them with you. If the switch above is off, this does nothing." } },
  { key = "lack", word = "missing", page = true, sect = "list", text = "Show quests I don't have", tip = {
    "On: the list shows quests you're missing.",
    "Off: they stay off the list. The top line still says how many are switched off." } },
  { key = "extra", word = "others", page = true, sect = "list", text = "Show quests others don't have", tip = {
    "On: the list shows quests you have that don't match, including ones the dungeon master abandoned.",
    "Off: they stay off the list. The top line still says how many are switched off." } },
  { key = "notes", word = "notes", page = true, sect = "list", text = "Show short notes", tip = {
    "Lines that need nothing from you and go away after " .. NOTE .. " seconds: someone took a quest you already did, or the dungeon master abandoned one you don't have." } },
  { key = "glow", word = "glow", page = true, sect = "list", text = "New quests light up", tip = {
    "On: a line flashes gold when it's a new alert.", "Off: it just appears. There is never a sound, either way." } },
  { key = "reopen", word = "reopen", page = true, sect = "box", text = "New alerts open a closed box", tip = {
    "On: if you closed the box with the x, it comes back when there's a new alert.", "Off: it stays closed until you type /qdm show or press Show hidden quests." } },
  { key = "count", word = "count", page = true, sect = "box", text = "Countdown line", tip = {
    "On: the bottom line of the box shows the countdown and the spinner. Click it to check now.", "Off: that line is gone, unless there are more quests than fit." } },
  { key = "raid", word = "raid", page = true, sect = "box", text = "Show the box in raids", tip = {
    "On: the box also works in raid groups.", "Off: it hides in raid groups. Quests are still compared, so others see yours." } },
  { key = "slim", word = "slim", page = true, sect = "box", text = "One line per quest", normal = false, tip = {
    "On: each quest takes one line, its title and then the names. Hover over it for the rest. After a click the line opens up for a moment to say what happened.",
    "Off: the title with a line of text under it." } },
  { key = "tall", word = "tall", page = true, sect = "box", text = "Keep the box at full height", normal = false, tip = {
    "On: the box stays as tall as the number of quests it's set to show, also when the list is shorter.",
    "Off: a short list makes a short box." } },
  { key = "news", word = "news", page = true, sect = "more", text = "Tell me about new versions", tip = {
    "On: when someone in your group has a newer Quest DM, a line in your chat says so, with the address of the download page. Once per login." } },
}
local SECTIONS = { { "follow", "Following HER" }, { "list", "The list" }, { "box", "The box" }, { "more", "Other" } }
local STEPS = {   -- sliders, only on the page in the game's options
  { key = "scale", word = "size", text = "Box size", min = .7, max = 1.6, step = .1, normal = 1, percent = true, tip = "Makes the whole box bigger or smaller, the text too." },
  { key = "dark", word = "dark", text = "Box background", min = 0, max = 1, step = .1, normal = .7, percent = true, tip = "How dark the background is. 0% is see-through, 100% is solid." },
  { key = "lines", word = "lines", text = "Quests shown at once", min = 3, max = MOST_ROWS, step = 1, normal = 6, tip = "How many quests the box shows. If there are more, scroll with the bar or the mouse wheel. Dragging the box's bottom right corner changes this too." },
  { key = "width", word = "width", text = "Box width", min = WIDTH, max = Box.WIDEST, step = 10, normal = WIDTH, tip = "How wide the box is. Dragging its bottom right corner changes this too." },
}
local function withHer(text)
  local n = dm and dm ~= me and short(roster[dm].name)
  return (text:gsub("HERS", n and n .. "'s" or "the DM's"):gsub("HER", n or "the DM"))
end
local function isOn(o) return (db[o.key] and true or false) ~= (o.off or false) end
local function switch(o, on)
  db[o.key] = on ~= (o.off or false)
  if o.key == "arrows" and not on then
    for n = #route, 1, -1 do dropStop(n) end
  end
  refresh()
  drawSettings()
  if ns.pageChanged then ns.pageChanged(o.word) end
end

do   -- Lua allows 200 locals in one place, so the rest stays in here
local COMMANDS = {   -- these do something once, so they have no on and off. sure = asks first. page = only in the game's options
  { word = "journal", verb = "Open", text = "Quest journal", tip = {
    "Opens a big book with your quest chains. Pick one on the left and it shows as a tree: what's done, where you are, what's next and where the chain ends. Class icons show where the others are.",
    "Quests for a profession stay hidden until you learn it.",
    "The chains come from Questie's quest database. Only one person in the group needs Questie: their addon sends the chains to the others.",
    "The tabs at the bottom show the big chains by zone, with the dungeons, every class's quests (/qdm classes) and a search by quest name (/qdm search)." } },
  { word = "zones", page = true, verb = "Open", text = "Chains by zone", tip = {
    "Opens the quest journal on its second tab: the big quest chains, by the zone they start in, with who gives the first quest and where. Good to look at while you fly somewhere.",
    "You need Questie yourself for this page." } },
  { word = "check", verb = "Check", text = "Check now", tip = { "Compares quests right now instead of waiting for the countdown. Clicking the countdown on the box does the same. Does nothing if the last check was less than 5 seconds ago." } },
  { word = "show", verb = "Show", text = "Show hidden quests", tip = { "Puts every quest you hid with a right-click back on the list, and opens the box if you closed it with the x." } },
  { word = "set", page = true, verb = "Set", text = "Make target the DM", sure = true, tip = {
    "Target a player first. That character becomes the only dungeon master, for the whole group. All characters saved before are replaced.",
    "To add another character of hers, use the next button. You can also type a name: /qdm set First Last" } },
  { word = "alt", page = true, verb = "Add", text = "Add target as her alt", tip = {
    "Target one of the dungeon master's other characters first. It's added to her list for the whole group, so it works whichever one she plays. There is room for " .. MOST_NAMES .. ".",
    "You can also type a name: /qdm alt First Last" } },
  { word = "clear", page = true, verb = "Remove", text = "Remove the DM", sure = true, tip = { "Forgets all of the dungeon master's characters, for the whole group. Nobody gets alerts until someone sets her again." } },
  { word = "who", page = true, verb = "List", text = "Who's running it", tip = { "Lists in chat who the dungeon master is, who in your group has Quest DM on, and your version." } },
  { word = "test", page = true, verb = "Show", text = "Example box", tip = { "Shows a made-up list so you can see what it looks like, put the box where you want it and stretch it. Alt + click a line to see a real quest. Click again to close it. Nobody else sees it." } },
  { word = "menu", text = "All options", tip = { "Opens the full options page in the game's own menu: Esc, Options, AddOns, Quest DM. It has more switches, the size of the box, your keys, setting the dungeon master, who's running it, the example box and resetting the box." } },
  { word = "reset", page = true, verb = "Reset", text = "Reset the box", tip = { "Puts the box back on the left side of your screen at its normal width and size, showing 6 quests, and lets you drag it again." } },
}
local TIMERS = {
  [FAST] = "For picking up quests in town. A quest that doesn't match shows within about a second. Normally everyone gets " .. WAIT .. " seconds to pick it up too before it shows. Whole quest logs are still compared every 10 seconds, because the game limits addon messages.",
  [10] = "The normal setting. Whole quest logs are compared every 10 seconds. Quests that are taken, abandoned or turned in don't wait for that.",
  [60] = "Whole quest logs are compared once a minute. Quests that are taken, abandoned or turned in don't wait for that.",
}

local S
function settingsOpen() return S and S:IsShown() end
function drawSettings()
  if not settingsOpen() then return end
  for n, b in pairs(S.rates) do
    if n == db.rate then b.bg:SetColorTexture(.6, .46, 0, 1) else b.bg:SetColorTexture(.22, .22, .25, .9) end
  end
  S.ask:SetText(dm == me and "Check everyone's quests every:" or withHer("Check my quests against HERS every:"))
  for o, b in pairs(S.toggles) do
    local na = o.others and dm == me   -- these do nothing for the DM herself
    local on = isOn(o) and not na
    b.text:SetText(withHer(o.text))
    b.state:SetText(na and "-" or on and "on" or "off")
    if on then b.lamp:SetColorTexture(.6, .46, 0, 1) else b.lamp:SetColorTexture(.28, .28, .31, 1) end
    b:SetAlpha(na and .4 or 1)
  end
end

local function explain(b, title, lines, last)
  GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
  GameTooltip:SetText(withHer(title), 1, .82, 0)
  for _, x in ipairs(lines) do GameTooltip:AddLine(withHer(x), 1, 1, 1, true) end
  if last then GameTooltip:AddLine(withHer(last), .6, .8, 1, true) end
  GameTooltip:Show()
end

local function button(x, y, w, label, enter, click)
  local b = CreateFrame("Button", nil, S)
  b:SetSize(w, 18)
  b:SetPoint("TOPLEFT", S, "TOPLEFT", x, -y)
  b.bg = b:CreateTexture(nil, "BORDER")
  b.bg:SetAllPoints(b)
  b.bg:SetColorTexture(.22, .22, .25, .9)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints(b)
  hl:SetColorTexture(1, 1, 1, .1)
  b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.text:SetPoint("CENTER", b, "CENTER", 0, 0)
  b.text:SetText(label)
  b:SetScript("OnEnter", enter)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  b:SetScript("OnClick", click)
  return b
end

local function words(x, y, text, font)
  local s = S:CreateFontString(nil, "OVERLAY", font or "GameFontNormalSmall")
  s:SetPoint("TOPLEFT", S, "TOPLEFT", x, -y)
  s:SetText(text)
  return s
end

local function rateTip(n) return TIMERS[n], dm == me
  and "Only changes your own box. When you check, everyone's quests are sent right away, whatever they picked."
  or withHer("Only changes your own box. When HER checks, your quests are still sent right away.") end
local function setRate(n)
  db.rate = n
  if dm then hello(dm == me and "*" or dm) end   -- starts the first one now
  refresh()
  drawSettings()
  foot()
  if ns.pageChanged then ns.pageChanged("rate") end
end
local function setAll(on)   -- the switches in the gear
  for _, o in ipairs(TOGGLES) do if not o.page and not (o.others and dm == me) then switch(o, on) end end
end

local function buildGear()
  S = CreateFrame("Frame", nil, UIParent)
  S:SetFrameStrata("DIALOG")
  S:SetClampedToScreen(true)
  S:EnableMouse(true)
  local bg = S:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(S)
  bg:SetColorTexture(.05, .05, .06, .95)
  local x = CreateFrame("Button", nil, S)
  x:SetSize(18, HEAD)
  x:SetPoint("TOPRIGHT", S, "TOPRIGHT", 0, 0)
  x.text = x:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  x.text:SetPoint("CENTER", x, "CENTER", 0, 0)
  x.text:SetText("x")
  x:SetScript("OnClick", function() S:Hide() refresh() end)
  words(8, 6, "Quest DM settings")
  S.ask = words(8, 26, "", "GameFontHighlightSmall")
  S.rates, S.toggles = {}, {}
  for i, n in ipairs(RATES) do
    S.rates[n] = button(8 + (i - 1) * 76, 42, 71, rateText(n), function(b)
      local text, last = rateTip(n)
      explain(b, "Check every " .. rateText(n), { text }, last)
    end, function() setRate(n) end)
  end
  words(8, 70, "Switches")
  button(121, 67, 52, "all on", function(b) explain(b, "All on", { "Turns every switch below on. That's how Quest DM comes." }, "Only changes your own game.") end, function() setAll(true) end)
  button(179, 67, 52, "all off", function(b)
    explain(b, "All off", { "Turns every switch below off. Nothing is accepted for you, your clicks don't share or abandon anything, HERS arrows don't come up, and the box is locked and only shows when a quest doesn't match.",
      "Others can still ask you to share a quest." }, "Only changes your own game.")
  end, function() setAll(false) end)
  local y = 88
  for _, o in ipairs(TOGGLES) do if not o.page then
    local function enter(b)
      explain(b, o.text, o.tip, (o.others and dm == me and "You are the dungeon master, so this does nothing for you." or "Only changes your own game.") .. " Typed: /qdm " .. o.word)
    end
    local b = button(8, y, 223, "", enter, function(b)
      if o.others and dm == me then return end
      switch(o, not isOn(o))
      enter(b)
    end)
    b.bg:SetColorTexture(.16, .16, .18, .9)
    b.text:ClearAllPoints()
    b.text:SetPoint("LEFT", b, "LEFT", 6, 0)
    b.lamp = b:CreateTexture(nil, "ARTWORK")
    b.lamp:SetSize(34, 18)
    b.lamp:SetPoint("RIGHT", b, "RIGHT", 0, 0)
    b.state = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.state:SetPoint("CENTER", b, "RIGHT", -17, 0)
    S.toggles[o] = b
    y = y + 21
  end end
  words(8, y + 6, "Commands")
  y = y + 22
  local i = 0
  for _, o in ipairs(COMMANDS) do if not o.page then
    i = i + 1
    button(i % 2 == 0 and 122 or 8, y, 109, o.text, function(b) explain(b, o.text, o.tip, "Typed: /qdm " .. o.word) end, function() command(o.word) end)
    if i % 2 == 0 then y = y + 21 end
  end end
  if i % 2 == 1 then y = y + 21 end
  S:SetSize(WIDTH, y + 6)
end

function settings()
  if settingsOpen() then S:Hide() return refresh() end
  if not S then buildGear() end
  S:ClearAllPoints()
  if F:IsShown() then S:SetPoint("TOPLEFT", F, "TOPRIGHT", 4, 0) else S:SetPoint("CENTER", UIParent, "CENTER", 0, 100) end
  S:Show()
  drawSettings()
  refresh()   -- a hidden box comes back while the settings are open
end

local category
function openOptions()
  if not category then return say("the game's options window can't be opened from here. Press Esc, then Options, AddOns, Quest DM.") end
  if InCombatLockdown() then return say("the options open after combat, or use the gear on the box.") end
  Settings.OpenToCategory(category:GetID())
end

local function setStep(o, to)   -- one of STEPS
  local was = db[o.key]
  db[o.key] = math.max(o.min, math.min(o.max, math.floor(to / o.step + .5) * o.step))
  if o.key == "scale" and db.pos then   -- the corner stays where it is
    db.pos[1], db.pos[2] = db.pos[1] * was / db.scale, db.pos[2] * was / db.scale
  end
  dress()
  refresh()
end

-- The keys (Bindings.xml): action, what the key list calls it, and the typed command it does
local KEYS = { { "QUESTDM_JOURNAL", "Quest journal", "journal" }, { "QUESTDM_ZONES", "Chains by zone", "zones" }, { "QUESTDM_CHECK", "Check now", "check" },
  { "QUESTDM_SHOW", "Show hidden quests", "show" }, { "QUESTDM_BOX", "Quest DM options", "options" } }
for _, k in ipairs(KEYS) do _G["BINDING_NAME_" .. k[1]] = k[2] end
function QuestDM_Key(word) command(word) end   -- what a key press calls

-- Esc > Options > AddOns > Quest DM: the game's own checkboxes, sliders and buttons, so it looks and works like any other page there
-- (search and the Defaults button too). Built from a list; the game draws it.
function gameOptions()
  local api = rawget(_G, "Settings")
  if not (api and api.RegisterVerticalLayoutCategory and api.RegisterProxySetting and rawget(_G, "CreateSettingsButtonInitializer")) then return end
  local cat, layout = api.RegisterVerticalLayoutCategory("Quest DM")
  local busy = false   -- the page itself is making the change
  local function setting(word, text, normal, get, set)
    return api.RegisterProxySetting(cat, "QUESTDM_" .. word:upper(), type(normal), withHer(text), normal, get, function(value)
      busy = true
      set(value)
      busy = false
    end)
  end
  function ns.pageChanged(word)   -- changed with the gear or a typed command while the page is open
    if not busy then api.NotifyUpdate("QUESTDM_" .. word:upper()) end
  end
  local function lines(tip, last) return function() return withHer(table.concat(tip, "\n\n") .. (last and "\n\n" .. last or "")) end end
  local function header(text) layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(withHer(text))) end
  local function push(text, verb, fn, tip) layout:AddInitializer(CreateSettingsButtonInitializer(withHer(text), verb, fn, tip, true)) end

  api.CreateDropdown(cat, setting("rate", "Check my quests every", RATE, function() return db.rate end, setRate), function()
    local list = api.CreateControlTextContainer()
    for _, n in ipairs(RATES) do list:Add(n, n == FAST and "1 second (in town)" or n == 60 and "1 minute" or n .. " seconds", (rateTip(n))) end
    return list:GetData()
  end, function() return "How often your quests are compared with the dungeon master's.\n\n" .. select(2, rateTip(RATE)) end)

  StaticPopupDialogs.QUESTDM_SURE = { text = "%s", button1 = YES, button2 = NO, timeout = 0, whileDead = true, hideOnEscape = true,
    OnAccept = function(_, word) command(word) end }
  local function press(word)   -- a button for something that exists nowhere else
    for _, o in ipairs(COMMANDS) do
      if o.word == word then
        push(o.text, o.verb, function()
          if not o.sure then return command(o.word) end
          StaticPopup_Show("QUESTDM_SURE", "Quest DM\n\n" .. o.text .. "? This changes it for the whole group.", nil, o.word)
        end, lines(o.tip, "Typed: /qdm " .. o.word))
      end
    end
  end
  header("Dungeon master")
  press("set") press("alt") press("clear") press("who")

  local parent
  for _, sect in ipairs(SECTIONS) do
    header(sect[2])
    for _, o in ipairs(TOGGLES) do
      if o.sect == sect[1] then
        local box = api.CreateCheckbox(cat, setting(o.word, o.text, o.normal ~= false, function() return isOn(o) end, function(on) switch(o, on) end),
          lines(o.tip, o.others and "Does nothing for the dungeon master."))
        if o.key == "auto" then parent = box
        elseif o.key == "fromNPC" or o.key == "fromShare" then box:SetParentInitializer(parent, function() return db.auto end) end
      end
    end
    if sect[1] == "box" then
      for _, o in ipairs(STEPS) do
        local range = api.CreateSliderOptions(o.min, o.max, o.step)
        range:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(v) return o.percent and math.floor(v * 100 + .5) .. "%" or tostring(math.floor(v + .5)) end)
        api.CreateSlider(cat, setting(o.word, o.text, o.normal, function() return db[o.key] end, function(v) setStep(o, v) end), range, o.tip)
      end
      press("test") press("reset")
    end
  end
  header("Quest journal")
  api.CreateCheckbox(cat, setting("whole", "Show every step", false, function() return db.matrix.whole or false end, function(on)
    db.matrix.whole = on
    ns.matrixRefresh(true)
  end), "On: every quest of a chain gets its own card.\n\nOff: long stretches become one card, such as \"5 more steps\", and side quests are only counted. Click a card like that to open it.")
  api.CreateCheckbox(cat, setting("map", "Open the map with an arrow", true, function() return db.matrix.map ~= false end, function(on)
    db.matrix.map = on
  end), "On: when you click a quest in the journal and get an arrow, the world map opens on that zone. The journal stays open next to it. Not in combat.\n\nOff: you only get the arrow.")
  local range = api.CreateSliderOptions(.7, 1.4, .1)
  range:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(v) return math.floor(v * 100 + .5) .. "%" end)
  api.CreateSlider(cat, setting("book", "Quest journal size", 1, function() return db.matrix.book or 1 end, function(v)
    local was, k = db.matrix.book or 1, math.floor(v * 10 + .5) / 10
    if db.matrix.place then for i = 1, 2 do db.matrix.place[i] = db.matrix.place[i] * was / k end end   -- the corner stays where it is
    db.matrix.book = k
    ns.matrixRefresh(true)
  end), range, "Makes the whole journal bigger or smaller, the text too.")
  header("Keys")   -- real key rows, as in the game's own key list
  local keys, row = rawget(_G, "C_KeyBindings"), rawget(_G, "CreateKeybindingEntryInitializer")
  for _, action in ipairs(KEYS) do
    local ok, index = pcall(function() return keys.GetBindingIndex(action[1]) end)
    if ok and index and row then
      local made, init = pcall(row, index, true)
      if made and init then
        pcall(function() init:AddSearchTags(action[2]) end)
        layout:AddInitializer(init)
      end
    end
  end
  api.RegisterAddOnCategory(cat)
  category = cat
end
end

do
-- Made-up names on real quests, so Alt + click has something to show. Enough of them to try stretching and scrolling alone.
local SAMPLE = {
  { kind = "theirs", quest = 65, who = { "Anna", "Ben", "Clara", "Dave" }, title = "The Defias Brotherhood" },
  { kind = "mine", quest = 214, who = { "Ben" }, title = "Red Silk Bandanas" },
  { kind = "took", quest = 168, who = { "Clara" }, title = "Collecting Memories" },
  { kind = "dropped", quest = 2040, who = { "Clara" }, title = "Underground Assault" },
  { kind = "mine", quest = 12, who = { "Anna", "Dave" }, title = "The People's Militia" },
  { kind = "theirs", quest = 36, who = { "Ben" }, title = "Westfall Stew" },
  { kind = "mine", quest = 22, who = { "Anna", "Ben", "Clara", "Dave" }, title = "Goretusk Liver Pie" },
  { kind = "theirs", quest = 64, who = { "Dave" }, title = "The Forgotten Heirloom" },
  { kind = "note", quest = 184, who = { "Clara" }, title = "Furlbrow's Deed", text = "took it. You already did this one." },
  { kind = "mine", quest = 103, who = { "Anna", "Clara" }, title = "Keeper of the Flame" },
  { kind = "theirs", quest = 117, who = { "Anna", "Ben" }, title = "Thunderbrew" },
  { kind = "mine", quest = 176, who = { "Anna", "Ben", "Dave" }, title = 'WANTED: "Hogger"' },
  { kind = "took", quest = 373, who = { "Anna" }, title = "The Unsent Letter" },
  { kind = "theirs", quest = 9, who = { "Ben", "Dave" }, title = "The Killing Fields" },
}
for i, e in ipairs(SAMPLE) do e.key, e.id = "t" .. i, i end

local function rowHeight(e, width)
  if db.slim then return clicked[e.key] and ROW or Box.SLIM end   -- a fresh message needs its second line
  return ROW + #nameLines(e, width) * LINE
end

-- How many rows fit, going from quest `from` down (step 1) or up (step -1), and how much height they take. Always at least one.
local function fit(list, from, step, most, space, width)
  local k, used, i = 0, 0, from
  while list[i] and k < most do
    local h = rowHeight(list[i], width)
    if k > 0 and used + h > space then break end
    k, used, i = k + 1, used + h, i + step
  end
  return k, used
end

local function setRow(r, e, width)
  local names = {}
  if db.slim and not clicked[e.key] then
    r.sub:SetText("")
    r.who:SetText(people(e.who))
    local w = math.min(math.floor(width * .45), math.ceil(r.who:GetUnboundedStringWidth()) + 1)   -- the title is cut first
    r.who:SetWidth(w)
    r.title:SetPoint("TOPRIGHT", r, "TOPRIGHT", -w - 12, -3)
  else
    if not db.slim then names = nameLines(e, width) end
    r.sub:SetText(describe(e))
    r.who:SetText("")
    r.title:SetPoint("TOPRIGHT", r, "TOPRIGHT", -6, -3)
  end
  for j, s in ipairs(r.names) do s:SetText(names[j] or "") end
  r.title:SetText(e.title)
  r.strip:SetColorTexture(unpack(COLOR[e.kind]))
end

function draw(list)
  if testing then list = SAMPLE end
  entries = list
  if Box.drag and (db.folded or db.locked) then Box.stop() end
  local n, open = #list, not db.folded
  if not testing and (closed or not dm or not db.raid and IsInRaid()) then F:Hide() return end   -- up the whole time while grouped with the DM
  local compared = dm == me and next(peers) or dm ~= me and dm and peers[dm] and peers[dm].log
  if not testing and db.quiet and n == 0 and compared and not settingsOpen() then F:Hide() return end   -- his choice: only when something is off
  local hidden = count(char.hidden)
  if testing then F.label:SetText("Quest DM test: " .. n)
  elseif n > 0 then F.label:SetText((hidden > 0 and "Out of sync: " or "Quests out of sync: ") .. n)   -- shorter: the hidden count has to fit too
  elseif muted > 0 then F.label:SetText("Nothing to show, " .. muted .. " switched off")
  elseif dm == me and not next(peers) then F.label:SetText("No one else has Quest DM on")
  elseif dm ~= me and not (peers[dm] and peers[dm].log) then F.label:SetText("No quest list from " .. short(roster[dm] and roster[dm].name or "her") .. " yet")
  else F.label:SetText("|cff66dd66Quests in sync|r") end
  F.hid.text:SetText("(" .. hidden .. " hidden)")
  F.hid:SetShown(hidden > 0 and compared and not testing or false)
  F.fold.text:SetText(open and "-" or "+")

  -- What fits: the number of quests asked for (dragged up or down: what the mouse's height holds), never more than the screen does.
  local sized = Box.drag and Box.drag.tall
  local width, most, unit = Box.drag and Box.drag.w or db.width, sized and MOST_ROWS or db.lines, db.slim and Box.SLIM or ROW
  local space = (sized and Box.drag.h or UIParent:GetHeight() / db.scale) - HEAD - FOOT
  local function measure(w)
    local atEnd = fit(list, n, -1, most, space, w)   -- so that the last quest can be scrolled fully into sight
    scroll = math.max(0, math.min(scroll, n - atEnd))
    local k, used = fit(list, scroll + 1, 1, most, space, w)
    return k, used, n - atEnd
  end
  local rowWidth = width
  local k, used, furthest = measure(rowWidth)
  local bar = open and k < n
  if bar then   -- rows end left of the scroll bar, which can push names onto one more line
    rowWidth = width - Box.BAR
    k, used, furthest = measure(rowWidth)
  end

  local y = HEAD
  for i = 1, math.max(#rows, open and k or 0) do
    rows[i] = rows[i] or newRow()
    local r, e = rows[i], open and i <= k and list[i + scroll] or nil
    r.e = e
    if e then
      local h = rowHeight(e, rowWidth)
      r:SetHeight(h)
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", F, "TOPLEFT", 0, -y)
      r:SetPoint("TOPRIGHT", F, "TOPRIGHT", bar and -Box.BAR or 0, -y)
      y = y + h
      setRow(r, e, rowWidth)
      if r.key ~= e.key then r.fade:Stop() end
      if db.glow and loud[e.key] and GetTime() - shown[e.key] < .5 then r.fade:Play() end
      r.key = e.key
      r:Show()
    else r.key = nil r:Hide() end
  end

  if Box.drag then   -- "Room for N quests": a list shorter than the space counts on at the normal row height
    local room = k + (k == n and math.floor(math.max(0, space - used) / unit) or 0)
    Box.drag.room = sized and math.max(Box.FEWEST, math.min(MOST_ROWS, room)) or db.lines
  end
  local extra = open and n - k or 0
  local grip = open and not db.locked
  F.more:SetText(extra > 0 and not Box.drag and extra .. " more" or "")
  F.more:SetPoint("RIGHT", F.foot, "RIGHT", grip and -19 or -7, 0)
  local line = db.count or extra > 0 or Box.drag ~= nil   -- the bottom line
  F.foot:SetShown(line)
  F.status:SetShown(db.count or Box.drag ~= nil)
  local bottom = line and FOOT or grip and db.slim and 14 or 3   -- without that line the corner would sit on a one-line row's names
  if db.tall and open then y = math.max(y, HEAD + math.min(db.lines, math.floor(space / unit)) * unit) end
  F:SetWidth(width)
  local high = Box.drag and math.max(Box.drag.h, sized and 0 or y + bottom) or y + bottom   -- dragged: the mouse's
  if Box.held and bar and IsMouseButtonDown("LeftButton") then high = math.max(high, Box.held) Box.held = high else Box.held = nil end
  F:SetHeight(high)
  F.grip:SetShown(grip)
  F.bar:SetShown(bar)
  if bar then
    Box.sliding = true
    F.bar:SetPoint("BOTTOMRIGHT", F, "BOTTOMRIGHT", -1, bottom + 1)
    F.bar:SetMinMaxValues(0, furthest)
    F.bar:SetValue(scroll)
    Box.sliding = false
  end
  F:Show()
  foot()
  drawSettings()
end

end

---------------------------------------------------------------------------------------------------
-- what the quest journal (Matrix.lua) needs
---------------------------------------------------------------------------------------------------
do
-- Q asks the group which of some quests they did, K answers. Everyone hears every answer, so nothing is asked twice.
-- Only while someone has the journal open. Versions before 1.6 don't answer: after three tries they aren't asked any more.
local need, asked, askNo, askedAt = {}, {}, 0, -100   -- the quests in my journal; what I asked last, and when
local watched, toldReady, lastReady = 0, nil, ""      -- somebody has the journal open until then; my "ready to turn in" list

local function questID(x) return x and #x < 6 and tonumber(x, 36) or nil end   -- nothing a game function would choke on
local function isReady(id) return C_QuestLog.IsComplete(id) or C_QuestLog.ReadyForTurnIn(id) or false end
local function readyList()
  local t = {}
  for id in pairs(mine) do if isReady(id) then t[#t + 1] = b36(id) .. "+" end end
  table.sort(t)
  return t
end

function ns.checkReady()   -- my objectives changed
  local list = readyList()
  local text = table.concat(list, ",")
  if text ~= lastReady then lastReady = text refresh() end
  ns.matrixRefresh()   -- "3/8" on a card
  if GetTime() < watched and text ~= toldReady then
    toldReady = text
    table.insert(list, 1, "0@")
    sendParts("K", list)
  end
end

function on.Q(p, k, body)   -- this player's journal wants to know which of these quests I did
  local q = readParts(p, "partQ", body, function(t, x)
    if not t.no then t.no = x elseif #t < 150 then t[#t + 1] = questID(x) end
  end)
  if not (q and q.no) then return end
  p.question, watched = q, GetTime() + 100
  soon("answer " .. k, .3 + math.random() * 1.5, function()
    local items, list = { q.no .. "@" .. k }, readyList()
    for _, id in ipairs(q) do if not mine[id] and (myDone[id] or flagged(id)) then items[#items + 1] = b36(id) end end
    toldReady = table.concat(list, ",")
    for _, x in ipairs(list) do items[#items + 1] = x end
    sendParts("K", items)
  end)
end

function on.K(p, k, body)   -- "4w" = did it, "4w+" = ready to turn in. The first item says which question this answers
  local a = readParts(p, "partK", body, function(t, x)
    if not t.ref then t.ref, t.done, t.ready = x, {}, {} return end
    local n, plus = x:match("^(%w+)(%+?)$")
    local id = questID(n)
    if id then t[plus == "+" and "ready" or "done"][id] = true end
  end)
  if not (a and a.ref) then return end
  p.ready, p.deaf = a.ready, nil
  p.fin, p.sure = p.fin or {}, p.sure or {}   -- quests they did; quests we have an answer about
  for id in pairs(a.done) do p.fin[id], p.sure[id] = true, true end
  local no, who = (a.ref or ""):match("^(%d+)@(.*)$")
  local q = who == me and asked or who and peers[who] and peers[who].question
  if q and q.no == no then for _, id in ipairs(q) do p.sure[id] = true end end
end

local function unknown(p, id) return not (p.q[id] or p.done[id] or p.fin and p.fin[id] or p.sure and p.sure[id]) end
local function ask()
  if not (ready and IsInGroup() and ns.matrixShown()) or GetNumGroupMembers() > 5 then return end   -- a raid would be too many messages
  local now, ids, new, who = GetTime(), {}, false, {}
  local had = {}
  for _, id in ipairs(asked) do had[id] = true end
  for id in pairs(need) do
    local open = false
    for k, p in pairs(peers) do
      if p.log and online(k) and (p.deaf or 0) < 3 and unknown(p, id) then open, who[p] = true, true end
    end
    if open then ids[#ids + 1] = id new = new or not had[id] end
  end
  local wait = (#ids == 0 and 60 or new and 3 or 15) - (now - askedAt)   -- nothing new: only says the journal is still open
  if wait > 0 then return soon("ask", wait, ask) end
  table.sort(ids)
  askNo, askedAt = askNo + 1, now
  asked = { no = tostring(askNo) }
  local items = { asked.no }
  for i = 1, math.min(#ids, 150) do asked[i], items[i + 1] = ids[i], b36(ids[i]) end
  for p in pairs(who) do p.deaf = (p.deaf or 0) + 1 end
  unqueue("Q")
  sendParts("Q", items)
  soon("ask", 15, ask)
end
function ns.ask(set)
  need = set
  if GetTime() - askedAt > 90 then   -- the journal was closed for a while: somebody may have done more since, and the message got lost
    for _, p in pairs(peers) do p.sure = nil end
  end
  soon("ask", .5, ask)
end

function ns.forget()   -- left the group
  need, asked, askedAt, watched, toldReady = {}, {}, -100, 0, nil
  ns.forgetChains()
end

function ns.members()
  local list = {}
  for k, r in pairs(roster) do
    local p, _, class = peers[k], UnitClass(r.unit)
    if secret(class) or not class then class = p and p.class ~= "" and p.class or nil end
    list[#list + 1] = { key = k, name = short(r.name), full = r.name, class = class, unit = r.unit, dm = k == dm, addon = p ~= nil,
      known = p and p.log or false, silent = p and (p.deaf or 0) >= 3 or false }   -- silent: has a version that doesn't answer
  end
  local name = nameOf("player") or me
  list[#list + 1] = { key = me, name = short(name), full = name, class = myClass, unit = "player", me = true, dm = dm == me, addon = true, known = ready }
  table.sort(list, function(a, b)
    if a.dm ~= b.dm then return a.dm end
    if (a.me or false) ~= (b.me or false) then return a.me or false end
    return a.key < b.key
  end)
  return list
end

function ns.quests()
  local set = {}
  for id in pairs(mine) do set[id] = true end
  for k, p in pairs(peers) do
    if roster[k] then for id, flags in pairs(p.q) do if not forClass(id, flags) then set[id] = true end end end
  end
  return set
end

function ns.state(k, id)
  if k == me then return mine[id] and (isReady(id) and "ready" or "on") or (myDone[id] or flagged(id)) and "done" or "no" end
  local p = peers[k]
  if not (p and p.log) then return nil end
  if p.q[id] then return p.ready and p.ready[id] and "ready" or "on" end
  if p.done[id] or p.fin and p.fin[id] then return "done" end
  return p.sure and p.sure[id] and "no" or nil
end

local function lineFor(id)   -- the quest as if it were a line on the list, so a click does the same
  local e = { id = id, who = {}, kind = mine[id] and (dm == me and "mine" or "dropped") or dm == me and "theirs" or "took" }
  for k, p in pairs(peers) do
    if online(k) and p.log then
      if mine[id] then if not (p.q[id] or p.done[id] or p.fin and p.fin[id]) then e.who[#e.who + 1] = k end
      elseif p.q[id] then e.who[#e.who + 1] = k end
    end
  end
  table.sort(e.who)
  e.key = e.kind .. ":" .. id
  return #e.who > 0 and e or nil   -- nobody to share it with, or nobody has it
end
function ns.click(id)
  local e = lineFor(id)
  if not e then return nil end
  local list, there = {}, false
  for i, x in ipairs(entries) do list[i], there = x, there or x.id == id end
  if not there then list[#list + 1] = e end
  return clickRow(e, list)
end
function ns.clickText(id)
  local e = lineFor(id)
  if not e then return nil end
  if not db.click then return "Left-click is switched off (gear)" end
  local g = db.npc[id]
  if needGiver(e) then return canPoint(g) and "Click: your own arrow to " .. g.n or "Get it from " .. g.n .. ", " .. g.w end
  if locked(e) then return dm == me and e.kind == "mine" and g and g.m and "Click: send them an arrow to " .. g.n or "Can't be shared." end
  return mine[id] and "Click: share it with the party" or "Click: ask " .. (#e.who > 1 and "one of them" or people(e.who)) .. " to share it"
end
ns.title, ns.soon = titleOf, soon
ns.on, ns.send = on, send   -- Detail.lua asks the group for quest texts
function ns.classOnly(id) return classOnly[id] or false end
end

do
-- The chains come from QuestieDB, but only one person in the group needs it: whoever is missing chains asks (G),
-- and someone who has them sends the links (J). Everyone hears those, so they go out once. Matrix.lua checks and keeps them.
local want, chainNo, chainAt, tries = {}, 0, -100, {}   -- quests I miss chains for; my last question; how often I asked per quest
local covered = {}                                      -- [quest] = when its links last went round
local function askChains()
  if not (ready and IsInGroup() and ns.matrixShown()) or GetNumGroupMembers() > 5 then return end
  local wait = 10 - (GetTime() - chainAt)
  if wait > 0 then return soon("chains", wait, askChains) end
  local items = { tostring(chainNo + 1) }
  for _, id in ipairs(want) do
    if (tries[id] or 0) < 3 and #items <= 60 then   -- after three tries: nobody here has it
      tries[id] = (tries[id] or 0) + 1
      items[#items + 1] = b36(id)
    end
  end
  if #items == 1 then return end
  chainNo, chainAt = chainNo + 1, GetTime()
  unqueue("G")
  sendParts("G", items)
  soon("chains", 20, askChains)
end
function ns.askChains(ids)
  want = ids
  if #ids > 0 then soon("chains", 1, askChains) end
end

function on.G(p, k, body)
  local q = readParts(p, "partG", body, function(t, x)
    if not t.no then t.no = x elseif #t < 60 and #x < 6 then t[#t + 1] = tonumber(x, 36) end
  end)
  if not (q and q.no) then return end
  p.chainQuestion = q
  if not ns.hasChains() then return end
  soon("chains for " .. k, .5 + math.random() * 4, function()   -- the first one to answer spares the others the work
    local ids = {}
    for _, id in ipairs(q) do if GetTime() - (covered[id] or -100) > 30 then ids[#ids + 1] = id end end
    if #ids == 0 then return end
    ns.exportChains(ids, function(records)
      for _, id in ipairs(ids) do
        if GetTime() - (covered[id] or -100) > 30 then ids.open = true end
        covered[id] = GetTime()
      end
      if ids.open and channel() then sendParts("J", { q.no .. "@" .. k, unpack(records) }) end
    end)
  end)
end

function on.J(p, k, body)
  local a = readParts(p, "partJ", body, function(t, x)
    if not t.ref then t.ref = x elseif #t < 400 then t[#t + 1] = x end
  end)
  if not a then return end
  local no, who = (a.ref or ""):match("^(%d+)@(.*)$")
  local q = who and peers[who] and peers[who].chainQuestion
  if q and q.no == no then for _, id in ipairs(q) do covered[id] = GetTime() end end
  ns.importChains(a)
end

function ns.forgetChains() want, chainAt, tries, covered = {}, -100, {}, {} end
end

---------------------------------------------------------------------------------------------------
-- commands
---------------------------------------------------------------------------------------------------
do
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
  say("the main switches are in the gear on the box, everything is under Esc > Options > AddOns > Quest DM (/qdm menu). Hover over anything there to see what it does.")
end

local function pick(text)   -- a typed name, or the target
  if text:lower() == "me" then return nameOf("player") end
  if text ~= "" then
    for k, r in pairs(roster) do if isEntry(k, key(text)) then return r.name end end
    return (text:gsub("[:;|=]", ""):sub(1, 40))
  end
  return UnitIsPlayer("target") and nameOf("target") or nil
end

function command(input)
  local word, rest = strtrim(input or ""):match("^(%S*)%s*(.-)$")
  word = word:lower()
  if word == "set" or word == "alt" then
    local name = pick(rest)
    if not name then return say("target her first, or type her name: /qdm " .. word .. " First Last") end
    local names = {}
    if word == "alt" and newest > (db.dm and db.dm.stamp or 0) then   -- adding to an outdated list would drop names for everyone
      sendH("")
      return say("someone has a newer list of her characters. Getting it now, try again in a few seconds.")
    end
    if word == "alt" and db.dm then
      for _, n in ipairs(db.dm.names) do if key(n) ~= key(name) then names[#names + 1] = n end end
    end
    names[#names + 1] = name
    if #names > MOST_NAMES then return say("her list is full (" .. MOST_NAMES .. " characters), no room for " .. name .. ".") end
    saveDM(names)
    soon("hello", 0.5, function() hello("*") sendNames() end)
  elseif word == "clear" then
    saveDM({})
    soon("hello", 0.5, function() hello("*") end)
  elseif word == "test" then
    testing = not testing
    if testing then db.folded = false say("sample list on. Drag it by the top bar, stretch it by the bottom right corner, Alt + click a line to see a quest. /qdm test again to close it.") end
    update()
  elseif word == "journal" or word == "matrix" then ns.toggleMatrix()
  elseif word == "zones" then ns.toggleMatrix("zones")
  elseif word == "classes" then ns.toggleMatrix("class")
  elseif word == "search" then ns.findQuest(rest)
  elseif word == "menu" then openOptions()
  elseif word == "check" then
    checkNow()
    if not dm then say("the dungeon master isn't in your group, so there is nothing to check.") end
  elseif word == "options" or word == "settings" then settings()
  elseif word == "show" then
    closed, db.folded = false, false
    wipe(char.hidden)
    refresh()
    if not dm then say("the box shows when you're grouped with the dungeon master. /qdm test to see it now.")
    elseif db.quiet then say("the box is hidden while all quests match. The gear or /qdm stay changes that.") end
  elseif word == "reset" then
    Box.stop()
    db.pos, db.locked = nil, nil
    for _, o in ipairs(STEPS) do if o.key ~= "dark" then db[o.key] = o.normal end end   -- size, number of quests, width
    dress()
    refresh()
    drawSettings()
    if ns.pageChanged then for _, w in ipairs({ "drag", "size", "lines", "width" }) do ns.pageChanged(w) end end
  else
    for _, o in ipairs(TOGGLES) do
      if o.word == word then
        switch(o, not isOn(o))
        return say(withHer(o.text) .. ": " .. (isOn(o) and "on" or "off") .. (o.others and dm == me and ". It doesn't do anything while you are the dungeon master." or "."))
      end
    end
    status()
  end
end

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
  if db.auto == nil then db.auto = true end
  db.matrix = db.matrix or {}
  if db.version ~= VERSION then db.version, db.matrix.learned = VERSION, nil end   -- chains others sent: start fresh, in case some were wrong
  ns.settings, ns.db = db.matrix, db
  for _, o in ipairs(STEPS) do   -- missing or silly: the normal value
    local v = tonumber(db[o.key])
    if v and v == v then
      if o.step >= 1 then v = math.floor(v / o.step + .5) * o.step end
      db[o.key] = math.max(o.min, math.min(o.max, v))
    else db[o.key] = o.normal end
  end
  db.tall, db.slim = db.tall == true, db.slim == true
  for _, k in ipairs({ "arrows", "click", "abandon", "fromNPC", "fromShare", "lack", "extra", "notes", "glow", "reopen", "count", "raid", "news" }) do if db[k] == nil then db[k] = true end end
  db.rate = db.rate or RATE
  if db.rate < FAST then db.rate = FAST elseif db.rate == 300 then db.rate = 60   -- the choices were different before
  elseif db.rate ~= FAST and db.rate ~= 60 then db.rate = RATE end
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
  readReplies()
  clearPin()   -- left over from before a /reload
  watchTomTom()
  build()
  gameOptions()
  SLASH_QUESTDM1 = "/qdm"
  SlashCmdList.QUESTDM = command
  soon("group", 2, readGroup)
  C_Timer.After(8, start)   -- an empty quest log never sends an update
end

function E.GROUP_ROSTER_UPDATE() soon("group", 0.5, readGroup) end
function E.GROUP_LEFT() soon("group", 0.5, readGroup) end
function E.UNIT_CONNECTION() refresh() end
function E.CHAT_MSG_SYSTEM(text) shareReply(text) end
function E.UI_INFO_MESSAGE(_, text) shareReply(text) end
function E.PLAYER_REGEN_ENABLED()
  shareNext()
  refresh()
end
function E.QUEST_DETAIL()   -- a quest is being offered: remember by whom
  if ns.learnOffered then ns.learnOffered() end   -- and its text, before anything accepts it
  window = GetQuestID()
  if not UnitExists("questnpc") then return autoAccept() end   -- a poster or an item
  if UnitIsPlayer("questnpc") then   -- somebody's share: no arrow needed, just Accept
    local id = GetQuestID()
    offered[id], go[id], givers[id] = GetTime(), nil, nil
    autoAccept()
    return refresh()
  end
  local name = nameOf("questnpc")
  if not name then return autoAccept() end
  local map = C_Map.GetBestMapForUnit("player")
  local pos = map and C_Map.GetPlayerMapPosition(map, "player")
  local w, x, y = GetZoneText(), nil, nil
  if pos then
    x, y = pos:GetXY()
    w = ("%s %d, %d"):format(w, x * 100, y * 100)
  end
  givers[GetQuestID()] = { n = name:gsub("[:|]", ""), w = w:gsub("[:|]", ""), m = pos and map or nil, x = x, y = y }
  autoAccept()
end
function E.SKILL_LINES_CHANGED() ns.skillsChanged() end
function E.QUEST_FINISHED() window = nil end
function E.GOSSIP_SHOW()   -- an NPC with several things to say: open the next quest she has
  if not db.fromNPC then return end
  for _, q in ipairs(C_GossipInfo.GetAvailableQuests()) do
    if wantIt(q.questID) and once("open" .. q.questID) then return C_GossipInfo.SelectAvailableQuest(q.questID) end
  end
end
function E.QUEST_GREETING()   -- the same, for NPCs with a plain quest list
  if not db.fromNPC then return end
  for i = 1, GetNumAvailableQuests() do
    local _, _, _, _, id = GetAvailableQuestInfo(i)
    if id and wantIt(id) and once("open" .. id) then return SelectAvailableQuest(i) end
  end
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
  if not ready then return end
  if classOnly[id] then return refresh() end   -- only for my own arrow and the class page
  if mine[id] then settle(id) end
  fresh[id], gone[id] = GetTime(), nil
  soon("scan", 0.1, rescan)
end
function E.QUEST_REMOVED(id)   -- the game says it is gone: no need to look at the log
  if ready then lose(id) end
  if ready and classOnly[id] then refresh() end
end
function E.QUEST_TURNED_IN(id)
  turnedIn[id], abandoned[id] = true, nil
  if ready and classOnly[id] then refresh() end
end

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
