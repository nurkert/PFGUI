#!/bin/sh
# Prints extra flags for `swift build` / `swift test`.
#
# Without Xcode, the Command Line Tools cannot build SwiftUI against the macOS 27
# SDK (its macro plugin ships only with Xcode), so fall back to the macOS 26 SDK.
if xcode-select -p | grep -q CommandLineTools; then
  SDK=$(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX26*.sdk 2>/dev/null | tail -n 1)
  if [ -n "$SDK" ]; then echo "--sdk $SDK"; fi
fi
