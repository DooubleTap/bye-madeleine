# bye-madeleine.tcl - kick and ban "Madeleine" spambots when they join
#
# Author: Seb (IRC nick: Seb)
# Repo:   https://github.com/DooubleTap/bye-madeleine
#
# Madeleine bots join a channel with a generated 12 character nick, a bare
# IPv4 host and an ident that gives them away. This script spots them on
# join and kickbans them before they can speak.
#
# What it does:
#   * checks every join in the channels listed below
#   * kicks and bans (+b *!*@ip) a bot, and lifts the ban again after
#     $banhours hours
#   * if a human removes one of its bans, that IP is remembered and never
#     auto-banned again
#   * DMs the banned nick; if it replies, the ban is lifted, the IP is
#     exempted for good, the nick is invited back, and the staff channel
#     gets a one-line report
#   * optionally tells a staff channel what it did
#
# Needs: Eggdrop 1.8 or newer, and the bot must be opped in the channel.
# Install: see README.md. No passwords, no accounts, no other scripts needed.

namespace eval ::byemad {

    # ---- SETTINGS: edit these ------------------------------------------

    # Channels to protect (Tcl list). Example: {"#help" "#chat"}
    variable channels {"#help"}

    # Staff channel to report to. "" = say nothing anywhere.
    variable notify ""

    # How long a ban lasts, in hours.
    variable banhours 48

    # ---- Appeal by private message --------------------------------------
    # After a ban the bot can DM the banned nick. If that nick answers (any
    # text, from the same IP), the bot lifts the ban, exempts the IP for good
    # and reports it to $notify in ONE line.

    # 1 = send the DM and accept a reply, 0 = never DM anyone.
    variable dm 1

    # 1 = invite the nick back into the channel after a reply, 0 = just unban.
    variable dminvite 1

    # 1 = one-line report to $notify when someone appeals, 0 = silent.
    variable dmreport 1

    # The DM sent right after the ban. You can use these variables, they are
    # replaced by the real value when the message is sent:
    #   %nick   nick of the banned user          (blondemuskox)
    #   %chan   channel they were banned from    (#help)
    #   %host   their IP / host                  (203.0.113.7)
    #   %ident  their ident                      (~blondemus)
    #   %mask   the ban mask                     (*!*@203.0.113.7)
    #   %hours  how long the ban lasts           (48)
    #   %bot    the bot's own nick               (HelpBot)
    variable dmtext "You have been banned from %chan because your nickname and other information match a bot that has been spamming this channel for a long time. If you are not a bot, please reply to this message."

    # The DM sent once they answered (same variables). "" = send nothing.
    variable dmthanks "Thanks %nick, the ban is removed and you are invited back to %chan. Sorry for the trouble."

    # Where it remembers temp bans and allowed IPs. Created automatically,
    # relative to the eggdrop folder.
    variable datafile "bye-madeleine.dat"

    # ---- END OF SETTINGS ------------------------------------------------

    variable tempbans {}   ;# "chan mask" -> unix time the ban ends
    variable allow {}      ;# lowercase ip  -> {ip who when}
    variable pending {}    ;# lowercase nick -> {chan host mask}, waiting for a DM reply
}

proc ::byemad::say {text} {
    variable notify
    if {$notify ne "" && [validchan $notify] && [botonchan $notify]} {
        puthelp "PRIVMSG $notify :$text"
    }
}

# Replace the %variables of a message (see the dmtext setting).
proc ::byemad::expand {text nick chan host ident mask} {
    variable banhours
    return [string map [list %nick $nick %chan $chan %host $host %ident $ident \
        %mask $mask %hours $banhours %bot $::botnick] $text]
}

proc ::byemad::watched {chan} {
    variable channels
    foreach c $channels {
        if {[string equal -nocase $c $chan]} { return 1 }
    }
    return 0
}

proc ::byemad::load {} {
    variable datafile
    variable tempbans {}
    variable allow {}
    if {![file exists $datafile]} { return }
    if {[catch {
        set f [open $datafile]
        set data [read $f]
        close $f
        if {[dict exists $data temp]} { set tempbans [dict get $data temp] }
        if {[dict exists $data allow]} { set allow [dict get $data allow] }
    }]} {
        putlog "bye-madeleine: could not read $datafile, starting empty"
    }
}

proc ::byemad::save {} {
    variable datafile
    variable tempbans
    variable allow
    set f [open $datafile.tmp w]
    puts $f [dict create temp $tempbans allow $allow]
    close $f
    file rename -force $datafile.tmp $datafile
}
::byemad::load

