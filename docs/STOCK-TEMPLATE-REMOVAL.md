# Stock production removal

The production app no longer builds any bundled character, fixed story, or scene from the removed factories. The original production path must use authored artwork and scenery. Blank documents, arbitrary drawing, rigging, motion, physics, particles and already saved projects are not modified by this change.

This source-only migration removes the 19 project templates, the 13 scene catalog drawing functions, the old fixed storyboard and local story generator, factory character artwork, alternate stock character artwork, and the hardcoded legend actor contours and story. Compatibility declarations for historical source-level callers contain no stock artwork; older tests expecting stock objects need original-art fixtures. The old storyboard compiler explicitly rejects generation.

Remaining work: audit the separate cinema demonstration artwork and clothing helpers, migrate legacy tests and sample assets, verify source references and Apple compilation before release. No runtime or build result is claimed.

## Follow-up cleanup

Removed factory clothing/hair/hat/glasses artwork and catalogs, the old city/harbor cinematic plates and factory decorative artwork, and the remaining private stock film compiler. Legacy storyboard fields now accept original actor and location names rather than preset IDs. Legacy film installation rejects the removed renderer before TTS is invoked. Existing native vector, gradient, particle, physics and rigging primitives remain available.

Historical API signatures remain non-producing for source compatibility. Test fixtures, examples, any references to the removed cinematic internals, and full native compile/runtime acceptance require migration and verification. No tests or builds were executed.

## Final cleanup (2026-12-18)

The remaining stock surface has been removed from production source:

- Deleted the leftover `SceneTemplates`, `SceneComposer`, `CharacterFactory`, `Look`, `FilmProfileRig`, `FilmActing`, `FilmGroundedGait`, `CinemaDistrict`, `CinemaHarbor`, `CinemaHeroDetail`, `CinemaLighting`, `ShortFilmSheet`, `FilmScoreAudition`, `FilmScoreClip`, `ShortFilmScore`, `AppModel+FilmWorkflow`, `ShortFilmPreflight`, `ShortFilmDirector`, `ShortFilmPrompt` files and the empty `DirectorArt.hero/tiger` stubs.
- Removed the fixed "武松打虎" legend board, `DirectorRequest.legend/conflict`, the local story generator (`FilmAgentStory.local`/`scenic`), the offline film path, the ensemble stock-role batch edit, the live-cast demo avatars, and the chat/onboarding suggestions that referenced stock stories, characters, outfits or scene themes.
- The chat planner, scene actions, batch edits, tool docs, workflow guides, preview scenarios and layers panel now only expose original artwork: import an image and auto-rig it, or ask the AI to draw an original layered character.
- Test targets build neutral fixtures (`NativeTests/MannequinFixture.swift`, `StudioChatTests/DirectorFixture.swift`, `NativeTests/DirectorFixture.swift`) from plain geometric primitives; no stock artwork is compiled into the app.
- `UITests/FilmScoreAuditionUITests.swift` was removed together with the deleted audition sheet.

## Harness and doc cleanup (2026-12-18, second pass)

- Deleted obsolete suites and examples that only exercised the removed offline story/film paths: `FilmActingTests/`, `FilmAudioTests/`, `FilmPlannerTests/`, `FilmPreviewTests/`, `MiMoIntegrationTests/`, `Examples/Studio/`, `Examples/Stage/`, the legacy `Examples/Cinema` storyboard/runner, `Examples/main.swift` and short-film demo scripts, `Tests/ShortFilmTests.swift`, `Tests/CinemaRegression.swift`, `Tests/StageRegression.swift`, `UITests/ShortFilmUITests.swift`, `SHORT-FILM.md`, `CINEMA.md` and `STAGING.md`.
- Migrated `FacePerformanceTests`, `LiveCastTests`, `CurverTests`, `MouthCorrectionTests`, `Tests/main.swift` and `Tests/AITransactionTests.swift` to `MannequinFixture`; `Tests/run-core-tests.sh` now compiles the fixture and the Export readback files needed by `StudioEditorialReadback`.
- Updated Stage 23 to 19 typed commands after removing `ensemble_build` (`docs/STAGE23-IDS.json`, `Examples/Stage23/Commands.json`, `Stage23Tests/verify.py`, README and `docs/STAGE23.md`), refreshed the story-performance source contracts, and fixed links and claims in README, MOHO-ACCEPTANCE, MOHO-PRO-BENCHMARK, ANIMATION-DIRECTOR, MIMO-TTS and LIVE-PERFORMANCE that pointed at deleted examples, stock characters or the offline path.

