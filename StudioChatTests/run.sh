#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-studiochat.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
export TMPDIR="$scratch"
export CLANG_MODULE_CACHE_PATH="$scratch/clang"
sources=()
if [[ "$(uname -s)" == Linux ]]; then sources+=(-I SequenceColorTests/zshim); fi
while IFS= read -r -d '' source; do sources+=("$source"); done < <(
  find Animuse/Core Animuse/Character Animuse/AI -name '*.swift' ! -name FoundationModelsPlanner.swift ! -name DiagLog.swift -type f -print0
)
# Exercise the actual director routing, data validation, storyboard review,
# visual review and shot repair on the CPU. Only the network transport that
# lives in AppModel+FilmPlanner.swift is replaced; FilmPlannerTests and
# FilmAgentTests compile the real one.
{
  echo 'import Foundation'
  sed -n '/^enum FilmRequestError/,/^}/p' Animuse/App/AppModel+FilmPlanner.swift
  cat StudioChatTests/DirectorHostWire.swift
} > "$scratch/DirectorWire.swift"
sources+=(NativeTests/MannequinFixture.swift)
sources+=("$scratch/DirectorWire.swift" Animuse/App/ProductionAgent.swift Animuse/App/DirectorArt.swift Animuse/App/DirectorPortrait.swift Animuse/App/DirectorFigure.swift Animuse/App/DirectorSetDrawing.swift Animuse/App/DirectorInk.swift Animuse/App/DirectorSectionEdit.swift Animuse/App/DirectorInkField.swift Animuse/App/DirectorFinish.swift Animuse/App/DirectorStage.swift Animuse/App/FilmAgentStory.swift Animuse/App/FilmSceneContinuity.swift Animuse/App/FilmActionMatch.swift Animuse/App/FilmDialogueOverlap.swift)
# Platform-independent host: preserve the exact production controllers and
# recipe declarations while recording requests instead of touching Apple APIs.
awk 'BEGIN {print "import Foundation"} /^import / {next} /^    \/\/ MARK: Settings sheet/ {print "}"; exit} {print}'   Animuse/App/AppModel+Chat.swift > "$scratch/ChatMethods.swift"
awk 'BEGIN {print "import Foundation"} /^import / {next} /^final class Exporter/ {exit} {print}'   Animuse/Export/Exporter.swift > "$scratch/Recipe.swift"
# The handoff also uses pure dimension preflight. Compile the same method,
# without pulling AVFoundation, Metal or Photos into the host.
{
  echo 'enum Exporter {'
  sed -n '/^    static func dimensions(/,/^    }/p' Animuse/Export/Exporter.swift
  echo '}'
} >> "$scratch/Recipe.swift"
# Compile the production key dispatcher, editor choices, navigation, and
# clipboard logic. Only UIKit and its audio/display boundary are replaced.
{
  echo 'import Foundation'
  sed -n '/^enum Selection:/,/^enum PlannerKind:/{ /^enum PlannerKind:/!p; }' Animuse/App/AppModel.swift
  echo 'extension AppModel {'
  sed -n '/^    func copySelected(/,/^    func swapPoseSides(/{ /^    func swapPoseSides(/!p; }' Animuse/App/AppModel.swift
  sed -n '/^    func swapPoseSides(/,/^    }/p' Animuse/App/AppModel.swift
  sed -n '/^    func fitView(/,/^    }/p' Animuse/App/AppModel.swift
  sed -n '/^    private func restoreHistoryProject(/,/^    }/p' Animuse/App/AppModel.swift
  sed -n '/^    var portableMediaConflict:/,/^    }/p' Animuse/App/AppModel+PortableMedia.swift
  sed -n '/^    var portableMediaBusy:/,/^    }/p' Animuse/App/AppModel+PortableMedia.swift
  sed -n '/^    func clearCanvasInPlace(/,/^    }/p' Animuse/App/AppModel.swift
  sed -n '/^    func clearAnimation(/,/^    }/p' Animuse/App/AppModel.swift
  sed -n '/^    func stepFrames(/,/^    }/p' Animuse/App/AppModel.swift
  sed -n '/^    func jumpTimeline(/,/^    }/p' Animuse/App/AppModel+Timeline.swift
  sed -n '/^    func addMarkerAtPlayhead(/,/^    }/p' Animuse/App/AppModel+Tools.swift
  sed -n '/^    @discardableResult func transferRigTake(/,/^    }/p' Animuse/App/AppModel+References.swift
  sed -n '/^    @discardableResult func copyRigScalarSpan(/,/^    }/p' Animuse/App/AppModel+References.swift
  sed -n '/^    @discardableResult func pasteRigStepSpan(/,/^    }/p' Animuse/App/AppModel+References.swift
  sed -n '/^    @discardableResult func pasteRigPointSpan(/,/^    }/p' Animuse/App/AppModel+References.swift
  echo '}'
} > "$scratch/EditorMethods.swift"
sources+=("$scratch/EditorMethods.swift" Animuse/App/AppModel+EditorDesk.swift StudioChatTests/Desk.swift StudioChatTests/VisemeTake.swift)
sources+=(Animuse/IO/DocumentLibrary.swift Animuse/IO/FileDeskStorage.swift Animuse/App/AppModel+FileDesk.swift StudioChatTests/FileDesk.swift)
sources+=(StudioChatTests/Web.swift StudioChatTests/FaceRetarget24.swift StudioChatTests/LiveRigAtomic.swift StudioChatTests/LiveRigCreation.swift StudioChatTests/LiveRigBoneChat.swift)
sed '/^extension AppModel {/,$d' Animuse/App/AppModel+References.swift > "$scratch/ReferenceShelf.swift"
sources+=("$scratch/ReferenceShelf.swift" Animuse/App/AppModel+StudioRun.swift Animuse/App/StudioDispatch.swift Animuse/App/StudioToolSession.swift StudioChatTests/StudioRun.swift StudioChatTests/DispatchTest.swift StudioChatTests/ToolSession26.swift StudioChatTests/AnimationAgent33.swift
          Animuse/Export/{BatchCheckpoint,BatchRenderQueue,BatchProjectInput,FilmMasterMedia}.swift StudioChatTests/Cycle.swift)
