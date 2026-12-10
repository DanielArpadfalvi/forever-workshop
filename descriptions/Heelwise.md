# Heelwise: is my pet set up right for where I am?

**Growl still on when the warrior pulls, or still off when you're back out questing alone?** Heelwise keeps a solo setup and a group setup for your hunter pet. Out of combat, it tells you in one line when the pet doesn't match where you are.

## What it does
- **Growl next to a tank:** in a dungeon or raid with a tank (a member marked as tank, or a warrior), it tells you when Growl autocast is on. Your pet would pull threat off the tank.
- **Growl left off:** after the group breaks up, it tells you when Growl is still off while you play alone.
- **Stance:** Aggressive in a dungeon (your pet pulls packs on its own) and Passive while solo (it won't help you) get one line each.
- **Daze aspects:** Aspect of the Pack or Aspect of the Cheetah while you're in a group in a dungeon. With the Pack, everyone near you gets dazed when hit; with the Cheetah, you do.
- **Ready check:** no pet out, or a dead one, when the ready check pops or you enter the instance.
- **Your own setups:** set the pet up the way you like it (stance plus every autocast ability, e.g. Dash or Bite) and `/heel save`. That becomes the setup for the place you're in, solo or group.
- **Checklist window:** where you are, the pet, its stance, each autocast and your aspect, green or red. It opens by itself when something new is wrong. It won't open again where you closed it, and it steps aside when a fight starts.

## Commands
`/heel` (window) · `/heel check` · `/heel save [solo|group]` · `/heel setups` · `/heel reset [solo|group]` · `/heel groups instance|everywhere` · `/heel warn|auto|sound|aspect|pet on|off` · `/heel off|on` (pause on this character) · `/heel help` (`/heelwise` always works; `/heel` only when no other addon uses it)

## Good to know
- Hunters only. On other characters it does nothing.
- Nothing is clicked, cast or changed for you. Right-click an ability on the pet bar to switch its autocast.
- Each problem is said once per place, and again only if it was fixed and came back. The ready check repeats everything.
- Nothing in combat: what comes up during a fight is said right after it. Login and `/reload` are quiet.
- By default, group rules apply in dungeons and raids. Use `/heel groups everywhere` to include quest groups in the world.
- If the client hides the pet bar or group roles, Heelwise skips that check rather than guessing.
- Nothing is sent to anyone. Free and open source (MIT).

## More from Forever Workshop
Small, free addons for Forever: Petwise · Coatwise · Supplywise · Selfcheck · Trainwise · Altwise · Wearwise · Restock · Flightbook · Goldflow · Hearthbook · Backlog · Cooldowner · Muster · Watchers Ledger · Hearthglow
