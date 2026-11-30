# Panel Administrativo (Representantes Universitarios)

Este documento resume los componentes agregados para la gestión administrativa de becas, intercambios, multimedia y revisión de postulaciones.

## Archivos añadidos y modificados

- `routes_admin.py`: Blueprint `admin` (`/admin`) con autenticación institucional, CRUD de oportunidades, gestión de multimedia local y cambio de estado de postulaciones.
- `app.py`: registro de `admin_bp` y límite de subida de archivos (`MAX_CONTENT_LENGTH = 10 MB`).
- `templates/base.html`: enlaces de acceso y cierre de sesión administrativo en la barra de navegación.
- `templates/admin_login.html`: inicio de sesión de administradores.
- `templates/admin_registro.html`: registro de nuevos administradores universitarios.
- `templates/admin_panel.html`: listado de oportunidades de la institución y tabla de postulaciones recientes.
- `templates/admin_oportunidad_form.html`: formulario de creación/edición de becas e intercambios y gestión de archivos en `static/uploads/`.
- `static/uploads/.gitkeep`: mantiene el directorio de almacenamiento local para imágenes y folletos PDF.

## Integración con la base de datos (`Script.sql`)

1. **Sesiones institucionales:**
   - El registro llama a `registrar_admin_universidad(...)` almacenando el hash generado con `werkzeug.security.generate_password_hash`.
   - El inicio de sesión valida `password_hash` con `check_password_hash` y exige `administrador_universidad.activo = TRUE`.
   - *Nota:* el administrador de ejemplo en `Datos_becas.sql` (`movilidad@unah.edu.hn`) tiene un hash ficticio de desarrollo, por lo que para pruebas locales conviene registrar una cuenta desde `/admin/registro`.
2. **Transacciones y triggers diferidos:**
   - Al crear o editar una oportunidad, las operaciones sobre `oportunidad` y `beca` o `intercambio` se ejecutan dentro de la misma transacción para cumplir con el trigger diferido `validar_detalle_oportunidad()`.
3. **Aislamiento por institución:**
   - Las becas publicadas quedan asociadas a la institución del administrador (`id_institucion_destino`).
   - Los intercambios publicados toman la institución del administrador como universidad de origen (`id_universidad_origen`).
4. **Multimedia y portada única:**
   - Los archivos permitidos (`png`, `jpg`, `jpeg`, `webp`, `gif`, `pdf`) se guardan en `static/uploads/` y su ruta `/static/uploads/<archivo>` se registra en `multimedia_oportunidad`.
   - Antes de marcar una nueva imagen como `es_portada = TRUE`, se desmarca la portada anterior dentro de la misma transacción para respetar el índice único `uq_multimedia_una_portada_por_oportunidad`.
5. **Postulaciones y cupos:**
   - Desde `/admin/` se puede actualizar el estado de una interacción (`Postulado`, `En revision`, `aceptado`, `rechazado`) sin modificar `cupos_disponibles` directamente, delegando la reserva y devolución de cupos a los triggers de PostgreSQL.
