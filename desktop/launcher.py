"""Lanceur autonome desktop pour ENSET Vie Étudiante (Windows .exe & dry-run local).

Rôles :
  1. Verrou d'instance unique (réouvre le navigateur si déjà démarré).
  2. Démarre une instance PostgreSQL 15 portable (127.0.0.1:5433) si non --serve-only.
  3. Initialise le schéma et le jeu d'essai complet (18 scripts SQL P1 -> P6) au premier lancement.
  4. Monte l'API FastAPI unifiée sous /api, /uploads et le build React (frontend_dist) à /.
  5. Ouvre le navigateur par défaut et expose un contrôleur (icône zone de notification / console).
  6. Arrête proprement Uvicorn et PostgreSQL à la fermeture.
"""

from __future__ import annotations

import argparse
import atexit
import json
import logging
import os
import secrets
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request
import webbrowser
from pathlib import Path

APP_NAME = "ENSET-VieEtudiante"
DEFAULT_PG_PORT = 5433
DEFAULT_HTTP_PORT = 8765
DEFAULT_DB_NAME = "parauniversitaire"
DEFAULT_DB_ADMIN = "app_admin"
DEFAULT_DB_RW_USER = "app_rw"
DEFAULT_DB_RW_PASSWORD = "change_me_rw_password"

SQL_SCRIPTS = [
    "P1_M1_conception_auth/01_schema.sql",
    "P1_M1_conception_auth/02_roles_grants.sql",
    "P2_M2_clubs_membres/10_club_membres.sql",
    "P2_M2_clubs_membres/11_jeu_essai_clubs.sql",
    "P3_M3_M10_bureaux_audit/20_bureaux.sql",
    "P3_M3_M10_bureaux_audit/21_audit.sql",
    "P3_M3_M10_bureaux_audit/22_archivage.sql",
    "P3_M3_M10_bureaux_audit/23_jeu_essai_bureaux.sql",
    "P4_M4_M7_activites_bilans/30_activites.sql",
    "P4_M4_M7_activites_bilans/31_bilan.sql",
    "P4_M4_M7_activites_bilans/32_calendrier_vues.sql",
    "P4_M4_M7_activites_bilans/33_jeu_essai_activites.sql",
    "P5_M5_M6_salles_validation/40_salles_reservations.sql",
    "P5_M5_M6_salles_validation/41_validation.sql",
    "P5_M5_M6_salles_validation/42_notifications.sql",
    "P5_M5_M6_salles_validation/43_jeu_essai_reservations.sql",
    "P6_M8_M9_stats_global/50_stats_vues.sql",
    "P6_M8_M9_stats_global/99_jeu_essai_complet.sql",
]


def is_windows() -> bool:
    return os.name == "nt"


def is_frozen() -> bool:
    return bool(getattr(sys, "frozen", False))


def get_install_dir() -> Path:
    if is_frozen():
        return Path(sys.executable).resolve().parent
    return Path(__file__).resolve().parents[1]


def get_bundle_dir() -> Path:
    if is_frozen():
        meipass = getattr(sys, "_MEIPASS", None)
        if meipass:
            return Path(meipass).resolve()
        return Path(sys.executable).resolve().parent / "_internal"
    return Path(__file__).resolve().parents[1]


def get_data_dir() -> Path:
    if is_windows():
        base = os.environ.get("LOCALAPPDATA") or str(Path.home() / "AppData" / "Local")
        return Path(base) / APP_NAME
    return Path(os.environ.get("XDG_DATA_HOME") or str(Path.home() / ".local" / "share")) / APP_NAME


def get_resource_path(name: str, fallback: str | None = None) -> Path:
    """Resolve bundled resources for both PyInstaller --onedir and source tree execution."""
    candidates = [
        get_bundle_dir() / name,
        get_install_dir() / name,
    ]
    if fallback:
        candidates.append(get_install_dir() / fallback)
    for path in candidates:
        if path.exists():
            return path
    return candidates[0]


def setup_logging(log_dir: Path) -> logging.Logger:
    log_dir.mkdir(parents=True, exist_ok=True)
    log_file = log_dir / "launcher.log"
    handlers: list[logging.Handler] = [logging.FileHandler(log_file, encoding="utf-8")]
    if sys.stdout is not None:
        handlers.append(logging.StreamHandler(sys.stdout))
    logging.basicConfig(
        level=logging.INFO,
        format="%(asctime)s [%(levelname)s] %(message)s",
        handlers=handlers,
    )
    return logging.getLogger("enset.launcher")


