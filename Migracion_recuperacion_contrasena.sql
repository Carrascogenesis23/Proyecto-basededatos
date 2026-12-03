ALTER TABLE estudiante
    ADD COLUMN IF NOT EXISTS password_hash VARCHAR(255);

CREATE TABLE IF NOT EXISTS token_recuperacion_contrasena (
    id_recuperacion BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    token_hash      CHAR(64) NOT NULL UNIQUE
                    CHECK (token_hash ~ '^[0-9a-f]{64}$'),
    tipo_cuenta     VARCHAR(24) NOT NULL
                    CHECK (tipo_cuenta IN ('estudiante', 'administrador', 'superadministrador')),
    id_estudiante   INT REFERENCES estudiante(id_estudiante) ON DELETE CASCADE,
    id_admin        INT REFERENCES administrador_universidad(id_admin) ON DELETE CASCADE,
    id_superadmin   INT REFERENCES superadministrador(id_superadmin) ON DELETE CASCADE,
    creada_en       TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    expira_en       TIMESTAMP NOT NULL,
    usada_en        TIMESTAMP,
    CHECK (expira_en > creada_en),
    CHECK (
        (tipo_cuenta = 'estudiante'
            AND id_estudiante IS NOT NULL
            AND id_admin IS NULL
            AND id_superadmin IS NULL)
        OR
        (tipo_cuenta = 'administrador'
            AND id_estudiante IS NULL
            AND id_admin IS NOT NULL
            AND id_superadmin IS NULL)
        OR
        (tipo_cuenta = 'superadministrador'
            AND id_estudiante IS NULL
            AND id_admin IS NULL
            AND id_superadmin IS NOT NULL)
    )
);

DROP INDEX IF EXISTS idx_token_recuperacion_estudiante;
DROP INDEX IF EXISTS idx_token_recuperacion_admin;
DROP INDEX IF EXISTS idx_token_recuperacion_superadmin;

CREATE UNIQUE INDEX IF NOT EXISTS uq_token_recuperacion_estudiante_pendiente
    ON token_recuperacion_contrasena(id_estudiante)
    WHERE usada_en IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS uq_token_recuperacion_admin_pendiente
    ON token_recuperacion_contrasena(id_admin)
    WHERE usada_en IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS uq_token_recuperacion_superadmin_pendiente
    ON token_recuperacion_contrasena(id_superadmin)
    WHERE usada_en IS NULL;
