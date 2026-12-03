import re
from urllib.parse import parse_qs, urlparse


YOUTUBE_VIDEO_ID_PATTERN = re.compile(r"^[A-Za-z0-9_-]{11}$")


def extraer_id_youtube(value: str) -> str | None:
    try:
        parsed = urlparse(value.strip())
    except ValueError:
        return None

    if parsed.scheme != "https" or parsed.username or parsed.password:
        return None

    try:
        port = parsed.port
    except ValueError:
        return None
    if port is not None:
        return None

    host = (parsed.hostname or "").lower()
    video_id = None

    if host == "youtu.be":
        video_id = parsed.path.strip("/").split("/", 1)[0]
    elif host == "www.youtube-nocookie.com":
        parts = parsed.path.strip("/").split("/")
        if len(parts) == 2 and parts[0] == "embed":
            video_id = parts[1]
    elif host in {"youtube.com", "www.youtube.com", "m.youtube.com"}:
        if parsed.path == "/watch":
            video_id = parse_qs(parsed.query).get("v", [None])[0]
        else:
            parts = parsed.path.strip("/").split("/")
            if len(parts) == 2 and parts[0] in {"embed", "shorts", "live"}:
                video_id = parts[1]

    if video_id and YOUTUBE_VIDEO_ID_PATTERN.fullmatch(video_id):
        return video_id
    return None


def url_embed_youtube(video_id: str) -> str:
    if not YOUTUBE_VIDEO_ID_PATTERN.fullmatch(video_id):
        raise ValueError("El identificador de YouTube no es válido.")
    return f"https://www.youtube-nocookie.com/embed/{video_id}"


def validar_archivo_subido(filename: str, content: bytes) -> tuple[str, str]:
    extension = filename.rsplit(".", 1)[-1].lower() if "." in filename else ""
    signatures = {
        "png": content.startswith(b"\x89PNG\r\n\x1a\n"),
        "jpg": content.startswith(b"\xff\xd8\xff"),
        "jpeg": content.startswith(b"\xff\xd8\xff"),
        "gif": content.startswith((b"GIF87a", b"GIF89a")),
        "webp": len(content) >= 12 and content[:4] == b"RIFF" and content[8:12] == b"WEBP",
        "pdf": content.startswith(b"%PDF-"),
    }

    if extension not in signatures or not signatures[extension]:
        raise ValueError("El contenido del archivo no coincide con un formato PNG, JPG, WEBP, GIF o PDF permitido.")

    tipo = "PDF" if extension == "pdf" else "Imagen"
    return extension, tipo
