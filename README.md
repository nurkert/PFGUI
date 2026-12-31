<p align="center">
  <img src="docs/icon.png" width="128" alt="PFGUI icon">
</p>

<h1 align="center">PFGUI</h1>

<p align="center">
  A small native macOS app for the built-in packet filter firewall (<code>pf</code>).<br>
  Click your rules together instead of writing <code>pf.conf</code> syntax.
</p>

![The rule list](docs/rules.png)

## What it does

- **Rules without syntax.** Allow or block by direction, service, address and interface. Pick a service such as SSH or Web instead of typing port numbers. Each rule tells you in a plain sentence what it does.
- **Open ports at a glance.** See which programs on your Mac are waiting for connections, whether your rules leave them open or block them, and change that with one click.
- **Helps you get it right.** The first matching rule wins; drag to reorder. Rules that can never match are pointed out, and nothing is loaded unless the firewall accepts it.
- **Address lists.** Name a group of addresses once and use it in any rule.
- **Safe by design.** `/etc/pf.conf` is never touched, one click turns your rules off again, and every change can be undone with ⌘Z.

![The overview](docs/overview.png)

## Install

Download `PFGUI.zip` from the [latest release](../../releases/latest), unzip it and move PFGUI to your Applications folder.

The app is not notarized by Apple, so macOS refuses to open it at first. Remove the download flag once:

```sh
xattr -dr com.apple.quarantine /Applications/PFGUI.app
```

Requires macOS 26 or later on a Mac with Apple silicon.

## Use

1. Open **Rules** and add a rule from a template, or start from an empty one.
2. On **Overview**, choose what happens when no rule matches. Most people block incoming connections.
3. Click **Activate** and enter your password. Your rules are now loaded.
4. Turn on **Load rules at startup** if they should survive a restart.

**Turn Off** on the overview removes your rules from the firewall at any time.

## Build from source

You need the Swift toolchain, either Xcode 26 or the Command Line Tools.

```sh
make app    # builds build/PFGUI.app
make run    # builds and opens it
make test       # runs the tests
make selftest   # checks the app against the real firewall of your Mac (asks for your password)
```

## More

- [How it works](docs/how-it-works.md): what the app changes on your Mac and how to remove it by hand
- [Testing](docs/testing.md): what is checked automatically, and how to check it on your own Mac
- [Releasing](docs/releasing.md): how a new version gets published

## License

GPL-3.0, see [LICENSE](LICENSE).
