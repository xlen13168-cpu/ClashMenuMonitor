"""Explicit export boundary; never walk the parent workspace or build caches."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ROOT_FILES = {"README.md", "README.zh-CN.md", "LICENSE", "SECURITY.md", "CONTRIBUTING.md", "CHANGELOG.md", "FILES.md", ".gitignore",
              "build.sh", "test.sh", "layout-test.sh", "preferences-test.sh", "integration-test.sh", "release.sh"}
FOLDERS = {"Sources", "Resources", "Scripts", "Tests", "docs", ".github"}
EXTENSIONS = {".swift", ".plist", ".py", ".md", ".yml", ".yaml", ".png"}


def public_files():
    for name in sorted(ROOT_FILES):
        path = ROOT / name
        if path.is_file() and not path.is_symlink():
            yield path
    for folder in sorted(FOLDERS):
        base = ROOT / folder
        if not base.is_dir() or base.is_symlink():
            continue
        for path in sorted(base.rglob("*")):
            if path.is_file() and not path.is_symlink() and path.suffix in EXTENSIONS:
                yield path
