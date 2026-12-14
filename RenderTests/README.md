# Focused renderer tests (no Apple frameworks)

From the repository root, on Linux or macOS:

```sh
mkdir -p "${TMPDIR:-/tmp}/animuse-render-modules"
swiftc -swift-version 5 -module-cache-path "${TMPDIR:-/tmp}/animuse-render-modules" \
  Animuse/Render/RenderInputs.swift Animuse/Core/{Geometry,Keyframes,Pose,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Scene,IK}.swift \
  RenderTests/main.swift -o "${TMPDIR:-/tmp}/animuse-render-test" &&
"${TMPDIR:-/tmp}/animuse-render-test"
```

Checks render inputs and cache invalidation, painted skinning grid/weights, concurrent reservations and stale results, finite raster limits, and CPU-side pixel-channel conversion. This does not execute Metal shaders or verify a GPU frame.

The offscreen working-set test walks 180 untagged cels in a portrait scene at 30000/1001, seeks backward and forward, and compares the selected layers to an unpruned pose oracle, including a hidden mask. It counts entries using the production RenderAssetStore with integer payloads. These are neither measured texture bytes nor GPU throughput. Native parity coverage is in NativeTests/MixedDeliveryAcceptanceTests.swift. See [the batch guide](../docs/FRAME-BATCH.md) for the chat inspection workflow.
