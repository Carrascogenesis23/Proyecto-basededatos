from contextlib import contextmanager
from datetime import date
from decimal import Decimal, InvalidOperation
from functools import wraps
import os
from pathlib import Path
from uuid import uuid4

import psycopg2
from flask import (
    Blueprint,
    current_app,
    flash,
    redirect,
    render_template,
    request,
    session,
    url_for,
)
from psycopg2.extras import RealDictCursor
from werkzeug.security import check_password_hash, generate_password_hash
from werkzeug.utils import secure_filename

from db import get_connection


admin_bp = Blueprint("admin", __name__, url_prefix="/admin")

ALLOWED_IMAGE_EXTENSIONS = {"png", "jpg", "jpeg", "webp", "gif"}
ALLOWED_DOC_EXTENSIONS = {"pdf"}
ALLOWED_EXTENSIONS = ALLOWED_IMAGE_EXTENSIONS | ALLOWED_DOC_EXTENSIONS


@contextmanager
def _database_cursor():
    connection = get_connection()
    try:
        with connection:
            with connection.cursor(cursor_factory=RealDictCursor) as cursor:
                yield cursor
    finally:
        connection.close()


def _extraer_mensaje_pg(error: psycopg2.Error) -> str:
    diag = getattr(error, "diag", None)
    if diag is not None and diag.message_primary:
        return diag.message_primary
    texto = str(error).strip()
    if texto:
        return texto.splitlines()[0]
    return "Ocurrió un error al procesar la solicitud en PostgreSQL."


def _obtener_admin(cursor, id_admin: int):
    cursor.execute(
        """
        SELECT
            a.id_admin,
            a.id_usuario,
            a.activo,
            a.fecha_registro,
            u.nombre1,
            u.nombre2,
            u.apellido1,
            u.apellido2,
            u.correo,
            u.id_universidad_de_origen AS id_institucion,
            i.nombre AS institucion
        FROM administrador_universidad AS a
        JOIN usuario AS u
          ON u.id_usuario = a.id_usuario
        JOIN institucion AS i
          ON i.id_institucion = u.id_universidad_de_origen
        WHERE a.id_admin = %s
          AND a.activo = TRUE
        """,
        (id_admin,),
    )
    return cursor.fetchone()


def _admin_actual():
    id_admin = session.get("id_admin")
    if not id_admin:
        return None
    try:
        with _database_cursor() as cursor:
            perfil = _obtener_admin(cursor, id_admin)
    except (psycopg2.Error, RuntimeError):
        return None

    if perfil is None:
        session.pop("id_admin", None)
    return perfil


@admin_bp.app_context_processor
def inyectar_admin_actual():
    return {"admin_actual": _admin_actual()}


def _admin_requerido(view_func):
    @wraps(view_func)
    def wrapped(*args, **kwargs):
        admin = _admin_actual()
        if admin is None:
            flash("Inicia sesión como administrador universitario para acceder al panel.", "warning")
            return redirect(url_for("admin.login", next=request.path))
        return view_func(admin, *args, **kwargs)

    return wrapped


def _uploads_dir() -> Path:
    upload_path = Path(current_app.root_path) / "static" / "uploads"
    upload_path.mkdir(parents=True, exist_ok=True)
    return upload_path


def _extension_permitida(filename: str) -> str:
    if "." not in filename:
        return ""
    ext = filename.rsplit(".", 1)[1].lower()
    return ext if ext in ALLOWED_EXTENSIONS else ""


def _guardar_archivo_local(file_storage) -> tuple[str, str] | None:
    if not file_storage or not file_storage.filename:
        return None
    original = secure_filename(file_storage.filename)
    ext = _extension_permitida(original)
    if not ext:
        raise ValueError("Formato no permitido. Usa PNG, JPG, JPEG, WEBP, GIF o PDF.")

    nombre_unico = f"{uuid4().hex}_{original}"
    destino = _uploads_dir() / nombre_unico
    file_storage.save(destino)
    tipo_nombre = "PDF" if ext in ALLOWED_DOC_EXTENSIONS else "Imagen"
    return f"/static/uploads/{nombre_unico}", tipo_nombre


def _eliminar_archivo_local(url_archivo: str) -> None:
    if not url_archivo or not url_archivo.startswith("/static/uploads/"):
        return
    nombre = url_archivo.replace("/static/uploads/", "", 1)
    if "/" in nombre or "\\" in nombre:
        return
    ruta = Path(current_app.root_path) / "static" / "uploads" / nombre
    if ruta.is_file():
        try:
            os.remove(ruta)
        except OSError:
            pass


