#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
tmp=$(mktemp -d "${TMPDIR:-/tmp}/animuse-tasks.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
# The storage, Swift property observers, controller, local-only and voice
# parsers, and HTTP serialization are production code; no network or Apple UI.
{
  echo 'import Foundation'
  sed -n '/^struct ChatMessage:/,/^}/p' Animuse/App/AppModel+Chat.swift
  sed -n '/^struct DirectorRequest:/,/^}/p' Animuse/App/ProductionAgent.swift
  # Keep the real story/voice privacy parsers, not the board compiler.
  # Rendering and dialogue scheduling are exercised by FilmAgentTests.
  echo 'enum FilmAgentStory {'
  sed -n -e '/^    static let storySeconds = /p' -e '/^    static let storyShots = /p' \
    -e '/^    struct ShotTiming {/,/^    }/p' \
    -e '/^    static func routingBrief(/,/^    static func requiresOffline(/p' \
    -e '/^    static func requiresOffline(/,/^    }/{ /^    static func requiresOffline(/!p; }' \
    -e '/^    static func storyBody(/,/^    }/p' -e '/^    static func storyBeats(/,/^    }/p' \
    -e '/^    private static func gazeRecipient(/,/^    }/p' -e '/^    static func cast(/,/^    }/p' \
    Animuse/App/FilmAgentStory.swift | sed -e '/^        func apply(_ source:DirectorBoard)/,/^        }/d' \
      -e '/^        func paced(/,/^        }/d' -e '/^        func scheduled(/,/^        }/d'
  echo '}'
  echo 'enum FilmWalkMatch {'
  sed -n '/^enum FilmWalkMatch {/,/^}/p' Animuse/App/FilmActionMatch.swift |
    sed -n '/^    private static func seats(/,/^    static func hasRequest(/p; /^    static func hasRequest(/,/^    }/{ /^    static func hasRequest(/!p; }'
  echo '}'
  sed -n '/^#if canImport(CryptoKit)/,/^#endif/p' Animuse/Core/PortableMedia.swift | head -3
  echo 'enum PortableMedia {'
  sed -n '/^    static func fingerprint(/,/^    }/p' Animuse/Core/PortableMedia.swift
  echo '}'
  sed -n '/^#if !canImport(CryptoKit)/,$p' Animuse/Core/PortableMedia.swift
  cat ChatTaskTests/Host.swift.in
  sed -n '/^    @Published var chatBook = /,/^    @Published var showReplyCard = /p' Animuse/App/AppModel.swift | sed 's/@Published //g'
  echo '}'
} > "$tmp/Host.swift"
"${SWIFTC:-swiftc}" -swift-version 5 -parse-as-library -module-cache-path "$tmp/modules" \
 "$tmp/Host.swift" Animuse/App/{ChatTaskStore,AppModel+ChatTasks}.swift ChatTaskTests/Tests.swift -o "$tmp/test"
"$tmp/test" "$tmp/data"
