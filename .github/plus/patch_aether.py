"""Works around a Swift compiler time-out in AetherEngine's benchmark file.

Newer Xcode gives up type-checking one long expression in
PerFrameBenchmark.swift. The same bytes are built with a plain loop instead.
"""
import pathlib
import re
import sys

root = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "build/ios/SourcePackages")
hits = list(root.glob("checkouts/*/Sources/AetherEngine/Diagnostics/PerFrameBenchmark.swift"))
if not hits:
    print("AetherEngine benchmark file not found under", root)
    sys.exit(0)
for path in hits:
    text = path.read_text()
    loop = (
        "var framed: [UInt8] = []\n"
        "        for nal in nals {\n"
        "            let n = nal.count\n"
        "            framed.append(UInt8(truncatingIfNeeded: n >> 24))\n"
        "            framed.append(UInt8(truncatingIfNeeded: n >> 16))\n"
        "            framed.append(UInt8(truncatingIfNeeded: n >> 8))\n"
        "            framed.append(UInt8(truncatingIfNeeded: n))\n"
        "            framed.append(contentsOf: nal)\n"
        "        }\n"
        "        return framed"
    )
    new, count = re.subn(r"return nals\.flatMap \{ nal in.*?\+ nal\s*\n\s*\}", loop, text, flags=re.S)
    nals_old = re.search(r"let nals: \[\[UInt8\]\] = (.*?)\n(\s*)(var framed|return)", new, flags=re.S)
    if nals_old:
        body = (
            "var nals: [[UInt8]] = [[35 << 1, 1, 0x50], sei]\n"
            "        for i in 0 ..< 4 {\n"
            "            var slice: [UInt8] = [19 << 1, 1]\n"
            "            for j in 0 ..< sliceBytes / 4 {\n"
            "                let v: Int = j &* 7 &+ i\n"
            "                slice.append(UInt8(0x11 &+ UInt8(truncatingIfNeeded: v)) | 1)\n"
            "            }\n"
            "            nals.append(slice)\n"
            "        }\n"
        )
        new = new[: nals_old.start()] + body + nals_old.group(2) + new[nals_old.start(3):]
    # SwiftPM leaves its checkouts read-only.
    path.chmod(0o644)
    path.write_text(new)
    print("Patched", path, "flatMap replaced:", count, "nals rebuilt:", bool(nals_old))
