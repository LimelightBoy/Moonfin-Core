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

# Swift 6 language mode turns AetherEngine's data-race checks into errors
# (PerFrameBenchmark.swift "Sending 'key' risks causing data races"). Build
# the package in Swift 5 mode, where they are warnings, as Xcode's own app
# targets are.
for manifest in root.glob("checkouts/*/Package.swift"):
    text = manifest.read_text()
    if "AetherEngine" not in text and "AetherEngine" not in str(manifest):
        continue
    first = text.splitlines()[0] if text else ""
    if not re.search(r"swift-tools-version:\s*6", first):
        print("Skipped", manifest, "(tools version", first, ")")
        continue
    if "Lenny: Swift 5 mode" in text:
        continue
    text = re.sub(r"swiftLanguageModes:\s*\[[^\]]*\]", "swiftLanguageModes: [.v5]", text)
    text = re.sub(r"swiftLanguageVersions:\s*\[[^\]]*\]", "swiftLanguageVersions: [.v5]", text)
    text += (
        "\n// Lenny: Swift 5 mode, so data-race checks are warnings.\n"
        "for target in package.targets where target.type != .binary {\n"
        "    var settings = target.swiftSettings ?? []\n"
        "    settings.append(.swiftLanguageMode(.v5))\n"
        "    target.swiftSettings = settings\n"
        "}\n"
    )
    manifest.chmod(0o644)
    manifest.write_text(text)
    print("Patched", manifest, "to Swift 5 language mode")

# Lenny: the held-picture wait is a plain calculation, but it sits on a
# main-actor type and is used as a default argument outside the main actor,
# which newer Xcode refuses. Marking it (and the constants it reads)
# nonisolated says what it is.
for path in root.glob("checkouts/*/Sources/AetherEngine/AetherEngine+HeldPicture.swift"):
    text = path.read_text()
    new = re.sub(r"(?m)^(\s*)static func heldPictureFrameWait\(", r"\1nonisolated static func heldPictureFrameWait(", text)
    new = re.sub(r"(?m)^(\s*)static let (heldPicture\w+|defaultHeldPicture\w+)", r"\1nonisolated static let \2", new)
    if new != text:
        # SwiftPM leaves its checkouts read-only.
        path.chmod(0o644)
        path.write_text(new)
        print("Patched", path.name, "(nonisolated held-picture wait)")
