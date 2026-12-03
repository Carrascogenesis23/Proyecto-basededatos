BEGIN;

CREATE TABLE superadministrador (
    id_superadmin   INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    correo          VARCHAR(120) NOT NULL,
    password_hash   VARCHAR(255) NOT NULL,
    activo          BOOLEAN NOT NULL DEFAULT TRUE,
    fecha_registro  TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE UNIQUE INDEX uq_superadministrador_correo_ci
    ON superadministrador (LOWER(correo));

CREATE TABLE solicitud_institucion (
    id_solicitud          INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    nombre_institucion    VARCHAR(200) NOT NULL,
    id_pais               INT NOT NULL REFERENCES pais(id_pais),
    sitio_web             VARCHAR(255) NOT NULL,
    nombre_contacto       VARCHAR(100) NOT NULL,
    cargo_contacto        VARCHAR(100) NOT NULL,
    correo_contacto       VARCHAR(120) NOT NULL,
    telefono_contacto     VARCHAR(40),
    motivo                VARCHAR(1000) NOT NULL,
    archivo_autorizacion  VARCHAR(100),
    estado                VARCHAR(12) NOT NULL DEFAULT 'pendiente'
                          CHECK (estado IN ('pendiente', 'aprobada', 'rechazada')),
    fecha_solicitud       TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    id_superadmin_revisor INT REFERENCES superadministrador(id_superadmin),
    fecha_revision        TIMESTAMP,
    id_institucion_creada INT REFERENCES institucion(id_institucion),
    notas_revision        VARCHAR(1000),
    CHECK (
        (estado = 'pendiente'
            AND archivo_autorizacion IS NOT NULL
            AND id_superadmin_revisor IS NULL
            AND fecha_revision IS NULL
            AND id_institucion_creada IS NULL)
        OR
        (estado = 'aprobada'
            AND archivo_autorizacion IS NULL
            AND id_superadmin_revisor IS NOT NULL
            AND fecha_revision IS NOT NULL
            AND id_institucion_creada IS NOT NULL)
        OR
        (estado = 'rechazada'
            AND archivo_autorizacion IS NULL
            AND id_superadmin_revisor IS NOT NULL
            AND fecha_revision IS NOT NULL
            AND id_institucion_creada IS NULL)
    )
);
CREATE UNIQUE INDEX uq_solicitud_institucion_pendiente
    ON solicitud_institucion (LOWER(nombre_institucion), id_pais)
    WHERE estado = 'pendiente';
CREATE INDEX idx_solicitud_institucion_estado_fecha
    ON solicitud_institucion (estado, fecha_solicitud DESC);

CREATE TABLE auditoria_solicitud_institucion (
    id_auditoria   INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_solicitud   INT NOT NULL REFERENCES solicitud_institucion(id_solicitud),
    id_superadmin  INT NOT NULL REFERENCES superadministrador(id_superadmin),
    evento         VARCHAR(30) NOT NULL
                   CHECK (evento IN ('documento_descargado', 'aprobada', 'rechazada')),
    detalle        VARCHAR(1000),
    fecha_evento   TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX idx_auditoria_solicitud_fecha
    ON auditoria_solicitud_institucion (id_solicitud, fecha_evento DESC);

COMMIT;
