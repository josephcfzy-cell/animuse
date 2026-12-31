"""Run the real GLM film host on a Windows desktop's dedicated WSL2 distro.

Only source files and the selected story's brief cross the build boundary.
The key travels on SSH stdin. Keep the build graph and the run's receipts
on the desktop so collecting an existing run never calls the model again.
"""
import argparse
import getpass
import hashlib
import io
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import uuid


def inputs(story):
    # The live branch of run.sh also parses some iOS files and extracts
    # shared declarations. Include their source, never the asset catalogs,
    # persisted jobs, Xcode settings, .git or the offline drawing fixtures.
    for folder in ("Core", "Character"):
        for path in sorted(Path("Animuse", folder).rglob("*.swift")):
            if path.name not in {"SampleProject.swift", "DiagLog.swift"}:
                yield path
    for folder, names in {
        "Animuse/App": (
            "AppModel AppModel+Chat AppModel+ChatTasks AppModel+FilmAgent AppModel+FilmPlanner "
            "AppModel+MiMoNarration ChatAttachmentDraft ChatTaskStore DirectorArt DirectorFigure "
            "DirectorFinish DirectorInk DirectorSectionEdit DirectorInkField DirectorPortrait DirectorSetDrawing DirectorStage "
            "FilmActionMatch FilmAgentStory FilmDialogueMix FilmDialogueOverlap FilmSceneContinuity "
            "GenerationBackgroundLease ProductionAgent"
        ),
        "Animuse/AI": "CloudWire Planner SceneActions StudioReview",
        "Animuse/Audio": "ShortFilmAudio AudioMixEngine VoiceSamples AudioEnvelope MiMoTTS",
        "Animuse/Export": "FrameDelivery StandaloneSVG",
        "Animuse/Render": "RenderInputs",
        "Animuse/UI": "ChatView ContentView DirectorSheet",
        "NativeTests": "FilmAgentAcceptanceTests DrawnVoiceFixture",
        "FilmAgentTests": "Host",
    }.items():
        for name in names.split():
            yield Path(folder, name + ".swift")
    yield Path("SequenceColorTests/zshim/AnimuseTestZlib.h")
    yield Path("SequenceColorTests/zshim/module.modulemap")
    for name in ("run.sh", "live_compile.py", "desktop_live.py", f"sets/glm54-{story}.json"):
        yield Path("FilmAgentTests", name)


CHECKER = (Path("FilmAgentTests/desktop_live.py"), Path("FilmAgentTests/preview_pixels.py"),
           Path("FilmAgentTests/preview_raster.c"), Path("Tools/FrameRender/C/SVGHost.h"))


def package(paths, folder):
    stream = io.BytesIO()
    with tarfile.open(fileobj=stream, mode="w:gz", compresslevel=3) as archive:
        for path in paths:
            if path.resolve() != Path.cwd() / path or not path.is_file():
                raise SystemExit(f"Expected a regular project input: {path}")
            data = path.read_bytes()
            if path.suffix == ".json":
                brief = json.loads(data)["brief"]
                if not isinstance(brief, str) or not brief.strip():
                    raise SystemExit("Empty novel")
                data = json.dumps({"brief": brief}, ensure_ascii=False).encode()
                if len(data) > 256000:
                    raise SystemExit("Novel exceeds the live host limit")
            entry = tarfile.TarInfo(f"{folder}/{path}")
            entry.mode, entry.size = 0o600, len(data)
            archive.addfile(entry, io.BytesIO(data))
    return stream.getvalue()


def worker(args):
    home = Path.home()
    upload = home / "tmp" / args.worker
    if Path(__file__).resolve() != upload / "FilmAgentTests/desktop_live.py":
        raise SystemExit("Run the worker only from its staged copy")
    output = home / "runs" / args.run
    try:
        if args.pixels:
            # Only inspect the host's committed receipts. This path never
            # starts a new GLM connection and never needs a key or novel.
            status = output / "status"
            if not status.is_file() or status.read_text().strip() != "0":
                raise SystemExit("Expected a successful completed desktop run")
            root = output / "frames"
            for name in dict.fromkeys(args.pixels):
                folder = root if name in ("frames", "optics") else root / name
                if output.is_symlink() or root.is_symlink() or folder.is_symlink():
                    raise SystemExit("Expected the named run's own preview directory")
                mode = "--optics" if name == "optics" else "--live"
                print(f"Checking {args.run}/{name}", flush=True)
                subprocess.run([sys.executable, "-B", str(upload / "FilmAgentTests/preview_pixels.py"),
                                "--windows-cuda", mode, str(folder)], cwd=home, check=True,
                               stdin=subprocess.DEVNULL)
                print(f"Verified {args.run}/{name} on the desktop GPU", flush=True)
            return 0
        return launch(args, upload, output)
    finally:
        os.chdir(home)
        shutil.rmtree(upload, ignore_errors=True)


