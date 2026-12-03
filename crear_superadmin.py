import argparse
from getpass import getpass
import re

import psycopg2
from werkzeug.security import generate_password_hash

from auth_security import validate_password
from db import get_connection


EMAIL_PATTERN = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")


def crear_superadministrador(correo: str, password: str) -> None:
    correo = correo.strip().lower()
    if not EMAIL_PATTERN.fullmatch(correo) or len(correo) > 120:
        raise ValueError("Ingresa un correo electrónico válido.")
    if len(password) < 12:
        raise ValueError("La contraseña del superadministrador debe tener al menos 12 caracteres.")
    password_error = validate_password(password)
    if password_error:
        raise ValueError(password_error)

    connection = get_connection()
    try:
        with connection:
            with connection.cursor() as cursor:
                cursor.execute(
                    """
                    INSERT INTO superadministrador (correo, password_hash)
                    VALUES (%s, %s)
                    """,
                    (correo, generate_password_hash(password)),
                )
    except psycopg2.Error as exc:
        if getattr(exc, "pgcode", None) == "23505":
            raise ValueError("Ya existe un superadministrador con ese correo.") from exc
        if getattr(exc, "pgcode", None) == "42P01":
            raise RuntimeError(
                "Falta la tabla de superadministradores. Aplica primero "
                "Migracion_solicitudes_institucion.sql."
            ) from exc
        raise
    finally:
        connection.close()


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Crea una cuenta privada de superadministrador."
    )
    parser.add_argument("--correo", required=True, help="Correo del superadministrador.")
    args = parser.parse_args()

    try:
        password = getpass("Contraseña nueva (12 a 128 caracteres): ")
        confirmation = getpass("Confirma la contraseña: ")
        if password != confirmation:
            raise ValueError("Las contraseñas no coinciden.")
        crear_superadministrador(args.correo, password)
    except (RuntimeError, ValueError) as exc:
        parser.exit(1, f"Error: {exc}\n")
    except psycopg2.Error:
        parser.exit(1, "Error de PostgreSQL al crear el superadministrador.\n")

    print("Cuenta de superadministrador creada. No existe registro público para este rol.")


if __name__ == "__main__":
    main()
