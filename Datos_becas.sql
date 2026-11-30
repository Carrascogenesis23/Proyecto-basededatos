insert into pais(nombre) values 
    ('Alemania'), ('Argentina'), ('Bélgica'), ('Brasil'), ('Chile'), ('China'),
    ('Colombia'), ('Corea del Sur'), ('Costa Rica'), ('Croacia'), ('Cuba'),
    ('Ecuador'), ('El Salvador'), ('Eslovaquia'), ('España'), ('Estados Unidos'),
    ('Francia'), ('Grecia'), ('Guatemala'), ('Honduras'), ('Italia'), ('Japón'),
    ('México'), ('Nicaragua'), ('Países Bajos'), ('Panamá'), ('Polonia'),
    ('Portugal'), ('República Dominicana'), ('Rumania'), ('Suiza'), ('Turquía'), ('Qatar')
on conflict(nombre) do nothing;

insert into nivel_academico(nombre) values 
    ('Pregrado'), ('postgrado'), ('Doctorado') 
on conflict (nombre) do nothing;

insert into tipo_beca(nombre) values 
    ('Completa'), ('Parcial'), ('Manutención')
on conflict (nombre) do nothing;

update beca as b
set id_tipo_beca = nueva.id_tipo_beca
from tipo_beca as anterior, tipo_beca as nueva
where b.id_tipo_beca = anterior.id_tipo_beca
  and anterior.nombre = 'Anual'
  and nueva.nombre = 'Completa';

  update beca as b
set id_tipo_beca = nueva.id_tipo_beca
from tipo_beca as anterior, tipo_beca as nueva
where b.id_tipo_beca = anterior.id_tipo_beca
  and anterior.nombre in ('Equidad social', 'talento')
  and nueva.nombre = 'Manutención';

delete from tipo_beca as anterior
where anterior.nombre in ('Anual', 'Equidad social', 'talento')
  and not exists (
      select 1
      from beca as b
      where b.id_tipo_beca = anterior.id_tipo_beca
  );

insert into estado_interaccion(nombre) values
   ('Favorito'), ('Postulado'), ('En revision'), ('aceptado'), ('rechazado')
on conflict (nombre) do nothing;

insert into modalidad_intercambio(nombre) values
     ('Semestral'), ('Anual'), ('Verano')
on conflict (nombre) do nothing;

insert into carrera (nombre) values
    ('Administración de Empresas'), ('Administración de Empresas Turísticas'),
    ('Arquitectura'), ('Comercio Internacional'), ('Comunicación Audiovisual y Publicitaria'),
    ('Contaduría Pública'), ('Derecho'), ('Diseño Gráfico'),
    ('Economía'), ('Enfermería'), ('Finanzas'), ('Física'),
    ('Gastronomía'), ('Ingeniería Ambiental'), ('Ingeniería Biomédica'),
    ('Ingeniería Civil'), ('Ingeniería Eléctrica Industrial'),
    ('Ingeniería en Sistemas Computacionales'), ('Ingeniería Industrial'),
    ('Ingeniería Mecánica Industrial'), ('Ingeniería Mecatrónica'),
    ('Ingeniería Química Industrial'), ('Lenguas Extranjeras'), ('Matemáticas'), ('Medicina'),
    ('Mercadotecnia'), ('Nutrición'), ('Odontología'), ('Pedagogía y Ciencias de la Educación'),
    ('Periodismo'), ('Psicología'), ('Química y Farmacia'), ('Relaciones Internacionales'),
    ('Trabajo Social')
on conflict (nombre) do nothing;

insert into tipo_multimedia (nombre) values
    ('Imagen'), ('Video'), ('PDF')
on conflict (nombre) do nothing;

insert into tipo_oportunidad (nombre) values
    ('Beca'), ('Intercambio'), ('Práctica profesional')
on conflict (nombre) do nothing;

insert into institucion(nombre, id_pais, logo_url) 
select v.nombre, pais.id_pais, null 
from (values 
    ('Universidad Nacional Autónoma de Honduras(UNAH)'),
    ('Universidad Pedagógica Nacional Francisco Morazán(UPNFM)'),
    ('Universidad Tecnológica Centroamericana(UNITEC)'),
    ('Universidad Católica de Honduras(UNICAH)'),
    ('Universidad José Cecilio del Valle(UJCV)'),
    ('Universidad Tecnológica de Honduras(UTH)')
) as v(nombre) 
cross join pais 
where pais.nombre = 'Honduras' 
on conflict (nombre, id_pais) do nothing;

