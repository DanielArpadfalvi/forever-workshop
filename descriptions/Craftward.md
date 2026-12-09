# Craftward: what do I lose if I unlearn this profession?

**At level 60 on WoW: Forever plenty of players are dropping a profession they regret, and the game's unlearn popup only asks "are you sure?". Craftward remembers every recipe you know, which ones came from recipe items you would have to find or buy again, which ones a trainer teaches back and for how much, and what else ties you to the profession. When the unlearn popup opens, it shows all of that in a card right under it.**

## What it does

- **A card next to the unlearn popup.** When you click to unlearn a profession, Craftward puts a card under the game's popup. The card lists:
  - the recipes that came from recipe items, with what you paid a vendor where it saw the purchase;
  - how many recipes a trainer teaches again, and the price of the ones it saw at a trainer;
  - how many recipes no other character of yours knows;
  - cooldown recipes;
  - gear you wear or carry that needs the profession (Armorsmith, Gnomish Engineer and other specialisations included);
  - tools in your bags that only this profession uses;
  - materials in your bags and bank that only this profession uses, with their vendor value, and the character of yours who also uses them;
  - what the profession makes that you can wear or wield, and how much of it binds on pickup.
  The card only informs. Accept and Cancel stay the game's buttons, and Craftward never presses, hides or answers the popup.
- **Every profession, every character.** `/cward` opens a window with all your characters' professions and the same audit for each one. `/cward bs` prints it in chat.
- **Recipes learned, with their source.** When you use a recipe item, Craftward notes it and links it to the "you have learned" message that follows. Vendor prices count only once the item is really in your bags. Trainer prices are read from any profession trainer you open.
- **After you unlearn.** Craftward keeps a snapshot of the profession you dropped, with all its recipes and the ones from recipe items. `/cward dropped` lists them, so picking the profession up again is easier.

## Commands

- `/cward` (or `/craftward`): the window
- `/cward <profession>`: the audit in chat (bs, lw, eng, alch, ench, tailor, or the full name)
- `/cward <character> <profession>`: another character's audit
- `/cward alts`: your characters' professions
- `/cward dropped`: the recipes of professions you unlearned
- `/cward card on|off`: the card next to the unlearn popup (on by default)
- `/cward test`: a sample card
- `/cward forget <character>`: delete a character's data
- `/cward status`, `/cward off | on` (pause or resume on this character), `/cward help`

## Good to know

- Craftward is read-only. It never clicks, accepts, declines or hides a popup, never buys, uses or moves an item, sends no chat or addon messages and makes no protected calls. Its hooks only note what you did after you did it.
- Open each profession window once (and visit your profession trainer) so Craftward has something to show. Another player's linked recipe list and the guild list are ignored.
- A recipe whose source Craftward did not see is shown as "not seen at a trainer yet". It is never guessed to be a trainer recipe or a drop. Unknown prices and vendor values stay unknown and are never counted as free.
- "No other character of yours knows it" covers only your characters on the same realm and faction whose profession windows Craftward has read.
- A profession is counted as unlearned only after two reads five seconds apart. A list that cannot be read changes nothing.
- Nothing opens in combat. In combat the popup gets one chat line instead of the card, and the card steps aside when a fight starts. Esc closes the card and the window. Login and `/reload` are silent.
- Gear checks use the item's tooltip data, which needs the 12.x client. Specialisation names (Armorsmith, Goblin Engineer and others) are matched in English, and the profession's own name in any language.
- `/cward` is only claimed if no other addon uses it. `/craftward` always works.