def subprocess_kwargs() -> dict:
    if is_windows():
        return {"creationflags": getattr(subprocess, "CREATE_NO_WINDOW", 0x08000000)}
    return {}


def is_port_free(port: int, host: str = "127.0.0.1") -> bool:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        try:
            sock.bind((host, port))
            return True
        except OSError:
            return False


def pick_free_port(preferred: int, host: str = "127.0.0.1") -> int:
    if is_port_free(preferred, host):
        return preferred
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
        sock.bind((host, 0))
        return int(sock.getsockname()[1])


def load_or_create_runtime_env(env_file: Path) -> dict[str, str]:
    values: dict[str, str] = {}
    if env_file.exists():
        for raw in env_file.read_text(encoding="utf-8").splitlines():
            line = raw.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            key, val = line.split("=", 1)
            values[key.strip()] = val.strip()

    changed = False
    if "JWT_SECRET" not in values or len(values["JWT_SECRET"]) < 32:
        values["JWT_SECRET"] = secrets.token_urlsafe(48)
        changed = True
    if "PG_ADMIN_PASSWORD" not in values:
        values["PG_ADMIN_PASSWORD"] = secrets.token_urlsafe(24)
        changed = True
    if "DB_RW_PASSWORD" not in values:
        values["DB_RW_PASSWORD"] = DEFAULT_DB_RW_PASSWORD
        changed = True

    if changed or not env_file.exists():
        env_file.parent.mkdir(parents=True, exist_ok=True)
        lines = [f"{k}={v}" for k, v in values.items()]
        env_file.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return values


def http_get_ok(url: str, timeout: float = 1.5) -> bool:
    try:
        with urllib.request.urlopen(url, timeout=timeout) as resp:
            return 200 <= resp.status < 400
    except (urllib.error.URLError, TimeoutError, OSError):
        return False


def wait_for_http(url: str, timeout_s: float = 30.0) -> bool:
    deadline = time.monotonic() + timeout_s
    while time.monotonic() < deadline:
        if http_get_ok(url, timeout=1.5):
            return True
        time.sleep(0.4)
    return False


def check_existing_instance(instance_file: Path) -> str | None:
    if not instance_file.exists():
        return None
    try:
        data = json.loads(instance_file.read_text(encoding="utf-8"))
        url = str(data.get("url", "")).rstrip("/")
        if url and http_get_ok(f"{url}/api/health", timeout=1.0):
            return url
    except (OSError, json.JSONDecodeError, ValueError):
        pass
    return None


class SingleInstanceLock:
    """OS-level Windows named mutex preventing concurrent launches during slow first-run init."""

    def __init__(self, name: str = f"Local\\{APP_NAME}-SingleInstance") -> None:
        self.name = name
        self._handle: int | None = None

    def acquire(self) -> bool:
        if not is_windows():
            return True
        import ctypes

        error_already_exists = 183
        kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
        kernel32.CreateMutexW.argtypes = [ctypes.c_void_p, ctypes.c_bool, ctypes.c_wchar_p]
        kernel32.CreateMutexW.restype = ctypes.c_void_p
        kernel32.CloseHandle.argtypes = [ctypes.c_void_p]
        kernel32.CloseHandle.restype = ctypes.c_bool

        handle = kernel32.CreateMutexW(None, False, self.name)
        last_err = ctypes.get_last_error()
        if not handle:
            return True
        if last_err == error_already_exists:
            kernel32.CloseHandle(handle)
            return False
        self._handle = int(handle)
        return True

    def release(self) -> None:
        if self._handle and is_windows():
            import ctypes

            kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
            kernel32.CloseHandle.argtypes = [ctypes.c_void_p]
            kernel32.CloseHandle.restype = ctypes.c_bool
            kernel32.CloseHandle(self._handle)
            self._handle = None


def show_error_dialog(title: str, message: str) -> None:
    if is_windows():
        try:
            import ctypes

            ctypes.windll.user32.MessageBoxW(0, message, title, 0x10)
            return
        except Exception:  # noqa: BLE001
            pass
    print(f"[{title}] {message}", file=sys.stderr)


def show_info_dialog(title: str, message: str) -> None:
    if is_windows():
        try:
            import ctypes

            ctypes.windll.user32.MessageBoxW(0, message, title, 0x40)
            return
        except Exception:  # noqa: BLE001
            pass
    print(f"[{title}] {message}")


