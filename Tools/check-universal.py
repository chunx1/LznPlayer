"""Check both slices of the finished app, including an app on a mounted DMG."""
import argparse
import plistlib
import re
import subprocess
import sys
from pathlib import Path

sys.dont_write_bytecode = True
from BundleMPV import dependencies


def version(value):
    fields = tuple(map(int, value.split(".")))
    return fields + (0,) * (3 - len(fields))


def check(app):
    contents = app / "Contents"
    info = plistlib.loads((contents / "Info.plist").read_bytes())
    binary = contents / "MacOS" / info["CFBundleExecutable"]
    frameworks = contents / "Frameworks"
    target = info["LSMinimumSystemVersion"]
    subprocess.run(["codesign", "--verify", "--all-architectures", "--deep", "--strict", app],
                   check=True)
    for arch in ("arm64", "x86_64"):
        subprocess.run(["lipo", binary, "-verify_arch", arch], check=True)
        links = subprocess.check_output(["otool", "-arch", arch, "-L", binary], text=True)
        if "@rpath/libmpv.2.dylib " not in links:
            raise SystemExit(f"{arch}: libmpv must be loaded from the app bundle")
        libraries = dependencies(frameworks, arch)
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
    parser.add_argument("app", type=Path, nargs="?",
                        default=Path(__file__).resolve().parents[1] / "build/universal/LznPlayer.app")
    check(parser.parse_args().app)
