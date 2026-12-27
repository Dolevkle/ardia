#!/usr/bin/env python3
"""Render a crisp side-by-side Before / After proof card PNG from two text files or inline strings, with no pip installs.

  proof-card.py BEFORE_FILE AFTER_FILE --out card.png [--title T] [--before-label L] [--after-label L]
  proof-card.py --before-text "..." --after-text "..." --out card.png [options]
  proof-card.py ... --dry-run

Options:
  --out PATH           PNG to write (parent dirs are created)
  --title T            heading above the two cards (omitted when empty)
  --before-label L     red header of the left card (default Before)
  --after-label L      green header of the right card (default After)
  --before-text S      inline Before text instead of BEFORE_FILE (use - as BEFORE_FILE to read stdin)
  --after-text S       inline After text instead of AFTER_FILE
  --theme dark|light   card palette (default dark)
  --width PT           canvas width in points (default 1200); each card gets half
  --scale N            pixels per point (default 2, Retina-crisp)
  --font-size PT       monospace body size (default 13)
  --dry-run            print the plan (renderer binary, inputs, output) and render nothing

Rendering is AppKit + CoreText through a tiny Swift program compiled once with /usr/bin/swiftc (Xcode or the
CommandLineTools, so it works on mbp1, mini and mini2) and cached by source hash in ~/Library/Caches/ardia-ops/, so the
first run takes a few seconds and later runs about 0.1 s. Text wraps at the character level, tabs expand to four spaces,
both cards share the taller body height and the canvas grows to fit, so nothing is ever clipped.
Exits: 0 on success, 1 when compiling or rendering failed, 2 on bad usage.
"""

import argparse
import hashlib
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time

