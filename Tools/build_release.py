#!/usr/bin/env python3
"""Build a sandboxed universal TakeTwo app and signed DMG; no hardware access."""
import argparse
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile


def run(*args):
    subprocess.run([str(a) for a in args], check=True)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--identity", required=True)
    p.add_argument("--keychain", type=Path)
    p.add_argument("--output", type=Path, required=True)
    args = p.parse_args()
    root = Path(__file__).resolve().parents[1]
    driver = root.parent / "EntregaDriver"
    keychain = ["--keychain", str(args.keychain)] if args.keychain else []
    args.output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="taketwo-release-") as temporary:
        stage = Path(temporary)
        run("xcodebuild", "-project", root / "QuickTakePOC.xcodeproj", "-scheme", "QuickTake",
            "-configuration", "Release", "-derivedDataPath", stage / "build", "CODE_SIGNING_ALLOWED=NO",
            "ARCHS=arm64 x86_64", "ONLY_ACTIVE_ARCH=NO", "build")
        app = stage / "build/Build/Products/Release/TakeTwo.app"
        executable = app / "Contents/MacOS/TakeTwo"
        # SwiftPM's local development search path must not survive distribution.
        commands = subprocess.check_output(["otool", "-l", str(executable)]).decode()
        for library_path in {str(driver / "Vendor"), str(driver.resolve() / "Vendor")}:
            if "path " + library_path + " " in commands:
                run("install_name_tool", "-delete_rpath", library_path, executable)
        # Use only the owner's supplied legacy exports. Tahoe continues to use
        # the compiled Icon Composer asset; no art is regenerated or resized.
        exports = root / "Resources/IconArtwork/pre-tahoe App Icons/App Icon Exports"
        iconset = stage / "App Icon.iconset"
        iconset.mkdir()
        for size in (16, 32, 128, 256, 512):
            for scale in (1, 2):
                source = exports / f"App Icon-macOS-Default-{size * scale}@1x.png"
                name = f"icon_{size}x{size}" + ("@2x" if scale == 2 else "") + ".png"
                shutil.copy2(source, iconset / name)
        run("iconutil", "-c", "icns", iconset, "-o", app / "Contents/Resources/App Icon.icns")
        for binary, entitlement in (
            (app / "Contents/Frameworks/libusb-1.0.dylib", None),
            (app / "Contents/Resources/quicktake-decode", root / "Resources/Decoder.entitlements"),
            (app, root / "Resources/TakeTwo.entitlements"),
        ):
            flags = ["--entitlements", str(entitlement)] if entitlement else []
            run("codesign", "--force", "--options", "runtime", "--timestamp", "--sign", args.identity,
                *keychain, *flags, binary)
        run("codesign", "--verify", "--deep", "--strict", app)
        entitlements = plistlib.loads(subprocess.check_output(["codesign", "-d", "--entitlements", ":-", str(app)], stderr=subprocess.DEVNULL))
        assert entitlements.get("com.apple.security.app-sandbox")
        assert entitlements.get("com.apple.security.files.user-selected.read-write")
        assert entitlements.get("com.apple.security.personal-information.photos-library")
        target = args.output / "TakeTwo.app"
        if target.exists():
            raise SystemExit(f"Refusing to replace existing product: {target}")
        shutil.copytree(app, target, symlinks=True)
        disk = stage / "disk"
        disk.mkdir()
        shutil.copytree(app, disk / "TakeTwo.app", symlinks=True)
        (disk / "Applications").symlink_to("/Applications")
        dmg = args.output / "TakeTwo-0.1.0-beta.1.dmg"
        run("hdiutil", "create", "-volname", "TakeTwo", "-srcfolder", disk, "-format", "UDZO", dmg)
        run("codesign", "--timestamp", "--sign", args.identity, *keychain, dmg)
        print(dmg)


if __name__ == "__main__":
    main()
