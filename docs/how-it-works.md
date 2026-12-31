# How it works

PFGUI is a front end for `pf`, the packet filter that ships with macOS. It does not
filter anything itself: it turns your rules into pf syntax and hands them to `pfctl`.

## What happens when you click Activate

Your rules are stored in `~/Library/Application Support/PFGUI/config.json`.
**Activate** asks for your password and then:

1. checks the generated rules with `pfctl -n`, so a mistake never reaches the firewall,
2. writes them to `/etc/pf.anchors/pfgui`,
3. loads them into the anchor `com.apple/pfgui`,
4. enables pf with an enable reference (`pfctl -E`) and keeps the token in `/var/run/pfgui.token`.

The default macOS ruleset already evaluates every anchor below `com.apple/`, so
`/etc/pf.conf` stays exactly as Apple ships it. Using an enable reference instead of
`pfctl -e` is what `/etc/pf.conf` asks for: other system services that use pf keep working.

**Turn Off** flushes the anchor, releases the reference and deletes the anchor file.

**Load rules at startup** installs `/Library/LaunchDaemons/org.pfgui.startup.plist`,
which repeats steps 3 and 4 at boot. Without it, your rules are off after a restart
until you activate them again.

## How rules are evaluated

The generated ruleset has three parts, in this order:

1. **Essentials** (optional): loopback, IPv6 neighbor discovery and DHCP are always allowed, so a strict setup cannot cut the Mac off from the network.
2. **Default policy**: what happens when no rule matches.
3. **Your rules**, top to bottom. The first one that matches decides.

Replies to connections you allowed are always let through, because pf keeps track of them.

The **pf Rules** section of the app shows the exact text that gets loaded.

## Open ports

The **Open Ports** section lists listening sockets with `lsof`. Without a password,
macOS only reveals the ports of your own programs. **Show…** runs the same query as
root once, to include system services such as Remote Login.

The verdict next to each port is worked out from your rules, not measured. It tells
you what the rules do once they are active.

## Remove everything by hand

```sh
sudo pfctl -a com.apple/pfgui -F all
sudo rm -f /etc/pf.anchors/pfgui /var/run/pfgui.token /Library/LaunchDaemons/org.pfgui.startup.plist
rm -rf ~/Library/Application\ Support/PFGUI
```

## Limits

- pf filters by address and port, not by app. "Block this app" is not something it can do.
- This is separate from the application firewall in System Settings. Both can be on at once.
- A major macOS update may reset files below `/etc`. Activate again if your rules are gone.