def _cargar_catalogos_oportunidad(cursor):
    cursor.execute("SELECT id_nivel, nombre FROM nivel_academico ORDER BY nombre")
    niveles = cursor.fetchall()

    cursor.execute("SELECT id_carrera, nombre FROM carrera ORDER BY nombre")
    carreras = cursor.fetchall()

    cursor.execute("SELECT id_tipo_beca, nombre FROM tipo_beca ORDER BY nombre")
    tipos_beca = cursor.fetchall()

    cursor.execute("SELECT id_modalidad, nombre FROM modalidad_intercambio ORDER BY nombre")
    modalidades = cursor.fetchall()

    cursor.execute(
        """
        SELECT i.id_institucion, i.nombre, p.nombre AS pais
        FROM institucion AS i
        JOIN pais AS p
          ON p.id_pais = i.id_pais
        ORDER BY p.nombre, i.nombre
        """
    )
    instituciones = cursor.fetchall()

    return {
        "niveles": niveles,
        "carreras": carreras,
        "tipos_beca": tipos_beca,
        "modalidades": modalidades,
        "instituciones": instituciones,
    }


def _obtener_oportunidad_admin(cursor, id_oportunidad: int, admin: dict):
    cursor.execute(
        """
        SELECT
            o.id_oportunidad,
            o.id_tipo_oportunidad,
            to2.nombre AS tipo_oportunidad,
            o.titulo,
            o.descripcion,
            o.fecha_limite,
            o.id_institucion_destino,
            o.id_nivel,
            o.id_carrera,
            o.id_admin_publicador,
            b.indice_minimo,
            b.id_tipo_beca,
            inc.id_universidad_origen,
            inc.cupos_disponibles,
            inc.id_modalidad
        FROM oportunidad AS o
        JOIN tipo_oportunidad AS to2
          ON to2.id_tipo_oportunidad = o.id_tipo_oportunidad
        LEFT JOIN beca AS b
          ON b.id_oportunidad = o.id_oportunidad
        LEFT JOIN intercambio AS inc
          ON inc.id_oportunidad = o.id_oportunidad
        WHERE o.id_oportunidad = %s
          AND (
              o.id_admin_publicador = %s
              OR (to2.nombre = 'Beca' AND o.id_institucion_destino = %s)
              OR (to2.nombre = 'Intercambio' AND inc.id_universidad_origen = %s)
          )
        """,
        (
            id_oportunidad,
            admin["id_admin"],
            admin["id_institucion"],
            admin["id_institucion"],
        ),
    )
    return cursor.fetchone()


@admin_bp.route("/login", methods=["GET", "POST"])
def login():
    if _admin_actual() is not None:
        return redirect(url_for("admin.panel"))

    correo_val = ""
    if request.method == "POST":
        correo_val = request.form.get("correo", "").strip().lower()
        password = request.form.get("password", "")

        if not correo_val or not password:
            flash("Ingresa tu correo institucional y contraseña.", "warning")
        else:
            with _database_cursor() as cursor:
                cursor.execute(
                    """
                    SELECT
                        a.id_admin,
                        a.password_hash,
                        a.activo,
                        u.nombre1
                    FROM administrador_universidad AS a
                    JOIN usuario AS u
                      ON u.id_usuario = a.id_usuario
                    WHERE LOWER(u.correo) = %s
                    """,
                    (correo_val,),
                )
                row = cursor.fetchone()

            if row is None or not check_password_hash(row["password_hash"], password):
                flash("Correo o contraseña incorrectos.", "danger")
            elif not row["activo"]:
                flash("Esta cuenta de administrador está desactivada.", "danger")
            else:
                session["id_admin"] = row["id_admin"]
                flash(f"Bienvenido(a), {row['nombre1']}.", "success")
                next_url = (request.form.get("next") or request.args.get("next") or "").strip()
                if next_url.startswith("/") and not next_url.startswith("//"):
                    return redirect(next_url)
                return redirect(url_for("admin.panel"))

    return render_template("admin_login.html", correo=correo_val, next_url=request.args.get("next", ""))


