-- Instalación nueva de KADIR en PostgreSQL 15+. Contiene los cambios de 001.
-- Usar únicamente en una base vacía con esquema public. No ejecutar 001 después.
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL search_path = pg_catalog, public, pg_temp;

CREATE FUNCTION public.fn_actualizar_timestamp() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    NEW.fecha_actualizacion = CURRENT_TIMESTAMP;
    RETURN NEW;
END;
$$;

CREATE FUNCTION public.kadir_acreditar(p_perfil integer, p_tipo text, p_clave text, p_puntos integer) RETURNS integer
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
BEGIN
    IF p_perfil IS NULL OR coalesce(p_puntos, 0) <= 0 THEN
        RETURN 0;
    END IF;
    INSERT INTO public.historial_puntos
        (id_perfil, tipo_evento, evento_origen_key, puntos_otorgados, fecha_registro)
    VALUES (p_perfil, p_tipo, p_clave, p_puntos, statement_timestamp())
    ON CONFLICT (evento_origen_key) DO NOTHING;
    IF NOT FOUND THEN
        RETURN 0;
    END IF;

    UPDATE public.perfil_estudiante AS p
    SET puntos_totales = coalesce(p.puntos_totales, 0) + p_puntos,
        nivel_actual = coalesce((
            SELECT r.nivel FROM public.regla_nivel AS r
            WHERE r.puntos_minimos_requeridos <= coalesce(p.puntos_totales, 0) + p_puntos
            ORDER BY r.puntos_minimos_requeridos DESC LIMIT 1
        ), p.nivel_actual),
        fecha_actualizacion = statement_timestamp()
    WHERE p.id_perfil = p_perfil;
    RETURN p_puntos;
END;
$$;

CREATE FUNCTION public.kadir_al_cerrar_reto() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
BEGIN
    -- Mantener el mismo orden de bloqueo si coinciden los jugadores de dos retos.
    PERFORM p.id_perfil FROM public.perfil_estudiante AS p
    WHERE p.id_perfil IN (NEW.id_estudiante_1, NEW.id_estudiante_2)
    ORDER BY p.id_perfil FOR NO KEY UPDATE;
    PERFORM public.kadir_acreditar(NEW.id_estudiante_1, 'RETO_ARENA',
        format('arena:%s:%s', NEW.id_sesion, NEW.id_estudiante_1), NEW.puntaje_est_1);
    IF NOT coalesce(NEW.es_oponente_simulado, false) AND NEW.id_estudiante_2 IS NOT NULL THEN
        PERFORM public.kadir_acreditar(NEW.id_estudiante_2, 'RETO_ARENA',
            format('arena:%s:%s', NEW.id_sesion, NEW.id_estudiante_2), NEW.puntaje_est_2);
    END IF;
    RETURN NEW;
END;
$$;

CREATE FUNCTION public.kadir_al_completar_ejercicio() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'public', 'pg_temp'
    AS $$
DECLARE
    instante timestamptz := statement_timestamp();
    hoy date := (instante AT TIME ZONE 'America/Lima')::date;
    ultima date;
    racha integer;
    premio integer;
BEGIN
    SELECT p.ultima_fecha_racha_lima, coalesce(p.racha_actual_dias, 0)
        INTO ultima, racha
    FROM public.perfil_estudiante AS p
    WHERE p.id_perfil = NEW.id_perfil FOR NO KEY UPDATE;

    SELECT coalesce(e.puntos_base, 10) INTO premio FROM public.ejercicio AS e
    WHERE e.id_ejercicio = NEW.id_ejercicio;
    premio := public.kadir_acreditar(NEW.id_perfil, 'EJERCICIO_RESUELTO',
        format('ejercicio:%s:%s', NEW.id_perfil, NEW.id_ejercicio), premio);
    IF NEW.puntos_otorgados IS DISTINCT FROM premio THEN
        UPDATE public.intento_ejercicio SET puntos_otorgados = premio WHERE id_intento = NEW.id_intento;
    END IF;

    INSERT INTO public.actividad_diaria_racha AS a
        (id_perfil, fecha_lima, cantidad_ejercicios_dia, primer_registro_dia, ultimo_registro_dia)
    VALUES (NEW.id_perfil, hoy, 1, instante, instante)
    ON CONFLICT (id_perfil, fecha_lima) DO UPDATE
        SET cantidad_ejercicios_dia = coalesce(a.cantidad_ejercicios_dia, 0) + 1,
            ultimo_registro_dia = greatest(instante, a.ultimo_registro_dia);

    IF ultima IS NULL OR ultima < hoy THEN
        racha := CASE WHEN ultima = hoy - 1 THEN racha + 1 ELSE 1 END;
        UPDATE public.perfil_estudiante
        SET ultima_fecha_racha_lima = hoy, racha_actual_dias = racha,
            racha_maxima_dias = greatest(coalesce(racha_maxima_dias, 0), racha),
            fecha_actualizacion = instante
        WHERE id_perfil = NEW.id_perfil;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TABLE public.actividad_diaria_racha (
    id_actividad_racha integer NOT NULL,
    id_perfil integer,
    fecha_lima date DEFAULT ((CURRENT_TIMESTAMP AT TIME ZONE 'America/Lima'::text))::date,
    cantidad_ejercicios_dia integer DEFAULT 1,
    primer_registro_dia timestamp with time zone DEFAULT CURRENT_TIMESTAMP,
    ultimo_registro_dia timestamp with time zone DEFAULT CURRENT_TIMESTAMP
);

