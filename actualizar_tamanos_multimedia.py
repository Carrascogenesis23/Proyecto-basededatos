from pathlib import Path
from urllib.parse import unquote

from db import get_connection


def actualizar_tamanos() -> int:
    uploads = Path(__file__).parent / "static" / "uploads"
    connection = get_connection()
    try:
        with connection:
            with connection.cursor() as cursor:
                cursor.execute(
                    """
                    SELECT id_multimedia, url_archivo
                    FROM multimedia_oportunidad
                    WHERE url_archivo LIKE '/static/uploads/%'
                    """
                )
                rows = cursor.fetchall()
                updates = []
                for id_multimedia, url_archivo in rows:
                    filename = unquote(url_archivo.removeprefix("/static/uploads/"))
                    if not filename or Path(filename).name != filename:
                        raise RuntimeError(
                            f"La ruta multimedia {id_multimedia} no es segura; requiere revisión manual."
                        )
                    path = uploads / filename
                    if not path.is_file():
                        raise RuntimeError(
                            f"No se encontró el archivo local de multimedia {id_multimedia}: {filename}"
                        )
                    size = path.stat().st_size
                    if size < 1 or size > 10_000_000:
                        raise RuntimeError(
                            f"El archivo multimedia {id_multimedia} no cumple el límite de 10 MB."
                        )
                    updates.append((size, id_multimedia))

                for size, id_multimedia in updates:
                    cursor.execute(
                        """
                        UPDATE multimedia_oportunidad
                        SET tamano_bytes = %s
                        WHERE id_multimedia = %s
                        """,
                        (size, id_multimedia),
                    )
        return len(updates)
    finally:
        connection.close()


if __name__ == "__main__":
    print(f"Tamaños sincronizados: {actualizar_tamanos()}")