class PortablePostgres:
    """Manages an isolated, localhost-only PostgreSQL 15 instance."""

    def __init__(
        self,
        pgsql_dir: Path,
        pgdata_dir: Path,
        log_dir: Path,
        sql_dir: Path,
        admin_password: str,
        logger: logging.Logger,
    ) -> None:
        self.pgsql_dir = pgsql_dir
        self.bin_dir = pgsql_dir / "bin"
        self.pgdata_dir = pgdata_dir
        self.log_file = log_dir / "postgres.log"
        self.sql_dir = sql_dir
        self.admin_password = admin_password
        self.logger = logger
        self.port = DEFAULT_PG_PORT
        self.started = False
        self.owns_process = False

    def _exe(self, name: str) -> str:
        suffix = ".exe" if is_windows() else ""
        candidate = self.bin_dir / f"{name}{suffix}"
        if not candidate.exists():
            raise FileNotFoundError(f"Binaire PostgreSQL introuvable : {candidate}")
        return str(candidate)

    def _pg_env(self) -> dict[str, str]:
        env = os.environ.copy()
        env["PGPASSWORD"] = self.admin_password
        env["PGCLIENTENCODING"] = "UTF8"
        env["LC_ALL"] = "C"
        env["LANG"] = "C"
        return env

    def _tail_log(self, max_lines: int = 40) -> str:
        try:
            lines = self.log_file.read_text(encoding="utf-8", errors="replace").splitlines()
            return "\n".join(lines[-max_lines:])
        except OSError:
            return ""

    def _run(
        self,
        cmd: list[str],
        *,
        check: bool = True,
        capture: bool = True,
        timeout: float = 120.0,
    ) -> subprocess.CompletedProcess[str]:
        kwargs: dict = {
            "env": self._pg_env(),
            "stdin": subprocess.DEVNULL,
            "check": check,
            "timeout": timeout,
            **subprocess_kwargs(),
        }
        if capture:
            kwargs.update(
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
            )
        else:
            # Avoid Windows pipe-inheritance deadlocks when pg_ctl spawns postgres.exe.
            kwargs.update(
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                close_fds=True,
            )
        return subprocess.run(cmd, **kwargs)

    def init_cluster_if_needed(self) -> None:
        if (self.pgdata_dir / "PG_VERSION").exists():
            return
        self.logger.info("Initialisation du cluster PostgreSQL dans %s", self.pgdata_dir)
        self.pgdata_dir.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.NamedTemporaryFile("w", delete=False, encoding="utf-8") as tmp:
            tmp.write(self.admin_password)
            pw_file = Path(tmp.name)
        try:
            res = self._run(
                [
                    self._exe("initdb"),
                    "-D",
                    str(self.pgdata_dir),
                    "-U",
                    DEFAULT_DB_ADMIN,
                    f"--pwfile={pw_file}",
                    "-A",
                    "scram-sha-256",
                    "--encoding=UTF8",
                    "--locale=C",
                ],
                check=False,
            )
            if res.returncode != 0:
                raise RuntimeError(f"Échec initdb : {res.stderr or res.stdout}")
        finally:
            pw_file.unlink(missing_ok=True)

    def start(self) -> int:
        self.init_cluster_if_needed()
        self.port = pick_free_port(DEFAULT_PG_PORT)
        self.log_file.parent.mkdir(parents=True, exist_ok=True)

        # Clean up stale postmaster.pid left by a forced OS shutdown
        pid_file = self.pgdata_dir / "postmaster.pid"
        if pid_file.exists():
            status_res = self._run(
                [self._exe("pg_ctl"), "-D", str(self.pgdata_dir), "status"],
                check=False,
            )
            if status_res.returncode == 0:
                # Already running: read actual port from postmaster.pid (line 4)
                try:
                    lines = pid_file.read_text(encoding="utf-8").splitlines()
                    if len(lines) >= 4:
                        self.port = int(lines[3].strip())
                        self.started = True
                        self.owns_process = False
                        self.logger.info("PostgreSQL déjà actif sur le port %d (géré par un autre processus).", self.port)
                        return self.port
                except (OSError, ValueError):
                    pass
            else:
                pid_file.unlink(missing_ok=True)

        pg_opts = (
            f"-h 127.0.0.1 -p {self.port} "
            "-c shared_buffers=64MB -c max_connections=50"
        )
        self.logger.info("Démarrage de PostgreSQL portable sur 127.0.0.1:%d", self.port)
        res = self._run(
            [
                self._exe("pg_ctl"),
                "-D",
                str(self.pgdata_dir),
                "-l",
                str(self.log_file),
                "-o",
                pg_opts,
                "-w",
                "-t",
                "60",
                "start",
            ],
            check=False,
            capture=False,
            timeout=90.0,
        )
        if res.returncode != 0:
            detail = self._tail_log()
            raise RuntimeError(f"Échec démarrage PostgreSQL (code {res.returncode}).\n{detail}")
        self.started = True
        self.owns_process = True
        return self.port

    def ensure_database(self) -> None:
        exists_res = self._run(
            [
                self._exe("psql"),
                "-w",
                "-h",
                "127.0.0.1",
                "-p",
                str(self.port),
                "-U",
                DEFAULT_DB_ADMIN,
                "-d",
                "postgres",
                "-tAc",
                f"SELECT 1 FROM pg_database WHERE datname = '{DEFAULT_DB_NAME}'",
            ],
            check=False,
            timeout=30.0,
        )
        if exists_res.returncode != 0:
            raise RuntimeError(f"Impossible d'interroger PostgreSQL : {exists_res.stderr}")
        if exists_res.stdout.strip() != "1":
            self.logger.info("Création de la base %s", DEFAULT_DB_NAME)
            res = self._run(
                [
                    self._exe("psql"),
                    "-w",
                    "-v",
                    "ON_ERROR_STOP=1",
                    "-h",
                    "127.0.0.1",
                    "-p",
                    str(self.port),
                    "-U",
                    DEFAULT_DB_ADMIN,
                    "-d",
                    "postgres",
                    "-c",
                    f'CREATE DATABASE "{DEFAULT_DB_NAME}" ENCODING \'UTF8\' TEMPLATE template0;',
                ],
                check=False,
                timeout=30.0,
            )
            if res.returncode != 0:
                raise RuntimeError(f"Échec CREATE DATABASE : {res.stderr or res.stdout}")

    def _run_sql_file(self, sql_file: Path) -> None:
        res = self._run(
            [
                self._exe("psql"),
                "-w",
                "-v",
                "ON_ERROR_STOP=1",
                "-h",
                "127.0.0.1",
                "-p",
                str(self.port),
                "-U",
                DEFAULT_DB_ADMIN,
                "-d",
                DEFAULT_DB_NAME,
                "-f",
                str(sql_file),
            ],
            check=False,
            timeout=120.0,
        )
        if res.returncode != 0:
            raise RuntimeError(f"Échec script SQL {sql_file.name} : {res.stderr or res.stdout}")

    def initialize_schema_and_seed(self, *, force_reset: bool = False) -> None:
        self.ensure_database()
        if not force_reset:
            tbl = self._run(
                [
                    self._exe("psql"),
                    "-w",
                    "-h",
                    "127.0.0.1",
                    "-p",
                    str(self.port),
                    "-U",
                    DEFAULT_DB_ADMIN,
                    "-d",
                    DEFAULT_DB_NAME,
                    "-tAc",
                    "SELECT to_regclass('public.utilisateur')",
                ],
                check=False,
                timeout=30.0,
            )
            if tbl.returncode == 0 and tbl.stdout.strip() == "utilisateur":
                self.logger.info("Base déjà initialisée — démarrage rapide.")
                return

        if force_reset:
            self.logger.info("Réinitialisation complète de la base de démonstration...")
            self._run_sql_file(self.sql_dir / "P1_M1_conception_auth" / "reset_db.sql")

        self.logger.info("Exécution des %d scripts SQL (P1 -> P6)...", len(SQL_SCRIPTS))
        for rel in SQL_SCRIPTS:
            script_path = self.sql_dir / rel
            if not script_path.exists():
                raise FileNotFoundError(f"Script SQL manquant : {script_path}")
            self.logger.info("  - %s", rel)
            self._run_sql_file(script_path)
        self.logger.info("Schéma et jeu d'essai complet chargés.")

    def stop(self) -> None:
        if not self.started or not self.owns_process:
            return
        self.logger.info("Arrêt propre de PostgreSQL...")
        try:
            self._run(
                [
                    self._exe("pg_ctl"),
                    "-D",
                    str(self.pgdata_dir),
                    "-m",
                    "fast",
                    "-w",
                    "-t",
                    "30",
                    "stop",
                ],
                check=False,
                capture=False,
                timeout=45.0,
            )
        except subprocess.TimeoutExpired:
            self.logger.warning("Timeout lors de l'arrêt de PostgreSQL (pg_ctl stop).")
        self.started = False