CREATE SEQUENCE public.actividad_diaria_racha_id_actividad_racha_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public.actividad_diaria_racha_id_actividad_racha_seq OWNED BY public.actividad_diaria_racha.id_actividad_racha;

CREATE TABLE public.config_oponente_simulado (
    id_bot integer NOT NULL,
    alias_visible character varying(60) DEFAULT 'Oponente Simulado [IA]'::character varying,
    nivel_dificultad integer DEFAULT 1,
    probabilidad_acierto numeric(4,2) DEFAULT 0.65,
    tiempo_respuesta_min_seg integer DEFAULT 5,
    tiempo_respuesta_max_seg integer DEFAULT 18,
    activo boolean DEFAULT true
);

CREATE SEQUENCE public.config_oponente_simulado_id_bot_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public.config_oponente_simulado_id_bot_seq OWNED BY public.config_oponente_simulado.id_bot;

CREATE TABLE public.ejercicio (
    id_ejercicio integer NOT NULL,
    id_microleccion integer,
    tipo_ejercicio character varying(30) DEFAULT 'OPCION_MULTIPLE'::character varying,
    enunciado text NOT NULL,
    recurso_grafico_url character varying(255),
    solucion_correcta character varying(255),
    explicacion_retroalimentacion text,
    tiempo_limite_seg integer DEFAULT 30,
    puntos_base integer DEFAULT 10,
    activo boolean DEFAULT true,
    id_creador integer,
    fecha_creacion timestamp with time zone DEFAULT CURRENT_TIMESTAMP,
    fecha_actualizacion timestamp with time zone DEFAULT CURRENT_TIMESTAMP
);

CREATE SEQUENCE public.ejercicio_id_ejercicio_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public.ejercicio_id_ejercicio_seq OWNED BY public.ejercicio.id_ejercicio;

CREATE TABLE public.historial_puntos (
    id_transaccion integer NOT NULL,
    id_perfil integer,
    tipo_evento character varying(40) DEFAULT 'EJERCICIO_RESUELTO'::character varying,
    evento_origen_key character varying(100),
    puntos_otorgados integer DEFAULT 0,
    descripcion character varying(255),
    fecha_registro timestamp with time zone DEFAULT CURRENT_TIMESTAMP
);

CREATE SEQUENCE public.historial_puntos_id_transaccion_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public.historial_puntos_id_transaccion_seq OWNED BY public.historial_puntos.id_transaccion;

CREATE TABLE public.inscripcion_tema (
    id_inscripcion integer NOT NULL,
    id_perfil integer,
    id_tema integer,
    ejercicios_completados integer DEFAULT 0,
    ejercicios_totales_tema integer DEFAULT 0,
    porcentaje_avance numeric(5,2) DEFAULT 0.00,
    completado boolean DEFAULT false,
    fecha_eleccion timestamp with time zone DEFAULT CURRENT_TIMESTAMP,
    ultima_interaccion timestamp with time zone DEFAULT CURRENT_TIMESTAMP
);

CREATE SEQUENCE public.inscripcion_tema_id_inscripcion_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public.inscripcion_tema_id_inscripcion_seq OWNED BY public.inscripcion_tema.id_inscripcion;

CREATE TABLE public.intento_ejercicio (
    id_intento integer NOT NULL,
    id_perfil integer,
    id_ejercicio integer,
    client_request_uuid uuid DEFAULT gen_random_uuid(),
    respuesta_enviada character varying(255),
    es_correcta boolean DEFAULT false,
    puntos_otorgados integer DEFAULT 0,
    tiempo_resolucion_seg integer,
    fecha_intento timestamp with time zone DEFAULT CURRENT_TIMESTAMP
);

CREATE SEQUENCE public.intento_ejercicio_id_intento_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public.intento_ejercicio_id_intento_seq OWNED BY public.intento_ejercicio.id_intento;

CREATE TABLE public.microleccion (
    id_microleccion integer NOT NULL,
    id_tema integer,
    titulo character varying(150) NOT NULL,
    contenido_explicacion text,
    analogia_base text,
    recurso_visual_url character varying(255),
    orden_secuencia integer DEFAULT 1,
    tiempo_lectura_estimado_seg integer DEFAULT 120,
    publicada boolean DEFAULT true,
    fecha_creacion timestamp with time zone DEFAULT CURRENT_TIMESTAMP,
    fecha_actualizacion timestamp with time zone DEFAULT CURRENT_TIMESTAMP
);

