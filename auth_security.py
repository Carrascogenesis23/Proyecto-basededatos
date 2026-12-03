import json
import os
from urllib.error import URLError
from urllib.parse import urlencode
from urllib.request import Request, urlopen

from flask import current_app


PASSWORD_MIN_LENGTH = 8
PASSWORD_MAX_LENGTH = 128
TURNSTILE_VERIFY_URL = "https://challenges.cloudflare.com/turnstile/v0/siteverify"


def validate_password(password: str, confirmation: str | None = None) -> str | None:
    if len(password) < PASSWORD_MIN_LENGTH:
        return f"La contraseña debe tener al menos {PASSWORD_MIN_LENGTH} caracteres."
    if len(password) > PASSWORD_MAX_LENGTH:
        return f"La contraseña no puede superar {PASSWORD_MAX_LENGTH} caracteres."
    if confirmation is not None and password != confirmation:
        return "Las contraseñas no coinciden."
    return None


def verify_turnstile(token: str, remote_ip: str | None, expected_action: str) -> bool:
    secret_key = os.getenv("TURNSTILE_SECRET_KEY", "").strip()
    if not os.getenv("TURNSTILE_SITE_KEY", "").strip() or not secret_key:
        current_app.logger.error("Turnstile no está configurado; se rechaza el registro.")
        return False
    if not token:
        return False

    fields = {"secret": secret_key, "response": token}
    if remote_ip:
        fields["remoteip"] = remote_ip

    request = Request(
        TURNSTILE_VERIFY_URL,
        data=urlencode(fields).encode("ascii"),
        headers={"Content-Type": "application/x-www-form-urlencoded"},
        method="POST",
    )
    try:
        with urlopen(request, timeout=5) as response:
            result = json.loads(response.read().decode("utf-8"))
    except (OSError, URLError, UnicodeDecodeError, json.JSONDecodeError):
        current_app.logger.exception("No se pudo verificar el token de Turnstile.")
        return False

    if not isinstance(result, dict):
        current_app.logger.error("Turnstile devolvió una respuesta con formato inválido.")
        return False
    return result.get("success") is True and result.get("action") == expected_action
