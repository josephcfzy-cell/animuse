"""Read-only comparison of Animuse previews on a CUDA worker or a local CPU.

Give pairs in chronological order, or use --sequence with frame-N.png
samples, or --live to read a Linux GLM preview folder. --optics
compares the issued still and the overscanned raster of the same
frame, reporting changes near the edge and in the interior. Send only
the checker, numeric indices and PNG bytes to the named SSH host over
stdin. Use --local for an offline comparison with NumPy and Pillow.
No temporary remote files or API calls.
"""
import argparse
from contextlib import nullcontext
import io
import json
from pathlib import Path
import re
import struct
import subprocess
import sys
import tempfile

LIMIT = 12 * 1024 * 1024
SIZE = (1920, 1080)


def worker(local=False):
    import numpy as np
    from PIL import Image

    if local:
        name = "CPU (NumPy)"
        inference = nullcontext()
        join = np.concatenate
        upload = np.asarray
        as_float = np.float32

        def max_delta(a, b):
            return np.abs(a - b).max(axis=-1)
    else:
        import torch
        if not torch.cuda.is_available():
            raise SystemExit("CUDA unavailable on the selected machine")
        device = torch.device("cuda")
        name = torch.cuda.get_device_name(device)
        inference = torch.inference_mode()
        join = torch.cat

        def upload(array):
            return torch.from_numpy(array).to(device=device)

        def as_float(array):
            return array.float()

        def max_delta(a, b):
            return (a - b).abs().amax(dim=-1)

    stream = sys.stdin.buffer

    def read_png():
        index, length = struct.unpack(">II", stream.read(8))
        if not 0 < length <= LIMIT:
            raise ValueError("Invalid preview length")
        with Image.open(io.BytesIO(stream.read(length)), formats=["PNG"]) as image:
            if image.size != SIZE:
                raise ValueError("Expected a full HD Animuse preview")
            pixels = np.array(image.convert("RGB"))
        return index, as_float(upload(pixels))

    print(json.dumps({"device": name}), flush=True)
    # Compare actual pixels at symmetric points about the optical axis.
    # This estimates scale for a centred, static subject. A different
    # subject, an off-axis move or acting can invalidate that estimate.
    ratios = np.arange(940, 1061, dtype=np.float32) / 1000

    def indices(size):
        centre = (size - 1) / 2
        offset = np.arange(0, size // 3, 4, dtype=np.float32) + 0.5
        points = np.concatenate((-offset[::-1], offset))
        return upload((points * ratios[:, None] + centre).round().astype(np.int64))

    x, y = map(indices, SIZE)
    mode, count = struct.unpack(">BI", stream.read(5))
    if mode not in (0, 1, 2):
        raise ValueError("Unknown comparison")
    sequence = mode == 1
    if not 1 <= count <= 255 or (not sequence and count > 128):
        raise ValueError("Invalid pair count")
    with inference:
        previous = None
        history = None
        for pair in range(count):
            left, a = previous if previous is not None else read_png()
            right, b = read_png()
            if sequence:
                previous = right, b
            diff = max_delta(a, b)
            if mode == 2:
                if left != right:
                    raise ValueError("Compare the same frame on both sides")
                # The kernel in a portrait shot has sigma <= 18 screen px.
                # The centre must stay registered even if the frame edge
                # is filled. Report absolute differences even under 10.
                def band(plane, offset):
                    c = plane if offset == 0 else plane[offset:-offset, offset:-offset]
                    return join((c[0], c[-1], c[1:-1, 0], c[1:-1, -1]))

                def edge_step(colour):
                    return join([max_delta(colour[0], colour[6]),
                                 max_delta(colour[-1], colour[-7]),
                                 max_delta(colour[:, 0], colour[:, 6]),
                                 max_delta(colour[:, -1], colour[:, -7])]).mean()

                print(json.dumps({
                    "frame": left,
                    "edge_change": [round(float(band(diff, d).mean()), 3) for d in (0, 6, 18, 72)],
                    "edge_step": [round(float(edge_step(im)), 3) for im in (a, b)],
                    "interior_peak": int(diff[96:-96, 96:-96].max()),
                    "interior_changed_pct": round(float(as_float(diff[96:-96, 96:-96] >= 10).mean()) * 100, 5),
                }), flush=True)
                continue
            reference = a[y[60, :, None], x[60]]
            error = []
            for start in range(0, len(ratios), 12):
                rows, cols = y[start:start+12], x[start:start+12]
                probe = b[rows[:, :, None], cols[:, None, :]]
                error.append(abs(probe - reference).mean((1, 2, 3)))
            errors = join(error)
            best = int(errors.argmin())
            baseline = float(errors[60])
            # Local acting can occupy a fraction of one percent of
            # the screen. Locate the 120 x 120 tile changing the most.
            tiles = diff.reshape(9, 120, 16, 120).mean((1, 3))
            row, col = divmod(int(tiles.argmax()), 16)
            same = not bool(diff.any())
            # Only compare equally spaced, consecutive exposures. A jump
            # cut between sparse storyboard samples is not a flash. Keep
            # the first image on device for the next triplet, never send
            # it again or save it to the worker's disk.
            transient = {}
            if sequence:
                if history and history[0] + 1 == left and left + 1 == right:
                    before = history[1]
                    # One-frame reversals at high contrast. Catch an
                    # intermittent seam or missing paint even when camera
                    # error over the whole image is nearly zero. Fast
                    # acting can produce the same response, so report the
                    # location rather than rejecting an animation.
                    steady = max_delta(before, b) <= 6
                    pulse = steady & (diff >= 28) & (max_delta(before, a) >= 28)
                    cells = pulse.reshape(9, 120, 16, 120).sum((1, 3))
                    ty, tx = divmod(int(cells.argmax()), 16)
                    hits = int(cells.sum())
                    transient = {"transient": {
                        "frames": [history[0], left, right],
                        "pixels": hits,
                        "peak_tile_xy": [tx * 120, ty * 120] if hits else None,
                        "peak_tile_pixels": int(cells.max()),
                    }}
                history = left, a
            print(json.dumps({
                "pair": pair + 1,
                **({"frames": [left, right]} if sequence else {}),
                **transient,
                "identical": same,
                "peak_tile_xy": None if same else [col * 120, row * 120],
                "peak_tile_delta": round(float(tiles.max()), 4),
                "mean_max_delta": round(float(diff.mean()), 4),
                "changed_at_10_pct": round(float(as_float(diff >= 10).mean()) * 100, 3),
                "center_scale": round(float(ratios[best]), 3) if baseline else None,
                "fit_improvement_pct": round(100 * (1 - float(errors[best]) / baseline), 2) if baseline else 0,
            }), flush=True)


def live_frames(parser, folder, minimum=2):
    # Never descend into other projects or upload the original vector
    # document. A backdrop and the first picture can both have index 0.
    if not folder.is_dir():
        parser.error("Expected one GLM preview directory")
    files = {}
    for path in folder.glob("frame-*-*.svg"):
        match = re.fullmatch(r"frame-([0-9]{1,9})-[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}\.svg", path.name)
        if not match:
            continue
        if path.is_symlink() or not path.is_file() or not 0 < path.stat().st_size <= LIMIT:
            parser.error("Expected regular preview SVGs up to 12 MiB")
        files.setdefault(int(match[1]), []).append(path)
    if len(files.get(0, [])) > 1:
        print("Omitting ambiguous frame 0 (backdrop or first shot)", file=sys.stderr)
        del files[0]
    if not minimum <= len(files) <= 256:
        parser.error(f"Use one run with {minimum} to 256 distinct frames")
    # Adjacent shot probes intentionally share the seam samples. Only
    # collapse them if the complete SVG byte streams agree.
    for number, group in files.items():
        if len(group) > 1:
            reference = group[0].read_bytes()
            if any(path.read_bytes() != reference for path in group[1:]):
                parser.error(f"Different drawings for frame {number}. Use one run at a time")
    return sorted((n, group[0]) for n, group in files.items())


def submit():
    parser = argparse.ArgumentParser(description=__doc__)
    target = parser.add_mutually_exclusive_group(required=True)
    target.add_argument("--ssh", help="Configured SSH host alias for CUDA")
    target.add_argument("--local", action="store_true", help="Run on this CPU, sending no data")
    parser.add_argument("--python", choices=["python", "python3", "python.exe"], default="python")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--live", action="store_true",
                      help="Compare one directory of original GLM SVG samples on Linux")
    mode.add_argument("--optics", action="store_true",
                      help="Compare one original Linux preview directory to its optics subdirectory")
    mode.add_argument("--sequence", action="store_true",
                      help="Sort by final frame number and compare neighbours, transmitting each PNG once")
    parser.add_argument("frames", type=Path, nargs="+")
    args = parser.parse_args()
    if not args.local and not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.-]{0,127}", args.ssh):
        parser.error("Use an SSH host alias")
    if args.live or args.optics:
        if len(args.frames) != 1 or not sys.platform.startswith("linux"):
            parser.error("Supply one local preview directory on Linux")
        numbered = live_frames(parser, args.frames[0])
        if args.optics:
            root = args.frames[0]
            folder = root / "optics"
            if folder.is_symlink():
                parser.error("The optics folder must be inside the same preview")
            issued = dict(numbered)
            optics = live_frames(parser, folder, minimum=1)
            if any(n and n not in issued for n, _ in optics):
                parser.error("Optics sample has no matching issued frame")
            numbered = [(n, frame) for n, cropped in optics if n in issued for frame in (issued[n], cropped)]
            if not 2 <= len(numbered) <= 256:
                parser.error("Expected 1 to 128 matching frame pairs")
        with tempfile.TemporaryDirectory(prefix="animuse-preview-") as scratch:
            renderer = Path(scratch) / "raster"
            source = Path(__file__).resolve().with_name("preview_raster.c")
            subprocess.run(["cc", "-std=c11", "-Wall", "-Wextra", str(source), "-o", str(renderer),
                            "-l:librsvg-2.so.2", "-l:libcairo.so.2", "-l:libgobject-2.0.so.0"], check=True)
            return send(args, numbered, renderer)
    if not 2 <= len(args.frames) <= 256 or (not args.sequence and len(args.frames) % 2):
        parser.error("Supply 1 to 128 pairs, or 2 to 256 frames with --sequence")
    numbered = []
    for path in args.frames:
        index = 0
        if args.sequence:
            match = re.search(r"(?:^|[-_])([0-9]{1,9})$", path.stem)
            if not match:
                parser.error("Sequence names must end in a frame number, e.g. frame-152.png")
            index = int(match[1])
        numbered.append((index, path))
        if path.suffix.lower() != ".png" or not path.is_file() or not 0 < path.stat().st_size <= LIMIT:
            parser.error("Expected a PNG of at most 12 MiB per frame")
        with path.open("rb") as file:
            if file.read(24) != b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR" + struct.pack(">II", *SIZE):
                parser.error("Expected a 1920 x 1080 PNG")

    if args.sequence:
        if len({n for n, _ in numbered}) != len(numbered):
            parser.error("Duplicate frame numbers in sequence")
        numbered.sort()
    return send(args, numbered)