CREATE SEQUENCE public.microleccion_id_microleccion_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public.microleccion_id_microleccion_seq OWNED BY public.microleccion.id_microleccion;

CREATE TABLE public.opcion_ejercicio (
    id_opcion integer NOT NULL,
    id_ejercicio integer,
    codigo_opcion character(1),
    texto_opcion text,
    es_correcta boolean DEFAULT false
);

CREATE SEQUENCE public.opcion_ejercicio_id_opcion_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public.opcion_ejercicio_id_opcion_seq OWNED BY public.opcion_ejercicio.id_opcion;

CREATE TABLE public.perfil_estudiante (
    id_perfil integer NOT NULL,
    id_usuario integer,
    id_zona integer,
    nivel_actual integer DEFAULT 1,
    puntos_totales integer DEFAULT 0,
    racha_actual_dias integer DEFAULT 0,
    racha_maxima_dias integer DEFAULT 0,
    ultima_fecha_racha_lima date,
    intereses_analogias character varying(255),
    grado_escolar character varying(30) DEFAULT '2do de Secundaria'::character varying,
    fecha_creacion timestamp with time zone DEFAULT CURRENT_TIMESTAMP,
    fecha_actualizacion timestamp with time zone DEFAULT CURRENT_TIMESTAMP,
    videojuego_rawg_id integer,
    videojuego_nombre character varying(500),
    videojuego_anio smallint,
    CONSTRAINT perfil_estudiante_videojuego_anio_check CHECK (((videojuego_anio >= 1) AND (videojuego_anio <= 9999))),
    CONSTRAINT perfil_estudiante_videojuego_rawg_id_check CHECK ((videojuego_rawg_id > 0)),
    CONSTRAINT perfil_juego_con_nombre CHECK ((((videojuego_rawg_id IS NULL) AND (videojuego_anio IS NULL)) OR (NULLIF(btrim((videojuego_nombre)::text), ''::text) IS NOT NULL)))
);

CREATE SEQUENCE public.perfil_estudiante_id_perfil_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public.perfil_estudiante_id_perfil_seq OWNED BY public.perfil_estudiante.id_perfil;

CREATE TABLE public.progreso_analogia (
    id_progreso integer NOT NULL,
    id_perfil integer NOT NULL,
    codigo_tema character varying(30) NOT NULL,
    plan_id uuid NOT NULL,
    referencia character varying(600) NOT NULL,
    videojuego_rawg_id integer,
    enfoque character varying(20) NOT NULL,
    resumen character varying(700) NOT NULL,
    clase_actual smallint DEFAULT 1 NOT NULL,
    total_clases smallint NOT NULL,
    pregunta_actual smallint,
    completado boolean DEFAULT false NOT NULL,
    fecha_actualizacion timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT progreso_analogia_check CHECK (((clase_actual >= 1) AND (clase_actual <= total_clases))),
    CONSTRAINT progreso_analogia_check1 CHECK (((NOT completado) OR (clase_actual = total_clases))),
    CONSTRAINT progreso_analogia_enfoque_check CHECK (((enfoque)::text = ANY ((ARRAY['desdeCero'::character varying, 'repasoRapido'::character varying, 'modoExamen'::character varying])::text[]))),
    CONSTRAINT progreso_analogia_pregunta_actual_check CHECK (((pregunta_actual >= 1) AND (pregunta_actual <= 3))),
    CONSTRAINT progreso_analogia_total_clases_check CHECK (((total_clases >= 1) AND (total_clases <= 6))),
    CONSTRAINT progreso_analogia_videojuego_rawg_id_check CHECK ((videojuego_rawg_id > 0))
);

ALTER TABLE public.progreso_analogia ALTER COLUMN id_progreso ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.progreso_analogia_id_progreso_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE public.regla_nivel (
    nivel integer NOT NULL,
    nombre_rango character varying(60),
    puntos_minimos_requeridos integer DEFAULT 0,
    descripcion_insignia character varying(150)
);

CREATE TABLE public.respuesta_reto_arena (
    id_respuesta_reto integer NOT NULL,
    id_sesion_pregunta integer,
    id_perfil integer,
    es_respuesta_bot boolean DEFAULT false,
    client_request_uuid uuid DEFAULT gen_random_uuid(),
    respuesta_enviada character varying(255),
    es_correcta boolean DEFAULT false,
    dentro_de_tiempo boolean DEFAULT true,
    tiempo_respuesta_ms integer DEFAULT 0,
    puntos_ganados integer DEFAULT 0,
    fecha_servidor timestamp with time zone DEFAULT CURRENT_TIMESTAMP
);