SWIFT_SOURCE = r"""
import AppKit
import Foundation

struct Payload: Decodable {
    let title: String
    let beforeLabel: String
    let afterLabel: String
    let beforeText: String
    let afterText: String
    let out: String
    let theme: String
    let width: Double
    let scale: Double
    let fontSize: Double
}

func rgb(_ hex: UInt32) -> NSColor {
    NSColor(
        srgbRed: CGFloat((hex >> 16) & 0xff) / 255,
        green: CGFloat((hex >> 8) & 0xff) / 255,
        blue: CGFloat(hex & 0xff) / 255,
        alpha: 1
    )
}

let payloadData = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
let payload = try JSONDecoder().decode(Payload.self, from: payloadData)
let dark = payload.theme == "dark"

let canvasFill = dark ? rgb(0x0d1117) : rgb(0xf6f8fa)
let cardFill = dark ? rgb(0x161b22) : rgb(0xffffff)
let cardStroke = dark ? rgb(0x30363d) : rgb(0xd0d7de)
let bodyColor = dark ? rgb(0xe6edf3) : rgb(0x1f2328)
let mutedColor = dark ? rgb(0x8b949e) : rgb(0x656d76)
let beforeColor = dark ? rgb(0xda3633) : rgb(0xcf222e)
let afterColor = dark ? rgb(0x238636) : rgb(0x1a7f37)

let margin: CGFloat = 32
let gap: CGFloat = 24
let headerHeight: CGFloat = 40
let padding: CGFloat = 18
let radius: CGFloat = 10
let width = CGFloat(payload.width)
let scale = CGFloat(payload.scale)
let cardWidth = floor((width - margin * 2 - gap) / 2)
let textWidth = cardWidth - padding * 2

let bodyStyle = NSMutableParagraphStyle()
bodyStyle.lineBreakMode = .byCharWrapping
bodyStyle.lineSpacing = 3
let titleStyle = NSMutableParagraphStyle()
titleStyle.lineBreakMode = .byWordWrapping

func bodyText(_ raw: String) -> NSAttributedString {
    let empty = raw.isEmpty
    return NSAttributedString(
        string: empty ? "(empty)" : raw,
        attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: CGFloat(payload.fontSize), weight: .regular),
            .foregroundColor: empty ? mutedColor : bodyColor,
            .paragraphStyle: bodyStyle,
        ]
    )
}

func measuredHeight(_ text: NSAttributedString, _ boxWidth: CGFloat) -> CGFloat {
    ceil(text.boundingRect(
        with: NSSize(width: boxWidth, height: .greatestFiniteMagnitude),
        options: [.usesLineFragmentOrigin, .usesFontLeading]
    ).height)
}

let title = NSAttributedString(
    string: payload.title,
    attributes: [
        .font: NSFont.systemFont(ofSize: 22, weight: .semibold),
        .foregroundColor: bodyColor,
        .paragraphStyle: titleStyle,
    ]
)
let titleWidth = width - margin * 2
let titleHeight = payload.title.isEmpty ? 0 : measuredHeight(title, titleWidth)
let titleBlock = payload.title.isEmpty ? 0 : titleHeight + 20

let before = bodyText(payload.beforeText)
let after = bodyText(payload.afterText)
let bodyHeight = max(measuredHeight(before, textWidth), measuredHeight(after, textWidth))
let cardHeight = headerHeight + padding + bodyHeight + padding
let height = ceil(margin + titleBlock + cardHeight + margin)

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(width * scale),
    pixelsHigh: Int(height * scale),
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
), let bitmapContext = NSGraphicsContext(bitmapImageRep: rep) else {
    FileHandle.standardError.write("proof-card: could not allocate the bitmap\n".data(using: .utf8)!)
    exit(1)
}

let cg = bitmapContext.cgContext
cg.scaleBy(x: scale, y: scale)
cg.translateBy(x: 0, y: height)
cg.scaleBy(x: 1, y: -1)
NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)

canvasFill.setFill()
NSRect(x: 0, y: 0, width: width, height: height).fill()

if !payload.title.isEmpty {
    title.draw(
        with: NSRect(x: margin, y: margin, width: titleWidth, height: titleHeight),
        options: [.usesLineFragmentOrigin, .usesFontLeading]
    )
}

func drawCard(x: CGFloat, label: String, status: NSColor, text: NSAttributedString) {
    let top = margin + titleBlock
    let frame = NSRect(x: x, y: top, width: cardWidth, height: cardHeight)
    let outline = NSBezierPath(roundedRect: frame, xRadius: radius, yRadius: radius)
    cardFill.setFill()
    outline.fill()
    NSGraphicsContext.saveGraphicsState()
    outline.addClip()
    status.setFill()
    NSRect(x: x, y: top, width: cardWidth, height: headerHeight).fill()
    NSGraphicsContext.restoreGraphicsState()
    cardStroke.setStroke()
    outline.lineWidth = 1
    outline.stroke()
    let header = NSAttributedString(
        string: label,
        attributes: [
            .font: NSFont.systemFont(ofSize: 15, weight: .bold),
            .foregroundColor: NSColor.white,
        ]
    )
    let headerSize = header.size()
    header.draw(at: NSPoint(x: x + padding, y: top + (headerHeight - headerSize.height) / 2))
    text.draw(
        with: NSRect(x: x + padding, y: top + headerHeight + padding, width: textWidth, height: bodyHeight),
        options: [.usesLineFragmentOrigin, .usesFontLeading]
    )
}

drawCard(x: margin, label: payload.beforeLabel, status: beforeColor, text: before)
drawCard(x: margin + cardWidth + gap, label: payload.afterLabel, status: afterColor, text: after)
NSGraphicsContext.current = nil

guard let png = rep.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write("proof-card: PNG encoding failed\n".data(using: .utf8)!)
    exit(1)
}
try png.write(to: URL(fileURLWithPath: payload.out), options: .atomic)
print("\(rep.pixelsWide)x\(rep.pixelsHigh)")
"""


def fail(message, code=2):
    print(f"proof-card: {message}", file=sys.stderr)
    sys.exit(code)


def renderer_path():
    digest = hashlib.sha256(SWIFT_SOURCE.encode()).hexdigest()[:16]
    cache = pathlib.Path(os.environ.get("XDG_CACHE_HOME", pathlib.Path.home() / "Library/Caches")) / "ardia-ops"
    return cache / f"proof-card-{digest}"


def ensure_renderer(binary):
    if binary.is_file() and os.access(binary, os.X_OK):
        return
    swiftc = shutil.which("swiftc") or "/usr/bin/swiftc"
    if not os.path.exists(swiftc):
        fail("swiftc not found; install the Xcode CommandLineTools (xcode-select --install)", 1)
    binary.parent.mkdir(parents=True, exist_ok=True)
    began = time.monotonic()
    with tempfile.TemporaryDirectory(prefix="proof-card-build.") as build:
        source = pathlib.Path(build) / "main.swift"
        source.write_text(SWIFT_SOURCE)
        staged = pathlib.Path(build) / binary.name
        result = subprocess.run([swiftc, "-O", "-o", str(staged), str(source)], capture_output=True, text=True)
        if result.returncode != 0:
            sys.stderr.write(result.stderr)
            fail("compiling the Swift renderer failed", 1)
        os.replace(staged, binary)
    print(f"proof-card: compiled renderer {binary} in {time.monotonic() - began:.1f}s", file=sys.stderr)


