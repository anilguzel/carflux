#!/bin/sh
# Xcode Cloud: proje dosyası git'te yok (XcodeGen üretir). Klonlamadan sonra üret.
set -e
cd "$CI_PRIMARY_REPOSITORY_PATH"
brew install xcodegen
xcodegen generate
