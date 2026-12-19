"""Check a Universal, Apple silicon or Intel build, including an app on a mounted DMG."""
import argparse
import plistlib
import re
import subprocess
import sys
from pathlib import Path

sys.dont_write_bytecode = True
from BundleMPV import dependencies, slices


def version(value):
    fields = tuple(map(int, value.split(".")))
    return fields + (0,) * (3 - len(fields))


def require_architectures(path, expected):
    actual = slices(path)
    if set(actual) != set(expected):
        raise SystemExit(f"{path.name}: expected {' '.join(expected)}, found {' '.join(actual)}")


def check(app, variant="universal"):
    contents = app / "Contents"
    info = plistlib.loads((contents / "Info.plist").read_bytes())
    binary = contents / "MacOS" / info["CFBundleExecutable"]
    frameworks = contents / "Frameworks"
    target = info["LSMinimumSystemVersion"]
    architectures = ("arm64", "x86_64") if variant == "universal" else (variant,)
    require_architectures(binary, architectures)
    subprocess.run(["codesign", "--verify", "--all-architectures", "--deep", "--strict", app],
                   check=True)
    for arch in architectures:
        links = subprocess.check_output(["otool", "-arch", arch, "-L", binary], text=True)
        direct = {name for name in re.findall(r"^\t(.+?) \(compatibility version ", links, re.M)
                  if not name.startswith(("/System/Library/", "/usr/lib/"))}
        if direct != {"@rpath/libmpv.2.dylib"}:
            raise SystemExit(f"{arch}: expected bundled libmpv as the only non-system dependency, "
                             f"found {sorted(direct)}")
        libraries = dependencies(frameworks, arch)
        if variant != "universal":
            extras = set(frameworks.iterdir()) - set(libraries)
            if extras:
                raise SystemExit(f"{arch}: unexpected Frameworks entries: {sorted(p.name for p in extras)}")
            for library in libraries:
                require_architectures(library, architectures)
        command = ["otool", "-arch", arch, "-l"]
        loads = subprocess.check_output([*command, binary], text=True)
        if "path @executable_path/../Frameworks " not in loads:
            raise SystemExit(f"{arch}: missing Frameworks runpath")
        loads += subprocess.check_output([*command, *libraries], text=True)
        # Older dependencies use LC_VERSION_MIN_MACOSX instead of LC_BUILD_VERSION.
        versions = re.findall(r"(?m)^\s*(?:minos |cmd LC_VERSION_MIN_MACOSX\s+cmdsize \d+\s+version )"
                              r"([\d.]+)", loads)
        if len(versions) != 1 + len(libraries):
            raise SystemExit(f"{arch}: missing deployment target")
        for path, minimum in zip([binary, *libraries], versions):
            if version(minimum) > version(target):
                raise SystemExit(f"{path.name} ({arch}) requires macOS {minimum}, expected <= {target}")
        print(f"{arch}: macOS {target}, {len(libraries)} embedded libraries verified")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--arch", choices=("universal", "arm64", "x86_64"), default="universal")
    parser.add_argument("app", type=Path, nargs="?", help="defaults to build/<arch>/LznPlayer.app")
    args = parser.parse_args()
    app = args.app or Path(__file__).resolve().parents[1] / "build" / args.arch / "LznPlayer.app"
    check(app, args.arch)
