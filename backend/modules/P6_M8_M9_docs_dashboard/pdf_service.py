"""Service de génération PDF (ReportLab + Pillow) pour le module M8 (P6)."""

from datetime import datetime, timezone
import hashlib
import io
from pathlib import Path
from typing import Any
from uuid import uuid4

from PIL import Image as PILImage
from psycopg import Connection
from reportlab.lib import colors
from reportlab.lib.pagesizes import A4
from reportlab.lib.units import mm
from reportlab.lib.utils import ImageReader
from reportlab.pdfgen import canvas

from core.config import get_settings


def _resolve_local_image(photo_path: str | None) -> Path | None:
    if not photo_path:
        return None
    settings = get_settings()
    p = Path(photo_path)
    candidates = [
        p,
        settings.upload_path.parent / photo_path,
        settings.upload_path / p.name,
    ]
    for cand in candidates:
        if cand.is_file():
            return cand
    return None


def _resized_image_reader(photo_path: str | None, max_size: tuple[int, int] = (240, 240)) -> ImageReader | None:
    path = _resolve_local_image(photo_path)
    if path is None:
        return None
    try:
        with PILImage.open(path) as img:
            img = img.convert("RGB")
            img.thumbnail(max_size)
            buf = io.BytesIO()
            img.save(buf, format="JPEG", quality=85)
            buf.seek(0)
            return ImageReader(buf)
    except Exception:
        return None


def _draw_header(c: canvas.Canvas, title: str, subtitle: str) -> None:
    width, height = A4
    c.setFillColor(colors.HexColor("#0f172a"))
    c.rect(0, height - 28 * mm, width, 28 * mm, fill=1, stroke=0)
    c.setFillColor(colors.white)
    c.setFont("Helvetica-Bold", 14)
    c.drawString(15 * mm, height - 12 * mm, title[:75])
    c.setFont("Helvetica", 9)
    c.drawString(15 * mm, height - 20 * mm, subtitle[:100])
    c.setFillColor(colors.black)


def _draw_footer(c: canvas.Canvas, page_num: int, total_pages: int, doc_label: str) -> None:
    width, _ = A4
    c.setStrokeColor(colors.HexColor("#cbd5e1"))
    c.line(15 * mm, 14 * mm, width - 15 * mm, 14 * mm)
    c.setFont("Helvetica", 8)
    c.setFillColor(colors.HexColor("#475569"))
    c.drawString(15 * mm, 9 * mm, f"ENSET Mohammadia — {doc_label}")
    c.drawRightString(width - 15 * mm, 9 * mm, f"Page {page_num}/{total_pages}")
    c.setFillColor(colors.black)


