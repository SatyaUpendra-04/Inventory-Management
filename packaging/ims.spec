# PyInstaller recipe for the IMS desktop app (one folder, no console window).
# Build with packaging/build_installer.ps1; see docs/DEVELOPER_GUIDE.md "Releasing".
from pathlib import Path

from PyInstaller.utils.hooks import collect_data_files, collect_submodules, copy_metadata

ROOT = Path(SPECPATH).parent  # noqa: F821 (set by PyInstaller)
SRC = ROOT / "src"

datas = []
# Every file in the package that is not Python code: screens (.qml), icons (.svg), help
# articles (.txt), templates ... A fixed list once missed the help articles; never again.
datas += collect_data_files("ims")
# Alembic reads the database upgrade scripts from disk, so ship them as files too.
datas += [(str(p), str(p.parent.relative_to(SRC))) for p in (SRC / "ims/adapters/sqlite/migrations").rglob("*.py")]
datas += copy_metadata("ims")  # the version shown in Settings > About and used by the update check

hiddenimports = collect_submodules("ims") + [
    "sqlalchemy.dialects.sqlite", "sqlalchemy.dialects.postgresql.psycopg", "psycopg_binary",
]

a = Analysis(  # noqa: F821
    [str(ROOT / "packaging/launch.py")],
    pathex=[str(SRC)],
    datas=datas,
    hiddenimports=hiddenimports,
    excludes=["tkinter", "pytest", "hypothesis", "mypy"],
)
pyz = PYZ(a.pure)  # noqa: F821
exe = EXE(  # noqa: F821
    pyz, a.scripts, [], exclude_binaries=True, name="IMS", console=False,
    icon=str(ROOT / "packaging/ims.ico"), version=None,
)
coll = COLLECT(exe, a.binaries, a.datas, name="IMS")  # noqa: F821
