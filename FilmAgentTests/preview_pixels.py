"""Read-only comparison of Animuse previews on a CUDA worker or a local CPU.

Give pairs in chronological order, or use --sequence with frame-N.png
samples, or --live to read a Linux GLM preview folder. --optics
compares the issued still and the overscanned raster of the same
frame, reporting changes near the edge and in the interior. --proofs
accepts matching pairs of small RGB previews made from the same camera
window. --pen-panels reads the actual before/after pairs inside issued
retouch sheets. Compare pixel changes without resizing either drawing.
Send only
the checker, numeric indices and PNG bytes to the named SSH host over
stdin. Use --local for an offline comparison with NumPy and Pillow.
Keep raw one-frame peaks, with an independent pan and scale check derived
from neighbouring colours. Unexplained changes still need visual review.
No temporary remote files or API calls.
"""
import argparse
from contextlib import nullcontext
import io
import json
from pathlib import Path
import re
import shutil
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

    def motion_check(before, middle, after, pulse, hits):
        """Keep the raw triplet and locate only peaks a broad move explains.

        Estimate one pan and scale from non-flashing neighbourhoods, then
        test the actual RGB of every suspect pixel on both exposures.
        Local features such as one eye cannot authorize a camera move.
        """
        raw = {"unexplained": hits}
        if not hits:
            return raw

        def host(array):
            return array if local else array.cpu().numpy()

        # 120-pixel tiles. Stay 24 px inside, so the sparse search never
        # sees wrapped pixels on the edge. Keep the scoring on the device.
        h, w = middle.shape[:2]
        gy, gx = np.mgrid[60:h:120, 60:w:120]
        sy, sx = np.mgrid[-36:37:9, -36:37:9]
        yy = upload(gy.reshape(-1, 1) + sy.reshape(1, -1))
        xx = upload(gx.reshape(-1, 1) + sx.reshape(1, -1))
        keep = as_float(~pulse[yy, xx])
        traces = [(plane[..., 0] + 2 * plane[..., 1] + plane[..., 2]) / 4
                  for plane in (before, middle, after)]
        sample = traces[1][yy, xx]
        indices = upload(np.arange(gy.size, dtype=np.int64))

        def search(radius, stride, cy=0, cx=0):
            dy, dx = np.mgrid[-radius:radius+1:stride, -radius:radius+1:stride]
            uy, ux = upload(dy.reshape(1, -1, 1)), upload(dx.reshape(1, -1, 1))
            py, px = yy[:, None, :] + cy, xx[:, None, :] + cx
            future = traces[2][py + uy, px + ux]
            py, px = yy[:, None, :] - cy, xx[:, None, :] - cx
            past = traces[0][py - uy, px - ux]
            error = abs(sample[:, None, :] - future) + abs(sample[:, None, :] - past)
            # Reduce the influence of animated occlusions and break ties
            # towards the smaller displacement, especially on flat fields.
            cost = (error.clip(0, 80) * keep[:, None, :]).sum(-1)
            cost += as_float((uy * uy + ux * ux).reshape(1, -1)) * 0.01
            best = cost.argmin(1)
            return (cy + uy[0, best, :].reshape(-1, 1, 1),
                    cx + ux[0, best, :].reshape(-1, 1, 1),
                    cost[:, dx.size // 2], cost[indices, best])

        dy, dx, zero, _ = search(18, 3)
        dy, dx, _, fit = search(2, 1, dy, dx)
        good = host((fit < zero * 0.75) & (zero - fit > 100) & (keep.sum(1) >= 56))
        if good.sum() < 8:
            return raw
        origins = np.column_stack((gx.ravel() - w / 2, gy.ravel() - h / 2))[good]
        moves = np.column_stack((host(dx).ravel(), host(dy).ravel()))[good]
        scales = np.arange(-24, 25, dtype=float) * 0.001
        pans = moves - scales[:, None, None] * origins
        centres = np.median(pans, axis=1)
        spread = abs(pans - centres[:, None, :]).max(axis=-1)
        rank = (spread < 1.35).sum(axis=1) - (spread.clip(0, 2).mean(axis=1) / 3)
        best = rank.argmax()
        mask = spread[best] < 1.35
        if (mask.sum() < max(8, len(moves) * 0.4) or
                np.ptp(origins[mask, 0]) < w * 0.33 or np.ptp(origins[mask, 1]) < h * 0.33):
            return raw
        scale = float(scales[best])
        pan_x, pan_y = map(float, np.median(pans[best, mask], axis=0))
        # No interpolation of the artwork. Count only pixels for which
        # BOTH true neighbours have the colour that flashed up. Cropped
        # support and unmatched colours remain in the inspection list.
        def integer(values):
            return values.round().astype(np.int64) if local else values.round().long()

        y0, x0 = np.nonzero(pulse) if local else torch.where(pulse)
        dx = integer((as_float(x0) - w / 2) * scale + pan_x)
        dy = integer((as_float(y0) - h / 2) * scale + pan_y)
        inside = ((x0 >= abs(dx)) & (x0 < w - abs(dx)) &
                  (y0 >= abs(dy)) & (y0 < h - abs(dy)))
        x1, y1 = x0[inside], y0[inside]
        mx, my = dx[inside], dy[inside]
        probe = middle[y1, x1]
        confirmed = ((max_delta(probe, before[y1 - my, x1 - mx]) <= 16) &
                     (max_delta(probe, after[y1 + my, x1 + mx]) <= 16))
        left = pulse.copy() if local else pulse.clone()
        left[y1[confirmed], x1[confirmed]] = False
        clusters = left.reshape(9, 120, 16, 120).sum((1, 3))
        ty, tx = divmod(int(clusters.argmax()), 16)
        count = int(clusters.sum())
        return {
            "pan_xy": [round(pan_x, 2), round(pan_y, 2)],
            "scale_step": round(scale, 4),
            "inlier_tiles": int(mask.sum()),
            "unexplained": count,
            "unexplained_peak_xy": [tx * 120, ty * 120] if count else None,
            "unexplained_peak_pixels": int(clusters.max()),
        }

    stream = sys.stdin.buffer

    def read_png():
        index, length = struct.unpack(">II", stream.read(8))
        if not 0 < length <= LIMIT:
            raise ValueError("Invalid preview length")
        with Image.open(io.BytesIO(stream.read(length)), formats=["PNG"]) as image:
            if mode in (3, 4):
                w, h = image.size
                if image.mode != "RGB" or not (1 <= w <= 480 and 1 <= h <= 480):
                    raise ValueError("Expected an RGB drawing proof of at most 480 x 480")
                if mode == 4 and (w != 480 or h not in (240, 480)):
                    raise ValueError("Expected a paired retouch sheet")
            elif image.size != SIZE:
                raise ValueError("Expected a full HD Animuse preview")
            pixels = np.array(image.convert("RGB"))
        return index, as_float(upload(pixels))

    def compare_paint(a, b, pair, panel=None):
        if a.shape != b.shape:
            raise ValueError("The two proof windows must match")
        diff = max_delta(a, b)
        mask = diff >= 10
        if local:
            ys, xs = np.nonzero(mask)
        else:
            ys, xs = mask.nonzero(as_tuple=True)
        box = [int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1] if len(xs) else None
        # Coordinates are half-open in unscaled proof space. These are
        # differences in paint, never a grade or a preference for detail.
        print(json.dumps({
            "pair": pair,
            **({"panel": panel} if panel is not None else {}),
            "size": [int(diff.shape[1]), int(diff.shape[0])],
            "changed_at_10": len(xs),
            "bounds_at_10": box,
            "changed_at_64": int((diff >= 64).sum()),
            "mean_max_delta": round(float(diff.mean()), 4),
        }), flush=True)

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
    if mode not in (0, 1, 2, 3, 4):
        raise ValueError("Unknown comparison")
    sequence = mode == 1
    if not 1 <= count <= 255 or (not sequence and count > 128):
        raise ValueError("Invalid pair count")
    with inference:
        previous = None
        history = None
        for pair in range(count):
            left, a = previous if previous is not None else read_png()
            if mode == 4:
                for top in range(0, a.shape[0], 240):
                    compare_paint(a[top:top + 240, :240], a[top:top + 240, 240:], pair + 1,
                                  "portrait" if top == 0 else "detail")
                continue
            right, b = read_png()
            if mode == 3:
                compare_paint(a, b, pair + 1)
                continue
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
                        "motion": motion_check(before, a, b, pulse, hits),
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
    target.add_argument("--windows-cuda", action="store_true",
                        help="On WSL, stream the rendered pixels directly to this PC's Windows Python and CUDA")
    parser.add_argument("--python", choices=["python", "python3", "python.exe"], default="python")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--live", action="store_true",
                      help="Compare one directory of original GLM SVG samples on Linux")
    mode.add_argument("--optics", action="store_true",
                      help="Compare one original Linux preview directory to its optics subdirectory")
    mode.add_argument("--proofs", action="store_true",
                      help="Compare pairs of RGB drawing proofs, same crop and dimensions, up to 480 x 480")
    mode.add_argument("--pen-panels", action="store_true",
                      help="Compare each row of the engine's before/after pen sheets")
    mode.add_argument("--sequence", action="store_true",
                      help="Sort by final frame number and compare neighbours, transmitting each PNG once")
    parser.add_argument("frames", type=Path, nargs="+")
    args = parser.parse_args()
    if args.ssh is not None and not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.-]{0,127}", args.ssh):
        parser.error("Use an SSH host alias")
    if args.windows_cuda and (not sys.platform.startswith("linux") or not shutil.which("python.exe")):
        parser.error("Windows Python must be on the WSL path")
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
    if args.pen_panels:
        if not 1 <= len(args.frames) <= 128:
            parser.error("Supply 1 to 128 pen sheets")
    elif not 2 <= len(args.frames) <= 256 or (not args.sequence and len(args.frames) % 2):
        parser.error("Supply 1 to 128 pairs, or 2 to 256 frames with --sequence")
    numbered = []
    pair_size = None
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
            header = file.read(26)
            if len(header) != 26 or header[:16] != b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR":
                parser.error("Expected a PNG preview")
            size = struct.unpack(">II", header[16:24])
            if args.proofs or args.pen_panels:
                if header[24:26] != b"\x08\x02" or not 1 <= min(size) <= max(size) <= 480:
                    parser.error("Expected a small 8-bit RGB proof")
                if args.pen_panels and size not in ((480, 240), (480, 480)):
                    parser.error("Expected a 480-wide pen sheet")
                if args.proofs and len(numbered) % 2 == 0 and pair_size != size:
                    parser.error("The two proof windows must match")
                pair_size = size
            elif size != SIZE:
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
        reader = f"import sys;exec(sys.stdin.buffer.read({len(script)}))"
        if args.windows_cuda:
            # Keep the WSL filesystem and the novel out of the GPU
            # worker's arguments. Both backends consume the same bytes.
            launch = [shutil.which("python.exe"), "-B", "-c", reader, "--worker"]
        else:
            command = args.python + ' -B -c "' + reader + '" --worker'
            launch = ["ssh", "-T", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=yes",
                      "-o", "ClearAllForwardings=yes", "-o", "ConnectTimeout=10", args.ssh, command]
    with subprocess.Popen(launch, stdin=subprocess.PIPE) as process:
        try:
            with process.stdin as sink:
                sink.write(script)
                count = len(numbered) - 1 if sequence else len(numbered) // 2
                mode = 4 if args.pen_panels else 3 if args.proofs else 2 if args.optics else int(sequence)
                if args.pen_panels:
                    count = len(numbered)
                sink.write(struct.pack(">BI", mode, count))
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