Still pending: `FilmAgentTests/*.swift` (and `FilmAgentTests/main.swift`'s offline checks) still call the removed `FilmAgentStory.local`, `DirectorBoard.legend` and `CinemaLighting.installHarborSet`; `ChatAttachmentTests/Host.swift` still calls the removed offline path; `ConversationSurfaceTests/verify.py`'s embedded harness lacks a `DiagLog` stub. Those suites were already failing at runtime before this cleanup and need migration to the cloud fixture path or pruning. Full iOS compile/run acceptance has not been executed in this environment.

## Core harness verification (2026-12-18, third pass)

- Compiled the Linux-host core suite (`Animuse/Core`, `Animuse/Character`, `Animuse/AI`, `Animuse/Export` readback helpers, `NativeTests/MannequinFixture.swift`, `Tests/main.swift`, `Tests/AITransactionTests.swift`) with Swift 6.2.3 and ran it with `ANIMUSE_STRESS_STEPS=0`: 0 compile errors, 420 PASS, 0 FAIL.
- Added a three-bone `tailProject()` helper in `Tests/main.swift` for the physics, wind, collision and scene-plan cases that previously relied on the removed cat character. Updated the marker-dedupe, chat-template, ProRes and export assertions to current behavior, and trimmed `AnimuseTaskManual.cloud` back within its 2048-byte test bound (2041 bytes).
- Removed stale `PBXFileReference`/`PBXBuildFile` entries for the 21 deleted source and test files from `Animuse.xcodeproj/project.pbxproj`, and repointed evidence paths in `docs/STAGE22-PARITY.csv` and `docs/STAGE23-PARITY.csv` to existing files.
- Python gates pass: `docs/check-parity-matrix.py`, `Stage23Tests/verify.py`, `docs/test-parity-gates.py`, `docs/test-feature-promotions.py`, `AppleAcceptance/run.py` unit tests, and `Tests/check-story-performance-source.sh`.

Still pending: `FilmAgentTests/*.swift` (and `FilmAgentTests/main.swift`'s offline checks) still call the removed `FilmAgentStory.local`, `DirectorBoard.legend` and `CinemaLighting.installHarborSet`; `ChatAttachmentTests/Host.swift` still calls the removed offline path; `ConversationSurfaceTests/verify.py`'s embedded harness lacks a `DiagLog` stub. Those suites were already failing at runtime before this cleanup and need migration to the cloud fixture path or pruning. Full iOS compile/run acceptance has not been executed in this environment.

## Dead stock profile path and on-device prompt cleanup (2026-12-18, fourth pass)

- Removed the unreachable `.profile` film source, `Rig.profileFacing`, `profileLeg`, the `profileStep`/`profileProgress` branches in `DirectorStage.act`, the dead `StockGaitAudit`/`auditStockGait` verifier and its `AppModel+FilmAgent` call and step log. `ProfileStep` remains for drawn-limb walk solving.
- `FilmFootstepFoley` now identifies vector-footed actors by the live `director:drawn-rig` tag (or the verified reference-walk tag), so original drawn actors' footsteps work after the stock profile tag was removed. Updated the stock-character error messages.
- Removed the stale `character(shape blob|robot|cat)`, `scene(text)` and `dressup(hint)` entries from the on-device `StudioDeviceBrief` prompt and the FoundationModels `shape` guide; added `text_style` and the current prop/particles shape lists.
- Verification: Linux core suite compiled with 0 errors and passed 423 PASS / 0 FAIL (`ALL PASS`); `StudioChatTests/run.sh` typechecked with 0 errors; `swiftc -parse` clean on the modified App/AI files; python parity gates pass.
