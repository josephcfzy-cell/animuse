#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-film-agent.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
export FILM_AGENT_SCRATCH="$scratch"
if [[ -n "${ANIMUSE_FILM_EXPORT:-}" && -d "$ANIMUSE_FILM_EXPORT" && -n "$(ls -A -- "$ANIMUSE_FILM_EXPORT")" ]]; then
  echo "Use a fresh, empty ANIMUSE_FILM_EXPORT directory for the editable project and video." >&2; exit 1
fi
if [[ -n "${ANIMUSE_FILM_TIMED_EXPORT:-}" && -d "$ANIMUSE_FILM_TIMED_EXPORT" && -n "$(ls -A -- "$ANIMUSE_FILM_TIMED_EXPORT")" ]]; then
  echo "Use a fresh, empty ANIMUSE_FILM_TIMED_EXPORT directory for the editable project and video." >&2; exit 1
fi
if [[ -n "${ANIMUSE_FILM_VOICE_EXPORT:-}" && -d "$ANIMUSE_FILM_VOICE_EXPORT" && -n "$(ls -A -- "$ANIMUSE_FILM_VOICE_EXPORT")" ]]; then
  echo "Use a fresh, empty ANIMUSE_FILM_VOICE_EXPORT directory for the editable project and video." >&2; exit 1
fi
if [[ -n "${ANIMUSE_MIMO_DIALOGUE_EXPORT:-}" && -d "$ANIMUSE_MIMO_DIALOGUE_EXPORT" && -n "$(ls -A -- "$ANIMUSE_MIMO_DIALOGUE_EXPORT")" ]]; then
  echo "Use a fresh, empty ANIMUSE_MIMO_DIALOGUE_EXPORT directory for the mocked Xiaomi film." >&2; exit 1
fi
if [[ -n "${ANIMUSE_MIMO_RESUME_EXPORT:-}" && -d "$ANIMUSE_MIMO_RESUME_EXPORT" && -n "$(ls -A -- "$ANIMUSE_MIMO_RESUME_EXPORT")" ]]; then
  echo "Use a fresh, empty ANIMUSE_MIMO_RESUME_EXPORT directory for the resumed role-cast film." >&2; exit 1
fi
if [[ -n "${ANIMUSE_FILM_RECOVERY_EXPORT:-}" && -d "$ANIMUSE_FILM_RECOVERY_EXPORT" && -n "$(ls -A -- "$ANIMUSE_FILM_RECOVERY_EXPORT")" ]]; then
  echo "Use a fresh, empty ANIMUSE_FILM_RECOVERY_EXPORT directory." >&2; exit 1
fi
if [[ -n "${ANIMUSE_FILM_DIRECTION_EXPORT:-}" ]]; then
  mkdir -p -- "$ANIMUSE_FILM_DIRECTION_EXPORT"
  if [[ -n "$(ls -A -- "$ANIMUSE_FILM_DIRECTION_EXPORT")" ]]; then
    echo "Use a fresh, empty ANIMUSE_FILM_DIRECTION_EXPORT directory." >&2; exit 1
  fi
fi
if [[ -n "${ANIMUSE_FILM_CARRY_EXPORT:-}" ]]; then
  mkdir -p -- "$ANIMUSE_FILM_CARRY_EXPORT"
  if [[ -n "$(ls -A -- "$ANIMUSE_FILM_CARRY_EXPORT")" ]]; then
    echo "Use a fresh, empty ANIMUSE_FILM_CARRY_EXPORT directory." >&2; exit 1
  fi
fi
if [[ -n "${ANIMUSE_SCENE_RECALL_EXPORT:-}" ]]; then
  mkdir -p -- "$ANIMUSE_SCENE_RECALL_EXPORT"
  if [[ -n "$(ls -A -- "$ANIMUSE_SCENE_RECALL_EXPORT")" ]]; then
    echo "Use a fresh, empty ANIMUSE_SCENE_RECALL_EXPORT directory." >&2; exit 1
  fi
fi
if [[ -n "${ANIMUSE_ACTION_MATCH_EXPORT:-}" ]]; then
  mkdir -p -- "$ANIMUSE_ACTION_MATCH_EXPORT"
  if [[ -n "$(ls -A -- "$ANIMUSE_ACTION_MATCH_EXPORT")" ]]; then
    echo "Use a fresh, empty ANIMUSE_ACTION_MATCH_EXPORT directory." >&2; exit 1
  fi
