.PHONY: app run test icon

app:
	Scripts/bundle.sh

run: app
	open build/PFGUI.app

test:
	swift test $$(Scripts/sdk-flags.sh)

icon:
	Scripts/make-icon.sh
