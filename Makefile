# Single entry point. `make install` builds, signs and installs Diva into
# /Applications; Diva copies its input method into ~/Library/Input Methods
# itself when it starts.
APP := build/Diva.app
IME := $(APP)/Contents/Resources/DivaIME.app
DEST := /Applications/Diva.app
# A stable signature keeps the microphone permission across rebuilds; an
# ad-hoc one changes with every build and macOS would ask again.
IDENTITY ?= Apple Development
# Every build is newer than the one before, so Diva replaces an older input method.
BUILD := $(shell date +%Y%m%d%H%M%S)

.PHONY: build test install uninstall

test:
	swift test

build:
	swift build -c release
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources $(IME)/Contents/MacOS $(IME)/Contents/Resources
	cp .build/release/Diva $(APP)/Contents/MacOS/Diva
	sed 's/__BUILD__/$(BUILD)/' Resources/Diva-Info.plist > $(APP)/Contents/Info.plist
	-cp -R .build/release/*.bundle $(APP)/Contents/Resources/
	cp .build/release/DivaIME $(IME)/Contents/MacOS/DivaIME
	sed 's/__BUILD__/$(BUILD)/' Resources/DivaIME-Info.plist > $(IME)/Contents/Info.plist
	sips --setProperty format tiff --resampleHeightWidth 16 16 \
		/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/GenericApplicationIcon.icns \
		--out $(IME)/Contents/Resources/icon.tiff >/dev/null
	codesign --force --sign "$(IDENTITY)" $(IME)
	codesign --force --sign "$(IDENTITY)" $(APP)
	codesign --verify --strict $(APP)

install: build
	-pkill -x Diva
	rm -rf "$(DEST)"
	cp -R $(APP) "$(DEST)"
	open "$(DEST)"

uninstall:
	-pkill -x Diva
	-pkill -x DivaIME
	rm -rf "$(DEST)" "$(HOME)/Library/Input Methods/DivaIME.app"