fi
if [[ -n "${ANIMUSE_J_CUT_EXPORT:-}" ]]; then
  mkdir -p -- "$ANIMUSE_J_CUT_EXPORT"
  if [[ -n "$(ls -A -- "$ANIMUSE_J_CUT_EXPORT")" ]]; then
    echo "Use a fresh, empty ANIMUSE_J_CUT_EXPORT directory." >&2; exit 1
  fi
fi
if [[ -n "${ANIMUSE_L_CUT_EXPORT:-}" ]]; then
  mkdir -p -- "$ANIMUSE_L_CUT_EXPORT"
  if [[ -n "$(ls -A -- "$ANIMUSE_L_CUT_EXPORT")" ]]; then
    echo "Use a fresh, empty ANIMUSE_L_CUT_EXPORT directory." >&2; exit 1
  fi
fi
if [[ -n "${ANIMUSE_DIALOGUE_MIX_EXPORT:-}" ]]; then
  mkdir -p -- "$ANIMUSE_DIALOGUE_MIX_EXPORT"
  if [[ -n "$(ls -A -- "$ANIMUSE_DIALOGUE_MIX_EXPORT")" ]]; then
    echo "Use a fresh, empty ANIMUSE_DIALOGUE_MIX_EXPORT directory." >&2; exit 1
  fi
fi
if [[ -n "${ANIMUSE_WALK_MATCH_EXPORT:-}" ]]; then
  mkdir -p -- "$ANIMUSE_WALK_MATCH_EXPORT"
  if [[ -n "$(ls -A -- "$ANIMUSE_WALK_MATCH_EXPORT")" ]]; then
    echo "Use a fresh, empty ANIMUSE_WALK_MATCH_EXPORT directory." >&2; exit 1
  fi
fi
if [[ -n "${ANIMUSE_DUET_WALK_EXPORT:-}" ]]; then
  mkdir -p -- "$ANIMUSE_DUET_WALK_EXPORT"
  if [[ -n "$(ls -A -- "$ANIMUSE_DUET_WALK_EXPORT")" ]]; then
    echo "Use a fresh, empty ANIMUSE_DUET_WALK_EXPORT directory." >&2; exit 1
  fi
fi
if [[ -n "${ANIMUSE_REFERENCE_WALK_EXPORT:-}" ]]; then
  mkdir -p -- "$ANIMUSE_REFERENCE_WALK_EXPORT"
  if [[ -n "$(ls -A -- "$ANIMUSE_REFERENCE_WALK_EXPORT")" ]]; then
    echo "Use a fresh, empty ANIMUSE_REFERENCE_WALK_EXPORT directory." >&2; exit 1
  fi
fi
if [[ -n "${ANIMUSE_PROP_FOLEY_EXPORT:-}" ]]; then
  mkdir -p -- "$ANIMUSE_PROP_FOLEY_EXPORT"
  if [[ -n "$(ls -A -- "$ANIMUSE_PROP_FOLEY_EXPORT")" ]]; then
    echo "Use a fresh, empty ANIMUSE_PROP_FOLEY_EXPORT directory." >&2; exit 1
  fi
fi
if [[ -n "${ANIMUSE_FOOTSTEP_FOLEY_EXPORT:-}" ]]; then
  mkdir -p -- "$ANIMUSE_FOOTSTEP_FOLEY_EXPORT"
  if [[ -n "$(ls -A -- "$ANIMUSE_FOOTSTEP_FOLEY_EXPORT")" ]]; then
    echo "Use a fresh, empty ANIMUSE_FOOTSTEP_FOLEY_EXPORT directory." >&2; exit 1
  fi
fi
if [[ -n "${ANIMUSE_REFERENCE_FOOTSTEP_EXPORT:-}" ]]; then
  mkdir -p -- "$ANIMUSE_REFERENCE_FOOTSTEP_EXPORT"
  if [[ -n "$(ls -A -- "$ANIMUSE_REFERENCE_FOOTSTEP_EXPORT")" ]]; then
    echo "Use a fresh, empty ANIMUSE_REFERENCE_FOOTSTEP_EXPORT directory." >&2; exit 1
  fi
fi
if [[ -n "${ANIMUSE_AMBIENCE_BRIDGE_EXPORT:-}" ]]; then
  mkdir -p -- "$ANIMUSE_AMBIENCE_BRIDGE_EXPORT"
  if [[ -n "$(ls -A -- "$ANIMUSE_AMBIENCE_BRIDGE_EXPORT")" ]]; then
    echo "Use a fresh, empty ANIMUSE_AMBIENCE_BRIDGE_EXPORT directory." >&2; exit 1
  fi
