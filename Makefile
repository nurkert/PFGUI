.PHONY: app run test selftest icon

app:
	Scripts/bundle.sh

run: app
	open build/PFGUI.app

test:
	swift test $$(Scripts/sdk-flags.sh)

icon:
	Scripts/make-icon.sh

# Loads a test rule into the real firewall, checks that it works, and removes it again.
selftest:
	Scripts/selftest.sh