def launch(args, upload, output):
    import fcntl

    home = Path.home()
    source = home / "build/FilmHost/source"
    source.mkdir(parents=True, exist_ok=True)
    # Keep the same absolute filenames and mtimes for unchanged primaries.
    # Never let another story replace sources under the active compiler.
    lock = (source.parent / "job.lock").open("a")
    try:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise SystemExit("Another Animuse desktop job is still running")
        if output.exists():
            raise SystemExit("This run already exists. Collect it or choose another name")
        os.chdir(upload)
        files = set(inputs(args.story))
        fingerprint = hashlib.sha256()
        for path in sorted(files):
            target = source / path
            data = path.read_bytes()
            # Identify the exact tested sources even with uncommitted
            # changes. Exclude the novel and credentials from the hash.
            if path.suffix != ".json":
                fingerprint.update(path.as_posix().encode() + b"\0")
                fingerprint.update(hashlib.sha256(data).digest())
            if not target.exists() or target.read_bytes() != data:
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(data)
        # run.sh discovers these two source folders recursively.
        for folder in ("Animuse/Core", "Animuse/Character"):
            for old in (source / folder).rglob("*.swift"):
                if old.relative_to(source) not in files:
                    old.unlink()
        output.mkdir()
    finally:
        os.chdir(home)
        shutil.rmtree(upload)
    env = dict(HOME=str(home), LANG="C.UTF-8", TMPDIR=str(home / "tmp"),
               PATH="/opt/swift-6.2.3/usr/bin:/usr/bin:/bin",
               ANIMUSE_FILM_BUILD_DIR=str(source.parent / "objects"),
               ANIMUSE_FILM_JOBS=str(args.jobs), ANIMUSE_GLM54_STORY=args.story,
               ANIMUSE_GLM54_PREVIEWS=str(output / "frames"))
    if args.review_own_ink:
        env["ANIMUSE_GLM54_REVIEW_OWN_INK"] = "1"
    def report(line):
        # Keep collecting a receipt if a progress reader disappears.
        try:
            print(line, flush=True)
        except BrokenPipeError:
            sys.stdout = open(os.devnull, "w")

    brief = source / f"FilmAgentTests/sets/glm54-{args.story}.json"
    with (output / "log").open("xb") as log:
        log.write(f"Desktop source SHA256 {fingerprint.hexdigest()}\n".encode())
        log.flush()
        job = subprocess.Popen(["stdbuf", "-oL", "-eL", "bash", "FilmAgentTests/run.sh", "--glm54-live"],
                               cwd=source, env=env, stdout=log, stderr=subprocess.STDOUT,
                               pass_fds=(lock.fileno(),))
        report(f"Started {args.run}, pid {job.pid}, {len(files)} inputs")
        # Report only the stage markers, never the submitted text or API
        # payload. The complete log stays available even for a failed run.
        with (output / "log").open(errors="replace") as progress:
            while True:
                try:
                    status = job.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    status = None
                for line in progress:
                    if line.startswith(("Swift compiling ·", "Swift incremental link", "Online reply ",
                                        "Online image payload ·", "Online validation site ·")):
                        report(line.strip())
                if status is not None:
                    break
    brief.unlink(missing_ok=True)
    (output / "frames").mkdir(exist_ok=True)
    receipt = output / "status.tmp"
    receipt.write_text(str(status) + "\n")
    receipt.replace(output / "status")
    # The worker completed the named job. Its own transport status is
    # separate from the host's exit code in the newly created receipt.
    return 0


