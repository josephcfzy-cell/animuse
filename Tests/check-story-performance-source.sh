#!/usr/bin/env bash
# Reproducible source/independent math checks. No Swift, Xcode, CI or model API.
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
export PYTHONDONTWRITEBYTECODE=1
case "${1:-}" in
    '') ;;
    --cairo) ;;
    *) printf 'usage: %s [--cairo]\n' "$0" >&2; exit 2 ;;
esac
if (( $# > 1 )); then exit 2; fi
if git rev-parse --verify HEAD >/dev/null 2>&1; then
    printf 'Source snapshot: %s\n' "$(git rev-parse HEAD)"
    git diff --check
    git diff --cached --check
fi
for check in \
    ConversationSurfaceTests/director_privacy.py ConversationSurfaceTests/model_film_boundary.py ConversationSurfaceTests/novel_workbench.py ConversationSurfaceTests/story_review_policy.py \
    Stage23Tests/verify.py RenderTests/check_stencil.py \
    BrushTests/swatches.py StudioChatTests/relative_pair_oracle.py \
    StudioChatTests/tool_follow_contract.py StudioChatTests/tool_swap_contract.py \
    StudioChatTests/tool_fade_contract.py StudioChatTests/tool_nod_contract.py \
    MotionTrackingTests/reseed_reference.py \
    FilmAgentTests/score_contract.py FilmAgentTests/timed_lens_contract.py FilmAgentTests/gesture_contract.py \
    FilmAgentTests/light_contract.py FilmAgentTests/trail_contract.py FilmAgentTests/handshake_contract.py FilmAgentTests/series_package_contract.py FilmAgentTests/continuous_review_contract.py FilmAgentTests/turn_handoff_plan_contract.py FilmAgentTests/turn_give_engine_contract.py FilmAgentTests/settled_handoff_voice_contract.py FilmAgentTests/turn_give_voice_engine_contract.py FilmAgentTests/episode_publication_contract.py FilmAgentTests/episode_cast_contract.py FilmAgentTests/episode_wardrobe_contract.py FilmAgentTests/episode_set_contract.py FilmAgentTests/episode_prop_contract.py FilmAgentTests/episode_prop_holder_contract.py FilmAgentTests/episode_prop_app_contract.py FilmAgentTests/series_document_recovery_contract.py FilmAgentTests/episode_movie_lineage_contract.py FilmAgentTests/original_look_contract.py FilmAgentTests/original_character_ink_contract.py FilmAgentTests/original_view_acceptance_contract.py FilmAgentTests/original_character_view_contract.py FilmAgentTests/original_set_design_contract.py \
    FilmAgentTests/drawn_walk_pelvis_contract.py FilmAgentTests/after_handoff_contract.py FilmAgentTests/retreat_carry_contract.py FilmAgentTests/grip_paint_contract.py FilmAgentTests/closeup_carry_contract.py FilmAgentTests/grip_retake_contract.py RigidStageTests/keyed_obstacle_contract.py Tests/staged-character-contract.py
do
    python3 "$check"
done
proof="$(mktemp -d)"
trap 'rm -rf -- "$proof"' EXIT
python3 FilmAgentTests/original_art_fixture_preview.py "$proof/reference.svg"
python3 ProjectedMatteTests/oblique_contract.py "$@"
if [[ -n "${MOHO_RENAME_FIXTURES:-}" ]]; then
    python3 MohoExchangeTests/switch_rename_proof.py "$MOHO_RENAME_FIXTURES"
fi
manifest="$(python3 AppleAcceptance/run.py --extended --list)"
printf 'Apple acceptance manifest: %s source entries (not run).\n' "$(printf '%s\n' "$manifest" | wc -l | tr -d '[:space:]')"
(cd AppleAcceptance; python3 -m unittest -q test_runner)
printf 'Source checks complete; no Swift/Metal, device or API run.\n'