insert into institucion (nombre, id_pais, logo_url)
select distinct v.nombre, p.id_pais, null
from (values
    ('Universidad Complutense de Madrid', 'España'),
    ('Universidad Nacional Autónoma de México (UNAM)', 'México'),
    ('Universidad Técnica de Múnich (TUM)', 'Alemania'),
    ('Universidad de Costa Rica (UCR)', 'Costa Rica'),
    ('Universidad de Málaga (UMA)', 'España'),
    ('Universidad de Valladolid (UVa)', 'España'),
    ('Universidad de Granada (UGR)', 'España'),
    ('Tecnológico de Monterrey', 'México'),
    ('Universidad Andrés Bello', 'Chile'),
    ('Universidad Europea (UE)', 'España'),
    ('Universidad Latinoamericana de Ciencia y Tecnología (ULACIT)', 'Costa Rica'),
    ('Universidad de Sevilla (US)', 'España'),
    ('Pontificia Universidad Javeriana', 'Colombia'),
    ('Universidad de Guadalajara (UdeG)', 'México'),
    ('Universidad Autónoma de Nuevo León (UANL)', 'México')
) as v(nombre, pais_nombre)
join pais p on p.nombre = v.pais_nombre
on conflict (nombre, id_pais) do nothing;

-- Usuarios de demostración:
-- Admin: movilidad@unah.edu.hn / admin123
-- Estudiantes: Maria.prueba@unah.hn y diego.alvarez@unitec.edu / estudiante123
do $$
begin
   if not exists (select 1 from usuario where correo = 'movilidad@unah.edu.hn') then
        perform registrar_admin_universidad(
            'Carlos',
            null,
            'Reyes',
            'Mendoza',
            'movilidad@unah.edu.hn',
            (select id_institucion from institucion where nombre = 'Universidad Nacional Autónoma de Honduras(UNAH)'),
            'scrypt:32768:8:1$RTbMz3jehNO0lcFt$b1571fd8ee8492a287d490f2486a9deb868326c5dab88a0a32451619d881d15c14b31050a6511d2573e2ee664ba3161bd393a08cf52086a3587d9b45069882ef'
        );
    end if;

    if not exists (select 1 from usuario where correo = 'Maria.prueba@unah.hn') then
        perform registrar_estudiante(
            'Maria', null, 'Reyes', 'Cruz',
            'Maria.prueba@unah.hn',
            (select id_institucion from institucion where nombre = 'Universidad Nacional Autónoma de Honduras(UNAH)'),
            (select id_carrera from carrera where nombre = 'Ingeniería en Sistemas Computacionales'),
            (select id_nivel from nivel_academico where nombre = 'Pregrado'),
            91.50,
            'scrypt:32768:8:1$CHHj2nb6J8Yyq9Ty$97c6a0b29fc67922a863eee7229cea65e2dd101a321eaad97fb9e3f3b5bfb45e57ab9d7d1123d9d2afee7dffff34a5f37e1347ac7eb855355048ae0f33ffcbbf'
        );
    end if;

    if not exists (select 1 from usuario where correo = 'diego.alvarez@unitec.edu') then
        perform registrar_estudiante(
            'Diego', null, 'Álvarez', 'Mejía',
            'diego.alvarez@unitec.edu',
            (select id_institucion from institucion where nombre = 'Universidad Tecnológica Centroamericana(UNITEC)'),
            (select id_carrera from carrera where nombre = 'Arquitectura'),
            (select id_nivel from nivel_academico where nombre = 'Pregrado'),
            86.00,
            'scrypt:32768:8:1$CHHj2nb6J8Yyq9Ty$97c6a0b29fc67922a863eee7229cea65e2dd101a321eaad97fb9e3f3b5bfb45e57ab9d7d1123d9d2afee7dffff34a5f37e1347ac7eb855355048ae0f33ffcbbf'
        );
    end if;
end $$;

do $$
declare
    v_tipo_beca_op int;
    v_tipo_imagen int;
    v_admin_id int;
    v_id_oportunidad int;
    rec record;