CREATE SEQUENCE public.respuesta_reto_arena_id_respuesta_reto_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public.respuesta_reto_arena_id_respuesta_reto_seq OWNED BY public.respuesta_reto_arena.id_respuesta_reto;

CREATE TABLE public.sesion_reto_arena (
    id_sesion integer NOT NULL,
    codigo_sala uuid DEFAULT gen_random_uuid(),
    id_zona integer,
    id_tema integer,
    nivel_reto integer DEFAULT 1,
    id_estudiante_1 integer,
    id_estudiante_2 integer,
    es_oponente_simulado boolean DEFAULT false,
    id_bot integer,
    puntaje_est_1 integer DEFAULT 0,
    puntaje_est_2 integer DEFAULT 0,
    id_ganador integer,
    estado_sesion character varying(25) DEFAULT 'EN_ESPERA'::character varying,
    tiempo_espera_max_seg integer DEFAULT 15,
    fecha_creacion timestamp with time zone DEFAULT CURRENT_TIMESTAMP,
    fecha_inicio timestamp with time zone,
    fecha_cierre timestamp with time zone
);

CREATE SEQUENCE public.sesion_reto_arena_id_sesion_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public.sesion_reto_arena_id_sesion_seq OWNED BY public.sesion_reto_arena.id_sesion;

CREATE TABLE public.sesion_reto_pregunta (
    id_sesion_pregunta integer NOT NULL,
    id_sesion integer,
    id_ejercicio integer,
    numero_orden integer DEFAULT 1,
    tiempo_maximo_seg integer DEFAULT 20
);

CREATE SEQUENCE public.sesion_reto_pregunta_id_sesion_pregunta_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public.sesion_reto_pregunta_id_sesion_pregunta_seq OWNED BY public.sesion_reto_pregunta.id_sesion_pregunta;

CREATE TABLE public.tema (
    id_tema integer NOT NULL,
    codigo_tema character varying(30),
    nombre character varying(120) NOT NULL,
    area_curricular character varying(60) DEFAULT 'MATEMATICA'::character varying,
    nivel_dificultad integer DEFAULT 1,
    descripcion text,
    activo boolean DEFAULT true,
    revisado_docente boolean DEFAULT false,
    id_creador integer,
    fecha_creacion timestamp with time zone DEFAULT CURRENT_TIMESTAMP,
    fecha_actualizacion timestamp with time zone DEFAULT CURRENT_TIMESTAMP
);

CREATE SEQUENCE public.tema_id_tema_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public.tema_id_tema_seq OWNED BY public.tema.id_tema;

CREATE TABLE public.usuario (
    id_usuario integer NOT NULL,
    identificador character varying(50),
    alias character varying(50) NOT NULL,
    password_hash character varying(255),
    rol character varying(20) DEFAULT 'ESTUDIANTE'::character varying,
    esta_activo boolean DEFAULT true,
    ultimo_login timestamp with time zone,
    fecha_creacion timestamp with time zone DEFAULT CURRENT_TIMESTAMP,
    fecha_actualizacion timestamp with time zone DEFAULT CURRENT_TIMESTAMP
);

CREATE SEQUENCE public.usuario_id_usuario_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public.usuario_id_usuario_seq OWNED BY public.usuario.id_usuario;

CREATE TABLE public.zona_logica (
    id_zona integer NOT NULL,
    codigo_zona character varying(20),
    nombre_zona character varying(100) NOT NULL,
    provincia_referencia character varying(80) DEFAULT 'Puno'::character varying,
    descripcion character varying(255),
    activa boolean DEFAULT true,
    fecha_creacion timestamp with time zone DEFAULT CURRENT_TIMESTAMP
);

CREATE SEQUENCE public.zona_logica_id_zona_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public.zona_logica_id_zona_seq OWNED BY public.zona_logica.id_zona;

ALTER TABLE ONLY public.actividad_diaria_racha ALTER COLUMN id_actividad_racha SET DEFAULT nextval('public.actividad_diaria_racha_id_actividad_racha_seq'::regclass);

ALTER TABLE ONLY public.config_oponente_simulado ALTER COLUMN id_bot SET DEFAULT nextval('public.config_oponente_simulado_id_bot_seq'::regclass);

ALTER TABLE ONLY public.ejercicio ALTER COLUMN id_ejercicio SET DEFAULT nextval('public.ejercicio_id_ejercicio_seq'::regclass);

ALTER TABLE ONLY public.historial_puntos ALTER COLUMN id_transaccion SET DEFAULT nextval('public.historial_puntos_id_transaccion_seq'::regclass);

ALTER TABLE ONLY public.inscripcion_tema ALTER COLUMN id_inscripcion SET DEFAULT nextval('public.inscripcion_tema_id_inscripcion_seq'::regclass);

ALTER TABLE ONLY public.intento_ejercicio ALTER COLUMN id_intento SET DEFAULT nextval('public.intento_ejercicio_id_intento_seq'::regclass);