@admin_bp.route("/registro", methods=["GET", "POST"])
def registro():
    if _admin_actual() is not None:
        return redirect(url_for("admin.panel"))

    form_data = {}
    if request.method == "POST":
        nombre1 = request.form.get("nombre1", "").strip()
        nombre2 = request.form.get("nombre2", "").strip() or None
        apellido1 = request.form.get("apellido1", "").strip()
        apellido2 = request.form.get("apellido2", "").strip() or None
        correo = request.form.get("correo", "").strip().lower()
        universidad_raw = request.form.get("universidad", "").strip()
        password = request.form.get("password", "")
        confirm_password = request.form.get("confirm_password", "")

        form_data = {
            "nombre1": nombre1,
            "nombre2": nombre2 or "",
            "apellido1": apellido1,
            "apellido2": apellido2 or "",
            "correo": correo,
            "universidad": universidad_raw,
        }

        errores = []
        if not nombre1 or not apellido1 or not correo:
            errores.append("Completa primer nombre, primer apellido y correo electrónico.")
        if len(password) < 6:
            errores.append("La contraseña debe tener al menos 6 caracteres.")
        if password != confirm_password:
            errores.append("Las contraseñas no coinciden.")
        try:
            id_universidad = int(universidad_raw)
        except ValueError:
            errores.append("Selecciona una universidad válida.")
            id_universidad = 0

        if errores:
            for msg in errores:
                flash(msg, "warning")
        else:
            password_hash = generate_password_hash(password)
            try:
                with _database_cursor() as cursor:
                    cursor.execute(
                        """
                        SELECT registrar_admin_universidad(
                            %s, %s, %s, %s, %s, %s, %s
                        ) AS id_usuario
                        """,
                        (
                            nombre1,
                            nombre2,
                            apellido1,
                            apellido2,
                            correo,
                            id_universidad,
                            password_hash,
                        ),
                    )
                    id_usuario = cursor.fetchone()["id_usuario"]
                    cursor.execute(
                        "SELECT id_admin FROM administrador_universidad WHERE id_usuario = %s",
                        (id_usuario,),
                    )
                    admin_row = cursor.fetchone()

                if admin_row is not None:
                    session["id_admin"] = admin_row["id_admin"]
                flash("Cuenta administrativa registrada correctamente.", "success")
                return redirect(url_for("admin.panel"))
            except psycopg2.Error as exc:
                if getattr(exc, "pgcode", None) == "23505":
                    flash("Ya existe un usuario con ese correo electrónico.", "danger")
                else:
                    flash(f"No se pudo registrar la cuenta: {_extraer_mensaje_pg(exc)}", "danger")

    with _database_cursor() as cursor:
        cursor.execute(
            """
            SELECT i.id_institucion, i.nombre
            FROM institucion AS i
            JOIN pais AS p
              ON p.id_pais = i.id_pais
            WHERE p.nombre = 'Honduras'
            ORDER BY i.nombre
            """
        )
        universidades = cursor.fetchall()

    return render_template("admin_registro.html", universidades=universidades, form_data=form_data)


@admin_bp.post("/logout")
def logout():
    session.pop("id_admin", None)
    flash("Sesión administrativa cerrada.", "info")
    return redirect(url_for("becas.listar_becas"))


