#!/bin/bash
# Lädt XcodeGen in fester Version aus dem offiziellen Release (Homebrew hing auf den Intel-Runnern) und erzeugt das Projekt.
set -euo pipefail
T="${RUNNER_TEMP:-/tmp}/xcodegen-tool"
mkdir -p "$T"
curl -fsSL --retry 4 --max-time 120 -o "$T/x.zip" https://github.com/yonaskolb/XcodeGen/releases/download/2.46.0/xcodegen.zip
unzip -qo "$T/x.zip" -d "$T"
"$(find "$T" -type f -path '*/bin/xcodegen' | head -1)" generate