def focus_existing_instance(url: str) -> bool:
    req = urllib.request.Request(f"{url}/__desktop/focus", data=b"", method="POST")
    try:
        with urllib.request.urlopen(req, timeout=1.5) as resp:
            if 200 <= resp.status < 400:
                payload = json.loads(resp.read().decode("utf-8"))
                return bool(payload.get("focused"))
    except (urllib.error.URLError, TimeoutError, OSError, json.JSONDecodeError, ValueError):
        pass
    return False


def build_unified_asgi_app(frontend_dist: Path, upload_dir: Path, window_holder: dict | None = None):
    """Wrap the existing FastAPI backend under /api while serving React SPA at /."""
    from fastapi import FastAPI
    from fastapi.responses import FileResponse, JSONResponse
    from fastapi.staticfiles import StaticFiles
    from main import app as backend_app

    upload_dir.mkdir(parents=True, exist_ok=True)
    wrapper = FastAPI(title="ENSET Vie Étudiante — Desktop", docs_url=None, redoc_url=None)
    wrapper.mount("/api", backend_app)
    wrapper.mount("/uploads", StaticFiles(directory=str(upload_dir)), name="uploads")

    assets_dir = frontend_dist / "assets"
    if assets_dir.exists():
        wrapper.mount("/assets", StaticFiles(directory=str(assets_dir)), name="assets")

    @wrapper.post("/__desktop/focus", include_in_schema=False)
    def focus_window():
        win = (window_holder or {}).get("window")
        if win is None:
            return {"focused": False}
        try:
            win.restore()
            win.show()
            return {"focused": True}
        except Exception:  # noqa: BLE001
            return {"focused": False}

    dist_root = frontend_dist.resolve()
    index_file = dist_root / "index.html"

    @wrapper.get("/{full_path:path}", include_in_schema=False)
    def serve_spa(full_path: str):
        if full_path:
            candidate = (dist_root / full_path).resolve()
            if candidate.is_file() and candidate.is_relative_to(dist_root):
                return FileResponse(candidate)
        if index_file.exists():
            return FileResponse(index_file)
        return JSONResponse({"error": "Frontend build introuvable"}, status_code=500)

    return wrapper


