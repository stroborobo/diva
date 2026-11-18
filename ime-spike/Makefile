APP := build/DivaSpike.app
DEST := $(HOME)/Library/Input Methods/DivaSpike.app

.PHONY: build install uninstall

build:
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	swiftc -O -o $(APP)/Contents/MacOS/DivaSpike main.swift
	cp Info.plist $(APP)/Contents/Info.plist
	sips --setProperty format tiff --resampleHeightWidth 16 16 \
		/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/GenericApplicationIcon.icns \
		--out $(APP)/Contents/Resources/icon.tiff >/dev/null
	codesign --force --sign - $(APP)

install: build
	-pkill -x DivaSpike
	rm -rf "$(DEST)"
	cp -R $(APP) "$(DEST)"
	swift register.swift "$(DEST)"

uninstall:
	-pkill -x DivaSpike
	rm -rf "$(DEST)"