ALTER TABLE ONLY public.microleccion ALTER COLUMN id_microleccion SET DEFAULT nextval('public.microleccion_id_microleccion_seq'::regclass);

ALTER TABLE ONLY public.opcion_ejercicio ALTER COLUMN id_opcion SET DEFAULT nextval('public.opcion_ejercicio_id_opcion_seq'::regclass);

ALTER TABLE ONLY public.perfil_estudiante ALTER COLUMN id_perfil SET DEFAULT nextval('public.perfil_estudiante_id_perfil_seq'::regclass);

ALTER TABLE ONLY public.respuesta_reto_arena ALTER COLUMN id_respuesta_reto SET DEFAULT nextval('public.respuesta_reto_arena_id_respuesta_reto_seq'::regclass);

ALTER TABLE ONLY public.sesion_reto_arena ALTER COLUMN id_sesion SET DEFAULT nextval('public.sesion_reto_arena_id_sesion_seq'::regclass);

ALTER TABLE ONLY public.sesion_reto_pregunta ALTER COLUMN id_sesion_pregunta SET DEFAULT nextval('public.sesion_reto_pregunta_id_sesion_pregunta_seq'::regclass);

ALTER TABLE ONLY public.tema ALTER COLUMN id_tema SET DEFAULT nextval('public.tema_id_tema_seq'::regclass);

ALTER TABLE ONLY public.usuario ALTER COLUMN id_usuario SET DEFAULT nextval('public.usuario_id_usuario_seq'::regclass);

ALTER TABLE ONLY public.zona_logica ALTER COLUMN id_zona SET DEFAULT nextval('public.zona_logica_id_zona_seq'::regclass);

ALTER TABLE ONLY public.actividad_diaria_racha
    ADD CONSTRAINT actividad_diaria_racha_pkey PRIMARY KEY (id_actividad_racha);

ALTER TABLE ONLY public.sesion_reto_arena
    ADD CONSTRAINT codigo_sala_unico UNIQUE (codigo_sala);

ALTER TABLE ONLY public.config_oponente_simulado
    ADD CONSTRAINT config_oponente_simulado_pkey PRIMARY KEY (id_bot);

ALTER TABLE ONLY public.sesion_reto_pregunta
    ADD CONSTRAINT ejercicio_en_sala UNIQUE (id_sesion, id_ejercicio);

ALTER TABLE ONLY public.ejercicio
    ADD CONSTRAINT ejercicio_pkey PRIMARY KEY (id_ejercicio);

ALTER TABLE ONLY public.historial_puntos
    ADD CONSTRAINT historial_puntos_pkey PRIMARY KEY (id_transaccion);

ALTER TABLE ONLY public.inscripcion_tema
    ADD CONSTRAINT inscripcion_tema_pkey PRIMARY KEY (id_inscripcion);

ALTER TABLE ONLY public.inscripcion_tema
    ADD CONSTRAINT inscripcion_unica UNIQUE (id_perfil, id_tema);

ALTER TABLE ONLY public.intento_ejercicio
    ADD CONSTRAINT intento_ejercicio_pkey PRIMARY KEY (id_intento);

ALTER TABLE ONLY public.intento_ejercicio
    ADD CONSTRAINT intento_uuid_unico UNIQUE (client_request_uuid);

ALTER TABLE ONLY public.microleccion
    ADD CONSTRAINT microleccion_pkey PRIMARY KEY (id_microleccion);

ALTER TABLE ONLY public.regla_nivel
    ADD CONSTRAINT nivel_por_umbral UNIQUE (puntos_minimos_requeridos);

ALTER TABLE ONLY public.opcion_ejercicio
    ADD CONSTRAINT opcion_ejercicio_pkey PRIMARY KEY (id_opcion);

ALTER TABLE ONLY public.sesion_reto_pregunta
    ADD CONSTRAINT orden_en_sala UNIQUE (id_sesion, numero_orden);

ALTER TABLE ONLY public.perfil_estudiante
    ADD CONSTRAINT perfil_estudiante_id_usuario_key UNIQUE (id_usuario);

ALTER TABLE ONLY public.perfil_estudiante
    ADD CONSTRAINT perfil_estudiante_pkey PRIMARY KEY (id_perfil);

ALTER TABLE ONLY public.progreso_analogia
    ADD CONSTRAINT progreso_analogia_id_perfil_codigo_tema_key UNIQUE (id_perfil, codigo_tema);

ALTER TABLE ONLY public.progreso_analogia
    ADD CONSTRAINT progreso_analogia_pkey PRIMARY KEY (id_progreso);

ALTER TABLE ONLY public.historial_puntos
    ADD CONSTRAINT puntos_por_evento UNIQUE (evento_origen_key);

ALTER TABLE ONLY public.actividad_diaria_racha
    ADD CONSTRAINT racha_por_dia UNIQUE (id_perfil, fecha_lima);

