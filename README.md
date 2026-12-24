# Quest DM (WoW Forever)

Keeps your party's quests in step with one main player, the "dungeon master". Everyone in the group needs it.

## Install
1. Download [QuestDM.zip](https://github.com/nuckchorris-wow/QuestDM/releases/latest/download/QuestDM.zip) (always the newest version).
2. Unzip it into `World of Warcraft\_forever_\Interface\AddOns`, so you get `AddOns\QuestDM\QuestDM.toc`.
3. Restart WoW.

## Update
Same steps, replacing the old files. If someone in your group has a newer version, the addon tells you in chat. Your settings stay.

## Use
- The box shows quests that don't match. It stays up while you're grouped with the dungeon master.
- Left-click a line to share that quest, right-click to hide it.
- When the dungeon master abandons a quest you still have, right-click that line to abandon yours too (shift + right-click hides it).
- Class quests never show.
- Quests the dungeon master has are accepted for you, from an NPC or a share. Hold Shift to skip one, or turn it off with the gear or `/qdm auto`.
- Arrows: the dungeon master clicks a quest on her list. Whoever can't get it by sharing gets a waypoint to the quest giver in their own [TomTom](https://www.curseforge.com/wow/addons/tomtom), numbered if there are several. Only she can send them. Without TomTom it uses the game's map pin.
- Gear: settings. The dungeon master picks how often quests are checked: 1s for picking up quests in town, 10s or 1 min. Everyone can turn these on or off: accepting her quests, her arrows, hiding the box when all matches, locking the box.
- `/qdm` shows who is running it and all commands.

## Safety
- Only download it from this page.
- The zip holds exactly three text files: `QuestDM.toc`, `Config.lua`, `QuestDM.lua`. There is no program to run. If you ever see an `.exe`, it isn't from here.
- It never turns in quests and never types in chat. It only accepts quests the dungeon master has, and only abandons a quest when you right-click a line saying the dungeon master dropped it.
