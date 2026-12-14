# Animuse core regression

Run from the repository root:

```sh
bash Tests/run-core-tests.sh
```

The command builds the checked-in pure Swift geometry, editor, SVG, animation, planner and export logic on Linux or macOS. Output is isolated in a temporary directory. A failing check, including a randomized invariant failure, exits nonzero. Install Node.js to run the required generated HTML runtime check.

```sh
# Optional shorter diagnostic, not a replacement for the default 250-step run.
ANIMUSE_STRESS_STEPS=20 bash Tests/run-core-tests.sh
```

The XcodeGen app target does not include these tests. For iOS, use a Mac with Xcode 26 or newer and XcodeGen:

```sh
xcodegen generate
open Animuse.xcodeproj
```

Select an available iPhone or iPad simulator and run the **Animuse** test scheme. For device-only checks (Metal, microphone, speech recognition, photo export and on-device AI), also test on a real device using your own Apple signing team. The project keeps iOS 17 as its deployment minimum and uses native Liquid Glass where the OS supports it. Use fixtures or a mock when checking cloud failures; no account tokens should be put into the project or tests.