ALTER TABLE ONLY public.regla_nivel
    ADD CONSTRAINT regla_nivel_pkey PRIMARY KEY (nivel);

ALTER TABLE ONLY public.respuesta_reto_arena
    ADD CONSTRAINT respuesta_por_jugador UNIQUE (id_sesion_pregunta, id_perfil);

ALTER TABLE ONLY public.respuesta_reto_arena
    ADD CONSTRAINT respuesta_reto_arena_pkey PRIMARY KEY (id_respuesta_reto);

ALTER TABLE ONLY public.respuesta_reto_arena
    ADD CONSTRAINT respuesta_uuid_unico UNIQUE (client_request_uuid);

ALTER TABLE ONLY public.sesion_reto_arena
    ADD CONSTRAINT sesion_reto_arena_pkey PRIMARY KEY (id_sesion);

ALTER TABLE ONLY public.sesion_reto_pregunta
    ADD CONSTRAINT sesion_reto_pregunta_pkey PRIMARY KEY (id_sesion_pregunta);

ALTER TABLE ONLY public.tema
    ADD CONSTRAINT tema_codigo_tema_key UNIQUE (codigo_tema);

ALTER TABLE ONLY public.tema
    ADD CONSTRAINT tema_pkey PRIMARY KEY (id_tema);

ALTER TABLE ONLY public.usuario
    ADD CONSTRAINT usuario_alias_key UNIQUE (alias);

ALTER TABLE ONLY public.usuario
    ADD CONSTRAINT usuario_identificador_key UNIQUE (identificador);

ALTER TABLE ONLY public.usuario
    ADD CONSTRAINT usuario_pkey PRIMARY KEY (id_usuario);

ALTER TABLE ONLY public.zona_logica
    ADD CONSTRAINT zona_logica_codigo_zona_key UNIQUE (codigo_zona);

ALTER TABLE ONLY public.zona_logica
    ADD CONSTRAINT zona_logica_nombre_zona_key UNIQUE (nombre_zona);

ALTER TABLE ONLY public.zona_logica
    ADD CONSTRAINT zona_logica_pkey PRIMARY KEY (id_zona);

CREATE INDEX avance_por_ejercicio ON public.intento_ejercicio USING btree (id_perfil, id_ejercicio) WHERE es_correcta;

CREATE INDEX ejercicio_activo_leccion ON public.ejercicio USING btree (id_microleccion) WHERE activo;

CREATE INDEX microleccion_orden_publicada ON public.microleccion USING btree (id_tema, orden_secuencia, id_microleccion) WHERE publicada;

CREATE UNIQUE INDEX opcion_correcta_unica ON public.opcion_ejercicio USING btree (id_ejercicio) WHERE es_correcta;

CREATE UNIQUE INDEX opcion_por_codigo ON public.opcion_ejercicio USING btree (id_ejercicio, upper((codigo_opcion)::text));

CREATE INDEX progreso_por_fecha ON public.progreso_analogia USING btree (id_perfil, fecha_actualizacion DESC);

CREATE INDEX puntos_por_fecha ON public.historial_puntos USING btree (id_perfil, fecha_registro DESC);

CREATE UNIQUE INDEX respuesta_por_bot ON public.respuesta_reto_arena USING btree (id_sesion_pregunta) WHERE es_respuesta_bot;

CREATE INDEX respuestas_del_jugador ON public.respuesta_reto_arena USING btree (id_perfil, id_sesion_pregunta) WHERE (NOT es_respuesta_bot);

CREATE INDEX sala_en_espera ON public.sesion_reto_arena USING btree (fecha_creacion) WHERE (((estado_sesion)::text = 'EN_ESPERA'::text) AND (NOT es_oponente_simulado));

CREATE INDEX sala_estudiante_1 ON public.sesion_reto_arena USING btree (id_estudiante_1, fecha_creacion DESC);

CREATE INDEX sala_estudiante_2 ON public.sesion_reto_arena USING btree (id_estudiante_2, fecha_creacion DESC);

CREATE UNIQUE INDEX usuario_alias_mayusculas ON public.usuario USING btree (upper((alias)::text));

CREATE UNIQUE INDEX usuario_identificador_mayusculas ON public.usuario USING btree (upper((identificador)::text));

CREATE TRIGGER kadir_puntos_y_racha AFTER INSERT ON public.intento_ejercicio FOR EACH ROW WHEN ((new.es_correcta AND (new.id_perfil IS NOT NULL) AND (new.id_ejercicio IS NOT NULL))) EXECUTE FUNCTION public.kadir_al_completar_ejercicio();

CREATE TRIGGER kadir_resultado_arena AFTER UPDATE OF estado_sesion ON public.sesion_reto_arena FOR EACH ROW WHEN ((((new.estado_sesion)::text = 'FINALIZADA'::text) AND ((old.estado_sesion)::text IS DISTINCT FROM (new.estado_sesion)::text))) EXECUTE FUNCTION public.kadir_al_cerrar_reto();

