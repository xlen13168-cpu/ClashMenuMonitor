import hashlib
import plistlib
import subprocess
import zipfile
from public_files import ROOT, public_files

app = ROOT / "dist/ClashMenuMonitorCommunity.app"
subprocess.run(["/usr/bin/codesign", "--verify", "--strict", str(app)], check=True)
with (app / "Contents/Info.plist").open("rb") as handle:
    version = plistlib.load(handle)["CFBundleShortVersionString"]
architectures = subprocess.check_output(["lipo", "-archs", str(app / "Contents/MacOS/ClashMenuMonitor")], text=True).split()
label = "universal" if set(architectures) == {"arm64", "x86_64"} else architectures[0]
dist = ROOT / "dist"
binary = dist / f"ClashMenuMonitorCommunity-{version}-{label}.zip"
subprocess.run(["/usr/bin/ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", str(app), str(binary)], check=True)
source = dist / f"ClashMenuMonitor-{version}-source.zip"
with zipfile.ZipFile(source, "w", compression=zipfile.ZIP_DEFLATED) as archive:
    for path in public_files():
        archive.write(path, "ClashMenuMonitor/" + path.relative_to(ROOT).as_posix())
checksum = dist / "SHA256SUMS.txt"
checksum.write_text("".join(hashlib.sha256(path.read_bytes()).hexdigest() + "  " + path.name + "\n" for path in [binary, source]))
print("Packaged " + binary.name + ", " + source.name + ", SHA256SUMS.txt")