begin
    select id_tipo_oportunidad into v_tipo_beca_op from tipo_oportunidad where nombre = 'Beca';
    select id_tipo_multimedia into v_tipo_imagen from tipo_multimedia where nombre = 'Imagen';
    select a.id_admin into v_admin_id
    from administrador_universidad a
    join usuario u on a.id_usuario = u.id_usuario
    where u.correo = 'movilidad@unah.edu.hn';

    for rec in
        select *
        from (values
            (
                'Beca DAAD EPOS - Posgrado en Alemania (TUM)',
                'Programa de beca completa del Servicio Alemán de Intercambio Académico (DAAD) para cursar estudios de maestría en áreas STEM y desarrollo sostenible en Múnich. Incluye estipendio mensual, seguro médico y boletos aéreos.',
                date '2027-12-15',
                'Universidad Técnica de Múnich (TUM)',
                'postgrado',
                null::varchar,
                85.00::numeric,
                'Completa',
                'https://images.unsplash.com/photo-1541339907198-e08756dedf3f?w=800',
                'Campus TUM Múnich - Beca DAAD'
            ),
            (
                'Beca Fundación Carolina - Posgrado en Madrid (UCM)',
                'Beca parcial para cursar estudios de posgrado en la Universidad Complutense de Madrid.',
                date '2027-02-20',
                'Universidad Complutense de Madrid',
                'postgrado',
                null::varchar,
                82.00::numeric,
                'Parcial',
                'https://www.fundacioncarolina.es/wp-content/uploads/2026/01/convocatoria_becas_select-8-scaled-e1767794301949-1536x814.jpg',
                'Beca Fundación Carolina - Universidad Complutense de Madrid'
            ),
            (
                'Beca Erasmus+ España',
                'Programa de movilidad académica en España',
                date '2027-06-30',
                'Universidad de Granada (UGR)',
                'Pregrado',
                'Ingeniería en Sistemas Computacionales',
                80.00::numeric,
                'Completa',
                'https://images.unsplash.com/photo-1498243691581-b145c3f54a5a?w=1200',
                'Erasmus'
            ),
            (
                'Beca DAAD Ingeniería Avanzada',
                'Posgrado en Alemania para ingenierías',
                date '2027-05-15',
                'Universidad Técnica de Múnich (TUM)',
                'postgrado',
                'Ingeniería en Sistemas Computacionales',
                85.00::numeric,
                'Manutención',
                'https://www.tum.de/fileadmin/_processed_/f/7/csm_1436302_39af3c4190.jpg',
                'DAAD'
            ),
            (
                'Beca Fulbright Graduate Program',
                'Posgrado en Estados Unidos',
                date '2027-08-01',
                'Universidad Europea (UE)',
                'postgrado',
                'Ingeniería en Sistemas Computacionales',
                88.00::numeric,
                'Completa',
                'https://images.unsplash.com/photo-1562774053-701939374585?w=1200',
                'Fulbright'
            ),
            (
                'Beca Fundación Carolina Doctorado',
                'Estudios doctorales en España',
                date '2027-05-30',
                'Universidad Complutense de Madrid',
                'Doctorado',
                'Relaciones Internacionales',
                90.00::numeric,
                'Completa',
                'https://images.unsplash.com/photo-1541339907198-e08756dedf3f?w=1200',
                'Fundación Carolina'
            ),
            (
                'Beca OEA Excelencia Académica',
                'Financiamiento internacional para posgrados',
                date '2027-07-20',
                'Universidad de Costa Rica (UCR)',
                'postgrado',
                'Psicología',
                78.00::numeric,
                'Parcial',
                'https://images.unsplash.com/photo-1522202176988-66273c2fd55f?w=1200',
                'OEA'
            ),
            (
                'Beca MEXT Japón',
                'Programa del gobierno japonés',
                date '2027-09-01',
                'Universidad Técnica de Múnich (TUM)',
                'postgrado',
                'Ingeniería en Sistemas Computacionales',
                85.00::numeric,
                'Completa',
                'https://images.unsplash.com/photo-1491841550275-ad7854e35ca6?w=1200',
                'MEXT'
            ),
            (
                'Beca Eiffel Excellence',
                'Posgrado en Francia',
                date '2027-07-15',
                'Universidad Europea (UE)',
                'postgrado',
                'Ingeniería Civil',
                89.00::numeric,
                'Completa',
                'https://images.unsplash.com/photo-1492538368677-f6e0afe31dcc?w=1200',
                'Eiffel'
            ),
            (
                'Beca Santander Talento',
                'Apoyo para estudiantes destacados',
                date '2027-04-30',
                'Universidad de Sevilla (US)',
                'Pregrado',
                'Ingeniería en Sistemas Computacionales',
                82.00::numeric,
                'Manutención',
                'https://images.unsplash.com/photo-1513258496099-48168024aec0?w=1200',
                'Santander'
            ),
            (
                'Beca Equidad Social Internacional',
                'Apoyo completo para movilidad',
                date '2027-08-10',
                'Universidad Andrés Bello',
                'postgrado',
                'Psicología',
                75.00::numeric,
                'Manutención',
                'https://images.unsplash.com/photo-1523240795612-9a054b0db644?w=1200',
                'Equidad Social'
            ),
            (
                'Beca STEM Internacional',
                'Para carreras tecnológicas',
                date '2027-10-01',
                'Universidad Técnica de Múnich (TUM)',
                'Pregrado',
                'Ingeniería Mecatrónica',
                83.00::numeric,
                'Manutención',
                'https://images.unsplash.com/photo-1516321318423-f06f85e504b3?w=1200',
                'STEM'
            )
        ) as v(
            titulo, descripcion, fecha_limite, institucion_destino,
            nivel, carrera, indice_minimo, tipo_beca, portada_url, portada_titulo
        )
    loop
        select id_oportunidad into v_id_oportunidad
        from oportunidad
        where titulo = rec.titulo
        limit 1;

        if v_id_oportunidad is null then
    insert into oportunidad (
        id_tipo_oportunidad, titulo, descripcion, fecha_limite,
        id_institucion_destino, id_nivel, id_carrera, id_admin_publicador
    )
    values (
                v_tipo_beca_op,
                rec.titulo,
                rec.descripcion,
                rec.fecha_limite,
                (select id_institucion from institucion where nombre = rec.institucion_destino),
                (select id_nivel from nivel_academico where nombre = rec.nivel),
                case when rec.carrera is null then null else (select id_carrera from carrera where nombre = rec.carrera) end,
                v_admin_id
     )
            returning id_oportunidad into v_id_oportunidad;