CREATE TRIGGER trg_ejercicio_actualizacion BEFORE UPDATE ON public.ejercicio FOR EACH ROW EXECUTE FUNCTION public.fn_actualizar_timestamp();

CREATE TRIGGER trg_microleccion_actualizacion BEFORE UPDATE ON public.microleccion FOR EACH ROW EXECUTE FUNCTION public.fn_actualizar_timestamp();

CREATE TRIGGER trg_tema_actualizacion BEFORE UPDATE ON public.tema FOR EACH ROW EXECUTE FUNCTION public.fn_actualizar_timestamp();

CREATE TRIGGER trg_usuario_actualizacion BEFORE UPDATE ON public.usuario FOR EACH ROW EXECUTE FUNCTION public.fn_actualizar_timestamp();

ALTER TABLE ONLY public.ejercicio
    ADD CONSTRAINT fk_ejercicio_creador FOREIGN KEY (id_creador) REFERENCES public.usuario(id_usuario) ON UPDATE CASCADE ON DELETE SET NULL;

ALTER TABLE ONLY public.ejercicio
    ADD CONSTRAINT fk_ejercicio_microleccion FOREIGN KEY (id_microleccion) REFERENCES public.microleccion(id_microleccion) ON UPDATE CASCADE ON DELETE CASCADE;

ALTER TABLE ONLY public.historial_puntos
    ADD CONSTRAINT fk_historial_perfil FOREIGN KEY (id_perfil) REFERENCES public.perfil_estudiante(id_perfil) ON UPDATE CASCADE ON DELETE CASCADE;

ALTER TABLE ONLY public.inscripcion_tema
    ADD CONSTRAINT fk_inscripcion_perfil FOREIGN KEY (id_perfil) REFERENCES public.perfil_estudiante(id_perfil) ON UPDATE CASCADE ON DELETE CASCADE;

ALTER TABLE ONLY public.inscripcion_tema
    ADD CONSTRAINT fk_inscripcion_tema FOREIGN KEY (id_tema) REFERENCES public.tema(id_tema) ON UPDATE CASCADE ON DELETE CASCADE;

ALTER TABLE ONLY public.intento_ejercicio
    ADD CONSTRAINT fk_intento_ejercicio FOREIGN KEY (id_ejercicio) REFERENCES public.ejercicio(id_ejercicio) ON UPDATE CASCADE ON DELETE CASCADE;

ALTER TABLE ONLY public.intento_ejercicio
    ADD CONSTRAINT fk_intento_perfil FOREIGN KEY (id_perfil) REFERENCES public.perfil_estudiante(id_perfil) ON UPDATE CASCADE ON DELETE CASCADE;

ALTER TABLE ONLY public.microleccion
    ADD CONSTRAINT fk_microleccion_tema FOREIGN KEY (id_tema) REFERENCES public.tema(id_tema) ON UPDATE CASCADE ON DELETE CASCADE;

ALTER TABLE ONLY public.opcion_ejercicio
    ADD CONSTRAINT fk_opcion_ejercicio FOREIGN KEY (id_ejercicio) REFERENCES public.ejercicio(id_ejercicio) ON UPDATE CASCADE ON DELETE CASCADE;

ALTER TABLE ONLY public.perfil_estudiante
    ADD CONSTRAINT fk_perfil_regla_nivel FOREIGN KEY (nivel_actual) REFERENCES public.regla_nivel(nivel) ON UPDATE CASCADE ON DELETE SET NULL;

ALTER TABLE ONLY public.perfil_estudiante
    ADD CONSTRAINT fk_perfil_usuario FOREIGN KEY (id_usuario) REFERENCES public.usuario(id_usuario) ON UPDATE CASCADE ON DELETE CASCADE;

ALTER TABLE ONLY public.perfil_estudiante
    ADD CONSTRAINT fk_perfil_zona FOREIGN KEY (id_zona) REFERENCES public.zona_logica(id_zona) ON UPDATE CASCADE ON DELETE SET NULL;

ALTER TABLE ONLY public.actividad_diaria_racha
    ADD CONSTRAINT fk_racha_perfil FOREIGN KEY (id_perfil) REFERENCES public.perfil_estudiante(id_perfil) ON UPDATE CASCADE ON DELETE CASCADE;

ALTER TABLE ONLY public.respuesta_reto_arena
    ADD CONSTRAINT fk_resp_reto_perfil FOREIGN KEY (id_perfil) REFERENCES public.perfil_estudiante(id_perfil) ON UPDATE CASCADE ON DELETE CASCADE;

