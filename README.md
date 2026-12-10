# bye-madeleine

An Eggdrop script that kicks and bans **Madeleine spambots** the moment they join your channel, before they can say anything.

It spots the bots by their pattern (12-character generated nick, bare IP address, matching ident), so there are no lists to maintain.

Examples of what it catches:

```
blondemuskox!~blondemus@203.0.113.7
Ethical_Vicu!~ircbot@203.0.113.8
```

Real users are not touched: anyone with a hostname (including Undernet users logged in to X) is ignored.

## What it does

- Kicks and bans (`+b *!*@ip`) a bot when it joins.
- Removes the ban by itself after 48 hours (you can change this).
- If an op removes one of its bans by hand, that IP is remembered and **never auto-banned again**.
- Can optionally report each ban to a staff channel.
- **Appeal by DM:** after a ban it sends the banned nick a private message. If that nick replies, the ban is lifted, the IP is exempted for good, the nick is invited back, and the staff channel gets a single-line report.

## What you need

- An Eggdrop (1.8 or newer) that is **already running** and connected.
- The bot must be **opped** in the channel (otherwise it can't ban).
- Access to the bot's files and to its console / partyline or an IRC channel where you are an owner.

## Install (5 minutes)

**1. Copy the script into the bot's `scripts` folder**

```
eggdrop/
  eggdrop.conf
  scripts/
    bye-madeleine.tcl   <-- put it here
```

**2. Edit the settings at the top of `bye-madeleine.tcl`**

Open it in any text editor. The only part you may need to change:

```tcl
variable channels {"#help"}     ;# channels to protect, e.g. {"#help" "#chat"}
variable notify ""              ;# staff channel to report to, "" = silent
variable banhours 48            ;# how long a ban lasts
```

The appeal options are described in [Appeal by DM](#appeal-by-dm).

**3. Tell Eggdrop to load it**

Open `eggdrop.conf`, go to the bottom (where the other `source scripts/...` lines are) and add:

```tcl
source scripts/bye-madeleine.tcl
```

**4. Reload the bot, no restart needed**

Pick one:

- In the partyline (DCC chat or telnet to the bot, as owner): type `.rehash`
- Or from the shell: `kill -HUP <pid of the bot>` (the pid is in the `pid.<botname>` file).

**5. Check that it loaded**

In the partyline or the bot's log (`logs/`) you should see:

```
bye-madeleine.tcl loaded (channels: "#help")
```

Make sure the bot has ops in your channel. Done.

## Appeal by DM

Right after a ban, the bot sends the banned nick a private message. If someone replies to it (any text, **from the same IP that was banned**), the bot:

1. removes the ban,
2. remembers the IP so it is **never auto-banned again**,
3. invites the nick back into the channel,
4. sends them a short thank-you DM,
5. writes **one single line** to the staff channel (`notify`), so the channel is not spammed:

```
blondemuskox!~blondemus@203.0.113.7 answered the ban DM in #help: 203.0.113.7 exempted from auto-ban, ban *!*@203.0.113.7 removed, blondemuskox invited back.
```

Pending appeals disappear when the ban expires, and are forgotten if the bot restarts.

### Options

All are at the top of `bye-madeleine.tcl`:

| Option | Default | What it does |
|---|---|---|
| `dm` | `1` | `1` = DM the banned nick and accept a reply. `0` = no DM, no appeal. |
| `dminvite` | `1` | `1` = invite the nick back after a reply. `0` = only remove the ban. |
| `dmreport` | `1` | `1` = one-line report to `notify` when someone appeals. `0` = silent. |
| `dmtext` | see below | The DM sent right after the ban. |
| `dmthanks` | see below | The DM sent after they replied. `""` = send nothing. |

Default `dmtext`:

```tcl
variable dmtext "You have been banned from %chan because your nickname and other information match a bot that has been spamming this channel for a long time. If you are not a bot, please reply to this message."
```

### Variables you can use in `dmtext` and `dmthanks`

They are replaced by the real value when the message is sent.

| Variable | Replaced by | Example |
|---|---|---|
| `%nick` | nick of the banned user | `blondemuskox` |
| `%chan` | channel they were banned from | `#help` |
| `%host` | their IP | `203.0.113.7` |
| `%ident` | their ident | `~blondemus` |
| `%mask` | the ban mask | `*!*@203.0.113.7` |
| `%hours` | how long the ban lasts (`banhours`) | `48` |
| `%bot` | the bot's own nick | `HelpBot` |

Example of a custom message:

```tcl
variable dmtext "Hi %nick, you were banned from %chan for %hours hours (%mask) because you look like a spambot. Not a bot? Reply to this message and you will be let back in."
```

Keep the message to one IRC line (about 400 characters) and keep a sentence asking them to reply, otherwise nobody can appeal.

## Files it creates

`bye-madeleine.dat` in the bot folder (created automatically on the first ban). It stores the current bans and IPs that ops have unbanned. You do not need to create or edit it. Delete it to reset everything.

## Test it

Easiest: set `notify` to a staff channel and wait for the next bot, the report appears there. If the bot is not opped, it says so there and does nothing.

## How it matches

A join is treated as a Madeleine bot only when **all** are true:

1. The host is a bare IPv4 address (no hostname).
2. The nick is exactly 12 characters.
3. One of these:
   - the ident is `~` plus the first 9 characters of the nick (case exact) and the nick looks generated: starts lowercase and letters only, or looks like `Word_...`; or
   - the ident is exactly `~ircbot` and the nick looks like `Word_...`.

You can read the rules in the `::byemad::check` procedure.

## Troubleshooting

| Problem | Fix |
|---|---|
| Nothing in the log after rehash | Check the `source scripts/bye-madeleine.tcl` line and the file path. |
| Bot joins but is not banned | The bot is not opped, or the channel is missing from `channels`. |
| A real person was banned | Unban them with `/mode #chan -b *!*@ip`. That IP is then never auto-banned again. |
| `invalid command name` errors | Eggdrop is older than 1.8. Update it. |

## Credits

Written by **Seb** (IRC nick: Seb). Repo: https://github.com/DooubleTap/bye-madeleine

## Privacy

The script stores only IP addresses of banned bots and of IPs that an op unbanned (with the op's nick and a timestamp), in `bye-madeleine.dat`. Nothing is sent anywhere, except the appeal DM to the nick that was banned.
