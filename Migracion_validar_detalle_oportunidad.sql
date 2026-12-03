BEGIN;

CREATE OR REPLACE FUNCTION validar_detalle_oportunidad()
RETURNS TRIGGER AS $$
DECLARE
    v_ids INT[];
    v_id INT;
    v_tipo VARCHAR(30);
    v_tiene_beca BOOLEAN;
    v_tiene_intercambio BOOLEAN;
BEGIN
    IF TG_OP = 'INSERT' THEN
        v_ids := ARRAY[NEW.id_oportunidad];
    ELSIF TG_OP = 'DELETE' THEN
        v_ids := ARRAY[OLD.id_oportunidad];
    ELSE
        v_ids := ARRAY[OLD.id_oportunidad, NEW.id_oportunidad];
    END IF;

    FOREACH v_id IN ARRAY v_ids LOOP
        SELECT t.nombre
        INTO v_tipo
        FROM oportunidad AS o
        JOIN tipo_oportunidad AS t
          ON t.id_tipo_oportunidad = o.id_tipo_oportunidad
        WHERE o.id_oportunidad = v_id;

        IF NOT FOUND THEN
            CONTINUE;
        END IF;

        SELECT EXISTS (
            SELECT 1 FROM beca WHERE id_oportunidad = v_id
        )
        INTO v_tiene_beca;

        SELECT EXISTS (
            SELECT 1 FROM intercambio WHERE id_oportunidad = v_id
        )
        INTO v_tiene_intercambio;

        IF (v_tipo = 'Beca') IS DISTINCT FROM v_tiene_beca THEN
            RAISE EXCEPTION
                'La oportunidad % debe tener exactamente el detalle correspondiente al tipo Beca.',
                v_id
                USING ERRCODE = '23514';
        END IF;

        IF (v_tipo = 'Intercambio') IS DISTINCT FROM v_tiene_intercambio THEN
            RAISE EXCEPTION
                'La oportunidad % debe tener exactamente el detalle correspondiente al tipo Intercambio.',
                v_id
                USING ERRCODE = '23514';
        END IF;
    END LOOP;

    RETURN NULL;
END;
$$ LANGUAGE plpgsql;

COMMIT;
