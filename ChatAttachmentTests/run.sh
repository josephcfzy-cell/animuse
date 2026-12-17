#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-composer.XXXXXX")
if [[ -z "${KEEP_WORK:-}" ]]; then
  trap 'rm -rf -- "$work"' EXIT
else
  printf 'Workspace: %s\n' "$work"
fi
swift="${SWIFTC:-swiftc}"
film="${FILM_DIR:-Animuse/App}"
"$swift" -frontend -parse -target arm64-apple-ios17.0 Animuse/{UI/{ChatView,ChatAttachmentComposer},IO/ChatAttachmentImporter,App/{ChatAttachment,ChatAttachmentDraft}}.swift NativeTests/ChatAttachmentAcceptanceTests.swift
{
  echo 'import Foundation'
  sed -n '/^struct DirectorRequest:/,/^}/p; /^struct DirectionFailure:/,/^}/p; /^struct DirectorBoard:/,/^}/p' "$film/ProductionAgent.swift"
  sed -n '/^struct FilmAgentAssets {/,/^}/p' "$film/AppModel+FilmAgent.swift"
  sed -n '/^struct ChatMessage:/,/^}/p' Animuse/App/AppModel+Chat.swift
  echo 'enum StudioReview {'
  sed -n '/^    static func request(_ raw:/,/^    }/p' Animuse/AI/StudioReview.swift
  echo '}'
  echo 'extension AppModel {'
  sed -n '/^    func mutate(label:/,/^    }/p' Animuse/App/AppModel.swift
  sed -n '/^    var portableMediaConflict:/,/^    }/p' Animuse/App/AppModel+PortableMedia.swift
  sed -n '/^    var portableMediaBusy:/,/^    }/p' Animuse/App/AppModel+PortableMedia.swift
  echo '}'
} > "$work/Methods.swift"
sources=( Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,LinkedScenes,AnimatedLayerIndex,LayerTransfer,PortableMedia,MouthTrack,AutoRigger,MaskAnalyzer,FilmReferenceRig,FilmExposureRenderer,SceneComposer,CinemaLighting,CinemaHarbor,CinemaDistrict,CinemaHeroDetail,SVGParser}.swift
  Animuse/Audio/{AudioMixEngine,VoiceSamples,AudioEnvelope}.swift Animuse/IO/{PortableMediaFiles,ChatAttachmentImporter}.swift
  Animuse/App/{ChatAttachment,ChatAttachmentDraft}.swift "$film"/{DirectorArt,DirectorStage,FilmAgentStory,FilmSceneContinuity,FilmActionMatch,FilmDialogueOverlap}.swift
  ChatAttachmentTests/Host.swift "$work/Methods.swift" ChatAttachmentTests/{Checks,ProfileChecks,StoryPlateChecks}.swift )
mkdir -p "$work/src"
cp "${sources[@]}" "$work/src/"
sources=( "$work"/src/*.swift )
if [[ "${TYPE_ONLY:-0}" == 1 ]]; then
  "$swift" -swift-version 5 -parse-as-library -whole-module-optimization -typecheck -module-cache-path "$work/modules" "${sources[@]}"
  exit 0
fi
"$swift" -swift-version 5 -parse-as-library -whole-module-optimization -num-threads 1 -module-cache-path "$work/modules" "${sources[@]}" -o "$work/check"
mkdir -p "$work/audio"
python3 -B ChatAttachmentTests/fixtures.py "$work"
"$work/check" "$work"
python3 -B ChatAttachmentTests/verify.py "$work"
if [[ -n "${ATTACHMENT_PROOF:-}" ]]; then
  mkdir -p "$ATTACHMENT_PROOF"
  cp "$work"/Chat.{animuse-pack,html} "$ATTACHMENT_PROOF/"
fi