fi
sw="${SWIFTC:-swiftc}"
sources=()
if [[ $(uname -s) == Linux ]]; then sources+=(-I SequenceColorTests/zshim); fi
while IFS= read -r -d '' f; do sources+=("$f"); done < <(
  find Animuse/Core Animuse/Character -type f -name '*.swift' ! -name SampleProject.swift ! -name DiagLog.swift -print0
)
# Extract only shared declarations used by ProductionTrace and CharacterFactory.
# The chat dispatcher itself is exercised in StudioChatTests.
{
  echo 'import Foundation'
  sed -n '/^enum FrameDeliveryProblem:/,/^}/p' Animuse/Export/FrameDelivery.swift
  sed -n '/^public struct ActionSpec:/,/^}/p; /^public struct PlanSpec:/,/^}/p; /^public enum PlannerError:/,/^}/p; /^public enum TargetResolver /,/^}/p' Animuse/AI/Planner.swift
  sed -n '/^public enum ColorNames /,/^}/p; /^public enum TextFactory /,/^}/p' Animuse/AI/SceneActions.swift
  echo 'enum ActionApplier {'
  echo '    static let appPresets: Set<String> = []'
  sed -n '/^    static func isBodyColour(/,/^    }/p' Animuse/AI/SceneActions.swift
  echo '}'
} > "$scratch/Errors.swift"
sed '/^\/\/ MARK: - Document-local conversation controller/,$d' Animuse/App/AppModel+ChatTasks.swift > "$scratch/TaskContext.swift"
sed -n '/^struct ChatMessage:/,/^}/p' Animuse/App/AppModel+Chat.swift >> "$scratch/TaskContext.swift"
# The novel storyboard workbench reads the composer's preview prefix with the
# production reader. The review record itself is bound to an open document and
# stays out of this host; only that one static function is compiled here.
{
  echo 'import Foundation'
  echo 'enum StudioReview {'
  sed -n '/^    static func request(/,/^    }/p' Animuse/AI/StudioReview.swift
  echo '}'
  sed -n '/^enum ChatStoryAction {/,/^}/p' Animuse/UI/ChatView.swift
} > "$scratch/StudioRequest.swift"
sources+=(Animuse/App/ChatTaskStore.swift "$scratch/TaskContext.swift" "$scratch/StudioRequest.swift" Animuse/AI/CloudWire.swift)
# Both paths compile the production runner. Keep the large offline suite,
# fixture plates and test transports outside the online executable.
if [[ $# == 1 && $1 == --glm54-live ]]; then
  sources+=(-DANIMUSE_GLM_LIVE FilmAgentTests/Host.swift)
else
  sed -n '/^enum OriginalArtAcceptanceFixture {/,/^}/p' NativeTests/OriginalArtAcceptanceFixtures.swift > "$scratch/OriginalFixture.swift"
  sources+=(-DMIMO_WIRE_TESTS FilmAgentTests/RecoveryChecks.swift "$scratch/OriginalFixture.swift"
    FilmAgentTests/ArchivedDrawingInputs.swift FilmAgentTests/KeyArtChecks.swift FilmAgentTests/VectorCharacterFixture.swift NativeTests/DrawnVoiceFixture.swift
    FilmAgentTests/{Host,StockStory,VoiceChecks,TimedVoiceChecks,DirectorWireChecks,BoardChecks,FullPictureChecks,AudioDeliveryChecks,DrawnVoiceChecks,SceneContinuityChecks,ActionMatchChecks,DialogueOverlapChecks,DialogueMixChecks,WalkMatchChecks,DuetWalkChecks,ReferenceWalkChecks,PropFoleyChecks,FootstepFoleyChecks,AmbienceBridgeChecks,main}.swift)
fi
"$sw" -frontend -parse -target arm64-apple-ios17.0 Animuse/App/{AppModel+FilmAgent,FilmAgentStory,FilmSceneContinuity,FilmActionMatch,FilmDialogueOverlap,FilmDialogueMix,AppModel,DirectorArt,DirectorPortrait,DirectorFigure,DirectorSetDrawing,DirectorInk,DirectorSectionEdit,DirectorInkField,DirectorFinish,DirectorStage,ProductionAgent,AppModel+Chat,ChatAttachmentDraft}.swift Animuse/UI/{ChatView,ContentView,DirectorSheet}.swift NativeTests/FilmAgentAcceptanceTests.swift NativeTests/DrawnVoiceFixture.swift
host_args=(-DANIMUSE_FILM_HOST -parse-as-library -swift-version 5
      ${sources[@]+"${sources[@]}"} "$scratch/Errors.swift" Animuse/Render/RenderInputs.swift Animuse/Export/StandaloneSVG.swift \
      Animuse/App/{AppModel+FilmPlanner,ProductionAgent,DirectorStage,DirectorArt,DirectorPortrait,DirectorFigure,DirectorSetDrawing,DirectorInk,DirectorSectionEdit,DirectorInkField,DirectorFinish,FilmAgentStory,FilmSceneContinuity,FilmActionMatch,FilmDialogueOverlap,FilmDialogueMix,AppModel+FilmAgent,AppModel+MiMoNarration,GenerationBackgroundLease}.swift \
      Animuse/Audio/{ShortFilmAudio,AudioMixEngine,VoiceSamples,AudioEnvelope,MiMoTTS}.swift)
# Keep Linux live runs in one cache between stories. An explicit
# empty value selects the original one-off compiler invocation.
if [[ $# == 1 && $1 == --glm54-live && $(uname -s) == Linux && -z ${ANIMUSE_FILM_BUILD_DIR+x} ]]; then
  export ANIMUSE_FILM_BUILD_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/animuse/FilmHost"
fi
if [[ $# == 1 && $1 == --glm54-live && -n "${ANIMUSE_FILM_BUILD_DIR:-}" ]]; then
  python3 FilmAgentTests/live_compile.py "$sw" "${host_args[@]}"
else
  "$sw" -whole-module-optimization -num-threads 8 -module-cache-path "$scratch/modules" \
    "${host_args[@]}" -o "$scratch/tests"
fi
# Some macOS virtual machines leave an unsigned executable hanging at its
# first launch; an ad-hoc signature is enough for this host build.
if [[ $(uname -s) == Darwin ]]; then codesign -f -s - "$scratch/tests" 2>/dev/null; fi
if [[ $# == 1 && $1 == --glm54-live ]]; then
  # Keep the key out of shell history, environment variables and argv.
  set +x
  ulimit -c 0
  umask 077
  if [[ -n "${ANIMUSE_GLM54_PREVIEWS:-}" ]]; then
    mkdir -- "$ANIMUSE_GLM54_PREVIEWS"
  fi
  if [[ -t 0 ]]; then
    IFS= read -r -s -p 'GLM-5.4 online test (billable), API key > ' glm54_live_secret
    printf '\n' >&2
    printf '%s\n' "$glm54_live_secret" | "$scratch/tests" --glm54-live
  else
    "$scratch/tests" --glm54-live
  fi
  exit 0
fi
"$scratch/tests"

# Compile parallelism: the typechecker/optimize thread count only affects
# wall clock, not the deterministic runtime the checks verify.
# SVG container metadata includes a serial frame number. Verify actual decoded
# pixels, not just unique source bytes, before reporting a moving preview.
if [[ -n "${ANIMUSE_FILM_EXPORT:-}" ]]; then
  python3 FilmAgentTests/check-footing.py "$ANIMUSE_FILM_EXPORT"
  ffmpeg -v error -threads 2 -i "$ANIMUSE_FILM_EXPORT/Film.mp4" -an -vf scale=320:180 -f framemd5 - |
    awk -F, '!/^#/ && NF>=6 {frames++; if (!seen[$NF]++) distinct++}
       END {printf "Decoded video: %d frames, %d distinct 320x180 samples\n", frames, distinct;
            if (frames != 192 || distinct < 173) exit 1}'
fi

if [[ -n "${ANIMUSE_FILM_TIMED_EXPORT:-}" ]]; then
  python3 -B FilmAgentTests/check-timed-voice.py "$ANIMUSE_FILM_TIMED_EXPORT"
fi

if [[ -n "${ANIMUSE_PARAGRAPH_EXPORT:-}" ]]; then
  python3 -B FilmAgentTests/check-paragraph.py "$ANIMUSE_PARAGRAPH_EXPORT"
fi

if [[ -n "${ANIMUSE_SEQUENCE_EXPORT:-}" ]]; then
  python3 -B FilmAgentTests/check-sequence.py "$ANIMUSE_SEQUENCE_EXPORT"
fi

if [[ -n "${ANIMUSE_PERFORMANCE_EXPORT:-}" ]]; then
  python3 -B FilmAgentTests/check-performance.py "$ANIMUSE_PERFORMANCE_EXPORT"
fi

if [[ -n "${ANIMUSE_FILM_CARRY_EXPORT:-}" ]]; then
  python3 -B FilmAgentTests/check-carry.py "$ANIMUSE_FILM_CARRY_EXPORT"
fi

if [[ -n "${ANIMUSE_DIALOGUE_PERFORMANCE_EXPORT:-}" ]]; then
  python3 -B FilmAgentTests/check-dialogue-performance.py "$ANIMUSE_DIALOGUE_PERFORMANCE_EXPORT"
fi

if [[ -n "${ANIMUSE_DRAWN_DIALOGUE_EXPORT:-}" ]]; then
  if [[ "${ANIMUSE_CINEMA_HARBOR:-}" == 1 ]]; then
    python3 -B FilmAgentTests/check-drawn-dialogue.py "$ANIMUSE_DRAWN_DIALOGUE_EXPORT" --harbor
  else
    python3 -B FilmAgentTests/check-drawn-dialogue.py "$ANIMUSE_DRAWN_DIALOGUE_EXPORT"
  fi
fi

if [[ -n "${ANIMUSE_REVERSE_SHOT_EXPORT:-}" ]]; then
  python3 -B FilmAgentTests/check-reverse-shot.py "$ANIMUSE_REVERSE_SHOT_EXPORT"
fi

if [[ -n "${ANIMUSE_MANDARIN_TIMING_EXPORT:-}" ]]; then
  python3 -B FilmAgentTests/check-reverse-shot.py "$ANIMUSE_MANDARIN_TIMING_EXPORT" --mandarin-timing
fi


if [[ -n "${ANIMUSE_MIMO_DIALOGUE_EXPORT:-}" ]]; then
    python3 -B FilmAgentTests/check-mimo-dialogue.py "$ANIMUSE_MIMO_DIALOGUE_EXPORT"
fi

if [[ -n "${ANIMUSE_SCENE_RECALL_EXPORT:-}" ]]; then
  python3 -B FilmAgentTests/check-scene-recall.py "$ANIMUSE_SCENE_RECALL_EXPORT"
fi

if [[ -n "${ANIMUSE_MIMO_RESUME_EXPORT:-}" ]]; then
    python3 -B FilmAgentTests/check-mimo-resume.py "$ANIMUSE_MIMO_RESUME_EXPORT"
fi

if [[ -n "${ANIMUSE_ACTION_MATCH_EXPORT:-}" ]]; then
  python3 -B FilmAgentTests/check-action-match.py "$ANIMUSE_ACTION_MATCH_EXPORT"
fi

if [[ -n "${ANIMUSE_J_CUT_EXPORT:-}" ]]; then
  python3 -B FilmAgentTests/check-j-cut.py "$ANIMUSE_J_CUT_EXPORT"
fi

if [[ -n "${ANIMUSE_L_CUT_EXPORT:-}" ]]; then
  python3 -B FilmAgentTests/check-j-cut.py "$ANIMUSE_L_CUT_EXPORT" --trailing
fi

if [[ -n "${ANIMUSE_DIALOGUE_MIX_EXPORT:-}" ]]; then
  python3 -B FilmAgentTests/check-dialogue-mix.py "$ANIMUSE_DIALOGUE_MIX_EXPORT"
fi

if [[ -n "${ANIMUSE_WALK_MATCH_EXPORT:-}" ]]; then
  python3 -B FilmAgentTests/check-walk-match.py "$ANIMUSE_WALK_MATCH_EXPORT"
fi

if [[ -n "${ANIMUSE_DUET_WALK_EXPORT:-}" ]]; then
  python3 -B FilmAgentTests/check-walk-match.py "$ANIMUSE_DUET_WALK_EXPORT" --duet
fi

if [[ -n "${ANIMUSE_REFERENCE_WALK_EXPORT:-}" ]]; then
  python3 -B FilmAgentTests/check-reference-walk.py "$ANIMUSE_REFERENCE_WALK_EXPORT"
fi


if [[ -n "${ANIMUSE_PROP_FOLEY_EXPORT:-}" ]]; then
  python3 -B FilmAgentTests/check-prop-foley.py "$ANIMUSE_PROP_FOLEY_EXPORT"
fi


if [[ -n "${ANIMUSE_FOOTSTEP_FOLEY_EXPORT:-}" ]]; then
  python3 -B FilmAgentTests/check-footstep-foley.py "$ANIMUSE_FOOTSTEP_FOLEY_EXPORT"
fi


if [[ -n "${ANIMUSE_REFERENCE_FOOTSTEP_EXPORT:-}" ]]; then
  python3 -B FilmAgentTests/check-reference-footsteps.py "$ANIMUSE_REFERENCE_FOOTSTEP_EXPORT"
fi


if [[ -n "${ANIMUSE_AMBIENCE_BRIDGE_EXPORT:-}" ]]; then
  python3 -B FilmAgentTests/check-ambience-bridge.py "$ANIMUSE_AMBIENCE_BRIDGE_EXPORT"
fi
