#!/bin/bash
# Собирает Chatbek.app. Нужны Xcode или Command Line Tools (xcode-select --install).
set -euo pipefail
cd "$(dirname "$0")"

# Universal: Apple Silicon и Intel в одном приложении.
ARCHS=(--arch arm64 --arch x86_64)
swift build -c release "${ARCHS[@]}"
BIN="$(swift build -c release "${ARCHS[@]}" --show-bin-path)"

APP="build/Chatbek.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN/Chatbek" "$APP/Contents/MacOS/"
# whisper.cpp для голосового ввода: кладём внутрь приложения и учим исполняемый файл искать его там.
ditto "$BIN/whisper.framework" "$APP/Contents/Frameworks/whisper.framework"
install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP/Contents/MacOS/Chatbek"
cp Info.plist "$APP/Contents/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/" # перерисовать: swift scripts/make_icon.swift
cp -R Resources/Fonts Resources/Icons Resources/Licenses "$APP/Contents/Resources/"
cp -R Resources/en.lproj Resources/ru.lproj "$APP/Contents/Resources/" # переводы интерфейса
# По умолчанию подпись ad-hoc. Со своим сертификатом macOS не забывает разрешения («Универсальный доступ»,
# микрофон) после каждой пересборки: SIGN_IDENTITY="Apple Development: …" ./build.sh
codesign --force --deep --sign "${SIGN_IDENTITY:--}" "$APP"

echo "Готово: $APP"
echo "Установить: cp -R \"$APP\" /Applications/ && open /Applications/Chatbek.app"
