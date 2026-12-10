# Assignwise: raid assignments everyone actually sees

**Write the jobs as plain lines, check them against your raid, send them once. Every raider with the addon gets their own job on screen.**

Forever's raids open on December 9, and every raid night starts with the same thing: who tanks skull, who heals whom, who decurses, who kicks. Pasting it into raid chat scrolls away in seconds. Assignwise keeps the plan, checks it, and shows each player the part that is theirs.

## Writing a plan
One line per job, the way you would type it in chat:
```
Kill order: {skull} > {cross}
{skull}: Tankone
{cross}: Tanktwo, Roguey (kick)
Heal {skull}: Priestone, Druidone
Decurse: mages, druids
Dispel: g1, g2
Everyone: stay out of the fire
```
- **Names**, **classes** (`priests`, `mage`), **groups** (`g1` or `group 3`) and `everyone` all work. A note in parentheses stays with the name.
- `{skull}`, `{cross}` and the other raid icons show as icons.
- Lines without names are notes. "Everyone:" lines go to everybody.
- Templates to start from: Trash, Boss and Onyxia. Plans are saved and reusable.

## Checking a plan
Against the raid you are in, Assignwise shows names that are not in the group (typos, people who left), who is offline, open slots, jobs nobody in the group can do, and who has no job at all, counted by class.

## Sending it
- **Send to raid** (leader or assistant): the plan goes to every raider with Assignwise. You see who has it and who does not.
- **Your job:** each raider gets a small frame with their own lines and a chat line with a sound. It comes back at every ready check.
- **Late joiners** get the plan automatically from whoever sent it.
- **Post in chat:** the plan line by line in raid chat, paced so it is not throttled. Only when you click.
- **Whisper missing:** their own lines, whispered to the raiders who do not have the addon. Only when you click.

## Commands
`/assign` window · `/assign new <name> [trash|boss|onyxia]` · `/assign send` · `/assign post` · `/assign whisper` · `/assign me` · `/assign frame` · `/assign ready` · `/assign sound`

`/assignwise` always works and takes the same options; the short `/assign` is used only when no other addon already has it.

## Notes
- Only the raid leader and assistants can send. Plans from anyone else are ignored.
- Nothing is posted or whispered unless you click it.
- Tested with 247 automated checks. Free and open source (MIT).

## More from Forever Workshop
Free addons for Forever: Attendwise (raid attendance) · Prepwise (raid consumables) · Reservewise (soft reserves) and many more at forever-workshop.pages.dev
