# Prayerwise: which of my groups still need Fortitude, Spirit or Shadow Protection?

**Three priests, eight groups, and somebody still has no Fortitude after the wipe?** Prayerwise is for priests: out of combat it shows who in your group or raid is missing Power Word: Fortitude, Divine Spirit or Shadow Protection, who has a weaker rank than you can give, and whose buff runs out soon. The priests split the groups between themselves without anyone setting it up, and each priest sees only their own groups.

## What it does
- **Coverage from any priest:** it reads the buffs themselves, so a Fortitude from a priest without the addon counts too. Fortitude for everyone, Divine Spirit only for players with mana, Shadow Protection when you switch it on for a fight.
- **Weaker ranks:** a rank 4 Fortitude from a leveling priest, or a rank 1 Prayer, is marked "weak rank" when you know a better one.
- **Split with no leader:** priests running Prayerwise send a short, quiet addon message; everyone works out the same split (groups 1-4 and 5-8 for two priests). Claim groups yourself with `/prayer take`, and the rest is shared among the others.
- **Prayer or single casts:** when 3 or more in one of your groups need a buff, the row suggests the group Prayer; otherwise one row per player.
- **Click to target:** each row is a standard targeting button. On a Prayer row it targets a member of that group in range. You cast the spell yourself.
- **Candles:** Holy and Sacred Candles in your bags against what your groups take per round and for the whole raid evening (3 hours by default; Prayer of Shadow Protection lasts only 20 minutes). One line at a ready check when you cannot cover a round, and one line at a vendor that sells them, with how many more you need.
- **At the ready check:** the window opens if your groups have gaps. After a fight, one line only if a buff is actually gone (deaths, dispels), not for timers running down.

## Commands
`/prayer` (window) · `/prayer status` · `/prayer split` · `/prayer take fort|spirit|shadow|all 1-4` · `/prayer take auto` · `/prayer tell` (posts the split to party/raid) · `/prayer fort|spirit|shadow on|off` · `/prayer mine|all` · `/prayer hours 1-8` · `/prayer soon 1-30` · `/prayer prayat 2-5` · `/prayer warn on|off` · `/prayer auto on|off` · `/prayer sound on|off` · `/prayer off|on` · `/prayer help`

`/prayerwise` always works and takes the same options; the short `/prayer` is used only when no other addon already has it.

## Good to know
- Nothing happens in combat: the window closes when a fight starts and never opens during one. Nothing is cast or bought for you.
- Buffs are found by spell id (any client language); the English name is the fallback. Buffs the game hides are shown as hidden, not as missing.
- The split is only posted to party/raid chat when you press "Tell split" or type `/prayer tell`. The addon message carries your known buffs, candle counts and claimed groups, nothing else.
- Quiet login, no sound unless you turn it on. `/prayer off` pauses it on one character. Free and open source (MIT).

## More from Forever Workshop
Small, free addons for Forever: Boonwise · Selfcheck · Supplywise · Restock · Stonewise · Coatwise · Shardwise · Petwise · Muster · Assignwise · Prepwise · Doorcheck · Rezwise
