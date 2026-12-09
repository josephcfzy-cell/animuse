`main.swift` is a command-line harness for the pure-Swift core (Geometry, Keyframes, Pose, Mesh,
CharacterFactory, MotionLibrary, Planner, ZipWriter). Build & run on Linux/macOS:

    swiftc -O -o /tmp/animuse-tests $(find ../Animuse/Core ../Animuse/Character ../Animuse/AI . -name '*.swift') && /tmp/animuse-tests

XcodeGen excludes `**/*.md`; the Tests folder is not part of the app target (only this harness uses it).