@admin_bp.get("/")
@_admin_requerido
def panel(admin):
    with _database_cursor() as cursor:
        cursor.execute(
            """
            SELECT
                o.id_oportunidad,
                o.titulo,
                o.fecha_limite,
                to2.nombre AS tipo_oportunidad,
                n.nombre AS nivel_academico,
                id_inst.nombre AS institucion_destino,
                b.indice_minimo,
                tb.nombre AS tipo_beca,
                inc.cupos_disponibles,
                mi.nombre AS modalidad,
                (
                    SELECT m.url_archivo
                    FROM multimedia_oportunidad AS m
                    WHERE m.id_oportunidad = o.id_oportunidad
                      AND m.es_portada = TRUE
                    LIMIT 1
                ) AS imagen_portada,
                COUNT(DISTINCT CASE WHEN LOWER(ei.nombre) <> 'favorito' THEN it.id_interaccion END) AS total_postulaciones
            FROM oportunidad AS o
            JOIN tipo_oportunidad AS to2
              ON to2.id_tipo_oportunidad = o.id_tipo_oportunidad
            JOIN nivel_academico AS n
              ON n.id_nivel = o.id_nivel
            JOIN institucion AS id_inst
              ON id_inst.id_institucion = o.id_institucion_destino
            LEFT JOIN beca AS b
              ON b.id_oportunidad = o.id_oportunidad
            LEFT JOIN tipo_beca AS tb
              ON tb.id_tipo_beca = b.id_tipo_beca
            LEFT JOIN intercambio AS inc
              ON inc.id_oportunidad = o.id_oportunidad
            LEFT JOIN modalidad_intercambio AS mi
              ON mi.id_modalidad = inc.id_modalidad
            LEFT JOIN interaccion AS it
              ON it.id_oportunidad = o.id_oportunidad
            LEFT JOIN estado_interaccion AS ei
              ON ei.id_estado = it.id_estado
            WHERE o.id_admin_publicador = %s
               OR (to2.nombre = 'Beca' AND o.id_institucion_destino = %s)
               OR (to2.nombre = 'Intercambio' AND inc.id_universidad_origen = %s)
            GROUP BY
                o.id_oportunidad, o.titulo, o.fecha_limite, to2.nombre,
                n.nombre, id_inst.nombre, b.indice_minimo, tb.nombre,
                inc.cupos_disponibles, mi.nombre
            ORDER BY o.id_oportunidad DESC
            """,
            (admin["id_admin"], admin["id_institucion"], admin["id_institucion"]),
        )
        oportunidades = cursor.fetchall()

        cursor.execute(
            """
            SELECT
                it.id_interaccion,
                it.fecha_accion,
                ei.nombre AS estado_actual,
                o.id_oportunidad,
                o.titulo AS oportunidad_titulo,
                to2.nombre AS tipo_oportunidad,
                u.nombre1,
                u.apellido1,
                u.correo,
                e.indice_academico,
                inst_est.nombre AS universidad_estudiante
            FROM interaccion AS it
            JOIN estado_interaccion AS ei
              ON ei.id_estado = it.id_estado
            JOIN oportunidad AS o
              ON o.id_oportunidad = it.id_oportunidad
            JOIN tipo_oportunidad AS to2
              ON to2.id_tipo_oportunidad = o.id_tipo_oportunidad
            LEFT JOIN intercambio AS inc
              ON inc.id_oportunidad = o.id_oportunidad
            JOIN estudiante AS e
              ON e.id_estudiante = it.id_estudiante
            JOIN usuario AS u
              ON u.id_usuario = e.id_usuario
            JOIN institucion AS inst_est
              ON inst_est.id_institucion = u.id_universidad_de_origen
            WHERE LOWER(ei.nombre) <> 'favorito'
              AND (
                  o.id_admin_publicador = %s
                  OR (to2.nombre = 'Beca' AND o.id_institucion_destino = %s)
                  OR (to2.nombre = 'Intercambio' AND inc.id_universidad_origen = %s)
              )
            ORDER BY it.fecha_accion DESC
            LIMIT 30
            """,
            (admin["id_admin"], admin["id_institucion"], admin["id_institucion"]),
        )
        postulaciones = cursor.fetchall()

        cursor.execute(
            """
            SELECT nombre
            FROM estado_interaccion
            WHERE LOWER(nombre) <> 'favorito'
            ORDER BY id_estado
            """
        )
        estados_revision = [row["nombre"] for row in cursor.fetchall()]

    return render_template(
        "admin_panel.html",
        oportunidades=oportunidades,
        postulaciones=postulaciones,
        estados_revision=estados_revision,
    )


