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

Still pending: legacy host harnesses under `Tests/`, `FilmAudioTests/`, `FilmActingTests/`, `FilmPreviewTests/`, `FilmPlannerTests/`, `MiMoIntegrationTests/`, `FacePerformanceTests/`, `LiveCastTests/`, `CurverTests/`, `ChatAttachmentTests/`, `Examples/` and several docs still reference the removed symbols and need migration. Full iOS compile/run acceptance has not been executed in this environment.