def build_trombinoscope_pdf(
    title: str,
    subtitle: str,
    members: list[dict[str, Any]],
) -> bytes:
    """Génère un trombinoscope PDF strictement paginé à 12 photos par page (grille 3x4)."""
    buf = io.BytesIO()
    c = canvas.Canvas(buf, pagesize=A4)
    width, height = A4

    per_page = 12
    cols = 3
    rows = 4
    total_pages = max(1, (len(members) + per_page - 1) // per_page)

    margin_x = 15 * mm
    top_y = height - 36 * mm
    bottom_y = 20 * mm
    usable_w = width - 2 * margin_x
    usable_h = top_y - bottom_y
    cell_w = usable_w / cols
    cell_h = usable_h / rows

    for page_idx in range(total_pages):
        _draw_header(c, title, subtitle)
        slice_members = members[page_idx * per_page : (page_idx + 1) * per_page]

        for idx, m in enumerate(slice_members):
            col = idx % cols
            row = idx // cols
            x = margin_x + col * cell_w + 2 * mm
            y = top_y - (row + 1) * cell_h + 2 * mm
            box_w = cell_w - 4 * mm
            box_h = cell_h - 4 * mm

            c.setStrokeColor(colors.HexColor("#cbd5e1"))
            c.setFillColor(colors.HexColor("#f8fafc"))
            c.roundRect(x, y, box_w, box_h, 3 * mm, fill=1, stroke=1)

            photo_size = min(box_w - 10 * mm, box_h - 22 * mm)
            photo_x = x + (box_w - photo_size) / 2
            photo_y = y + box_h - photo_size - 4 * mm

            reader = _resized_image_reader(m.get("photo_path"))
            if reader is not None:
                c.drawImage(reader, photo_x, photo_y, width=photo_size, height=photo_size, preserveAspectRatio=True)
            else:
                c.setFillColor(colors.HexColor("#e2e8f0"))
                c.rect(photo_x, photo_y, photo_size, photo_size, fill=1, stroke=1)
                initials = (
                    (m.get("prenom") or "?")[:1].upper()
                    + (m.get("nom") or "?")[:1].upper()
                )
                c.setFillColor(colors.HexColor("#334155"))
                c.setFont("Helvetica-Bold", 14)
                c.drawCentredString(photo_x + photo_size / 2, photo_y + photo_size / 2 - 5, initials)

            c.setFillColor(colors.HexColor("#0f172a"))
            c.setFont("Helvetica-Bold", 8.5)
            full_name = f"{m.get('prenom', '')} {m.get('nom', '')}".strip()
            c.drawCentredString(x + box_w / 2, y + 12 * mm, full_name[:28])

            c.setFont("Helvetica", 7.5)
            c.setFillColor(colors.HexColor("#1d4ed8"))
            c.drawCentredString(x + box_w / 2, y + 7.5 * mm, str(m.get("fonction") or "Membre")[:28])

            c.setFillColor(colors.HexColor("#475569"))
            filiere = f"{m.get('filiere', '')} ({m.get('annee_etude', '')}A)".strip()
            c.drawCentredString(x + box_w / 2, y + 3.5 * mm, filiere[:30])

        _draw_footer(c, page_idx + 1, total_pages, title)
        c.showPage()

    c.save()
    return buf.getvalue()


def build_poster_pdf(data: dict[str, Any]) -> bytes:
    """Génère une affiche PDF pour une activité."""
    buf = io.BytesIO()
    c = canvas.Canvas(buf, pagesize=A4)
    width, height = A4

    _draw_header(
        c,
        f"{data.get('club_nom', 'Club')} ({data.get('club_sigle') or ''})",
        f"Activité parauniversitaire — {data.get('type_activite', '')}",
    )

    y = height - 48 * mm
    c.setFillColor(colors.HexColor("#0f172a"))
    c.setFont("Helvetica-Bold", 20)
    c.drawString(15 * mm, y, str(data.get("titre") or "Événement")[:55])
    y -= 12 * mm

    c.setFillColor(colors.HexColor("#f1f5f9"))
    c.roundRect(15 * mm, y - 34 * mm, width - 30 * mm, 38 * mm, 4 * mm, fill=1, stroke=0)
    c.setFillColor(colors.HexColor("#0f172a"))
    c.setFont("Helvetica-Bold", 11)
    debut = data.get("date_debut")
    fin = data.get("date_fin")
    c.drawString(20 * mm, y - 4 * mm, f"Date : {debut:%Y-%m-%d %H:%M}  ->  {fin:%Y-%m-%d %H:%M}" if debut and fin else "Date : À confirmer")
    lieu = (
        f"{data.get('salle_nom')} ({data.get('batiment_nom')})"
        if data.get("salle_nom")
        else "Lieu à confirmer"
    )
    c.drawString(20 * mm, y - 13 * mm, f"Lieu : {lieu}")
    c.drawString(20 * mm, y - 22 * mm, f"Public prévu : {data.get('nb_participants_prevus', '-')} participants")
    if data.get("intervenants"):
        c.drawString(20 * mm, y - 31 * mm, f"Intervenants : {str(data['intervenants'])[:70]}")

    y -= 48 * mm
    c.setFont("Helvetica-Bold", 12)
    c.drawString(15 * mm, y, "Présentation")
    y -= 7 * mm
    c.setFont("Helvetica", 10)
    desc = str(data.get("description") or "Aucune description fournie.")
    for line_idx in range(0, min(len(desc), 700), 85):
        c.drawString(15 * mm, y, desc[line_idx : line_idx + 85])
        y -= 6 * mm

    if data.get("objectifs"):
        y -= 6 * mm
        c.setFont("Helvetica-Bold", 12)
        c.drawString(15 * mm, y, "Objectifs")
        y -= 7 * mm
        c.setFont("Helvetica", 10)
        obj = str(data["objectifs"])
        for line_idx in range(0, min(len(obj), 400), 85):
            c.drawString(15 * mm, y, obj[line_idx : line_idx + 85])
            y -= 6 * mm

    _draw_footer(c, 1, 1, f"Affiche — {data.get('club_nom', '')}")
    c.showPage()
    c.save()
    return buf.getvalue()


def build_authorization_pdf(data: dict[str, Any], validation_row: dict[str, Any] | None) -> bytes:
    """Génère une autorisation officielle d'organisation d'activité."""
    buf = io.BytesIO()
    c = canvas.Canvas(buf, pagesize=A4)
    width, height = A4

    _draw_header(c, "AUTORISATION D'ACTIVITÉ PARAUNIVERSITAIRE", "ENSET Mohammadia — Responsable de la Vie Étudiante (RVE)")

    y = height - 46 * mm
    c.setFont("Helvetica-Bold", 12)
    c.drawString(15 * mm, y, f"Activité #{data['id_activite']} : {data['titre'][:60]}")
    y -= 10 * mm

    c.setFont("Helvetica", 10.5)
    lines = [
        f"Club organisateur : {data['club_nom']} ({data.get('club_sigle') or '-'})",
        f"Type d'activité : {data['type_activite']}",
        f"Statut actuel : {data['etat']}",
        f"Créneau : {data['date_debut']:%Y-%m-%d %H:%M} au {data['date_fin']:%Y-%m-%d %H:%M}",
        f"Salle réservée : {data.get('salle_nom') or 'Non attribuée'} ({data.get('batiment_nom') or '-'})",
        f"Participants prévus : {data['nb_participants_prevus']}",
        f"Budget prévisionnel : {data['budget_prevu']} MAD",
    ]
    if validation_row:
        lines.append(
            f"Décision RVE : {validation_row['decision']} par {validation_row['validateur_login']} "
            f"le {validation_row['date_decision']:%Y-%m-%d %H:%M}"
        )
        if validation_row.get("commentaire"):
            lines.append(f"Commentaire : {validation_row['commentaire'][:80]}")

    for line in lines:
        c.drawString(15 * mm, y, line)
        y -= 8 * mm

    y -= 15 * mm
    c.setFont("Helvetica-Bold", 10)
    c.drawString(20 * mm, y, "Signature Président du Club")
    c.drawString(width - 75 * mm, y, "Visa Responsable Vie Étudiante")
    c.rect(20 * mm, y - 28 * mm, 60 * mm, 24 * mm, fill=0, stroke=1)
    c.rect(width - 80 * mm, y - 28 * mm, 60 * mm, 24 * mm, fill=0, stroke=1)

    _draw_footer(c, 1, 1, "Autorisation officielle")
    c.showPage()
    c.save()
    return buf.getvalue()


def build_attendance_pdf(activity: dict[str, Any], rows: list[dict[str, Any]]) -> bytes:
    """Génère la feuille de présence d'une activité (multi-pages si besoin)."""
    buf = io.BytesIO()
    c = canvas.Canvas(buf, pagesize=A4)
    width, height = A4

    per_page = 25
    total_pages = max(1, (len(rows) + per_page - 1) // per_page)

    for page_idx in range(total_pages):
        _draw_header(
            c,
            f"FEUILLE DE PRÉSENCE — {activity['titre'][:45]}",
            f"Club : {activity['club_nom']} | Date : {activity['date_debut']:%Y-%m-%d %H:%M}",
        )
        y = height - 40 * mm
        c.setFont("Helvetica-Bold", 9)
        c.drawString(15 * mm, y, "CNE / Massar")
        c.drawString(48 * mm, y, "Nom & Prénom")
        c.drawString(110 * mm, y, "Filière")
        c.drawString(155 * mm, y, "Présence / Émargement")
        c.line(15 * mm, y - 2 * mm, width - 15 * mm, y - 2 * mm)
        y -= 8 * mm

        c.setFont("Helvetica", 9)
        for row in rows[page_idx * per_page : (page_idx + 1) * per_page]:
            c.drawString(15 * mm, y, str(row.get("cne_massar") or "")[:14])
            c.drawString(48 * mm, y, f"{row.get('nom', '')} {row.get('prenom', '')}"[:30])
            c.drawString(110 * mm, y, str(row.get("filiere") or "")[:22])
            status_txt = "Présent(e)" if row.get("present") is True else ("Absent(e)" if row.get("present") is False else "[  ] ___________")
            c.drawString(155 * mm, y, status_txt)
            y -= 8 * mm

        _draw_footer(c, page_idx + 1, total_pages, "Feuille de présence")
        c.showPage()

    c.save()
    return buf.getvalue()


def build_certificate_pdf(activity: dict[str, Any], student: dict[str, Any]) -> bytes:
    """Génère une attestation de participation personnalisée."""
    buf = io.BytesIO()
    c = canvas.Canvas(buf, pagesize=A4)
    width, height = A4

    _draw_header(c, "ATTESTATION DE PARTICIPATION", "ENSET Mohammadia — Activités Parauniversitaires")

    c.setStrokeColor(colors.HexColor("#1e293b"))
    c.rect(15 * mm, 28 * mm, width - 30 * mm, height - 68 * mm, fill=0, stroke=1)

    y = height - 65 * mm
    c.setFont("Helvetica-Bold", 18)
    c.drawCentredString(width / 2, y, "ATTESTATION DE PARTICIPATION")
    y -= 20 * mm

    c.setFont("Helvetica", 12)
    c.drawCentredString(width / 2, y, "Le Responsable de la Vie Étudiante atteste que l'étudiant(e) :")
    y -= 14 * mm

    c.setFont("Helvetica-Bold", 15)
    c.drawCentredString(width / 2, y, f"{student['prenom']} {student['nom']}")
    y -= 10 * mm

    c.setFont("Helvetica", 11)
    c.drawCentredString(
        width / 2,
        y,
        f"CNE/Massar : {student['cne_massar']}  |  Filière : {student['filiere']} ({student['annee_etude']}e année)",
    )
    y -= 18 * mm

    c.drawCentredString(width / 2, y, "a participé activement à l'activité parauniversitaire :")
    y -= 12 * mm

    c.setFont("Helvetica-Bold", 13)
    c.drawCentredString(width / 2, y, f"« {activity['titre']} »")
    y -= 10 * mm

    c.setFont("Helvetica", 11)
    c.drawCentredString(
        width / 2,
        y,
        f"Organisée par {activity['club_nom']} du {activity['date_debut']:%d/%m/%Y} au {activity['date_fin']:%d/%m/%Y}.",
    )

    y -= 30 * mm
    c.setFont("Helvetica", 10)
    c.drawRightString(width - 25 * mm, y, f"Fait à Mohammadia, le {datetime.now(timezone.utc):%d/%m/%Y}")

    _draw_footer(c, 1, 1, "Attestation de participation")
    c.showPage()
    c.save()
    return buf.getvalue()


def persist_and_register_document(
    conn: Connection,
    doc_type: str,
    pdf_bytes: bytes,
    user_id: int,
    id_activite: int | None = None,
    id_club: int | None = None,
) -> tuple[int, str]:
    """Sauvegarde le PDF généré, calcule son hash SHA-256 et appelle sp_enregistrer_document."""
    settings = get_settings()
    docs_dir = settings.upload_path / "documents" / doc_type.lower()
    docs_dir.mkdir(parents=True, exist_ok=True)
    filename = f"{uuid4().hex}.pdf"
    file_path = docs_dir / filename
    file_path.write_bytes(pdf_bytes)

    rel_path = f"uploads/documents/{doc_type.lower()}/{filename}"
    sha256_hex = hashlib.sha256(pdf_bytes).hexdigest()

    out = conn.execute(
        "CALL sp_enregistrer_document(%s, %s, %s, %s, %s, %s, NULL, NULL)",
        (doc_type, id_activite, id_club, rel_path, sha256_hex, user_id),
    ).fetchone()
    return out["p_id_document"], out["p_numero_reference"]
