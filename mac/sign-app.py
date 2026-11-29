"""Sign nested Mach-O files first, then the app bundle."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import subprocess
import sys

app = Path(sys.argv[1])
identity = sys.argv[2]
flags = ["--timestamp=none"] if identity == "-" else ["--options", "runtime", "--timestamp"]
magic = {bytes.fromhex(value) for value in ("cffaedfe", "cefaedfe", "feedfacf", "feedface", "cafebabe", "cafebabf")}


def is_executable(path):
    if not path.is_file() or path.is_symlink():
        return False
    with path.open("rb") as f:
        return f.read(4) in magic


def sign(path):
    subprocess.run(["codesign", "--force", "--sign", identity, *flags, str(path)],
                   check=True, capture_output=True)


nested = [p for p in (app / "Contents" / "Resources").rglob("*") if is_executable(p)]
try:
    with ThreadPoolExecutor(max_workers=8) as pool:
        list(pool.map(sign, nested))
    sign(app)
except subprocess.CalledProcessError as exc:
    print(exc.stderr.decode(errors="replace"), file=sys.stderr)
    raise SystemExit(exc.returncode) from exc
subprocess.run(["codesign", "--verify", "--deep", "--strict", "--verbose=2", str(app)], check=True)
