import argparse
import hashlib
import secrets

from db import get_connection


def crear_invitacion(id_institucion: int, correo: str, horas_vigencia: int = 168) -> str:
    correo = correo.strip().lower()
    if not correo or horas_vigencia < 1:
        raise ValueError("Se requiere un correo válido y una vigencia positiva.")

    codigo = secrets.token_urlsafe(32)
    token_hash = hashlib.sha256(codigo.encode("utf-8")).hexdigest()

    connection = get_connection()
    try:
        with connection:
            with connection.cursor() as cursor:
                cursor.execute(
                    """
                    SELECT activa
                    FROM institucion
                    WHERE id_institucion = %s
                    FOR UPDATE
                    """,
                    (id_institucion,),
                )
                institucion = cursor.fetchone()
                if institucion is None:
                    raise ValueError(f"No existe la institución {id_institucion}.")
                if not institucion[0]:
                    raise ValueError(
                        "No se puede emitir una invitación para una institución inactiva."
                    )

                cursor.execute(
                    """
                    SELECT 1
                    FROM administrador_universidad
                    WHERE id_institucion = %s AND activo = TRUE
                    """,
                    (id_institucion,),
                )
                if cursor.fetchone() is not None:
                    raise ValueError(
                        "La institución ya tiene un administrador activo; desactívalo antes de emitir otra invitación."
                    )

                cursor.execute(
                    """
                    UPDATE invitacion_administrador
                    SET revocada_en = CURRENT_TIMESTAMP
                    WHERE id_institucion = %s
                      AND usada_en IS NULL
                      AND revocada_en IS NULL
                    """,
                    (id_institucion,),
                )
                cursor.execute(
                    """
                    INSERT INTO invitacion_administrador (
                        id_institucion, correo, token_hash, expira_en
                    )
                    VALUES (%s, %s, %s, CURRENT_TIMESTAMP + (%s * INTERVAL '1 hour'))
                    """,
                    (id_institucion, correo, token_hash, horas_vigencia),
                )
    finally:
        connection.close()

    return codigo


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Emite un código de invitación administrativa de un solo uso."
    )
    parser.add_argument("--institucion", type=int, required=True, help="ID de institución en PostgreSQL.")
    parser.add_argument("--correo", required=True, help="Correo autorizado para registrar la cuenta.")
    parser.add_argument(
        "--horas",
        type=int,
        default=168,
        help="Vigencia en horas (por defecto, 168 horas / 7 días).",
    )
    args = parser.parse_args()

    codigo = crear_invitacion(args.institucion, args.correo, args.horas)
    print("Copia y entrega este Id_Acceso solo al contacto institucional verificado:")
    print(codigo)
    print("El código se almacena como hash y no podrá consultarse de nuevo.")


if __name__ == "__main__":
    main()
