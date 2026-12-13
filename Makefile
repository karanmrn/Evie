APP=.build/Evie.app
.PHONY: build test run
build:
	mkdir -p $(APP)/Contents/MacOS
	cp Info.plist $(APP)/Contents/
	xcrun swiftc -O -target arm64-apple-macos26.0 Core.swift LocalCalculation.swift Grounding.swift NoteInquiry.swift ModelState.swift Checkpoint.swift Region.swift LMStudio.swift Ollama.swift SpeechActivity.swift Voice.swift RibbonGeometry.swift ChatArchive.swift Presence.swift VisualInquiry.swift Panel.swift Evie.swift -o $(APP)/Contents/MacOS/Evie
	codesign --force --sign - $(APP)
test:
	python3 -B -m unittest discover -s Tests -p test_compare_matrix.py
	mkdir -p .build
	swiftc ChatArchive.swift Tests/ChatArchiveTests.swift -o .build/archive-tests
	.build/archive-tests
	swiftc Presence.swift Tests/PresenceTests.swift -o .build/presence-tests
	.build/presence-tests
	swiftc Core.swift ModelState.swift Tests/main.swift -o .build/tests
	.build/tests
	swiftc Core.swift Grounding.swift Tests/GroundingTests.swift -o .build/grounding-tests
	.build/grounding-tests
	swiftc -O Core.swift Tests/ContextNotes.swift -o .build/context-tests
	.build/context-tests
	swiftc LocalCalculation.swift Tests/Calculation.swift -o .build/calculation-tests
	.build/calculation-tests
	swiftc Core.swift Tests/Sentence.swift -o .build/sentences
	.build/sentences
	swiftc Core.swift Checkpoint.swift Tests/preview.swift -o .build/preview-tests
	.build/preview-tests
	xcrun swiftc -target arm64-apple-macos26.0 Core.swift SpeechActivity.swift Voice.swift Tests/SpeechRate.swift -o .build/speech-tests
	.build/speech-tests
	swiftc SpeechActivity.swift Tests/Activity.swift -o .build/activity
	.build/activity
	swiftc ModelState.swift Ollama.swift LMStudio.swift Tests/LM.swift -o .build/lm-tests
	.build/lm-tests
	xcrun swiftc -target arm64-apple-macos26.0 Region.swift Tests/RegionPNG.swift -o .build/region-png
	.build/region-png
	xcrun swiftc -D COMPANION_TEST -target arm64-apple-macos26.0 Core.swift LocalCalculation.swift Grounding.swift NoteInquiry.swift ModelState.swift Checkpoint.swift Region.swift LMStudio.swift Ollama.swift SpeechActivity.swift Voice.swift RibbonGeometry.swift ChatArchive.swift Presence.swift VisualInquiry.swift Panel.swift Evie.swift Tests/Companion.swift -o .build/companion-tests
	.build/companion-tests
	.build/companion-tests --facts
	xcrun swiftc -D COMPANION_TEST -target arm64-apple-macos26.0 Core.swift LocalCalculation.swift Grounding.swift NoteInquiry.swift ModelState.swift Checkpoint.swift Region.swift LMStudio.swift Ollama.swift SpeechActivity.swift Voice.swift RibbonGeometry.swift ChatArchive.swift Presence.swift VisualInquiry.swift Panel.swift Evie.swift Tests/PanelLayout.swift -o .build/panel-tests
	.build/panel-tests
	swiftc -O RibbonGeometry.swift Tests/RibbonBench.swift -o .build/geometry-tests
	.build/geometry-tests
run: build
	open $(APP)

.PHONY: test-context
test: test-context
test-context:
	python3 Tests/context.py