def read_side(name, path, inline):
    if inline is not None and path is not None:
        fail(f"give {name} as a file or --{name}-text, not both")
    if inline is not None:
        raw = inline
    elif path == "-":
        raw = sys.stdin.read()
    elif path is not None:
        try:
            raw = pathlib.Path(path).read_text(errors="replace")
        except OSError as error:
            fail(f"cannot read {name} file {path}: {error.strerror}")
    else:
        fail(f"missing {name}: pass {name.upper()}_FILE or --{name}-text")
    return raw.replace("\r\n", "\n").expandtabs(4).rstrip("\n")


def main():
    parser = argparse.ArgumentParser(
        prog="proof-card.py",
        description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter,
        usage=argparse.SUPPRESS,
    )
    parser.add_argument("before_file", nargs="?")
    parser.add_argument("after_file", nargs="?")
    parser.add_argument("--out")
    parser.add_argument("--title", default="")
    parser.add_argument("--before-label", default="Before")
    parser.add_argument("--after-label", default="After")
    parser.add_argument("--before-text")
    parser.add_argument("--after-text")
    parser.add_argument("--theme", choices=("dark", "light"), default="dark")
    parser.add_argument("--width", type=float, default=1200)
    parser.add_argument("--scale", type=float, default=2)
    parser.add_argument("--font-size", type=float, default=13)
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    before_file, after_file = args.before_file, args.after_file
    if before_file is not None and after_file is None and args.before_text is not None:
        before_file, after_file = None, before_file
    if not args.out:
        fail("--out <path.png> is required")
    if not args.out.lower().endswith(".png"):
        fail(f"--out must end in .png (got {args.out})")
    if not 400 <= args.width <= 4000 or not 1 <= args.scale <= 4 or not 6 <= args.font_size <= 48:
        fail("--width must be 400-4000, --scale 1-4 and --font-size 6-48")
    if sys.platform != "darwin":
        fail("proof-card renders with AppKit and only runs on macOS", 1)

    before = read_side("before", before_file, args.before_text)
    after = read_side("after", after_file, args.after_text)
    out = pathlib.Path(args.out).expanduser().resolve()
    binary = renderer_path()

    if args.dry_run:
        state = "cached" if binary.is_file() else "would compile with swiftc"
        print(f"renderer: {binary} ({state})")
        print(f"before: {args.before_label!r}, {len(before.splitlines())} lines, {len(before)} chars")
        print(f"after: {args.after_label!r}, {len(after.splitlines())} lines, {len(after)} chars")
        print(f"canvas: {args.width:g}pt x {args.scale:g} = {int(args.width * args.scale)}px wide, {args.theme} theme")
        print(f"would write: {out}")
        return 0

    ensure_renderer(binary)
    out.parent.mkdir(parents=True, exist_ok=True)
    payload = {
        "title": args.title,
        "beforeLabel": args.before_label,
        "afterLabel": args.after_label,
        "beforeText": before,
        "afterText": after,
        "out": str(out),
        "theme": args.theme,
        "width": args.width,
        "scale": args.scale,
        "fontSize": args.font_size,
    }
    began = time.monotonic()
    with tempfile.NamedTemporaryFile("w", suffix=".json", prefix="proof-card.", delete=False) as handle:
        json.dump(payload, handle)
        payload_path = handle.name
    try:
        result = subprocess.run([str(binary), payload_path], capture_output=True, text=True)
    finally:
        os.unlink(payload_path)
    if result.returncode != 0 or not out.is_file() or out.stat().st_size == 0:
        sys.stderr.write(result.stderr)
        fail(f"rendering {out} failed", 1)
    print(f"proof-card: wrote {out} ({result.stdout.strip()} px) in {time.monotonic() - began:.2f}s")
    return 0


if __name__ == "__main__":
    sys.exit(main())
