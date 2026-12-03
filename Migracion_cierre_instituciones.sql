BEGIN;

ALTER TABLE institucion
    ADD COLUMN IF NOT EXISTS activa BOOLEAN NOT NULL DEFAULT TRUE;

CREATE UNIQUE INDEX IF NOT EXISTS uq_admin_id_institution
    ON administrador_universidad(id_admin, id_institucion);

CREATE TABLE IF NOT EXISTS solicitud_cierre_institucion (
    id_solicitud_cierre INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_institucion       INT NOT NULL,
    id_admin_solicitante INT NOT NULL,
    motivo               VARCHAR(1000) NOT NULL,
    estado               VARCHAR(12) NOT NULL DEFAULT 'pendiente'
                         CHECK (estado IN ('pendiente', 'aprobada', 'rechazada')),
    fecha_solicitud      TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    id_superadmin_revisor INT REFERENCES superadministrador(id_superadmin),
    fecha_revision       TIMESTAMP,
    notas_revision       VARCHAR(1000),
    CHECK (length(trim(motivo)) > 0),
    CHECK (
        (estado = 'pendiente'
            AND id_superadmin_revisor IS NULL
            AND fecha_revision IS NULL)
        OR
        (estado IN ('aprobada', 'rechazada')
            AND id_superadmin_revisor IS NOT NULL
            AND fecha_revision IS NOT NULL)
    ),
    FOREIGN KEY (id_admin_solicitante, id_institucion)
        REFERENCES administrador_universidad(id_admin, id_institucion)
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_solicitud_cierre_institucion_pendiente
    ON solicitud_cierre_institucion(id_institucion)
    WHERE estado = 'pendiente';
CREATE INDEX IF NOT EXISTS idx_solicitud_cierre_estado_fecha
    ON solicitud_cierre_institucion(estado, fecha_solicitud DESC);

CREATE OR REPLACE FUNCTION registrar_estudiante(
    p_nombre1 VARCHAR,
    p_nombre2 VARCHAR,
    p_apellido1 VARCHAR,
    p_apellido2 VARCHAR,
    p_correo VARCHAR,
    p_id_universidad INT,
    p_id_carrera INT,
    p_id_nivel INT,
    p_indice NUMERIC,
    p_password_hash VARCHAR
)
RETURNS INT AS $$
DECLARE
    v_id_usuario INT;
BEGIN
    PERFORM 1
    FROM institucion
    WHERE id_institucion = p_id_universidad
      AND activa = TRUE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'No se puede registrar un estudiante en una institución inactiva.'
            USING ERRCODE = '23514';
    END IF;

    INSERT INTO usuario (nombre1, nombre2, apellido1, apellido2, correo, id_universidad_de_origen)
    VALUES (p_nombre1, p_nombre2, p_apellido1, p_apellido2, p_correo, p_id_universidad)
    RETURNING id_usuario INTO v_id_usuario;

    INSERT INTO estudiante (id_carrera, id_nivel, indice_academico, password_hash, id_usuario)
    VALUES (p_id_carrera, p_id_nivel, p_indice, p_password_hash, v_id_usuario);

    RETURN v_id_usuario;
END;
$$ LANGUAGE plpgsql;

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
    JOIN institucion AS i
      ON i.id_institucion = ia.id_institucion
     AND i.activa = TRUE
    WHERE ia.id_invitacion = NEW.id_invitacion
      AND ia.id_institucion = NEW.id_institucion
      AND lower(ia.correo) = lower(u.correo)
      AND ia.usada_en IS NULL
      AND ia.revocada_en IS NULL
      AND ia.expira_en > CURRENT_TIMESTAMP
    FOR UPDATE OF ia;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'La invitación administrativa es inválida, vencida, usada, revocada o corresponde a una institución inactiva.'
            USING ERRCODE = '23514';
    END IF;

    UPDATE invitacion_administrador
    SET usada_en = CURRENT_TIMESTAMP
    WHERE id_invitacion = v_id_invitacion;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION validar_interaccion_postulacion()
RETURNS TRIGGER AS $$
DECLARE
    v_indice NUMERIC(5,2);
    v_universidad_estudiante INT;
    v_tipo_oportunidad VARCHAR(30);
    v_indice_minimo NUMERIC(5,2);
    v_universidad_origen INT;
    v_instituciones_activas BOOLEAN;
BEGIN
    SELECT destino.activa
           AND (intercambio.id_oportunidad IS NULL OR origen.activa)
    INTO v_instituciones_activas
    FROM oportunidad AS o
    JOIN institucion AS destino
      ON destino.id_institucion = o.id_institucion_destino
    LEFT JOIN intercambio
      ON intercambio.id_oportunidad = o.id_oportunidad
    LEFT JOIN institucion AS origen
      ON origen.id_institucion = intercambio.id_universidad_origen
    WHERE o.id_oportunidad = NEW.id_oportunidad;

    IF NOT FOUND OR NOT COALESCE(v_instituciones_activas, FALSE) THEN
        RAISE EXCEPTION 'La oportunidad pertenece a una institución inactiva.'
            USING ERRCODE = '23514';
    END IF;

    IF NOT estado_reserva_cupo(NEW.id_estado) THEN
        RETURN NEW;
    END IF;

    SELECT e.indice_academico, u.id_universidad_de_origen
    INTO v_indice, v_universidad_estudiante
    FROM estudiante AS e
    JOIN usuario AS u
      ON u.id_usuario = e.id_usuario
    WHERE e.id_estudiante = NEW.id_estudiante;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'No se encontró el perfil del estudiante %.', NEW.id_estudiante
            USING ERRCODE = '23514';
    END IF;

    SELECT t.nombre, b.indice_minimo, i.id_universidad_origen
    INTO v_tipo_oportunidad, v_indice_minimo, v_universidad_origen
    FROM oportunidad AS o
    JOIN tipo_oportunidad AS t
      ON t.id_tipo_oportunidad = o.id_tipo_oportunidad
    LEFT JOIN beca AS b
      ON b.id_oportunidad = o.id_oportunidad
    LEFT JOIN intercambio AS i
      ON i.id_oportunidad = o.id_oportunidad
    WHERE o.id_oportunidad = NEW.id_oportunidad;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'No se encontró la oportunidad %.', NEW.id_oportunidad
            USING ERRCODE = '23514';
    END IF;

    IF v_tipo_oportunidad = 'Beca' THEN
        IF v_indice_minimo IS NULL OR v_indice < v_indice_minimo THEN
            RAISE EXCEPTION
                'El índice académico (%) no alcanza el mínimo requerido (%) para esta beca.',
                v_indice, v_indice_minimo
                USING ERRCODE = '23514';
        END IF;
    ELSIF v_tipo_oportunidad = 'Intercambio' THEN
        IF v_universidad_origen IS NULL
           OR v_universidad_estudiante <> v_universidad_origen THEN
            RAISE EXCEPTION
                'El intercambio no está disponible para la universidad de origen del estudiante.'
                USING ERRCODE = '23514';
        END IF;
    ELSE
        RAISE EXCEPTION
            'No se permiten postulaciones para este tipo de oportunidad.'
            USING ERRCODE = '23514';
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE VIEW vw_becas_disponibles AS
SELECT
    o.id_oportunidad,
    o.titulo,
    o.descripcion,
    o.fecha_limite,
    i.nombre AS institucion_destino,
    p.id_pais,
    p.nombre AS pais_destino,
    n.id_nivel,
    n.nombre AS nivel_academico,
    c.nombre AS carrera,
    b.indice_minimo,
    tb.id_tipo_beca,
    tb.nombre AS tipo_beca,
    (
        SELECT m.url_archivo
        FROM multimedia_oportunidad AS m
        JOIN tipo_multimedia AS tm
          ON tm.id_tipo_multimedia = m.id_tipo_multimedia
        WHERE m.id_oportunidad = o.id_oportunidad
          AND m.es_portada = TRUE
          AND tm.nombre = 'Imagen'
        ORDER BY m.fecha_subida DESC, m.id_multimedia DESC
        LIMIT 1
    ) AS portada_url
FROM oportunidad AS o
JOIN tipo_oportunidad AS to_tipo
  ON to_tipo.id_tipo_oportunidad = o.id_tipo_oportunidad
JOIN beca AS b
  ON b.id_oportunidad = o.id_oportunidad
JOIN tipo_beca AS tb
  ON tb.id_tipo_beca = b.id_tipo_beca
JOIN institucion AS i
  ON i.id_institucion = o.id_institucion_destino
JOIN pais AS p
  ON p.id_pais = i.id_pais
JOIN nivel_academico AS n
  ON n.id_nivel = o.id_nivel
LEFT JOIN carrera AS c
  ON c.id_carrera = o.id_carrera
WHERE to_tipo.nombre = 'Beca'
  AND i.activa = TRUE
  AND (o.fecha_limite IS NULL OR o.fecha_limite >= CURRENT_DATE);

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
  AND origen.activa = TRUE
  AND destino.activa = TRUE
  AND (o.fecha_limite IS NULL OR o.fecha_limite >= CURRENT_DATE)
  AND intercambio.cupos_disponibles > 0;

COMMIT;
