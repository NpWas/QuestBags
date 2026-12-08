# QuestBags

Which items in your bags a quest still needs, and which are left over and can be deleted. For WoW Forever.

Quest items pile up: a quest is handed in and a few extras stay behind, a quest is dropped and its items
don't go with it. QuestBags looks at every item you carry and at Questie's quest database, and sorts the
items that belong to a quest into four groups:

| Group | Meaning | Mark in the bags |
|---|---|---|
| **Needed for quests in your log** | A quest in your log asks for it or handed it to you. Shows how far along you are, such as `3/8`. | Green tick |
| **Starts a quest** | Use it to take a quest you haven't done. | Yellow `!` |
| **Left over: safe to delete** | Every quest it is for is finished, no longer on offer, or not for your character. | Red cross |
| **For quests not in your log** | A quest you dropped or haven't taken, which you can still do. | Yellow `?` |

QuestBags never deletes anything itself. It tells you, and you decide.

## Requirements and dependencies

QuestBags is for **WoW Forever** (Interface 16001). It is not written for other versions of the game.

It works with three other add-ons. None of them is bundled: each is installed separately. QuestBags loads
without any of them and does what it can, but without QuestieDB, the quest database that Questie uses, it
cannot tell you what is left over.

| Add-on | Needed? | With it | Without it |
|---|---|---|---|
| [QuestieDB](https://github.com/Questie/QuestieDB/releases) | Needed for the leftovers | QuestBags knows which quest every item is for. | Only items your quest log names in an objective are marked as needed. Nothing is ever called a leftover. |
| [Questie](https://www.curseforge.com/wow/addons/questie) | Recommended | Its fixes to the database are read too: QuestBags waits for Questie to finish starting (up to a minute) before it reads the quests. | QuestBags reads QuestieDB as it is. |
| [Baganator](https://www.curseforge.com/wow/addons/baganator) | Optional | Each item gets its mark in a corner of its icon in your bags. | No marks in the bags. The window, the tooltip line and the chat line work with any bag add-on. |

Current versions of Questie need QuestieDB as well, so if you play with Questie you most likely have it
already: look for a `QuestieDB` folder next to `Questie` in your add-ons folder. If it is missing, take the
zip whose name ends in `-Forever.zip` from QuestieDB's releases page.

Written against QuestieDB 1.1.3, Questie 12.11.1 and Baganator 867.

## Installation

1. Install QuestieDB, if you don't have it yet (see above).
2. Download `QuestBags-<version>.zip` from this repository's **Releases** page. Take the attached zip, not
   GitHub's "Source code" archives: those unpack to a folder with the wrong name.
3. Unzip it into your add-ons folder:

   ```
   World of Warcraft/_forever_/Interface/AddOns/
   ```

   You should end up with `Interface/AddOns/QuestBags/QuestBags.toc`.
4. Restart the game. A `/reload` does not pick up a newly installed add-on.
5. On the character screen, open **AddOns** and check that QuestBags and QuestieDB are ticked.

With git instead of the zip, clone this repository into the add-ons folder as `QuestBags`:

```
git clone <this repository's URL> QuestBags
```

**Updating:** replace the `QuestBags` folder with the one from the new release, then restart the game.

**Removing:** delete the `QuestBags` folder. Its settings are in
`WTF/Account/<account>/SavedVariables/QuestBags.lua`.

## Use

There is nothing to set up. A few seconds after you log in QuestBags has read the quests, and from then on
it follows your bags and your quest log.

**In your bags (Baganator).** Items that belong to a quest carry one of the four marks from the table above,
in the top right corner of the icon. To move the mark to another corner, or to take it off, open Baganator's
settings and look for **Quest Bags** under **Icon Corners**.

**The window.** Type `/questbags` to open or close the list: the four groups, and beside each item the quest
it is for. Hover an item for its tooltip and the quests behind its mark. Hover a heading for what the group
means. Drag the window to move it; Esc closes it.

**Tooltips.** A leftover you carry says so on its own tooltip, with the quests it was for.

**Chat.** When something in your bags turns out to be a leftover, one chat line names it. An item is
mentioned once for as long as you carry it.

| Command | What it does |
|---|---|
| `/questbags` | Opens or closes the window |
| `/questbags chat` | Turns the chat line off, or back on |

`/qbags` works in place of `/questbags`. Settings are saved for the whole account.

### Deleting a leftover

1. Open the window with `/questbags`.
2. Click the item under **Left over: safe to delete** or **For quests not in your log**. It is now on your
   cursor.
3. Click anywhere outside your bags. The game asks whether to destroy it, as it does when you drag an item
   out of a bag yourself.

To keep the item after all, click it back into a bag slot. Shift-click an item in the window to link it
into an open chat box.

## How it decides

- **Only quest items are ever leftovers.** Cloth, meat or bars that a quest also asks for are marked as
  needed while that quest is in your log, and are left alone otherwise.
- **Hand-ins for repeatable quests are left alone.** Those quests never sit in the quest log, so their items
  would otherwise always look like leftovers.
- **An item for several quests** is needed if any of them is in your log, and safe to delete only when
  nothing is left to do in any of them.
- **"For quests not in your log" is your call.** The quest can still be done, and the items would count
  again if you took it. Delete them if you dropped the quest for good; keep them if you mean to take it.

## Limits

- QuestBags knows what QuestieDB knows. An item whose quest is missing from the database gets no mark,
  unless that quest is in your log and names the item in an objective.
- The database can be wrong about a quest. Read the quest name beside the item before you destroy it.
- The window lists your bags, not your bank.
- The text is in English.

## Troubleshooting

- **No marks and an empty window just after logging in.** The quests are still being read; the window says
  how far along it is. With Questie this starts once Questie has finished starting.
- **"Without the QuestieDB add-on only the items your quest log names are known."** QuestieDB is not
  installed or not enabled.
- **No marks in the bags.** Marks need Baganator. If you use it, check that **Quest Bags** is in one of the
  corners under **Icon Corners** in its settings.
- **An item you expected is not marked.** It is not a quest item, it is a hand-in for a repeatable quest, or
  its quest is not in the database.

## How it works

QuestieDB has no list of quests by item, so QuestBags reads every quest once after login, a few milliseconds
a frame: each quest's objective items, the item it hands you, the items it needs and the items that start
it. For each item you carry it then checks those quests against your quest log and the quests you have
finished. The quest log's own objectives count too, so a quest in your log marks the items it names even if
the database lacks it.

Because it reads QuestieDB through that add-on's public interface, a QuestieDB update that changes the
interface can stop the marks showing until QuestBags is updated. Your bags keep working either way.
