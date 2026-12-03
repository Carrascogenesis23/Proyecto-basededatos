BEGIN;

DROP FUNCTION IF EXISTS registrar_admin_universidad(
    VARCHAR, VARCHAR, VARCHAR, VARCHAR, VARCHAR, INT, VARCHAR
);

CREATE TABLE IF NOT EXISTS invitacion_administrador (
    id_invitacion INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_institucion INT NOT NULL REFERENCES institucion(id_institucion),
    correo         VARCHAR(120) NOT NULL,
    token_hash     CHAR(64) NOT NULL UNIQUE,
    creada_en      TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    expira_en      TIMESTAMP NOT NULL,
    usada_en       TIMESTAMP,
    revocada_en    TIMESTAMP,
    UNIQUE (id_invitacion, id_institucion),
    CHECK (expira_en > creada_en),
    CHECK (usada_en IS NULL OR revocada_en IS NULL)
);

ALTER TABLE usuario
    ADD CONSTRAINT uq_usuario_id_institucion UNIQUE (id_usuario, id_universidad_de_origen);

ALTER TABLE administrador_universidad
    ADD COLUMN id_institucion INT REFERENCES institucion(id_institucion),
    ADD COLUMN id_invitacion INT;

UPDATE administrador_universidad AS a
SET id_institucion = u.id_universidad_de_origen
FROM usuario AS u
WHERE u.id_usuario = a.id_usuario;

INSERT INTO invitacion_administrador (
    id_institucion, correo, token_hash, creada_en, expira_en, usada_en
)
SELECT
    u.id_universidad_de_origen,
    u.correo,
    repeat(md5('legacy-admin:' || a.id_admin::text), 2),
    CURRENT_TIMESTAMP,
    CURRENT_TIMESTAMP + INTERVAL '1 day',
    CURRENT_TIMESTAMP
FROM administrador_universidad AS a
JOIN usuario AS u
  ON u.id_usuario = a.id_usuario
WHERE a.id_invitacion IS NULL
ON CONFLICT (token_hash) DO NOTHING;

UPDATE administrador_universidad AS a
SET id_invitacion = ia.id_invitacion
FROM invitacion_administrador AS ia
JOIN usuario AS u
  ON lower(u.correo) = lower(ia.correo)
WHERE a.id_invitacion IS NULL
  AND ia.usada_en IS NOT NULL
  AND ia.token_hash = repeat(md5('legacy-admin:' || a.id_admin::text), 2)
  AND u.id_usuario = a.id_usuario;

ALTER TABLE administrador_universidad
    ALTER COLUMN id_institucion SET NOT NULL,
    ALTER COLUMN id_invitacion SET NOT NULL,
    ADD CONSTRAINT fk_admin_usuario_institucion
        FOREIGN KEY (id_usuario, id_institucion)
        REFERENCES usuario(id_usuario, id_universidad_de_origen),
    ADD CONSTRAINT fk_admin_invitacion_institucion
        FOREIGN KEY (id_invitacion, id_institucion)
        REFERENCES invitacion_administrador(id_invitacion, id_institucion),
    ADD CONSTRAINT uq_admin_invitacion UNIQUE (id_invitacion);

DO $$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM administrador_universidad
        WHERE activo = TRUE
        GROUP BY id_institucion
        HAVING COUNT(*) > 1
    ) THEN
        RAISE EXCEPTION
            'Hay universidades con más de un administrador activo. Desactiva los duplicados elegidos antes de aplicar esta migración.';
    END IF;
END;
$$;

CREATE UNIQUE INDEX uq_admin_activo_por_institucion
    ON administrador_universidad(id_institucion)
    WHERE activo = TRUE;

CREATE UNIQUE INDEX uq_invitacion_pendiente_por_institucion
    ON invitacion_administrador(id_institucion)
    WHERE usada_en IS NULL AND revocada_en IS NULL;

ALTER TABLE multimedia_oportunidad
    ADD COLUMN tamano_bytes BIGINT NOT NULL DEFAULT 0,
    ADD CONSTRAINT ck_multimedia_tamano_bytes
        CHECK (tamano_bytes BETWEEN 0 AND 10000000);

CREATE OR REPLACE FUNCTION consumir_invitacion_administrador()
RETURNS TRIGGER AS $$
DECLARE
    v_id_invitacion INT;
BEGIN
    SELECT ia.id_invitacion
    INTO v_id_invitacion
    FROM invitacion_administrador AS ia
    JOIN usuario AS u
      ON u.id_usuario = NEW.id_usuario
    WHERE ia.id_invitacion = NEW.id_invitacion
      AND ia.id_institucion = NEW.id_institucion
      AND lower(ia.correo) = lower(u.correo)
      AND ia.usada_en IS NULL
      AND ia.revocada_en IS NULL
      AND ia.expira_en > CURRENT_TIMESTAMP
    FOR UPDATE OF ia;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'La invitación administrativa es inválida, vencida, usada o no corresponde a esta cuenta.'
            USING ERRCODE = '23514';
    END IF;

    UPDATE invitacion_administrador
    SET usada_en = CURRENT_TIMESTAMP
    WHERE id_invitacion = v_id_invitacion;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_consumir_invitacion_administrador ON administrador_universidad;