# Returns why a join looks like a Madeleine bot, or "" when it does not.
# Both rules need a bare IPv4 host and a 12 character nick, so anyone with
# a hostname (including Undernet X logins) is never touched.
#   1. ident is "~" + the first 9 chars of the nick (case exact), and the
#      nick looks generated: lowercase start and letters only, or Word_...
#         blondemuskox!~blondemus@1.2.3.4
#   2. flat "~ircbot" ident with a Word_... nick
#         Ethical_Vicu!~ircbot@1.2.3.4
proc ::byemad::check {nick ident host} {
    if {$ident eq "" || $host eq ""} { return "" }
    if {![regexp {^\d+\.\d+\.\d+\.\d+$} $host]} { return "" }
    if {[string length $nick] != 12} { return "" }
    if {$ident eq "~ircbot" && [regexp {^[A-Z][a-z]+_} $nick]} {
        return "12-char nick, flat ~ircbot ident, bare IP, Word_ nick shape"
    }
    if {[string index $ident 0] ne "~"} { return "" }
    set id [string range $ident 1 end]
    if {[string length $id] != 9} { return "" }
    # string equal is case sensitive on purpose
    if {![string equal $id [string range $nick 0 8]]} { return "" }
    if {![regexp {^[a-z][a-zA-Z]+$} $nick] && ![regexp {^[A-Z][a-z]+_} $nick]} { return "" }
    return "12-char nick, ident ~$id = first 9 of the nick (case exact), bare IP, generated nick shape"
}

proc ::byemad::join {nick uhost hand chan} {
    variable banhours
    variable tempbans
    variable allow
    variable pending
    variable dm
    variable dmtext
    if {[isbotnick $nick] || ![watched $chan]} { return 0 }
    lassign [split $uhost @] ident host
    set why [check $nick $ident $host]
    if {$why eq ""} { return 0 }
    set mask "*!*@$host"
    set hkey [string tolower $host]
    if {[dict exists $allow $hkey]} {
        lassign [dict get $allow $hkey] - who
        say "Madeleine pattern on $nick!$uhost in $chan, left alone: $who lifted a ban on $mask before."
        return 0
    }
    if {![botisop $chan]} {
        say "Madeleine bot $nick!$uhost joined $chan but I'm not opped. Matched: $why"
        return 0
    }
    putquick "MODE $chan +b $mask"
    putquick "KICK $chan $nick :Spambot (madeleine) removed"
    dict set tempbans "[string tolower $chan] $mask" [expr {[clock seconds] + $banhours * 3600}]
    save
    if {$dm && $dmtext ne ""} {
        dict set pending [string tolower $nick] [list $chan $host $mask $ident]
        puthelp "PRIVMSG $nick :[expand $dmtext $nick $chan $host $ident $mask]"
    }
    say "Madeleine bot removed from $chan: $nick!$uhost, banned $mask ($banhours h). Matched: $why"
    return 0
}
bind join - "* *" ::byemad::join

# A person (not the bot) removed one of our bans: forget the temp ban and
# never auto-ban that IP again.
proc ::byemad::unban {nick uhost hand chan mode target} {
    variable tempbans
    variable allow
    if {[isbotnick $nick] || ![watched $chan]} { return 0 }
    set tkey "[string tolower $chan] [string tolower $target]"
    set found 0
    dict for {k v} $tempbans {
        if {[string tolower $k] eq $tkey} {
            dict unset tempbans $k
            set found 1
        }
    }
    if {!$found} { return 0 }
    if {[regexp {^\*!\*@([^*?!@]+)$} $target -> host]} {
        dict set allow [string tolower $host] [list $host $nick [clock seconds]]
    }
    save
    return 0
}
bind mode - "* -b" ::byemad::unban

# The banned nick answered our DM: it is probably a person. Lift the ban,
# remember the IP so it is never banned again, invite them back and report
# everything to the staff channel in one line.
proc ::byemad::reply {nick uhost hand text} {
    variable pending
    variable tempbans
    variable allow
    variable dminvite
    variable dmreport
    variable dmthanks
    set nkey [string tolower $nick]
    if {![dict exists $pending $nkey]} { return 0 }
    lassign [dict get $pending $nkey] chan host mask ident
    # must come from the same IP that was banned
    if {![string equal -nocase [lindex [split $uhost @] 1] $host]} { return 0 }
    dict unset pending $nkey
    dict unset tempbans "[string tolower $chan] $mask"
    dict set allow [string tolower $host] [list $host $nick [clock seconds]]
    save
    set did "ban $mask removed"
    if {[validchan $chan] && [botonchan $chan]} {
        if {[ischanban $mask $chan]} { putquick "MODE $chan -b $mask" }
        if {$dminvite} {
            putquick "INVITE $nick $chan"
            append did ", $nick invited back"
        }
    }
    if {$dmthanks ne ""} {
        puthelp "PRIVMSG $nick :[expand $dmthanks $nick $chan $host $ident $mask]"
    }
    if {$dmreport} {
        say "$nick!$uhost answered the ban DM in $chan: $host exempted from auto-ban, $did."
    }
    return 0
}
bind msgm - "*" ::byemad::reply

# Every 5 minutes: lift bans that ran out.
proc ::byemad::expire {args} {
    variable tempbans
    variable pending
    set now [clock seconds]
    set changed 0
    dict for {k expires} $tempbans {
        if {$expires > $now} { continue }
        lassign $k chan mask
        if {[validchan $chan] && [botisop $chan] && [ischanban $mask $chan]} {
            pushmode $chan -b $mask
        }
        dict unset tempbans $k
        dict for {n v} $pending {
            if {[string equal -nocase [lindex $v 0] $chan] && [lindex $v 2] eq $mask} { dict unset pending $n }
        }
        set changed 1
    }
    if {$changed} { save }
}
bind time - "?0 * * * *" ::byemad::expire
bind time - "?5 * * * *" ::byemad::expire

putlog "bye-madeleine.tcl loaded (channels: $::byemad::channels)"
