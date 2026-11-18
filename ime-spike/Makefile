APP := build/DivaSpike.app
DEST := $(HOME)/Library/Input Methods/DivaSpike.app
# A stable signature keeps the microphone permission across rebuilds; an
# ad-hoc one changes with every build and macOS would ask again.
IDENTITY ?= Apple Development

.PHONY: build install uninstall

build:
	swift build -c release
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp .build/release/DivaSpike $(APP)/Contents/MacOS/DivaSpike
	-cp -R .build/release/*.bundle $(APP)/Contents/Resources/
	cp Info.plist $(APP)/Contents/Info.plist
	sips --setProperty format tiff --resampleHeightWidth 16 16 \
		/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/GenericApplicationIcon.icns \
		--out $(APP)/Contents/Resources/icon.tiff >/dev/null
	codesign --force --deep --sign "$(IDENTITY)" $(APP)

install: build
	-pkill -x DivaSpike
	rm -rf "$(DEST)"
	cp -R $(APP) "$(DEST)"
	swift register.swift "$(DEST)"

uninstall:
	-pkill -x DivaSpike
	rm -rf "$(DEST)"