def run_native_window(
    app_url: str,
    storage_dir: Path,
    icon_path: Path | None,
    window_holder: dict,
    logger: logging.Logger,
) -> bool:
    """Open the React app inside a native OS window (Edge WebView2 on Windows).

    Returns True when the native window ran and closed cleanly, or False when
    pywebview/WebView2 is unavailable so the caller can fall back to the browser.
    """
    try:
        import webview
    except Exception as exc:  # noqa: BLE001
        logger.warning("pywebview indisponible (%s) — bascule vers le navigateur.", exc)
        return False

    try:
        storage_dir.mkdir(parents=True, exist_ok=True)
        webview.settings["ALLOW_DOWNLOADS"] = True
        webview.settings["OPEN_EXTERNAL_LINKS_IN_BROWSER"] = True

        window = webview.create_window(
            title="ENSET Vie Étudiante — Gestion des Activités Parauniversitaires",
            url=app_url,
            width=1366,
            height=860,
            min_size=(1024, 680),
            resizable=True,
            text_select=True,
            background_color="#f5f7fa",
        )
        window_holder["window"] = window

        start_kwargs: dict = {
            "private_mode": False,
            "storage_path": str(storage_dir),
            "debug": False,
        }
        if is_windows():
            start_kwargs["gui"] = "edgechromium"
        if icon_path is not None and icon_path.exists():
            start_kwargs["icon"] = str(icon_path)

        logger.info("Ouverture de la fenêtre native ENSET Vie Étudiante (%s).", app_url)
        webview.start(**start_kwargs)
        window_holder["window"] = None
        return True
    except Exception as exc:  # noqa: BLE001
        window_holder["window"] = None
        logger.exception("Impossible d'ouvrir la fenêtre native (%s) — bascule vers le navigateur.", exc)
        return False


