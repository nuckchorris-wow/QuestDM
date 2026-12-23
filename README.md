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
- Skull button: the quest can't be shared. Click it near the quest giver to mark them.
- Gear: how often quests are checked (the dungeon master picks). 0.5s is for picking up quests in town, then 10s or 5 min.
- `/qdm` shows who is running it and all commands.

## Safety
- Only download it from this page.
- The zip holds exactly three text files: `QuestDM.toc`, `Config.lua`, `QuestDM.lua`. There is no program to run. If you ever see an `.exe`, it isn't from here.
- It never accepts or turns in quests, and never types in chat. It only abandons a quest when you right-click a line saying the dungeon master dropped it.