if [[ "${ANIMUSE_STUDIO_RUN_MP4:-0}" == 1 ]]; then
  # Optional integration: same production queue and saved-project reader,
  # replacing only Apple Metal/AVFoundation with the repository's host worker.
  sed '/^@main struct ReelRender {/,$d' Tools/ReelRender/CLI.swift > "$scratch/CLIProblem.swift"
  sources+=(-DANIMUSE_RUN_VIDEO "$scratch/CLIProblem.swift" Tools/ReelRender/Worker.swift Tools/FrameRender/SVGHost.swift
            -I Tools/FrameRender/C)
  if [[ "$(uname -s)" == Linux ]]; then
    sources+=(-Xlinker -l:librsvg-2.so.2 -Xlinker -l:libcairo.so.2 -Xlinker -l:libgobject-2.0.so.0)
  else
    read -r -a libs <<< "$(pkg-config --libs-only-L --libs-only-l librsvg-2.0 cairo gobject-2.0)"
    sources+=(${libs[@]+"${libs[@]}"})
  fi
fi
sources+=(LayerBatchTests/MarqueeFixture.swift StudioChatTests/Marquee.swift)
sources+=(LayerTransferTests/Fixture.swift StudioChatTests/LayerTransfer19.swift)
sources+=(PointGroupTests/ProjectiveFixture.swift StudioChatTests/Projective20.swift)
sources+=(StudioChatTests/DeviceCurve.swift)
sources+=(LayerEffectTests/LayerEffectFixture.swift StudioChatTests/LayerEffect21.swift)
sources+=(StudioChatTests/OrderedTools20.swift)
sources+=(StudioChatTests/ToolFinder21.swift)
sources+=(StudioChatTests/Stage22.swift)
sources+=(StudioChatTests/Stage23.swift StudioChatTests/TemporalMatte.swift NativeTests/ProjectedMatteAcceptanceTests.swift StudioChatTests/LiveIK26.swift ChainIKTests/LiveTargetFixture.swift Animuse/App/AppModel+ChainIK.swift)
sources+=(LiquidShapeTests/ClipInkFixture26.swift StudioChatTests/ClipInk26.swift Animuse/App/AppModel+ShapeStack.swift)
sources+=(StudioChatTests/Segment17.swift Animuse/App/AppModel+CurveStudio.swift)
sources+=(CurveStudioTests/MotionFixture.swift)
sources+=(StudioChatTests/HoldFrames18.swift StudioChatTests/Freehand19.swift)
sources+=(InkStrokeTests/Flow21.swift StudioChatTests/InkFlow21.swift)
sources+=(StudioChatTests/Pose19.swift PlaybackAppearanceTests/MirrorFixture.swift Animuse/App/AppModel+PoseReflect.swift)
sources+=(SubjectCameraTests/Projected.swift)
sources+=(SmartShapeTests/ScopedFixture25.swift StudioChatTests/ScopedAI25.swift)
sources+=(SmartShapeTests/LensFixture.swift StudioChatTests/SmartLens21.swift Animuse/App/AppModel+SmartDial.swift)
sources+=(MeshSceneTests/UVFixture.swift)
sources+=(MeshSceneTests/ProjectCameraFixture.swift StereoDeliveryTests/MeshFixture.swift StudioChatTests/{ProjectCamera19,StereoMesh26}.swift)
sources+=(MeshSceneTests/MeshDepthFixture.swift StudioChatTests/MeshDepth20.swift)
sources+=(StudioChatTests/RenderPlan.swift Animuse/Export/{StudioRenderPlan+Resolve,MovieBatchPlan}.swift Animuse/Render/RenderInputs.swift)
sources+=(Animuse/IO/PortableMediaFiles.swift Animuse/Export/{SequenceColor,SequencePNG}.swift)
sources+=(StudioChatTests/AutoRig28.swift StudioChatTests/BitmapRig20.swift LocalRigTests/BitmapFixture.swift Animuse/App/AppModel+LocalRig.swift Animuse/App/AppModel+RigidBind.swift)
sources+=(StudioChatTests/DelayedFK.swift LocalRigTests/DelayedFixture.swift Animuse/App/AppModel+FKFollow.swift)
sources+=(StudioChatTests/PictureQCProof.swift StudioChatTests/PictureNotesProof.swift Animuse/App/AppModel+PictureQC.swift)
if [[ -n "${ANIMUSE_TRACK_INPUT:-}" ]]; then
  sources+=(-DANIMUSE_TRACK_RECOVERY StudioChatTests/TrackingRecovery.swift)
  if [[ "$(uname -s)" == Linux ]]; then sources+=(-I MotionTrackingTests/HostPNG MotionTrackingTests/HostPNG.swift); fi
