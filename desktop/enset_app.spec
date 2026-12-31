# -*- mode: python ; coding: utf-8 -*-
"""PyInstaller --onedir spec for ENSET Vie Étudiante (Windows desktop deliverable)."""

import sys
from pathlib import Path
from PyInstaller.utils.hooks import collect_data_files, collect_submodules

ROOT_DIR = Path(SPECPATH).resolve().parent
BACKEND_DIR = ROOT_DIR / "backend"
if str(BACKEND_DIR) not in sys.path:
    sys.path.insert(0, str(BACKEND_DIR))
FRONTEND_DIST = ROOT_DIR / "frontend" / "dist"
SQL_DIR = ROOT_DIR / "sql"
P6_ASSETS = BACKEND_DIR / "modules" / "P6_M8_M9_docs_dashboard" / "assets"
ICON_FILE = ROOT_DIR / "desktop" / "app.ico"

datas = [
    (str(FRONTEND_DIST), "frontend_dist"),
    (str(SQL_DIR), "sql"),
    (str(P6_ASSETS), "modules/P6_M8_M9_docs_dashboard/assets"),
]
if ICON_FILE.exists():
    datas.append((str(ICON_FILE), "."))

for _pkg in ("webview", "pythonnet", "clr_loader"):
    try:
        datas += collect_data_files(_pkg)
    except Exception:
        pass

hiddenimports = [
    "main",
    "psycopg",
    "psycopg_binary",
    "psycopg_pool",
    "uvicorn.logging",
    "uvicorn.loops",
    "uvicorn.loops.auto",
    "uvicorn.protocols",
    "uvicorn.protocols.http",
    "uvicorn.protocols.http.auto",
    "uvicorn.protocols.http.h11_impl",
    "uvicorn.protocols.websockets",
    "uvicorn.protocols.websockets.auto",
    "uvicorn.lifespan",
    "uvicorn.lifespan.on",
    "pwdlib",
    "pwdlib.hashers.bcrypt",
    "bcrypt",
    "email_validator",
    "pydantic_settings",
    "pystray",
    "pystray._win32",
    "webview",
    "webview.platforms.edgechromium",
    "webview.platforms.winforms",
    "clr",
    "pythonnet",
    "clr_loader",
    "bottle",
    "proxy_tools",
    "PIL",
    "PIL.Image",
    "PIL.ImageDraw",
    "multipart",
    "python_multipart",
    "reportlab",
    "reportlab.graphics.barcode",
]
hiddenimports += collect_submodules("modules")
hiddenimports += collect_submodules("core")
try:
    hiddenimports += collect_submodules("webview")
except Exception:
    pass

a = Analysis(
    [str(ROOT_DIR / "desktop" / "launcher.py")],
    pathex=[str(BACKEND_DIR)],
    binaries=[],
    datas=datas,
    hiddenimports=hiddenimports,
    hookspath=[],
    hooksconfig={},
    runtime_hooks=[],
    excludes=["pytest", "unittest", "IPython", "matplotlib", "scipy", "numpy"],
    noarchive=False,
)

pyz = PYZ(a.pure)

exe = EXE(
    pyz,
    a.scripts,
    [],
    exclude_binaries=True,
    name="ENSET-VieEtudiante",
    debug=False,
    bootloader_ignore_signals=False,
    strip=False,
    upx=False,
    console=False,
    icon=str(ICON_FILE) if ICON_FILE.exists() else None,
)

coll = COLLECT(
    exe,
    a.binaries,
    a.datas,
    strip=False,
    upx=False,
    name="ENSET-VieEtudiante",
)