ALTER TABLE ONLY public.respuesta_reto_arena
    ADD CONSTRAINT fk_resp_reto_sesion_pregunta FOREIGN KEY (id_sesion_pregunta) REFERENCES public.sesion_reto_pregunta(id_sesion_pregunta) ON UPDATE CASCADE ON DELETE CASCADE;

ALTER TABLE ONLY public.sesion_reto_pregunta
    ADD CONSTRAINT fk_reto_preg_ejercicio FOREIGN KEY (id_ejercicio) REFERENCES public.ejercicio(id_ejercicio) ON UPDATE CASCADE ON DELETE CASCADE;

ALTER TABLE ONLY public.sesion_reto_pregunta
    ADD CONSTRAINT fk_reto_preg_sesion FOREIGN KEY (id_sesion) REFERENCES public.sesion_reto_arena(id_sesion) ON UPDATE CASCADE ON DELETE CASCADE;

ALTER TABLE ONLY public.sesion_reto_arena
    ADD CONSTRAINT fk_sesion_bot FOREIGN KEY (id_bot) REFERENCES public.config_oponente_simulado(id_bot) ON UPDATE CASCADE ON DELETE SET NULL;

ALTER TABLE ONLY public.sesion_reto_arena
    ADD CONSTRAINT fk_sesion_estudiante_1 FOREIGN KEY (id_estudiante_1) REFERENCES public.perfil_estudiante(id_perfil) ON UPDATE CASCADE ON DELETE CASCADE;

ALTER TABLE ONLY public.sesion_reto_arena
    ADD CONSTRAINT fk_sesion_estudiante_2 FOREIGN KEY (id_estudiante_2) REFERENCES public.perfil_estudiante(id_perfil) ON UPDATE CASCADE ON DELETE SET NULL;

ALTER TABLE ONLY public.sesion_reto_arena
    ADD CONSTRAINT fk_sesion_ganador FOREIGN KEY (id_ganador) REFERENCES public.perfil_estudiante(id_perfil) ON UPDATE CASCADE ON DELETE SET NULL;

ALTER TABLE ONLY public.sesion_reto_arena
    ADD CONSTRAINT fk_sesion_tema FOREIGN KEY (id_tema) REFERENCES public.tema(id_tema) ON UPDATE CASCADE ON DELETE SET NULL;

ALTER TABLE ONLY public.sesion_reto_arena
    ADD CONSTRAINT fk_sesion_zona FOREIGN KEY (id_zona) REFERENCES public.zona_logica(id_zona) ON UPDATE CASCADE ON DELETE SET NULL;

ALTER TABLE ONLY public.tema
    ADD CONSTRAINT fk_tema_creador FOREIGN KEY (id_creador) REFERENCES public.usuario(id_usuario) ON UPDATE CASCADE ON DELETE SET NULL;

ALTER TABLE ONLY public.progreso_analogia
    ADD CONSTRAINT progreso_analogia_codigo_tema_fkey FOREIGN KEY (codigo_tema) REFERENCES public.tema(codigo_tema) ON UPDATE CASCADE;

ALTER TABLE ONLY public.progreso_analogia
    ADD CONSTRAINT progreso_analogia_id_perfil_fkey FOREIGN KEY (id_perfil) REFERENCES public.perfil_estudiante(id_perfil) ON DELETE CASCADE;

INSERT INTO public.regla_nivel (nivel, nombre_rango, puntos_minimos_requeridos)
VALUES (1, 'Inicial', 0), (2, 'Intermedio', 150), (3, 'Avanzado', 400);

INSERT INTO public.zona_logica (codigo_zona, nombre_zona, activa)
VALUES ('PUNO-01', 'Puno', true);

INSERT INTO public.tema (codigo_tema, nombre, area_curricular, activo, revisado_docente)
VALUES
    ('lm-01', 'Fracciones y proporciones', 'logicoMatematico', true, false),
    ('lm-02', 'Ecuaciones de primer grado', 'logicoMatematico', true, false),
    ('lm-03', 'Porcentajes y variaciones', 'logicoMatematico', true, false),
    ('lm-04', 'Teorema de Pitágoras', 'logicoMatematico', true, false),
    ('cl-01', 'Idea principal e inferencia', 'comprensionLectora', true, false),
    ('cl-02', 'Texto argumentativo y tesis', 'comprensionLectora', true, false),
    ('cl-03', 'Conectores lógicos y cohesión', 'comprensionLectora', true, false),
    ('cl-04', 'Hecho vs. opinión e intención', 'comprensionLectora', true, false),
    ('ci-01', 'Fisión Nuclear y Reacción en Cadena', 'ciencias', true, false),
    ('ci-02', 'Leyes de Newton y fuerza neta', 'ciencias', true, false),
    ('ci-03', 'Fotosíntesis y respiración celular', 'ciencias', true, false),
    ('ci-04', 'Enlaces químicos (iónico y covalente)', 'ciencias', true, false)
ON CONFLICT (codigo_tema) DO NOTHING;

COMMIT;