fi
sources+=(StudioChatTests/PointRig.swift Animuse/App/AppModel+PointRig.swift)
if [[ "${ANIMUSE_POINT_RIG_BRIDGE:-0}" == 1 ]]; then
  python3 -B StudioChatTests/point_rig_bridge.py before
  sources+=(-DANIMUSE_POINT_RIG_BRIDGE StudioChatTests/PointRigNative.swift Animuse/IO/Moho*.swift Animuse/App/AppModel+VectorOutline.swift)
fi
sources+=(StudioChatTests/MoviePitch21.swift)
sources+=(Animuse/App/AppModel+MovieClip.swift StudioChatTests/MovieClip.swift Animuse/Audio/{AudioMixEngine,VoiceSamples}.swift)
sources+=(StudioChatTests/PSDArchive21.swift)
sources+=(StudioChatTests/{Timeline,Sound,MediaReview,Continuity,ActionEdit}.swift Animuse/App/AppModel+StudioMedia.swift)
sources+=(Animuse/App/{AppModel+ActionInstances,AppModel+PortableAction,AppModel+LayerComps}.swift PortableActionTests/Profile.swift)
sources+=(Animuse/App/{ChatTaskStore,AppModel+ChatTasks}.swift StudioChatTests/TaskConversation.swift)
sources+=("$scratch/ChatMethods.swift" "$scratch/Recipe.swift"
  Animuse/App/AppModel+StudioHandoff.swift Animuse/Export/{LayerCompArchive,ProResSoundtrack}.swift
  Animuse/Export/{PSDSequence,PSDLayerVisibility}.swift StudioChatTests/PSDDelivery.swift
  Animuse/Export/{FrameDelivery,FrameBitmap,FrameJPEG,StandaloneSVG,StereoDelivery,StereoMovie}.swift
  StudioChatTests/{Performance,AudioFixture,GaitFixture,InkScripts}.swift
  StudioChatTests/Editorial.swift StudioChatTests/Workspace.swift StudioChatTests/Dynamics.swift StudioChatTests/Bucket.swift StudioChatTests/Craft.swift StudioChatTests/DirectorFixture.swift StudioChatTests/Parity.swift StudioChatTests/ControllerHost.swift StudioChatTests/Suite.swift StudioChatTests/Director.swift StudioChatTests/Stage.swift)
"${SWIFTC:-swiftc}" -DANIMUSE_CONTROLLER_HOST -parse-as-library -swift-version 5 -module-cache-path "$scratch/modules" \
  -j "${SWIFT_JOBS:-3}" -o "$scratch/check" ${sources[@]+"${sources[@]}"} StudioChatTests/main.swift
"$scratch/check"
if [[ "${ANIMUSE_POINT_RIG_BRIDGE:-0}" == 1 ]]; then
  python3 -B StudioChatTests/point_rig_bridge.py after
fi
