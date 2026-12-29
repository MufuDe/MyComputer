DERIVED := build/DerivedData
APP_NAME := 我的电脑
APP_DEBUG := $(DERIVED)/Build/Products/Debug/$(APP_NAME).app

.PHONY: project build run test app icon clean

project:
	xcodegen generate

build: project
	xcodebuild -project MyComputer.xcodeproj -scheme MyComputer -configuration Debug -derivedDataPath $(DERIVED) build

run: build
	open "$(APP_DEBUG)"

test: project
	xcodebuild -project MyComputer.xcodeproj -scheme MyComputer -derivedDataPath $(DERIVED) test

app: project
	xcodebuild -project MyComputer.xcodeproj -scheme MyComputer -configuration Release -derivedDataPath $(DERIVED) build
	rm -rf "build/$(APP_NAME).app" && cp -R "$(DERIVED)/Build/Products/Release/$(APP_NAME).app" build/

# 重新生成 AppIcon：图标由 tools/make_mycomputer_icon.py 矢量绘出，再转成各尺寸 png
icon:
	python3 tools/make_mycomputer_icon.py build-icon
	cp build-icon/AppIcon.appiconset/*.png Arbor/Resources/Assets.xcassets/AppIcon.appiconset/

clean:
	rm -rf build MyComputer.xcodeproj