def send(args, numbered, renderer=None):
    sequence = args.live or args.sequence
    if args.local:
        script = b""
        launch = [sys.executable, "-B", str(Path(__file__).resolve()), "--cpu-worker"]
    else:
        script = Path(__file__).read_bytes()
        command = args.python + ' -B -c "import sys;exec(sys.stdin.buffer.read(%d))" --worker' % len(script)
        launch = ["ssh", "-T", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=yes",
                  "-o", "ClearAllForwardings=yes", "-o", "ConnectTimeout=10", args.ssh, command]
    with subprocess.Popen(launch, stdin=subprocess.PIPE) as process:
        try:
            with process.stdin as sink:
                sink.write(script)
                count = len(numbered) - 1 if sequence else len(numbered) // 2
                sink.write(struct.pack(">BI", 2 if args.optics else int(sequence), count))
                for index, path in numbered:
                    if renderer:
                        with path.open("rb") as svg:
                            data = subprocess.run([str(renderer)], stdin=svg, stdout=subprocess.PIPE, check=True).stdout
                    else:
                        data = path.read_bytes()
                    if not 0 < len(data) <= LIMIT:
                        raise ValueError("Invalid PNG length")
                    sink.write(struct.pack(">II", index, len(data)))
                    sink.write(data)
        except BrokenPipeError:
            status = process.wait()
            raise SystemExit(f"Comparison worker stopped before receiving all previews (exit {status})") from None
        raise SystemExit(process.wait())


if __name__ == "__main__":
    if sys.argv[1:] == ["--worker"]:
        worker()
    elif sys.argv[1:] == ["--cpu-worker"]:
        worker(local=True)
    else:
        submit()
