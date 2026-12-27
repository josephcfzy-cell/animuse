"""Build only the live film host with a reusable Swift dependency graph.

The driver decides which primaries need compilation, including transitive
dependents. The per-run executable stays under run.sh's scratch directory.
"""
import fcntl
import json
import os
from pathlib import Path
import subprocess
import sys
import time


def update(path, data):
    # Preserve the mtime of unchanged declarations extracted by run.sh.
    if not path.exists() or path.read_bytes() != data:
        temporary = path.with_suffix(path.suffix + ".new")
        temporary.write_bytes(data)
        temporary.replace(path)


def build(compiler, arguments):
    os.umask(0o077)
    cache = Path(os.environ["ANIMUSE_FILM_BUILD_DIR"]).expanduser().resolve()
    scratch = Path(os.environ["FILM_AGENT_SCRATCH"]).resolve()
    if cache == scratch or scratch in cache.parents:
        raise SystemExit("Choose a fixed build directory outside FILM_AGENT_SCRATCH")
    cache.mkdir(mode=0o700, exist_ok=True, parents=True)
    # Concurrent stories can share objects. Serialise compilation and
    # linking, then release the lock before any provider request.
    with (cache / "compile.lock").open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            print("Waiting for the current Swift build to release the shared cache", file=sys.stderr, flush=True)
            fcntl.flock(lock, fcntl.LOCK_EX)
        generated = cache / "generated"
        generated.mkdir(exist_ok=True)
        options, sources, objects = [], [], []
        product_map = {"": {"swift-dependencies": str(cache / "FilmHost.swiftdeps")}}
        for arg in arguments:
            if not arg.endswith(".swift"):
                options.append(arg)
                continue
            source = Path(arg).resolve()
            if source.parent == scratch:
                stable = generated / source.name
                update(stable, source.read_bytes())
                source = stable
            obj = str(cache / (source.stem + ".o"))
            if obj in objects:
                raise SystemExit(f"Duplicate Swift primary {source.name}")
            objects.append(obj)
            sources.append(str(source))
            product_map[str(source)] = {
                "object": obj,
                "swift-dependencies": str(cache / (source.stem + ".swiftdeps")),
                "dependencies": str(cache / (source.stem + ".d")),
            }
        manifest = cache / "outputs.json"
        update(manifest, json.dumps(product_map, sort_keys=True).encode())
        jobs = os.getenv("ANIMUSE_FILM_JOBS", "1" if sys.platform.startswith("linux") else "2")
        if not jobs.isdecimal() or not 1 <= int(jobs) <= 8:
            raise SystemExit("ANIMUSE_FILM_JOBS must be between 1 and 8")
        mtimes = {obj: Path(obj).stat().st_mtime_ns for obj in objects if Path(obj).is_file()}
        # A batch containing several of the larger production sources
        # can exhaust the VPS even with just two compiler processes.
        # A single Swift frontend compiling the film agent can need over
        # 2 GiB. Limit both concurrent frontends and primaries per batch.
        # Keep one primary per Linux frontend even on a host where
        # two jobs fit. Increasing concurrency must not also double
        # the number of large files retained by *each* frontend.
        batch = "1" if int(jobs) == 1 or sys.platform.startswith("linux") else "2"
        command = [compiler, "-c", "-module-name", "FilmHost", "-incremental",
                   "-enable-batch-mode", "-driver-batch-size-limit", batch, "-j", jobs,
                   "-output-file-map", str(manifest), "-module-cache-path", str(cache / "modules"),
                   *options, *sorted(sources)]
        # A quiet incremental rebuild can take several minutes after a
        # change to the shared drawing types. Counts are written outputs,
        # not a percentage. The driver also checks unchanged dependents.
        start = time.monotonic()
        # Keep the lock for the driver lifetime even if this wrapper is
        # interrupted during compilation. Do not pass interactive stdin.
        with subprocess.Popen(command, stdin=subprocess.DEVNULL, pass_fds=(lock.fileno(),)) as build_job:
            while True:
                try:
                    status = build_job.wait(timeout=30)
                    break
                except subprocess.TimeoutExpired:
                    written = 0
                    for obj in objects:
                        try:
                            written += Path(obj).stat().st_mtime_ns != mtimes.get(obj)
                        except FileNotFoundError:
                            pass
                    elapsed = int(time.monotonic() - start)
                    print(f"Swift compiling · {elapsed}s · {written} objects updated · jobs {jobs}",
                          file=sys.stderr, flush=True)
            if status:
                raise subprocess.CalledProcessError(status, command)
        unchanged = sum(Path(obj).stat().st_mtime_ns == mtimes.get(obj) for obj in objects)
        print(f"Swift incremental link: {len(objects)} current compilation units, {unchanged} objects unchanged", flush=True)
        subprocess.run([compiler, *sorted(objects), "-o", str(scratch / "tests")],
                       check=True, stdin=subprocess.DEVNULL, pass_fds=(lock.fileno(),))


if __name__ == "__main__":
    try:
        build(sys.argv[1], sys.argv[2:])
    except subprocess.CalledProcessError as error:
        raise SystemExit(error.returncode if error.returncode > 0 else 1)
