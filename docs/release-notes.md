Download `PFGUI.zip`, unzip it and move PFGUI to your Applications folder.

The app is not notarized by Apple, so macOS refuses to open it at first. Remove the
download flag once, then open it as usual:

```sh
xattr -dr com.apple.quarantine /Applications/PFGUI.app
```

Requires macOS 26 or later on a Mac with Apple silicon.
See the [README](https://github.com/nurkert/PFGUI#readme) for what it does.
