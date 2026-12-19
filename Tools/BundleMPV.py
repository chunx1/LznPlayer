"""Bundle the union of libmpv dependencies for the requested architectures."""
import re
import subprocess
import sys
from pathlib import Path


def dependencies(frameworks, arch):
    # Traverse only reachable libraries. IINA can contain unrelated libraries
    # built for another architecture that otool -arch would reject.
    pending = {"libmpv.2.dylib"}
    seen = set()
    while pending:
        paths = [frameworks / name for name in sorted(pending)]
        for path in paths:
            if not path.is_file():
                raise SystemExit(f"缺少 {arch} 依赖 {path}。请检查 IINA_FRAMEWORKS 目录。")
            # otool can silently skip a thin library for the wrong architecture.
            if arch not in subprocess.check_output(["lipo", "-archs", path], text=True).split():
                raise SystemExit(f"{path.name} 不支持 {arch}。请提供包含该架构的 IINA_FRAMEWORKS。")
        links = subprocess.check_output(["otool", "-arch", arch, "-L", *paths], text=True)
        seen.update(pending)
        pending = set()
        for link in re.findall(r"^\t(.+?) \(compatibility version ", links, re.M):
            if link.startswith(("/System/Library/", "/usr/lib/")):
                continue
            local = re.fullmatch(r"@(?:rpath|loader_path)/([^/]+\.dylib)", link)
            if not local:
                raise SystemExit(f"无法打包 {arch} 外部依赖 {link}。请提供使用 @rpath 的依赖库。")
            if local[1] not in seen:
                pending.add(local[1])
    return [frameworks / name for name in sorted(seen)]


if __name__ == "__main__":
    source, destination, *architectures = sys.argv[1:]
    if not architectures:
        raise SystemExit("Usage: BundleMPV.py SOURCE DESTINATION ARCH [ARCH ...]")
    libraries = set()
    for arch in architectures:
        required = dependencies(Path(source), arch)
        print(f"{arch} 依赖 {len(required)} 个动态库")
        libraries.update(required)
    # On APFS cp -c clones data until modified. Signatures remain intact.
    subprocess.run(["/bin/cp", "-c", *sorted(libraries), destination], check=True)
