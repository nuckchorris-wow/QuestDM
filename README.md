# Quest DM (WoW Forever)

Keeps your party's quests in step with one main player, the "dungeon master". Everyone in the group needs it.

## Install
1. Download [QuestDM.zip](https://github.com/nuckchorris-wow/QuestDM/releases/latest/download/QuestDM.zip) (always the newest version).
2. Unzip it into `World of Warcraft\_forever_\Interface\AddOns`, so you get `AddOns\QuestDM\QuestDM.toc`.
3. Restart WoW.

## Update
Same steps, replacing the old files. If someone in your group has a newer version, the addon tells you in chat. Your settings stay.

## Use
- The box shows quests that don't match, one entry per quest, with the names of everyone it's about underneath. It stays up while you're grouped with the dungeon master.
- Left-click a quest to share it, right-click to hide it. Click "(2 hidden)" at the top to get hidden quests back.
- Alt + click a quest to see what it is before you ask for it: it opens in the quest journal. Nothing is shared, asked or hidden by that.
- Drag the box by its top bar to move it, and by its bottom right corner to make it wider or show more quests (3 to 30). A scroll bar appears when there are more. Right-click the corner for the display options.
- When the dungeon master abandons a quest you still have, right-click it to abandon yours too (shift + right-click hides it).
- Class quests never show in the box. They have their own page in the journal.
- Quests the dungeon master has are accepted for you, from an NPC or a share. Hold Shift to skip one.
- Arrows: the dungeon master clicks a quest on her list. Whoever can't get it by sharing gets a waypoint to the quest giver in their own [TomTom](https://www.curseforge.com/wow/addons/tomtom), numbered if there are several. Without TomTom it's a pin on your map.
- Quest journal (the four squares on the box, or `/qdm journal`): your quest chains as trees, with where you are, what's next and where they end. Class icons show where the others are. Quests for a profession stay hidden until you learn it. The chains come from the quest database of [Questie](https://www.curseforge.com/wow/addons/questie). Only one person in the group needs Questie, their addon sends the chains to the others.
- Zoom a chain with the mouse wheel or the - and + buttons, and hold the left mouse button to move it around. Fit shows the whole chain.
- Chains by zone (the second tab at the bottom of the journal, or `/qdm zones`): the big quest chains, by continent and the zone they start in, with who gives the first quest, how far you are, and an arrow to the start. "Read more" on a chain opens the details. Good for deciding where to begin while you fly somewhere. You need Questie yourself for this page.
- Dungeons (next to the continents on the zone page): every dungeon and raid on its own, with its quests and everything you need to do before them, also outside the dungeon.
- Class quests (the third tab, or `/qdm classes`): the quests of all nine classes, one class at a time, whatever you play. Yours show how far you are, the others where they start.
- Search (the last tab, or `/qdm search kobold`): type part of a quest's name to find it. You see where you are with it, where it starts, and which other quests want the same mobs, so you can do them together. Needs Questie on your own PC.
- Click a quest in the journal that you don't have yet: you get your own arrow to where it starts, and the world map opens on that zone. The journal stays open next to the map. You can switch the map off in the options.
- Right-click a step in the journal (or a chain on the left, or on the zone page): the quest as its quest giver shows it, on a page in the journal itself, with the text, objective, items with their tooltips, money, XP and reputation. The quests of the same chain are listed next to it, so you can move between them. The game only has a quest's text for people who have the quest or are offered it, so it fills in once you, or someone in your group with Quest DM, has seen it. With the addon [LibQuestDB](https://www.curseforge.com/wow/addons/questdb) installed, most of them show right away. Reward items and money work the same way: the game only has them for quests you have or are offered, so the rest comes from what you've seen before, the dungeon journal addon or LibQuestDB if you have them, and Questie.
- The two arrows at the top left of the journal go one level out or in: one quest, its chain, all the chains of a zone, dungeon or class, and just the list. Each tab remembers where you were. Esc closes the journal.
- An orange x2 on a quest: another quest wants the same mobs, so do them together. Hover over it to see which one. Shift + right-click it (Alt for a second one) to see that quest's chain, with a button to go back. It turns grey once that's done. Needs Questie on your own PC.
- Gear on the box: how often your quests are checked, the main switches and the commands you use most. Hover over anything to see what it does.
- Esc > Options > AddOns > Quest DM: everything, such as setting the dungeon master and how the box looks: its size, width and background, how many quests show, one line per quest, always at full height, and a reset.
- Keys (on that options page, under Keys): set your own for the journal, chains by zone, check now, show hidden quests and the Quest DM options. None are set to begin with.
- Your settings only change your own game. Only setting, adding or removing the dungeon master changes it for the whole group.

## Safety
- Only download it from this page.
- The zip holds exactly eight files, all plain text: `QuestDM.toc`, `Config.lua`, `QuestDM.lua`, `Zones.lua`, `Pairs.lua`, `Matrix.lua`, `Detail.lua`, `Bindings.xml`. There is no program to run. If you ever see an `.exe`, it isn't from here.
- It never turns in quests and never types in chat. It only accepts quests the dungeon master has, and only abandons a quest when you right-click a line saying the dungeon master dropped it.