CREATE TRIGGER trg_consumir_invitacion_administrador
BEFORE INSERT ON administrador_universidad
FOR EACH ROW EXECUTE FUNCTION consumir_invitacion_administrador();

CREATE OR REPLACE FUNCTION reasignar_oportunidades_al_transferir_admin()
RETURNS TRIGGER AS $$
BEGIN
    UPDATE oportunidad AS o
    SET id_admin_publicador = NEW.id_admin
    WHERE (
        (
            o.id_admin_publicador IS NULL
            AND (
                (
                    EXISTS (
                        SELECT 1
                        FROM tipo_oportunidad AS tipo
                        WHERE tipo.id_tipo_oportunidad = o.id_tipo_oportunidad
                          AND tipo.nombre = 'Beca'
                    )
                    AND o.id_institucion_destino = NEW.id_institucion
                )
                OR EXISTS (
                    SELECT 1
                    FROM intercambio AS inc
                    WHERE inc.id_oportunidad = o.id_oportunidad
                      AND inc.id_universidad_origen = NEW.id_institucion
                )
            )
        )
        OR (
            o.id_admin_publicador IS NOT NULL
            AND EXISTS (
                SELECT 1
                FROM administrador_universidad AS anterior
                WHERE anterior.id_institucion = NEW.id_institucion
                  AND anterior.activo = FALSE
                  AND anterior.id_admin <> NEW.id_admin
                  AND anterior.id_admin = o.id_admin_publicador
            )
        )
    );

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_reasignar_oportunidades_al_transferir_admin ON administrador_universidad;
CREATE TRIGGER trg_reasignar_oportunidades_al_transferir_admin
AFTER INSERT ON administrador_universidad
FOR EACH ROW EXECUTE FUNCTION reasignar_oportunidades_al_transferir_admin();

CREATE OR REPLACE FUNCTION validar_cuotas_multimedia()
RETURNS TRIGGER AS $$
DECLARE
    v_id_excluido INT;
    v_id_bloqueo INT;
    v_tipo VARCHAR(30);
    v_cantidad INT;
    v_total_bytes BIGINT;
BEGIN
    v_id_excluido := NULL;
    IF TG_OP = 'UPDATE' THEN
        v_id_excluido := OLD.id_multimedia;
    END IF;

    IF TG_OP = 'UPDATE' AND OLD.id_oportunidad <> NEW.id_oportunidad THEN
        FOR v_id_bloqueo IN
            SELECT o.id_oportunidad
            FROM oportunidad AS o
            WHERE o.id_oportunidad IN (OLD.id_oportunidad, NEW.id_oportunidad)
            ORDER BY o.id_oportunidad
            FOR UPDATE
        LOOP
            NULL;
        END LOOP;
    ELSE
        PERFORM 1
        FROM oportunidad
        WHERE id_oportunidad = NEW.id_oportunidad
        FOR UPDATE;
    END IF;

    SELECT nombre
    INTO v_tipo
    FROM tipo_multimedia
    WHERE id_tipo_multimedia = NEW.id_tipo_multimedia;

    IF v_tipo IS NULL OR v_tipo NOT IN ('Imagen', 'Video', 'PDF') THEN
        RAISE EXCEPTION 'Tipo multimedia no soportado por las cuotas.'
            USING ERRCODE = '23514';
    END IF;

    IF NEW.es_portada AND v_tipo <> 'Imagen' THEN
        RAISE EXCEPTION 'Solo una imagen puede ser portada.'
            USING ERRCODE = '23514';
    END IF;

    IF v_tipo = 'Video' THEN
        IF NEW.tamano_bytes <> 0
           OR NEW.es_portada
           OR NEW.url_archivo !~ '^https://www\.youtube-nocookie\.com/embed/[A-Za-z0-9_-]{11}$' THEN
            RAISE EXCEPTION 'El video debe ser un enlace de YouTube válido, externo y sin portada.'
                USING ERRCODE = '23514';
        END IF;
    ELSIF NEW.tamano_bytes < 0 OR NEW.tamano_bytes > 10000000
       OR (
           NEW.url_archivo LIKE '/static/uploads/%'
           AND NEW.tamano_bytes = 0
       ) THEN
        RAISE EXCEPTION 'Cada archivo local de imagen o PDF debe medir entre 1 byte y 10 MB.'
            USING ERRCODE = '23514';
    END IF;

    IF v_tipo = 'Imagen' THEN
        SELECT COUNT(*)
        INTO v_cantidad
        FROM multimedia_oportunidad AS m
        JOIN tipo_multimedia AS t
          ON t.id_tipo_multimedia = m.id_tipo_multimedia
        WHERE m.id_oportunidad = NEW.id_oportunidad
          AND t.nombre = 'Imagen'
          AND (v_id_excluido IS NULL OR m.id_multimedia <> v_id_excluido);

        IF v_cantidad >= 10 THEN
            RAISE EXCEPTION 'Cada oportunidad admite como máximo 10 imágenes.'
                USING ERRCODE = '23514';
        END IF;
    ELSIF v_tipo = 'Video' THEN
        SELECT COUNT(*)
        INTO v_cantidad
        FROM multimedia_oportunidad AS m
        JOIN tipo_multimedia AS t
          ON t.id_tipo_multimedia = m.id_tipo_multimedia
        WHERE m.id_oportunidad = NEW.id_oportunidad
          AND t.nombre = 'Video'
          AND (v_id_excluido IS NULL OR m.id_multimedia <> v_id_excluido);

        IF v_cantidad >= 5 THEN
            RAISE EXCEPTION 'Cada oportunidad admite como máximo 5 videos de YouTube.'
                USING ERRCODE = '23514';
        END IF;
    END IF;

    IF v_tipo IN ('Imagen', 'PDF') THEN
        SELECT COALESCE(SUM(m.tamano_bytes), 0)
        INTO v_total_bytes
        FROM multimedia_oportunidad AS m
        JOIN tipo_multimedia AS t
          ON t.id_tipo_multimedia = m.id_tipo_multimedia
        WHERE m.id_oportunidad = NEW.id_oportunidad
          AND t.nombre IN ('Imagen', 'PDF')
          AND (v_id_excluido IS NULL OR m.id_multimedia <> v_id_excluido);

        IF v_total_bytes + NEW.tamano_bytes > 50000000 THEN
            RAISE EXCEPTION 'El total de imágenes y PDF no puede superar 50 MB por oportunidad.'
                USING ERRCODE = '23514';
        END IF;
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_validar_cuotas_multimedia ON multimedia_oportunidad;
CREATE TRIGGER trg_validar_cuotas_multimedia
BEFORE INSERT OR UPDATE ON multimedia_oportunidad
FOR EACH ROW EXECUTE FUNCTION validar_cuotas_multimedia();