insert into beca (id_oportunidad, indice_minimo, id_tipo_beca)
values (
                v_id_oportunidad,
                rec.indice_minimo,
                (select id_tipo_beca from tipo_beca where nombre = rec.tipo_beca)
            );
        end if;

        if not exists (
            select 1 from multimedia_oportunidad where id_oportunidad = v_id_oportunidad
        ) then
            insert into multimedia_oportunidad (
                id_oportunidad, id_tipo_multimedia, url_archivo, titulo_descriptivo, es_portada
            )
            values (
                v_id_oportunidad, v_tipo_imagen, rec.portada_url, rec.portada_titulo, true
            );
        end if;
    end loop;
end $$;

-- Oportunidades de Intercambios y sus portadas (sin IDs fijos)
do $$
declare
    v_tipo_inc_op int;
    v_tipo_imagen int;
    v_admin_id int;
    v_id_oportunidad int;
    rec record;
begin
    select id_tipo_oportunidad into v_tipo_inc_op from tipo_oportunidad where nombre = 'Intercambio';
    select id_tipo_multimedia into v_tipo_imagen from tipo_multimedia where nombre = 'Imagen';
    select a.id_admin into v_admin_id
    from administrador_universidad a
    join usuario u on a.id_usuario = u.id_usuario
    where u.correo = 'movilidad@unah.edu.hn';

    for rec in
        select *
        from (values
            (

        'Intercambio Académico en Ingeniería Informática y Sistemas - Universidad de Málaga (UMA)',
        'Movilidad semestral en la E.T.S. de Ingeniería Informática de la Universidad de Málaga (España) para cursar asignaturas de desarrollo de software, bases de datos y redes bajo convenio bilateral.',
        date '2027-01-18',
        'Universidad Nacional Autónoma de Honduras(UNAH)',
                'Universidad de Málaga (UMA)',
                'Pregrado',
                'Ingeniería en Sistemas Computacionales',
                4,
                'Anual',
                'https://uniscopio.com/wp-content/uploads/2019/01/uma-universidad-de-malaga.jpg',
                'Campus Universidad de Málaga (UMA)'
            ),
            (
                'Intercambio Académico en Arquitectura - Tecnológico de Monterrey',
                'Movilidad académica en México para cursar talleres de diseño arquitectónico y urbanismo.',
                date '2027-02-10',
                'Universidad Tecnológica Centroamericana(UNITEC)',
                'Tecnológico de Monterrey',
                'Pregrado',
                'Arquitectura',
                3,
                'Semestral',
                'https://images.unsplash.com/photo-1562774053-701939374585?w=1200',
                'Tecnológico de Monterrey'
            ),
            (
                'Intercambio Universidad de Sevilla',
                'Movilidad académica semestral',
                date '2027-06-15',
                'Universidad Nacional Autónoma de Honduras(UNAH)',
                'Universidad de Sevilla (US)',
                'Pregrado',
                'Ingeniería en Sistemas Computacionales',
                10,
                'Semestral',
                'https://images.unsplash.com/photo-1562774053-701939374585?w=1200',
                'Sevilla'
            ),
            (
                'Intercambio Universidad de Granada',
                'Programa internacional en España',
                date '2027-07-01',
                'Universidad Nacional Autónoma de Honduras(UNAH)',
                'Universidad de Granada (UGR)',
                'Pregrado',
                'Arquitectura',
                12,
                'Semestral',
                'https://images.unsplash.com/photo-1541339907198-e08756dedf3f?w=1200',
                'Granada'
            ),
            (
                'Intercambio Universidad Complutense',
                'Experiencia internacional en Madrid',
                date '2027-06-20',
                'Universidad Nacional Autónoma de Honduras(UNAH)',
                'Universidad Complutense de Madrid',
                'postgrado',
                'Relaciones Internacionales',
                8,
                'Anual',
                'https://encrypted-tbn0.gstatic.com/images?q=tbn:ANd9GcQ17Z4-HuFinujqsDGP_poXfHuOe4FhKrrdVXCMbJ0cwW6iQy9YVHSXL14&s=10',
                'Complutense'
            ),
            (
                'Intercambio Tecnológico de Monterrey',
                'Intercambio en México',
                date '2027-08-01',
                'Universidad Nacional Autónoma de Honduras(UNAH)',
                'Tecnológico de Monterrey',
                'Pregrado',
                'Ingeniería en Sistemas Computacionales',
                15,
                'Semestral',
                'https://images.unsplash.com/photo-1562774053-701939374585?w=1200',
                'Tecnológico Monterrey'
            ),
            (
                'Intercambio Universidad de Costa Rica',
                'Programa regional centroamericano',
                date '2027-07-15',
                'Universidad Nacional Autónoma de Honduras(UNAH)',
                'Universidad de Costa Rica (UCR)',
                'Pregrado',
                'Ingeniería en Sistemas Computacionales',
                10,
                'Semestral',
                'https://images.unsplash.com/photo-1517486808906-6ca8b3f04846?w=1200',
                'Costa Rica'
            ),
            (
                'Intercambio Pontificia Javeriana',
                'Experiencia académica en Colombia',
                date '2027-06-30',
                'Universidad Nacional Autónoma de Honduras(UNAH)',
                'Pontificia Universidad Javeriana',
                'postgrado',
                'Psicología',
                7,
                'Anual',
                'https://images.unsplash.com/photo-1498243691581-b145c3f54a5a?w=1200',
                'Javeriana'
            ),
            (
                'Intercambio Universidad Andrés Bello',
                'Programa de investigación',
                date '2027-09-01',
                'Universidad Nacional Autónoma de Honduras(UNAH)',
                'Universidad Andrés Bello',
                'Pregrado',
                'Ingeniería en Sistemas Computacionales',
                9,
                'Semestral',
                'https://images.unsplash.com/photo-1522202176988-66273c2fd55f?w=1200',
                'Andrés Bello'
            ),
            (
                'Intercambio Universidad Técnica de Múnich',
                'Innovación tecnológica internacional',
                date '2027-10-01',
                'Universidad Nacional Autónoma de Honduras(UNAH)',
                'Universidad Técnica de Múnich (TUM)',
                'postgrado',
                'Ingeniería Mecatrónica',
                5,
                'Anual',
                'https://images.unsplash.com/photo-1491841550275-ad7854e35ca6?w=1200',
                'TUM'
            ),
            (
                'Intercambio Universidad de Valladolid',
                'Programa de movilidad europea',
                date '2027-08-15',
                'Universidad Nacional Autónoma de Honduras(UNAH)',
                'Universidad de Valladolid (UVa)',
                'Pregrado',
                'Ingeniería Civil',
                8,
                'Semestral',
                'https://images.unsplash.com/photo-1492538368677-f6e0afe31dcc?w=1200',
                'Valladolid'
            ),
            (
                'Intercambio UNAM México',
                'Intercambio latinoamericano',
                date '2027-11-01',
                'Universidad Nacional Autónoma de Honduras(UNAH)',
                'Universidad Nacional Autónoma de México (UNAM)',
                'Pregrado',
                'Ingeniería en Sistemas Computacionales',
                14,
                'Semestral',
                'https://images.unsplash.com/photo-1516321318423-f06f85e504b3?w=1200',
                'UNAM'
            )
        ) as v(
            titulo, descripcion, fecha_limite, universidad_origen, institucion_destino,
            nivel, carrera, cupos_disponibles, modalidad, portada_url, portada_titulo
        )
    loop
        select id_oportunidad into v_id_oportunidad
        from oportunidad
        where titulo = rec.titulo
        limit 1;

        if v_id_oportunidad is null then
            insert into oportunidad (
                id_tipo_oportunidad, titulo, descripcion, fecha_limite,
                id_institucion_destino, id_nivel, id_carrera, id_admin_publicador
            )
            values (
                v_tipo_inc_op,
                rec.titulo,
                rec.descripcion,
                rec.fecha_limite,
                (select id_institucion from institucion where nombre = rec.institucion_destino),
                (select id_nivel from nivel_academico where nombre = rec.nivel),
                case when rec.carrera is null then null else (select id_carrera from carrera where nombre = rec.carrera) end,
                v_admin_id
            )
            returning id_oportunidad into v_id_oportunidad;
            insert into intercambio (
                 id_oportunidad, id_universidad_origen, cupos_disponibles, id_modalidad
            )
            values (
                v_id_oportunidad,
                (select id_institucion from institucion where nombre = rec.universidad_origen),
                rec.cupos_disponibles,
                (select id_modalidad from modalidad_intercambio where nombre = rec.modalidad)
            );
        end if;

        if not exists (
            select 1 from multimedia_oportunidad where id_oportunidad = v_id_oportunidad
        ) then
        insert into multimedia_oportunidad (
                id_oportunidad, id_tipo_multimedia, url_archivo, titulo_descriptivo, es_portada
            )
            values (
                v_id_oportunidad, v_tipo_imagen, rec.portada_url, rec.portada_titulo, true
            );
        end if;
    end loop;
end $$;

-- Interacciones de demostración
insert into interaccion (id_estudiante, id_oportunidad, id_estado)
select
    est.id_estudiante,
    o.id_oportunidad,
    (select id_estado from estado_interaccion where nombre = 'Postulado')
from estudiante est
join usuario u on est.id_usuario = u.id_usuario
cross join oportunidad o
where u.correo = 'Maria.prueba@unah.hn'
  and o.titulo = 'Intercambio Académico en Ingeniería Informática y Sistemas - Universidad de Málaga (UMA)'
on conflict (id_estudiante, id_oportunidad) do nothing;

insert into interaccion (id_estudiante, id_oportunidad, id_estado)
select
    est.id_estudiante,
    o.id_oportunidad,
    (select id_estado from estado_interaccion where nombre = 'Postulado')
from estudiante est
join usuario u on est.id_usuario = u.id_usuario
cross join oportunidad o
where u.correo = 'diego.alvarez@unitec.edu'
  and o.titulo = 'Intercambio Académico en Arquitectura - Tecnológico de Monterrey'
on conflict (id_estudiante, id_oportunidad) do nothing;
