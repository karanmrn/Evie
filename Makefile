APP=.build/Evie.app
.PHONY: build test run
build:
	mkdir -p $(APP)/Contents/MacOS
	cp Info.plist $(APP)/Contents/
	xcrun swiftc -target arm64-apple-macos26.0 Core.swift ModelState.swift Voice.swift Evie.swift -o $(APP)/Contents/MacOS/Evie
	codesign --force --sign - $(APP)
test:
	mkdir -p .build
	swiftc Core.swift ModelState.swift Tests/main.swift -o .build/tests
	.build/tests
run: build
	open $(APP)

.PHONY: test-context
test: test-context
test-context:
	python3 Tests/context.py
