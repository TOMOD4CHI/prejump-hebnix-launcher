"""Builds the zip for hebnix.com/upload. Hebnix unpacks it straight into its plugins
folder, so everything sits in one folder named after the plugin."""
import pathlib, re, tomllib, zipfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
PLUGIN = ROOT / "hebnix-plugin" / "training-pack-launcher"
FILES = ["plugin.toml", "main.lua", "launcher.lua", "prejump.lua"]

found = sorted(p.name for p in PLUGIN.iterdir())
assert found == sorted(FILES), f"unexpected files in the plugin folder: {found}"
version = tomllib.loads((PLUGIN / "plugin.toml").read_text(encoding="utf8"))["version"]
assert re.fullmatch(r"\d+(\.\d+){0,2}", version), "the site only takes versions like 1.2.0"

out = ROOT / "dist" / f"{PLUGIN.name}-{version}.zip"
out.parent.mkdir(exist_ok=True)
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    for name in FILES:
        z.write(PLUGIN / name, f"{PLUGIN.name}/{name}")
    z.write(ROOT / "LICENSE", f"{PLUGIN.name}/LICENSE.txt")
print(out, out.stat().st_size, "bytes")