def _parsear_y_validar_oportunidad(form, admin, es_edicion=False, tipo_fijo=None):
    tipo = tipo_fijo if es_edicion else form.get("tipo", "Beca").strip()
    if tipo not in ("Beca", "Intercambio"):
        return None, ["Selecciona un tipo de oportunidad válido (Beca o Intercambio)."]

    titulo = form.get("titulo", "").strip()
    descripcion = form.get("descripcion", "").strip() or None
    fecha_raw = form.get("fecha_limite", "").strip()
    nivel_raw = form.get("id_nivel", "").strip()
    carrera_raw = form.get("id_carrera", "").strip()

    errores = []
    if not titulo:
        errores.append("El título es obligatorio.")

    fecha_limite = None
    if fecha_raw:
        try:
            fecha_limite = date.fromisoformat(fecha_raw)
        except ValueError:
            errores.append("La fecha límite no tiene un formato válido (AAAA-MM-DD).")

    try:
        id_nivel = int(nivel_raw)
    except ValueError:
        errores.append("Selecciona un nivel académico válido.")
        id_nivel = 0

    id_carrera = None
    if carrera_raw:
        try:
            id_carrera = int(carrera_raw)
        except ValueError:
            errores.append("La carrera seleccionada no es válida.")

    datos = {
        "tipo": tipo,
        "titulo": titulo,
        "descripcion": descripcion,
        "fecha_limite": fecha_limite,
        "id_nivel": id_nivel,
        "id_carrera": id_carrera,
    }

    if tipo == "Beca":
        indice_raw = form.get("indice_minimo", "").strip()
        tipo_beca_raw = form.get("id_tipo_beca", "").strip()
        try:
            indice_minimo = Decimal(indice_raw)
            if not indice_minimo.is_finite() or not Decimal("70") <= indice_minimo <= Decimal("100"):
                errores.append("El índice mínimo para becas debe estar entre 70 y 100.")
        except InvalidOperation:
            errores.append("Ingresa un índice mínimo numérico válido.")
            indice_minimo = Decimal("70")

        try:
            id_tipo_beca = int(tipo_beca_raw)
        except ValueError:
            errores.append("Selecciona un tipo de beca válido.")
            id_tipo_beca = 0

        datos["id_institucion_destino"] = admin["id_institucion"]
        datos["indice_minimo"] = indice_minimo
        datos["id_tipo_beca"] = id_tipo_beca
    else:
        destino_raw = form.get("id_institucion_destino", "").strip()
        cupos_raw = form.get("cupos_disponibles", "").strip()
        modalidad_raw = form.get("id_modalidad", "").strip()

        try:
            id_institucion_destino = int(destino_raw)
            if id_institucion_destino == admin["id_institucion"]:
                errores.append("La universidad de destino del intercambio debe ser distinta a la de origen.")
        except ValueError:
            errores.append("Selecciona una institución de destino válida.")
            id_institucion_destino = 0

        try:
            cupos = int(cupos_raw)
            if cupos < 0:
                errores.append("Los cupos disponibles no pueden ser negativos.")
        except ValueError:
            errores.append("Ingresa un número entero válido para los cupos disponibles.")
            cupos = 0

        try:
            id_modalidad = int(modalidad_raw)
        except ValueError:
            errores.append("Selecciona una modalidad de intercambio válida.")
            id_modalidad = 0

        datos["id_institucion_destino"] = id_institucion_destino
        datos["id_universidad_origen"] = admin["id_institucion"]
        datos["cupos_disponibles"] = cupos
        datos["id_modalidad"] = id_modalidad

    return datos, errores


@admin_bp.route("/oportunidades/nueva", methods=["GET", "POST"])
@_admin_requerido
def crear_oportunidad(admin):
    with _database_cursor() as cursor:
        catalogos = _cargar_catalogos_oportunidad(cursor)

    if request.method == "POST":
        datos, errores = _parsear_y_validar_oportunidad(request.form, admin)
        archivo = request.files.get("archivo")
        titulo_archivo = request.form.get("titulo_archivo", "").strip() or None

        if errores:
            for msg in errores:
                flash(msg, "warning")
            return render_template(
                "admin_oportunidad_form.html",
                modo="crear",
                oportunidad=request.form,
                multimedia=[],
                **catalogos,
            )

        archivo_guardado = None
        try:
            if archivo and archivo.filename:
                archivo_guardado = _guardar_archivo_local(archivo)

            with _database_cursor() as cursor:
                cursor.execute(
                    "SELECT id_tipo_oportunidad FROM tipo_oportunidad WHERE nombre = %s",
                    (datos["tipo"],),
                )
                tipo_row = cursor.fetchone()
                if tipo_row is None:
                    raise RuntimeError(f"No existe el tipo de oportunidad '{datos['tipo']}' en la base.")

                cursor.execute(
                    """
                    INSERT INTO oportunidad (
                        id_tipo_oportunidad,
                        titulo,
                        descripcion,
                        fecha_limite,
                        id_institucion_destino,
                        id_nivel,
                        id_carrera,
                        id_admin_publicador
                    )
                    VALUES (%s, %s, %s, %s, %s, %s, %s, %s)
                    RETURNING id_oportunidad
                    """,
                    (
                        tipo_row["id_tipo_oportunidad"],
                        datos["titulo"],
                        datos["descripcion"],
                        datos["fecha_limite"],
                        datos["id_institucion_destino"],
                        datos["id_nivel"],
                        datos["id_carrera"],
                        admin["id_admin"],
                    ),
                )
                id_oportunidad = cursor.fetchone()["id_oportunidad"]

                if datos["tipo"] == "Beca":
                    cursor.execute(
                        """
                        INSERT INTO beca (id_oportunidad, indice_minimo, id_tipo_beca)
                        VALUES (%s, %s, %s)
                        """,
                        (id_oportunidad, datos["indice_minimo"], datos["id_tipo_beca"]),
                    )
                else:
                    cursor.execute(
                        """
                        INSERT INTO intercambio (
                            id_oportunidad,
                            id_universidad_origen,
                            cupos_disponibles,
                            id_modalidad
                        )
                        VALUES (%s, %s, %s, %s)
                        """,
                        (
                            id_oportunidad,
                            datos["id_universidad_origen"],
                            datos["cupos_disponibles"],
                            datos["id_modalidad"],
                        ),
                    )

                if archivo_guardado is not None:
                    url_archivo, tipo_mult = archivo_guardado
                    cursor.execute(
                        "SELECT id_tipo_multimedia FROM tipo_multimedia WHERE nombre = %s",
                        (tipo_mult,),
                    )
                    tm_row = cursor.fetchone()
                    if tm_row is not None:
                        cursor.execute(
                            """
                            INSERT INTO multimedia_oportunidad (
                                id_oportunidad,
                                id_tipo_multimedia,
                                url_archivo,
                                titulo_descriptivo,
                                es_portada
                            )
                            VALUES (%s, %s, %s, %s, %s)
                            """,
                            (
                                id_oportunidad,
                                tm_row["id_tipo_multimedia"],
                                url_archivo,
                                titulo_archivo or datos["titulo"],
                                tipo_mult == "Imagen",
                            ),
                        )

            flash("Oportunidad publicada correctamente.", "success")
            return redirect(url_for("admin.editar_oportunidad", id_oportunidad=id_oportunidad))

        except ValueError as exc:
            flash(str(exc), "warning")
        except (psycopg2.Error, RuntimeError) as exc:
            if archivo_guardado is not None:
                _eliminar_archivo_local(archivo_guardado[0])
            msg = _extraer_mensaje_pg(exc) if isinstance(exc, psycopg2.Error) else str(exc)
            flash(f"No se pudo guardar la oportunidad: {msg}", "danger")

    return render_template(
        "admin_oportunidad_form.html",
        modo="crear",
        oportunidad={},
        multimedia=[],
        **catalogos,
    )