def run_smoke_test(base_url: str, logger: logging.Logger) -> None:
    """Verify /, /api/health, admin login, and PDF generation against the live server."""
    logger.info("Exécution du smoke test sur %s", base_url)

    # 1. React SPA HTML
    with urllib.request.urlopen(f"{base_url}/", timeout=5) as resp:
        html = resp.read().decode("utf-8", errors="replace")
        assert resp.status == 200 and "<div id=\"root\">" in html, "SPA index.html invalide"
    logger.info("  [OK] GET / -> HTML React")

    # 2. API health + DB connectivity
    with urllib.request.urlopen(f"{base_url}/api/health", timeout=5) as resp:
        health = json.loads(resp.read().decode("utf-8"))
        assert resp.status == 200 and health.get("database") == "connected", f"Health KO : {health}"
    logger.info("  [OK] GET /api/health -> database=connected")

    # 3. Admin login
    login_req = urllib.request.Request(
        f"{base_url}/api/auth/login",
        data=json.dumps({"login": "admin", "password": "Admin@2026!"}).encode("utf-8"),
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    with urllib.request.urlopen(login_req, timeout=10) as resp:
        tokens = json.loads(resp.read().decode("utf-8"))
        access_token = tokens.get("access_token")
        assert resp.status == 200 and access_token, "Login admin KO"
    logger.info("  [OK] POST /api/auth/login (admin)")

    # 4. Dashboard KPI (verifies pre-populated demo data)
    kpi_req = urllib.request.Request(
        f"{base_url}/api/dashboard/kpi",
        headers={"Authorization": f"Bearer {access_token}"},
    )
    with urllib.request.urlopen(kpi_req, timeout=10) as resp:
        kpi = json.loads(resp.read().decode("utf-8"))
        assert resp.status == 200 and int(kpi.get("nb_activites_total", 0)) > 0, f"KPI vide : {kpi}"
    logger.info("  [OK] GET /api/dashboard/kpi (nb_activites_total=%s)", kpi.get("nb_activites_total"))

    # 5. PDF generation (verifies ReportLab + bundled ENSET logo asset)
    acts_req = urllib.request.Request(
        f"{base_url}/api/activities?limit=1",
        headers={"Authorization": f"Bearer {access_token}"},
    )
    with urllib.request.urlopen(acts_req, timeout=10) as resp:
        acts = json.loads(resp.read().decode("utf-8"))
        first_id = acts["items"][0]["id_activite"]
    pdf_req = urllib.request.Request(
        f"{base_url}/api/documents/poster/{first_id}",
        headers={"Authorization": f"Bearer {access_token}"},
    )
    with urllib.request.urlopen(pdf_req, timeout=15) as resp:
        pdf_bytes = resp.read()
        assert resp.status == 200 and pdf_bytes.startswith(b"%PDF"), "PDF affiche invalide"
    logger.info("  [OK] GET /api/documents/poster/%s -> %d octets PDF", first_id, len(pdf_bytes))


def run_tray_or_console(
    app_url: str,
    log_dir: Path,
    pg: PortablePostgres | None,
    stop_event: threading.Event,
    logger: logging.Logger,
) -> None:
    def open_browser(_icon=None, _item=None) -> None:
        webbrowser.open(app_url)

    def open_logs(_icon=None, _item=None) -> None:
        if is_windows():
            os.startfile(str(log_dir))  # type: ignore[attr-defined]
        else:
            logger.info("Dossier logs : %s", log_dir)

    def reset_demo_db(_icon=None, _item=None) -> None:
        if pg is None:
            show_info_dialog(APP_NAME, "Réinitialisation indisponible en mode --serve-only.")
            return
        try:
            pg.initialize_schema_and_seed(force_reset=True)
            show_info_dialog(
                APP_NAME,
                "La base de données de démonstration a été réinitialisée avec succès.\nActualisez la page dans le navigateur.",
            )
        except Exception as exc:  # noqa: BLE001
            logger.exception("Erreur lors de la réinitialisation")
            show_error_dialog(APP_NAME, f"Échec de la réinitialisation :\n{exc}")

    def quit_app(icon=None, _item=None) -> None:
        stop_event.set()
        if icon is not None:
            icon.stop()

    try:
        import pystray
        from PIL import Image, ImageDraw

        logo_path = get_resource_path("frontend_dist/enset-logo.png", "frontend/public/enset-logo.png")
        if logo_path.exists():
            icon_img = Image.open(logo_path).convert("RGBA")
            icon_img.thumbnail((64, 64))
        else:
            icon_img = Image.new("RGBA", (64, 64), (0, 75, 135, 255))
            draw = ImageDraw.Draw(icon_img)
            draw.ellipse((14, 14, 50, 50), fill=(255, 255, 255, 255))

        menu = pystray.Menu(
            pystray.MenuItem("Ouvrir ENSET Vie Étudiante", open_browser, default=True),
            pystray.MenuItem("Réinitialiser la base de démo", reset_demo_db),
            pystray.MenuItem("Ouvrir le dossier des logs", open_logs),
            pystray.Menu.SEPARATOR,
            pystray.MenuItem("Quitter", quit_app),
        )
        icon = pystray.Icon("enset_vie_etudiante", icon_img, "ENSET Vie Étudiante", menu)
        logger.info("Contrôleur actif dans la zone de notification (%s).", app_url)
        icon.run()
    except Exception as exc:  # noqa: BLE001
        logger.info("Zone de notification indisponible (%s) — mode console actif.", exc)
        if sys.stdout is not None:
            print(f"\nENSET Vie Étudiante est actif sur : {app_url}")
            print("Appuyez sur Ctrl+C pour arrêter proprement l'application.\n")
        try:
            while not stop_event.is_set():
                time.sleep(0.5)
        except KeyboardInterrupt:
            stop_event.set()


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Lanceur autonome ENSET Vie Étudiante")
    parser.add_argument("--smoke-test", action="store_true", help="Vérifie l'application puis quitte")
    parser.add_argument("--reset-db", action="store_true", help="Réinitialise la base de démonstration")
    parser.add_argument("--serve-only", action="store_true", help="Utilise un PostgreSQL déjà démarré")
    parser.add_argument("--browser", action="store_true", help="Ouvre dans le navigateur par défaut au lieu de la fenêtre native")
    parser.add_argument("--no-browser", action="store_true", help="N'ouvre pas automatiquement le navigateur (mode --browser)")
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    data_dir = get_data_dir()
    log_dir = data_dir / "logs"
    upload_dir = data_dir / "uploads"
    pgdata_dir = data_dir / "pgdata"
    webview_dir = data_dir / "webview"
    env_file = data_dir / "runtime.env"
    instance_file = data_dir / "instance.json"

    logger = setup_logging(log_dir)

    # Allow backend modules to be imported when running from source
    if not is_frozen():
        backend_dir = get_install_dir() / "backend"
        if str(backend_dir) not in sys.path:
            sys.path.insert(0, str(backend_dir))

    frontend_dist = get_resource_path("frontend_dist", "frontend/dist")
    sql_dir = get_resource_path("sql", "sql")
    pgsql_dir = get_resource_path("pgsql", "pgsql")
    icon_path = get_resource_path("app.ico", "desktop/app.ico")

    instance_lock: SingleInstanceLock | None = None
    if not args.smoke_test and not args.serve_only:
        instance_lock = SingleInstanceLock()
        if not instance_lock.acquire():
            if args.reset_db:
                show_info_dialog(
                    APP_NAME,
                    "ENSET Vie Étudiante est déjà ouvert.\nVeuillez fermer l'application avant de réinitialiser la base de démonstration.",
                )
                return 0
            logger.info("Une autre instance est déjà en cours de démarrage ou active — attente de mise au premier plan...")
            deadline = time.monotonic() + 30.0
            while time.monotonic() < deadline:
                existing_url = check_existing_instance(instance_file)
                if existing_url:
                    if focus_existing_instance(existing_url):
                        logger.info("Instance déjà active sur %s — fenêtre ramenée au premier plan.", existing_url)
                    elif not args.no_browser:
                        logger.info("Instance déjà active sur %s — ouverture du navigateur.", existing_url)
                        webbrowser.open(existing_url)
                    return 0
                time.sleep(0.5)
            logger.warning("Impossible de contacter l'instance existante après 30 s.")
            return 0

    if not args.smoke_test and not args.reset_db and not args.serve_only:
        existing_url = check_existing_instance(instance_file)
        if existing_url:
            if focus_existing_instance(existing_url):
                logger.info("Instance déjà active sur %s — fenêtre ramenée au premier plan.", existing_url)
            else:
                logger.info("Instance déjà active sur %s — ouverture du navigateur.", existing_url)
                if not args.no_browser:
                    webbrowser.open(existing_url)
            if instance_lock is not None:
                instance_lock.release()
            return 0

    runtime_env = load_or_create_runtime_env(env_file)
    pg: PortablePostgres | None = None

    try:
        if args.serve_only:
            pg_host = os.environ.get("POSTGRES_HOST", "127.0.0.1")
            pg_port = int(os.environ.get("POSTGRES_PORT", "5432"))
            db_name = os.environ.get("POSTGRES_DB", DEFAULT_DB_NAME)
            db_rw_user = os.environ.get("DB_RW_USER", DEFAULT_DB_RW_USER)
            db_rw_pass = os.environ.get("DB_RW_PASSWORD", DEFAULT_DB_RW_PASSWORD)
            jwt_secret = os.environ.get("JWT_SECRET", runtime_env["JWT_SECRET"])
        else:
            pg = PortablePostgres(
                pgsql_dir=pgsql_dir,
                pgdata_dir=pgdata_dir,
                log_dir=log_dir,
                sql_dir=sql_dir,
                admin_password=runtime_env["PG_ADMIN_PASSWORD"],
                logger=logger,
            )
            pg_port = pg.start()
            atexit.register(pg.stop)
            pg.initialize_schema_and_seed(force_reset=args.reset_db)

            if args.reset_db and not args.smoke_test:
                show_info_dialog(
                    APP_NAME,
                    "La base de données de démonstration a été réinitialisée avec succès.",
                )

            pg_host = "127.0.0.1"
            db_name = DEFAULT_DB_NAME
            db_rw_user = DEFAULT_DB_RW_USER
            db_rw_pass = runtime_env["DB_RW_PASSWORD"]
            jwt_secret = runtime_env["JWT_SECRET"]

        http_port = pick_free_port(DEFAULT_HTTP_PORT)
        app_url = f"http://127.0.0.1:{http_port}"

        # Populate environment before importing backend.main
        os.environ["POSTGRES_HOST"] = pg_host
        os.environ["POSTGRES_PORT"] = str(pg_port)
        os.environ["POSTGRES_DB"] = db_name
        os.environ["DB_RW_USER"] = db_rw_user
        os.environ["DB_RW_PASSWORD"] = db_rw_pass
        os.environ["JWT_SECRET"] = jwt_secret
        os.environ["UPLOAD_DIR"] = str(upload_dir)
        os.environ["CORS_ORIGINS"] = f"{app_url},http://localhost:{http_port}"

        # Ensure bundled uploads directory exists
        for sub in ("etudiants", "documents/affiche", "documents/autorisation", "documents/attestation", "documents/fiche_activite", "documents/trombinoscope"):
            (upload_dir / sub).mkdir(parents=True, exist_ok=True)

        import uvicorn

        window_holder: dict = {"window": None}
        asgi_app = build_unified_asgi_app(frontend_dist, upload_dir, window_holder=window_holder)
        config = uvicorn.Config(
            asgi_app,
            host="127.0.0.1",
            port=http_port,
            log_level="warning",
            access_log=False,
            log_config=None,
        )
        server = uvicorn.Server(config)

        server_thread = threading.Thread(target=server.run, daemon=True)
        server_thread.start()

        if not wait_for_http(f"{app_url}/api/health", timeout_s=30.0):
            raise RuntimeError(f"L'API interne ne répond pas sur {app_url}/api/health.")

        instance_file.parent.mkdir(parents=True, exist_ok=True)
        instance_file.write_text(json.dumps({"url": app_url, "pid": os.getpid()}), encoding="utf-8")

        if args.smoke_test:
            run_smoke_test(app_url, logger)
            if is_windows():
                import webview  # noqa: F401
                logger.info("  [OK] Module pywebview disponible pour la fenêtre native")
            server.should_exit = True
            server_thread.join(timeout=5.0)
            return 0

        if not args.browser and not args.no_browser:
            if run_native_window(
                app_url=app_url,
                storage_dir=webview_dir,
                icon_path=icon_path if icon_path.exists() else None,
                window_holder=window_holder,
                logger=logger,
            ):
                server.should_exit = True
                server_thread.join(timeout=5.0)
                return 0

        if not args.no_browser:
            webbrowser.open(app_url)

        stop_event = threading.Event()

        def _handle_signal(_sig, _frame) -> None:
            stop_event.set()

        signal.signal(signal.SIGINT, _handle_signal)
        signal.signal(signal.SIGTERM, _handle_signal)

        run_tray_or_console(app_url, log_dir, pg, stop_event, logger)

        server.should_exit = True
        server_thread.join(timeout=5.0)
        return 0
    except Exception as exc:  # noqa: BLE001
        logger.exception("Erreur fatale au démarrage")
        if not args.smoke_test:
            show_error_dialog(
                f"{APP_NAME} — Erreur de démarrage",
                f"{exc}\n\nConsultez les journaux dans :\n{log_dir}",
            )
        return 1
    finally:
        if not args.serve_only:
            instance_file.unlink(missing_ok=True)
        try:
            from core.database import close_pool

            close_pool()
        except Exception:  # noqa: BLE001
            pass
        if pg is not None:
            pg.stop()
        if instance_lock is not None:
            instance_lock.release()


if __name__ == "__main__":
    raise SystemExit(main())
