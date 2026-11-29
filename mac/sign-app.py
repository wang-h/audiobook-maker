"""Sign nested Mach-O files before the containing Mac app."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import subprocess
import sys

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("app", type=Path)
parser.add_argument("identity")
parser.add_argument("--helpers", type=Path, help="Sandbox inheritance entitlements for helpers")
parser.add_argument("--app-entitlements", type=Path)
parser.add_argument("--nested-only", action="store_true")
parser.add_argument("--no-timestamp", action="store_true", help="For a local or Xcode development build")
args = parser.parse_args()
flags = [] if args.identity == "-" else ["--options", "runtime"]
flags.append("--timestamp=none" if args.no_timestamp or args.identity == "-" else "--timestamp")
magic = {bytes.fromhex(value) for value in ("cffaedfe", "cefaedfe", "feedfacf", "feedface", "cafebabe", "cafebabf")}


def is_executable(path):
    if not path.is_file() or path.is_symlink():
        return False
    with path.open("rb") as f:
        return f.read(4) in magic


def sign(path, entitlements=None):
    entitlements_flags = ["--entitlements", str(entitlements)] if entitlements else []
    subprocess.run(["codesign", "--force", "--sign", args.identity, *flags, *entitlements_flags, str(path)],
                   check=True, capture_output=True)


contents = args.app / "Contents"
nested = [p for p in (contents / "Resources").rglob("*") if is_executable(p)]
helpers = [p for p in (contents / "Helpers").glob("*") if is_executable(p)]
try:
    with ThreadPoolExecutor(max_workers=8) as pool:
        list(pool.map(sign, nested))
    for helper in helpers:
        sign(helper, args.helpers)
    if not args.nested_only:
        sign(args.app, args.app_entitlements)
        subprocess.run(["codesign", "--verify", "--deep", "--strict", "--verbose=2", str(args.app)], check=True)
except subprocess.CalledProcessError as exc:
    if exc.stderr:
        print(exc.stderr.decode(errors="replace"), file=sys.stderr)
    raise SystemExit(exc.returncode) from exc