@admin_bp.route("/oportunidades/<int:id_oportunidad>/editar", methods=["GET", "POST"])
@_admin_requerido
def editar_oportunidad(admin, id_oportunidad: int):
    with _database_cursor() as cursor:
        oportunidad = _obtener_oportunidad_admin(cursor, id_oportunidad, admin)
        if oportunidad is None:
            flash("Oportunidad no encontrada o sin permisos para administrarla.", "danger")
            return redirect(url_for("admin.panel"))
        catalogos = _cargar_catalogos_oportunidad(cursor)

    if request.method == "POST":
        datos, errores = _parsear_y_validar_oportunidad(
            request.form,
            admin,
            es_edicion=True,
            tipo_fijo=oportunidad["tipo_oportunidad"],
        )
        if errores:
            for msg in errores:
                flash(msg, "warning")
        else:
            try:
                with _database_cursor() as cursor:
                    cursor.execute(
                        """
                        UPDATE oportunidad
                        SET titulo = %s,
                            descripcion = %s,
                            fecha_limite = %s,
                            id_institucion_destino = %s,
                            id_nivel = %s,
                            id_carrera = %s
                        WHERE id_oportunidad = %s
                        """,
                        (
                            datos["titulo"],
                            datos["descripcion"],
                            datos["fecha_limite"],
                            datos["id_institucion_destino"],
                            datos["id_nivel"],
                            datos["id_carrera"],
                            id_oportunidad,
                        ),
                    )
                    if datos["tipo"] == "Beca":
                        cursor.execute(
                            """
                            UPDATE beca
                            SET indice_minimo = %s,
                                id_tipo_beca = %s
                            WHERE id_oportunidad = %s
                            """,
                            (datos["indice_minimo"], datos["id_tipo_beca"], id_oportunidad),
                        )
                    else:
                        cursor.execute(
                            """
                            UPDATE intercambio
                            SET cupos_disponibles = %s,
                                id_modalidad = %s
                            WHERE id_oportunidad = %s
                            """,
                            (datos["cupos_disponibles"], datos["id_modalidad"], id_oportunidad),
                        )

                flash("Oportunidad actualizada correctamente.", "success")
                return redirect(url_for("admin.editar_oportunidad", id_oportunidad=id_oportunidad))
            except psycopg2.Error as exc:
                flash(f"No se pudo actualizar: {_extraer_mensaje_pg(exc)}", "danger")

    with _database_cursor() as cursor:
        oportunidad = _obtener_oportunidad_admin(cursor, id_oportunidad, admin)
        cursor.execute(
            """
            SELECT
                m.id_multimedia,
                m.url_archivo,
                m.titulo_descriptivo,
                m.es_portada,
                m.fecha_subida,
                tm.nombre AS tipo_multimedia
            FROM multimedia_oportunidad AS m
            JOIN tipo_multimedia AS tm
              ON tm.id_tipo_multimedia = m.id_tipo_multimedia
            WHERE m.id_oportunidad = %s
            ORDER BY m.es_portada DESC, m.fecha_subida DESC
            """,
            (id_oportunidad,),
        )
        multimedia = cursor.fetchall()

    return render_template(
        "admin_oportunidad_form.html",
        modo="editar",
        oportunidad=oportunidad,
        multimedia=multimedia,
        **catalogos,
    )