def collect(ssh, run, dest):
    # Transfer a bounded set of plain files. No remote paths, links or
    # intermediate project snapshots are installed on the orchestrator.
    dest.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    fetch = ssh + ["tar", "-czf", "-", "-C", f"runs/{run}", "status", "log", "frames"]
    with tempfile.TemporaryDirectory(dir=dest.parent, prefix="animuse-receipts-") as temp:
        incoming = Path(temp) / "result"
        incoming.mkdir()
        left = 512 * 1024 * 1024
        with subprocess.Popen(fetch, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE) as task:
            with tarfile.open(fileobj=task.stdout, mode="r|gz") as archive:
                for item in archive:
                    if item.isdir():
                        continue
                    if (not item.isfile() or not 0 <= item.size <= min(left, 16 * 1024 * 1024) or
                            not re.fullmatch(r"(status|log|frames/(?:[a-zA-Z0-9_-]+/)*[a-zA-Z0-9_-]+\.(?:svg|png))", item.name)):
                        raise SystemExit("Unexpected desktop output")
                    path = incoming / item.name
                    left -= item.size
                    path.parent.mkdir(parents=True, exist_ok=True)
                    with path.open("xb") as fp:
                        shutil.copyfileobj(archive.extractfile(item), fp)
            if task.wait() or not all((incoming / name).is_file() for name in ("log", "status")):
                raise SystemExit("No complete receipt. Check the named job before retrieving it again.")
        if dest.exists():
            raise SystemExit("Output appeared while collecting")
        incoming.rename(dest)
    print("\n".join((dest / "log").read_text(errors="replace").splitlines()[-10:]))
    return int((dest / "status").read_text())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ssh", help="Configured SSH host for the AnimuseBuild WSL distro")
    parser.add_argument("--run", required=True, help="Unique name under the desktop runs directory")
    parser.add_argument("--output", type=Path, help="New directory for the receipts and preview files")
    parser.add_argument("--story")
    parser.add_argument("--jobs", type=int, choices=range(1, 9), default=4)
    parser.add_argument("--review-own-ink", action="store_true")
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--glm54-live", action="store_true", help="Billable. Start from the novel")
    mode.add_argument("--collect", action="store_true", help="Retrieve a completed job only")
    mode.add_argument("--pixels", nargs="+", choices=["frames", "timeline", "stance", "eyes", "optics"],
                      help="Compare completed previews directly on the desktop GPU")
    parser.add_argument("--worker", help=argparse.SUPPRESS)
    args = parser.parse_args()
    if not re.fullmatch("[a-zA-Z0-9][a-zA-Z0-9_-]{0,63}", args.run):
        parser.error("Invalid run ID")
    if args.glm54_live and not re.fullmatch("[a-z0-9-]{1,48}", args.story or ""):
        parser.error("Supply the name of a glm54 story")
    if not args.glm54_live and (args.story or args.review_own_ink):
        parser.error("Story and own-ink review are only used for a new live run")
    os.umask(0o077)
    if args.worker:
        if args.collect or not re.fullmatch("upload-[0-9a-f]{32}", args.worker):
            parser.error("Invalid stage directory")
        return worker(args)
    if not re.fullmatch("[a-zA-Z0-9][a-zA-Z0-9_.-]{0,127}", args.ssh or ""):
        parser.error("Supply a configured SSH alias")
    if not args.pixels and (not args.output or args.output.exists()):
        parser.error("Supply a new output directory")
    if args.pixels and args.output:
        parser.error("The pixel report goes to standard output")
    dest = args.output.absolute() if args.output else None
    ssh = ["ssh", "-T", "-o", "BatchMode=yes", "-o", "ConnectTimeout=20",
           "-o", "StrictHostKeyChecking=yes", "-o", "ClearAllForwardings=yes",
           "-o", "ServerAliveInterval=20", "-o", "ServerAliveCountMax=12", args.ssh, "wsl.exe",
           "--distribution", "AnimuseBuild", "--user", "animuse", "--cd", "/home/animuse", "--exec"]
    if not args.collect:
        os.chdir(Path(__file__).resolve().parents[1])
        folder = "upload-" + uuid.uuid4().hex
        payload = package(CHECKER if args.pixels else inputs(args.story), folder)
        command = ssh + ["python3", "-B", f"tmp/{folder}/FilmAgentTests/desktop_live.py",
                         "--worker", folder, "--run", args.run]
        if args.pixels:
            subprocess.run(ssh + ["tar", "-xzf", "-", "-C", "tmp"], input=payload, check=True)
            return subprocess.run(command + ["--pixels", *args.pixels], stdin=subprocess.DEVNULL).returncode
        command += ["--glm54-live", "--story", args.story, "--jobs", str(args.jobs)]
        if args.review_own_ink:
            command.append("--review-own-ink")
        key = getpass.getpass("GLM-5.4 API key > ").encode() if sys.stdin.isatty() else sys.stdin.buffer.readline().strip()
        if not key:
            raise SystemExit("Missing API key")
        subprocess.run(ssh + ["tar", "-xzf", "-", "-C", "tmp"], input=payload, check=True)
        with subprocess.Popen(command, stdin=subprocess.PIPE) as task:
            with task.stdin as stream:
                stream.write(key + b"\n")
            del key
            status = task.wait()
        if status:
            raise SystemExit("Desktop launch or transport failed. Check the named run before using --collect.")
    return collect(ssh, args.run, dest)


if __name__ == "__main__":
    raise SystemExit(main())