CREATE OR REPLACE VIEW vw_intercambios_disponibles AS
SELECT
    o.id_oportunidad,
    o.titulo,
    o.descripcion,
    o.fecha_limite,
    origen.id_institucion AS id_universidad_origen,
    origen.nombre AS universidad_origen,
    destino.id_institucion AS id_institucion_destino,
    destino.nombre AS institucion_destino,
    pais.id_pais,
    pais.nombre AS pais_destino,
    nivel.id_nivel,
    nivel.nombre AS nivel_academico,
    carrera.nombre AS carrera,
    modalidad.id_modalidad,
    modalidad.nombre AS modalidad,
    intercambio.cupos_disponibles,
    (
        SELECT multimedia.url_archivo
        FROM multimedia_oportunidad AS multimedia
        JOIN tipo_multimedia AS tipo
          ON tipo.id_tipo_multimedia = multimedia.id_tipo_multimedia
        WHERE multimedia.id_oportunidad = o.id_oportunidad
          AND multimedia.es_portada = TRUE
          AND tipo.nombre = 'Imagen'
        ORDER BY multimedia.fecha_subida DESC, multimedia.id_multimedia DESC
        LIMIT 1
    ) AS portada_url
FROM oportunidad AS o
JOIN tipo_oportunidad AS tipo_oportunidad
  ON tipo_oportunidad.id_tipo_oportunidad = o.id_tipo_oportunidad
JOIN intercambio
  ON intercambio.id_oportunidad = o.id_oportunidad
JOIN institucion AS origen
  ON origen.id_institucion = intercambio.id_universidad_origen
JOIN pais AS pais_origen
  ON pais_origen.id_pais = origen.id_pais
JOIN institucion AS destino
  ON destino.id_institucion = o.id_institucion_destino
JOIN pais
  ON pais.id_pais = destino.id_pais
JOIN nivel_academico AS nivel
  ON nivel.id_nivel = o.id_nivel
JOIN modalidad_intercambio AS modalidad
  ON modalidad.id_modalidad = intercambio.id_modalidad
LEFT JOIN carrera
  ON carrera.id_carrera = o.id_carrera
WHERE tipo_oportunidad.nombre = 'Intercambio'
  AND pais_origen.nombre = 'Honduras'
  AND pais.nombre <> 'Honduras'
  AND (o.fecha_limite IS NULL OR o.fecha_limite >= CURRENT_DATE)
  AND intercambio.cupos_disponibles > 0;

CREATE INDEX IF NOT EXISTS idx_oportunidad_admin ON oportunidad(id_admin_publicador);
CREATE INDEX IF NOT EXISTS idx_multimedia_oportunidad ON multimedia_oportunidad(id_oportunidad);
CREATE INDEX IF NOT EXISTS idx_multimedia_tipo ON multimedia_oportunidad(id_tipo_multimedia);
CREATE UNIQUE INDEX IF NOT EXISTS uq_multimedia_una_portada_por_oportunidad
    ON multimedia_oportunidad(id_oportunidad)
    WHERE es_portada = TRUE;

COMMIT;