@admin_bp.post("/oportunidades/<int:id_oportunidad>/eliminar")
@_admin_requerido
def eliminar_oportunidad(admin, id_oportunidad: int):
    try:
        with _database_cursor() as cursor:
            oportunidad = _obtener_oportunidad_admin(cursor, id_oportunidad, admin)
            if oportunidad is None:
                flash("Oportunidad no encontrada o sin permisos.", "danger")
                return redirect(url_for("admin.panel"))

            cursor.execute(
                "SELECT url_archivo FROM multimedia_oportunidad WHERE id_oportunidad = %s",
                (id_oportunidad,),
            )
            archivos = [row["url_archivo"] for row in cursor.fetchall()]

            cursor.execute("DELETE FROM oportunidad WHERE id_oportunidad = %s", (id_oportunidad,))

        for url_archivo in archivos:
            _eliminar_archivo_local(url_archivo)
        flash("Oportunidad eliminada.", "info")
    except psycopg2.Error as exc:
        flash(f"No se pudo eliminar la oportunidad: {_extraer_mensaje_pg(exc)}", "danger")

    return redirect(url_for("admin.panel"))


@admin_bp.post("/oportunidades/<int:id_oportunidad>/multimedia")
@_admin_requerido
def subir_multimedia(admin, id_oportunidad: int):
    archivo = request.files.get("archivo")
    titulo_descriptivo = request.form.get("titulo_descriptivo", "").strip() or None
    es_portada = request.form.get("es_portada") == "1"

    if not archivo or not archivo.filename:
        flash("Selecciona una imagen o PDF para subir.", "warning")
        return redirect(url_for("admin.editar_oportunidad", id_oportunidad=id_oportunidad))

    archivo_guardado = None
    try:
        with _database_cursor() as cursor:
            oportunidad = _obtener_oportunidad_admin(cursor, id_oportunidad, admin)
            if oportunidad is None:
                flash("Oportunidad no encontrada o sin permisos.", "danger")
                return redirect(url_for("admin.panel"))

            archivo_guardado = _guardar_archivo_local(archivo)
            url_archivo, tipo_mult = archivo_guardado

            cursor.execute(
                "SELECT id_tipo_multimedia FROM tipo_multimedia WHERE nombre = %s",
                (tipo_mult,),
            )
            tm_row = cursor.fetchone()
            if tm_row is None:
                raise RuntimeError(f"Tipo multimedia '{tipo_mult}' no encontrado en catálogo.")

            marcar_portada = es_portada and tipo_mult == "Imagen"
            if marcar_portada:
                cursor.execute(
                    """
                    UPDATE multimedia_oportunidad
                    SET es_portada = FALSE
                    WHERE id_oportunidad = %s
                      AND es_portada = TRUE
                    """,
                    (id_oportunidad,),
                )

            cursor.execute(
                """
                INSERT INTO multimedia_oportunidad (
                    id_oportunidad,
                    id_tipo_multimedia,
                    url_archivo,
                    titulo_descriptivo,
                    es_portada
                )
                VALUES (%s, %s, %s, %s, %s)
                """,
                (
                    id_oportunidad,
                    tm_row["id_tipo_multimedia"],
                    url_archivo,
                    titulo_descriptivo or oportunidad["titulo"],
                    marcar_portada,
                ),
            )
        flash("Archivo subido correctamente.", "success")
    except ValueError as exc:
        flash(str(exc), "warning")
    except (psycopg2.Error, RuntimeError) as exc:
        if archivo_guardado is not None:
            _eliminar_archivo_local(archivo_guardado[0])
        msg = _extraer_mensaje_pg(exc) if isinstance(exc, psycopg2.Error) else str(exc)
        flash(f"No se pudo subir el archivo: {msg}", "danger")

    return redirect(url_for("admin.editar_oportunidad", id_oportunidad=id_oportunidad))


