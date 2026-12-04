#!/bin/bash
# Собирает Chatbek.app. Нужны Xcode или Command Line Tools (xcode-select --install).
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release

APP="build/Chatbek.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp .build/release/Chatbek "$APP/Contents/MacOS/"
# whisper.cpp для голосового ввода: кладём внутрь приложения и учим исполняемый файл искать его там.
ditto "$(swift build -c release --show-bin-path)/whisper.framework" "$APP/Contents/Frameworks/whisper.framework"
install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP/Contents/MacOS/Chatbek"
cp Info.plist "$APP/Contents/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/" # перерисовать: swift scripts/make_icon.swift
cp -R Resources/en.lproj Resources/ru.lproj "$APP/Contents/Resources/" # переводы интерфейса
codesign --force --deep --sign - "$APP"

echo "Готово: $APP"
echo "Установить: cp -R \"$APP\" /Applications/ && open /Applications/Chatbek.app"
