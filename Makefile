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
# (dot-separated integers, small: macOS reads CFBundleVersion as such.) Two
# builds in the same minute share a build number, so the second one does not
# replace the first one's input method.
BUILD := $(shell date +%y%m%d.%H%M)

.PHONY: build test check install uninstall clean check-input-source check-recognition replay

test:
	swift test

# DivaCore is the pure part (rules, windowing, profile file, wire format): it
# imports Foundation only, which it uses for strings, dates, JSON and files.
# Anything else (AppKit, SwiftUI, AVFoundation, Carbon, InputMethodKit,
# FluidAudio, ...) belongs to Sources/Diva or Sources/DivaIME. An allowlist,
# so a new platform framework fails here without being named first.
check:
	@bad=$$(grep -rnE '^[[:space:]]*(@[A-Za-z]+[[:space:]]+)*(public |internal )?import [A-Za-z_]+' Sources/DivaCore \
		| grep -vE 'import Foundation$$'); \
	if [ -n "$$bad" ]; then echo "Sources/DivaCore must stay pure (Foundation only), found:"; echo "$$bad"; exit 1; fi
	@echo "check ok"

build:
	swift build -c release
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources $(IME)/Contents/MacOS $(IME)/Contents/Resources
	cp .build/release/Diva $(APP)/Contents/MacOS/Diva
	sed 's/__BUILD__/$(BUILD)/' Resources/Diva-Info.plist > $(APP)/Contents/Info.plist
	cp -R .build/release/*.bundle $(APP)/Contents/Resources/
	cp .build/release/DivaIME $(IME)/Contents/MacOS/DivaIME
	sed 's/__BUILD__/$(BUILD)/' Resources/DivaIME-Info.plist > $(IME)/Contents/Info.plist
	cp -R Resources/en.lproj Resources/de.lproj $(IME)/Contents/Resources/
	sips --setProperty format tiff --resampleHeightWidth 16 16 \
		/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/GenericApplicationIcon.icns \
		--out $(IME)/Contents/Resources/icon.tiff >/dev/null
	codesign --force --sign "$(IDENTITY)" $(IME)
	codesign --force --sign "$(IDENTITY)" $(APP)
	codesign --verify --strict $(APP)

# Quits a running Diva the normal way: SIGTERM is treated like Quit (a running
# dictation is committed first). Waits until it has quit; only after 10 s is it
# ended hard.
define QUIT_DIVA
-pkill -TERM -x Diva
@i=0; while pgrep -x Diva >/dev/null && [ $$i -lt 100 ]; do sleep 0.1; i=$$((i+1)); done; \
if pgrep -x Diva >/dev/null; then echo "Diva still running after 10 s: ending it hard"; pkill -9 -x Diva; fi
endef

install: build
	$(QUIT_DIVA)
	rm -rf "$(DEST)"
	cp -R $(APP) "$(DEST)"
	open "$(DEST)"

uninstall:
	$(QUIT_DIVA)
	-pkill -x DivaIME
	rm -rf "$(DEST)" "$(HOME)/Library/Input Methods/DivaIME.app"

# Build products and generated output only; probe sources stay.
clean:
	rm -rf .build build probe/windowed/.build probe/vad/.build probe/sliding-window/.build \
		probe/ime-spike/.build probe/ime-spike/build asr-bench/.build \
		$(SPEECH).aiff

# Headless check of System Settings' "add input source" sheet: renders its rows
# off screen, sandboxed, from a copy of the keyboard pane's own input source
# cache (none yet: the fresh list the pane would build). See probe/nameless-row.
ROWPROBE := build/nameless-row
CACHES = $(shell getconf DARWIN_USER_CACHE_DIR)
SETTINGS_CACHE = $(CACHES)com.apple.Keyboard-Settings.extension
ROWPROBE_CACHE = $(CACHES)de.stroborobo.probe.nameless-row

$(ROWPROBE): probe/nameless-row/sheet.swift probe/nameless-row/Info.plist probe/nameless-row/sandbox.entitlements
	mkdir -p build
	swiftc -O probe/nameless-row/sheet.swift -o $@ \
		-Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker probe/nameless-row/Info.plist
	codesign --force --sign "$(IDENTITY)" --identifier de.stroborobo.probe.nameless-row \
		--entitlements probe/nameless-row/sandbox.entitlements $@

check-input-source: $(ROWPROBE)
	mkdir -p "$(ROWPROBE_CACHE)"
	rm -f "$(ROWPROBE_CACHE)"/com.apple.IntlDataCache.le*
	@if ls "$(SETTINGS_CACHE)"/com.apple.IntlDataCache.le* >/dev/null 2>&1; then \
		cp -p "$(SETTINGS_CACHE)"/com.apple.IntlDataCache.le* "$(ROWPROBE_CACHE)/"; \
		echo "using the keyboard pane's cache"; \
	else echo "keyboard pane has no cache yet: checking the list it will build"; fi
	$(ROWPROBE)

# Headless check of the windowing (DivaCore.Windowing) with the real model:
# German speech from `say`, fed in real time and stopped right after the last
# word. Fails on doubled words, capitals at seams, lost words or a lost tail.
# Timing varies from run to run, so a pass is evidence, not proof.
SPEECH := probe/windowed/audio/de-long
WINDOWED := probe/windowed/.build/release/windowed

$(SPEECH).aiff: $(SPEECH).txt
	say -v Anna -r 170 -o $@ -f $<

$(WINDOWED): probe/windowed/Sources/windowed/main.swift Sources/DivaCore/Segmenter.swift
	cd probe/windowed && swift build -c release

check-recognition: $(WINDOWED) $(SPEECH).aiff
	$(WINDOWED) $(SPEECH).aiff $(SPEECH).txt --quiet

# Replays a kept recording through the same windowing, headless:
#   make replay REC="$$HOME/Library/Application Support/Diva/Recordings/2026-11-19 101530.wav"
# Prints each step, the final text, the text committed when it was recorded,
# and any doubled words.
replay: $(WINDOWED)
	@test -n "$(REC)" || { echo 'usage: make replay REC="<recording>.wav"'; exit 2; }
	$(WINDOWED) "$(REC)"