@admin_bp.post("/multimedia/<int:id_multimedia>/portada")
@_admin_requerido
def marcar_portada(admin, id_multimedia: int):
    with _database_cursor() as cursor:
        cursor.execute(
            """
            SELECT m.id_oportunidad, tm.nombre AS tipo_multimedia
            FROM multimedia_oportunidad AS m
            JOIN tipo_multimedia AS tm
              ON tm.id_tipo_multimedia = m.id_tipo_multimedia
            WHERE m.id_multimedia = %s
            """,
            (id_multimedia,),
        )
        item = cursor.fetchone()
        if item is None:
            flash("Archivo multimedia no encontrado.", "danger")
            return redirect(url_for("admin.panel"))

        id_oportunidad = item["id_oportunidad"]
        if _obtener_oportunidad_admin(cursor, id_oportunidad, admin) is None:
            flash("No tienes permisos sobre esta oportunidad.", "danger")
            return redirect(url_for("admin.panel"))

        if item["tipo_multimedia"] != "Imagen":
            flash("Solo una imagen puede marcarse como portada.", "warning")
            return redirect(url_for("admin.editar_oportunidad", id_oportunidad=id_oportunidad))

        cursor.execute(
            """
            UPDATE multimedia_oportunidad
            SET es_portada = FALSE
            WHERE id_oportunidad = %s
              AND es_portada = TRUE
            """,
            (id_oportunidad,),
        )
        cursor.execute(
            "UPDATE multimedia_oportunidad SET es_portada = TRUE WHERE id_multimedia = %s",
            (id_multimedia,),
        )

    flash("Imagen de portada actualizada.", "success")
    return redirect(url_for("admin.editar_oportunidad", id_oportunidad=id_oportunidad))


@admin_bp.post("/multimedia/<int:id_multimedia>/eliminar")
@_admin_requerido
def eliminar_multimedia(admin, id_multimedia: int):
    with _database_cursor() as cursor:
        cursor.execute(
            "SELECT id_oportunidad, url_archivo FROM multimedia_oportunidad WHERE id_multimedia = %s",
            (id_multimedia,),
        )
        item = cursor.fetchone()
        if item is None:
            flash("Archivo multimedia no encontrado.", "danger")
            return redirect(url_for("admin.panel"))

        id_oportunidad = item["id_oportunidad"]
        if _obtener_oportunidad_admin(cursor, id_oportunidad, admin) is None:
            flash("No tienes permisos sobre esta oportunidad.", "danger")
            return redirect(url_for("admin.panel"))

        cursor.execute("DELETE FROM multimedia_oportunidad WHERE id_multimedia = %s", (id_multimedia,))

    _eliminar_archivo_local(item["url_archivo"])
    flash("Archivo eliminado.", "info")
    return redirect(url_for("admin.editar_oportunidad", id_oportunidad=id_oportunidad))


@admin_bp.post("/interacciones/<int:id_interaccion>/estado")
@_admin_requerido
def actualizar_estado_postulacion(admin, id_interaccion: int):
    nuevo_estado = request.form.get("estado", "").strip()
    if not nuevo_estado or nuevo_estado.lower() == "favorito":
        flash("Selecciona un estado de revisión válido.", "warning")
        return redirect(url_for("admin.panel"))

    try:
        with _database_cursor() as cursor:
            cursor.execute(
                """
                SELECT it.id_oportunidad
                FROM interaccion AS it
                WHERE it.id_interaccion = %s
                """,
                (id_interaccion,),
            )
            interaccion = cursor.fetchone()
            if interaccion is None or _obtener_oportunidad_admin(cursor, interaccion["id_oportunidad"], admin) is None:
                flash("Postulación no encontrada o sin permisos.", "danger")
                return redirect(url_for("admin.panel"))

            cursor.execute(
                "SELECT id_estado FROM estado_interaccion WHERE nombre = %s",
                (nuevo_estado,),
            )
            estado_row = cursor.fetchone()
            if estado_row is None:
                flash("El estado seleccionado no existe en el catálogo.", "danger")
                return redirect(url_for("admin.panel"))

            cursor.execute(
                """
                UPDATE interaccion
                SET id_estado = %s,
                    fecha_accion = CURRENT_TIMESTAMP
                WHERE id_interaccion = %s
                """,
                (estado_row["id_estado"], id_interaccion),
            )
        flash(f"Estado de postulación actualizado a '{nuevo_estado}'.", "success")
    except psycopg2.Error as exc:
        flash(f"No se pudo cambiar el estado: {_extraer_mensaje_pg(exc)}", "danger")

    return redirect(url_for("admin.panel"))
