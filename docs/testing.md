# Testing

A firewall tool has to be right, so PFGUI is checked on three levels.

## Unit tests: `make test`

Run on every push, no admin rights needed.

- **Rule generation.** Everything the app can generate is fed to the real `pfctl` parser of the machine running the tests, not to a copy of its grammar.
- **Hostile input.** Rule names, addresses, list names and interface names are tried with quotes, backslashes, line breaks, shell syntax and pf syntax. Names must never change or remove a rule; anything else that is not plain valid input must be rejected.
- **Open ports.** Parsing of `lsof` output and the verdict the rules give for a port.
- **App logic.** Saving and loading, undo and redo, renaming lists, the Allow and Block buttons. These tests use a temporary folder and never touch your own rules.
- **The way to root.** The scripts are passed through the same AppleScript quoting the app uses and must arrive unchanged.
- **Old files.** Saved rules with missing or unknown fields still load. A file that cannot be read is moved aside, never overwritten.

## Self-test against the real firewall: `make selftest`

Needs root: it asks for your password, or uses `sudo` where that works without asking.

It runs the same scripts the app runs, against the real pf of the Mac:

1. opens a test port on the loopback interface and confirms it is reachable,
2. activates a rule that blocks it and confirms that **the connection is really refused**,
3. changes the rule to allow, and confirms the port is reachable again,
4. tries to load broken rules and confirms they are refused without changing anything,
5. installs the startup item, puts pf into the state it has after a restart, runs the item and confirms the rules are back,
6. turns everything off and confirms that the anchor is empty, the files are gone, pf is enabled or disabled as it was before, and `/etc/pf.conf` was never changed.

The test refuses to run while your own PFGUI rules are active, so it cannot disturb them.

## On GitHub

`.github/workflows/build.yml` runs both on every push: the unit tests in the `build`
job and the self-test in the `firewall` job. A release is only published by the
`build` job after its tests passed.

## Not covered automatically

- Clicking through the interface. The logic behind the buttons is tested, the buttons themselves are not.
- Filtering of traffic that arrives from another machine. The self-test connects from the Mac to itself.
- A real restart. The startup item is run by hand in the state pf has after a restart.
