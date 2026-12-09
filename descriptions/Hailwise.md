# Hailwise: should you take that invite?

**A stranger invites you while you kill gnolls. Hailwise tells you what a group would do to *your* quests, who is asking, and lets you say no kindly with one click.**

## What it does

On Forever there is no shared mob tagging. Kill credit is shared with the group members near you. Quest drops are shared out between the members, and each of you still needs your own. Things you click or gather are never shared. The game says none of this, so people decline in silence or invite in silence, and both sides end up annoyed.

- **Invite card.** When someone invites you (out of combat), a small card appears under the game's invite popup. It shows:
  - their class, level and guild, when the game shows them;
  - whether they are fighting one of your quest mobs right now;
  - a plain verdict for each of your quests in this zone: "5 kills left: every kill counts for the whole group", "drops are shared out, each of you still needs your own", "everyone clicks their own", "ready to turn in".
- **Reply buttons.** Click a reply ("Almost done", "Just farming", "Half AFK") to whisper a friendly reason, then accept or decline with the game's own buttons. You can write your own replies.
- **Ask first.** `/hw ask` whispers your target before you invite: "Want to group for Riverpaw Gnoll Bounty? Kills count for both of us. I'll only invite if you say yes." When they answer, an **Invite** button appears.
- **`/hw` window.** All your quests here, with a group verdict for each and a short explanation of how sharing works.
- **Player tooltips.** They say "Fighting your quest mob: Riverpaw Gnoll" when another player is on one of your kill quests.
- **A thank-you nudge.** When the quests you grouped for are done, one quiet line suggests `/hw thanks`.

## Commands

- `/hw` (or `/hailwise`): the window. `/hw status`, `/hw list`
- `/hw ask [name]`: ask your target (or a player by name) before inviting. `/hw cancel`
- `/hw thanks`: say thanks in group chat. `/hw thanks <text> | reset`: set your own
- `/hw replies`, `/hw reply <1-3> <text> | reset`
- `/hw who <name>`, `/hw forget <name>`
- `/hw card | tooltip | nudge | sound on|off`
- `/hw test`: a sample invite card (nothing is sent)
- `/hw off | on`: pause or resume on this character
- `/hw help`

## Good to know

- Nothing is ever sent or invited without your click, and declining is always the game's own button. There are no addon messages, chat filters or automation.
- Nothing opens in combat. An invite that comes during a fight shows its card afterwards, if the invite is still waiting.
- Every window closes with Esc. A card you close stays closed for that invite.
- `/hw` is only claimed if no other addon uses it. `/hailwise` always works.
- Hailwise remembers only how often a player invited you or was asked, for "invited you 2 times before". Use `/hw forget <name>` to remove a player.
- Login is silent.
