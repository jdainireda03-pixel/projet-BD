"""Service d'envoi d'e-mail optionnel (SMTP) lors d'une décision RVE."""

import logging
import smtplib
from email.message import EmailMessage

from .config import settings

logger = logging.getLogger("p5.email")


def send_decision_email(
    recipient: str | None,
    activity_title: str,
    decision: str,
    commentaire: str | None = None,
) -> bool:
    """Envoie un e-mail si SMTP_ENABLED=true. Ne bloque jamais la transaction BD."""
    if not recipient or not settings.smtp_enabled:
        logger.debug(
            "SMTP désactivé ou destinataire absent — décision %s sur '%s' non envoyée par mail.",
            decision,
            activity_title,
        )
        return False

    msg = EmailMessage()
    msg["Subject"] = f"[ENSET RVE] Décision {decision} — {activity_title}"
    msg["From"] = settings.smtp_from
    msg["To"] = recipient

    body_lines = [
        "Bonjour,",
        "",
        f"La Responsable de la Vie Étudiante a rendu une décision pour votre activité \"{activity_title}\" :",
        f"  Décision : {decision}",
    ]
    if commentaire:
        body_lines.append(f"  Commentaire : {commentaire}")
    body_lines.extend([
        "",
        "Connectez-vous à la plateforme parauniversitaire pour consulter les détails.",
        "",
        "Cordialement,",
        "Service Vie Étudiante — ENSET",
    ])
    msg.set_content("\n".join(body_lines))

    try:
        with smtplib.SMTP(settings.smtp_host, settings.smtp_port, timeout=5) as server:
            if settings.smtp_use_tls:
                server.starttls()
            if settings.smtp_user:
                server.login(settings.smtp_user, settings.smtp_password)
            server.send_message(msg)
        return True
    except Exception as exc:  # noqa: BLE001 — ne jamais casser une décision déjà commitée
        logger.warning("Échec d'envoi SMTP vers %s : %s", recipient, exc)
        return False
