#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."

scope=${1:-apple}
case "$scope" in
  apple|web|all) ;;
  *) echo "Usage : $0 [apple|web|all]" >&2; exit 2 ;;
esac

if [ "$scope" != web ]; then
  swift test --package-path apple/VaultCardsCore

  # Générer le projet à part pour préserver les réglages de signature du développeur.
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  rsync -a --exclude=.build --exclude=.swiftpm --exclude='*.xcodeproj' --exclude=build apple/ "$work/"
  (
    cd "$work"
    xcodegen
    build() {
      xcodebuild -quiet -project VaultCards.xcodeproj -derivedDataPath "$work/build" CODE_SIGNING_ALLOWED=NO "$@"
    }
    build -scheme VaultCardsSyncTests -destination 'platform=macOS' test
    build -scheme VaultCards -destination 'generic/platform=iOS Simulator' build
    build -scheme VaultCards -destination 'generic/platform=macOS' build
    plist="build/Build/Products/Debug/Vault Cards.app/Contents/Info.plist"
    plutil -extract NSMicrophoneUsageDescription raw "$plist"
    plutil -extract NSSpeechRecognitionUsageDescription raw "$plist"
  )
fi

if [ "$scope" != apple ]; then
  if [ "$(node -p 'process.versions.node.split(".")[0]')" != 24 ]; then
    echo "Les vérifications web nécessitent Node 24." >&2
    exit 1
  fi
  npm ci
  npm run lint
  npm run typecheck
  npm test
  npm run build
  node tools/dev/fsrs-vectors.ts --check
fi
