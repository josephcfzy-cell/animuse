# Stock production removal

The production app no longer builds any bundled character, fixed story, or scene from the removed factories. The original production path must use authored artwork and scenery. Blank documents, arbitrary drawing, rigging, motion, physics, particles and already saved projects are not modified by this change.

This source-only migration removes the 19 project templates, the 13 scene catalog drawing functions, the old fixed storyboard and local story generator, factory character artwork, alternate stock character artwork, and the hardcoded legend actor contours and story. Compatibility declarations for historical source-level callers contain no stock artwork; older tests expecting stock objects need original-art fixtures. The old storyboard compiler explicitly rejects generation.

Remaining work: audit the separate cinema demonstration artwork and clothing helpers, migrate legacy tests and sample assets, verify source references and Apple compilation before release. No runtime or build result is claimed.

## Follow-up cleanup

Removed factory clothing/hair/hat/glasses artwork and catalogs, the old city/harbor cinematic plates and factory decorative artwork, and the remaining private stock film compiler. Legacy storyboard fields now accept original actor and location names rather than preset IDs. Legacy film installation rejects the removed renderer before TTS is invoked. Existing native vector, gradient, particle, physics and rigging primitives remain available.

Historical API signatures remain non-producing for source compatibility. Test fixtures, examples, any references to the removed cinematic internals, and full native compile/runtime acceptance require migration and verification. No tests or builds were executed.
