-- =====================================================
-- CORRA POR VOCE 2.0
-- MIGRACAO 015 - PLANILHAS DE TREINAMENTO
-- =====================================================

BEGIN;

SET LOCAL lock_timeout = '5s';


-- =====================================================
-- 1. TABELA DE PLANILHAS
-- =====================================================

CREATE TABLE public.planilhas_treino (

    id bigint GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    avaliacao_id bigint NOT NULL
        REFERENCES public.avaliacoes_esportivas(id)
        ON DELETE RESTRICT,

    tipo text NOT NULL,

    titulo text NOT NULL,

    objetivo text NOT NULL,

    data_inicio date NOT NULL,

    data_fim date NOT NULL,

    status text NOT NULL DEFAULT 'RASCUNHO',

    origem text NOT NULL DEFAULT 'KENIA_IA',

    modelo_ia text,

    versao_metodologia text NOT NULL,

    orientacoes_gerais text,

    criado_em timestamptz NOT NULL DEFAULT now(),

    ativado_em timestamptz,

    CONSTRAINT planilhas_tipo_check

        CHECK (
            tipo IN (
                'CORRIDA',
                'FORTALECIMENTO'
            )
        ),

    CONSTRAINT planilhas_status_check

        CHECK (
            status IN (
                'RASCUNHO',
                'ATIVA',
                'CONCLUIDA',
                'SUBSTITUIDA',
                'CANCELADA'
            )
        ),

    CONSTRAINT planilhas_periodo_check

        CHECK (
            data_fim >= data_inicio

            AND data_fim - data_inicio <= 6
        ),

    CONSTRAINT planilhas_origem_check

        CHECK (
            origem IN (
                'KENIA_IA',
                'MOTOR_REGRAS',
                'PROFISSIONAL'
            )
        ),

    CONSTRAINT planilhas_titulo_check

        CHECK (
            length(trim(titulo))
            BETWEEN 3 AND 150
        )

);


-- =====================================================
-- 2. SESSOES DE TREINAMENTO
-- =====================================================

CREATE TABLE public.treinos_programados (

    id bigint GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    planilha_id bigint NOT NULL
        REFERENCES public.planilhas_treino(id)
        ON DELETE CASCADE,

    data_treino date NOT NULL,

    ordem integer NOT NULL DEFAULT 1,

    tipo_treino text NOT NULL,

    titulo text NOT NULL,

    descricao text NOT NULL,

    distancia_km numeric(8,2),

    duracao_minutos integer,

    intensidade text NOT NULL DEFAULT 'LEVE',

    aquecimento text,

    parte_principal text,

    desaquecimento text,

    exercicios jsonb NOT NULL DEFAULT '[]'::jsonb,

    status text NOT NULL DEFAULT 'PROGRAMADO',

    realizado_em timestamptz,

    feedback_atleta text,

    esforco_percebido integer,

    criado_em timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT treinos_ordem_check

        CHECK (ordem > 0),

    CONSTRAINT treinos_tipo_check

        CHECK (
            tipo_treino IN (
                'CAMINHADA',
                'CAMINHADA_CORRIDA',
                'RODAGEM',
                'REGENERATIVO',
                'INTERVALADO',
                'FARTLEK',
                'PROGRESSIVO',
                'LONGAO',
                'FORTALECIMENTO',
                'MOBILIDADE',
                'DESCANSO'
            )
        ),

    CONSTRAINT treinos_intensidade_check

        CHECK (
            intensidade IN (
                'DESCANSO',
                'LEVE',
                'MODERADA',
                'ALTA'
            )
        ),

    CONSTRAINT treinos_status_check

        CHECK (
            status IN (
                'PROGRAMADO',
                'REALIZADO',
                'NAO_REALIZADO',
                'CANCELADO'
            )
        ),

    CONSTRAINT treinos_distancia_check

        CHECK (
            distancia_km BETWEEN 0 AND 999
        ),

    CONSTRAINT treinos_duracao_check

        CHECK (
            duracao_minutos BETWEEN 1 AND 1440
        ),

    CONSTRAINT treinos_esforco_check

        CHECK (
            esforco_percebido BETWEEN 1 AND 10
        ),

    CONSTRAINT treinos_exercicios_check

        CHECK (
            jsonb_typeof(exercicios) = 'array'
        ),

    CONSTRAINT treinos_ordem_unique

        UNIQUE (
            planilha_id,
            data_treino,
            ordem
        )

);


-- =====================================================
-- 3. INDICES
-- =====================================================

CREATE INDEX idx_planilhas_avaliacao

ON public.planilhas_treino (
    avaliacao_id,
    tipo,
    data_inicio
);


CREATE INDEX idx_treinos_calendario

ON public.treinos_programados (
    planilha_id,
    data_treino
);


-- =====================================================
-- 4. SEGURANCA
-- =====================================================

ALTER TABLE public.planilhas_treino
ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.treinos_programados
ENABLE ROW LEVEL SECURITY;


REVOKE ALL ON TABLE

    public.planilhas_treino,
    public.treinos_programados

FROM PUBLIC, anon, authenticated;


REVOKE ALL ON SEQUENCE

    public.planilhas_treino_id_seq,
    public.treinos_programados_id_seq

FROM PUBLIC, anon, authenticated;


GRANT SELECT ON TABLE

    public.planilhas_treino,
    public.treinos_programados

TO authenticated;


-- =====================================================
-- 5. ATLETA CONSULTA SUAS PLANILHAS
-- =====================================================

CREATE POLICY atleta_consultar_planilhas

ON public.planilhas_treino

FOR SELECT

TO authenticated

USING (

    status <> 'RASCUNHO'

    AND EXISTS (

        SELECT 1

        FROM public.avaliacoes_esportivas a

        INNER JOIN public.inscricoes i
            ON i.id = a.inscricao_id

        WHERE a.id = planilhas_treino.avaliacao_id

        AND i.user_id = (SELECT auth.uid())

    )

);


-- =====================================================
-- 6. ATLETA CONSULTA SEUS TREINOS
-- =====================================================

CREATE POLICY atleta_consultar_treinos

ON public.treinos_programados

FOR SELECT

TO authenticated

USING (

    EXISTS (

        SELECT 1

        FROM public.planilhas_treino p

        WHERE p.id = treinos_programados.planilha_id

    )

);


-- =====================================================
-- 7. VALIDAR ELEGIBILIDADE PARA PERSONALIZACAO
-- =====================================================

CREATE FUNCTION public.pode_gerar_planilha(

    p_avaliacao_id bigint

)

RETURNS boolean

LANGUAGE sql

STABLE

SECURITY DEFINER

SET search_path = ''

AS $$

    SELECT EXISTS (

        SELECT 1

        FROM public.avaliacoes_esportivas a

        INNER JOIN public.inscricoes i
            ON i.id = a.inscricao_id

        INNER JOIN public.temporadas t
            ON t.id = i.temporada_id

        WHERE a.id = p_avaliacao_id

        AND i.user_id = (SELECT auth.uid())

        AND i.status_inscricao = 'CONFIRMADO'

        AND a.consentimento_personalizacao = true

        AND a.consentimento_revogado_em IS NULL

        AND a.necessita_avaliacao_profissional = false

        AND t.status IN (
            'INSCRICOES_ABERTAS',
            'EM_ANDAMENTO'
        )

        AND t.data_fim >= (

            now() AT TIME ZONE 'America/Recife'

        )::date

        AND NOT EXISTS (

            SELECT 1

            FROM public.avaliacoes_esportivas nova

            WHERE nova.inscricao_id = a.inscricao_id

            AND (

                nova.criado_em,
                nova.id

            ) > (

                a.criado_em,
                a.id

            )

        )

    );

$$;


REVOKE ALL ON FUNCTION

public.pode_gerar_planilha(bigint)

FROM PUBLIC, anon, authenticated;


GRANT EXECUTE ON FUNCTION

public.pode_gerar_planilha(bigint)

TO authenticated;


-- =====================================================
-- 8. VALIDAR PERIODO DOS TREINOS
-- =====================================================

CREATE FUNCTION public.validar_periodo_treino()

RETURNS trigger

LANGUAGE plpgsql

SET search_path = ''

AS $$

DECLARE

    v_inicio date;

    v_fim date;

BEGIN

    SELECT

        p.data_inicio,
        p.data_fim

    INTO STRICT

        v_inicio,
        v_fim

    FROM public.planilhas_treino p

    WHERE p.id = NEW.planilha_id;


    IF NEW.data_treino < v_inicio

    OR NEW.data_treino > v_fim THEN

        RAISE EXCEPTION
            'Treino fora do periodo da planilha.';

    END IF;


    RETURN NEW;

END;

$$;


REVOKE ALL ON FUNCTION

public.validar_periodo_treino()

FROM PUBLIC, anon, authenticated;


CREATE TRIGGER trg_validar_periodo_treino

BEFORE INSERT OR UPDATE OF
    data_treino,
    planilha_id

ON public.treinos_programados

FOR EACH ROW

EXECUTE FUNCTION
public.validar_periodo_treino();


-- =====================================================
-- 9. REGISTRAR EXECUCAO DO TREINO
-- =====================================================

CREATE FUNCTION public.registrar_execucao_treino(

    p_treino_id bigint,

    p_realizado boolean,

    p_esforco_percebido integer DEFAULT NULL,

    p_feedback text DEFAULT NULL

)

RETURNS void

LANGUAGE plpgsql

SECURITY DEFINER

SET search_path = ''

AS $$

DECLARE

    v_user_id uuid := auth.uid();

BEGIN

    IF v_user_id IS NULL THEN

        RAISE EXCEPTION
            'Usuario nao autenticado.';

    END IF;


    IF p_realizado IS NULL THEN

        RAISE EXCEPTION
            'Informe se o treino foi realizado.';

    END IF;


    IF p_esforco_percebido IS NOT NULL

    AND p_esforco_percebido NOT BETWEEN 1 AND 10 THEN

        RAISE EXCEPTION
            'Esforco percebido deve estar entre 1 e 10.';

    END IF;


    IF length(coalesce(p_feedback, '')) > 500 THEN

        RAISE EXCEPTION
            'Feedback limitado a 500 caracteres.';

    END IF;


    UPDATE public.treinos_programados tr

    SET

        status = CASE

            WHEN p_realizado
                THEN 'REALIZADO'

            ELSE 'NAO_REALIZADO'

        END,

        realizado_em = CASE

            WHEN p_realizado THEN now()

            ELSE NULL

        END,

        esforco_percebido = CASE

            WHEN p_realizado
                THEN p_esforco_percebido

            ELSE NULL

        END,

        feedback_atleta = p_feedback

    FROM public.planilhas_treino p

    INNER JOIN public.avaliacoes_esportivas a
        ON a.id = p.avaliacao_id

    INNER JOIN public.inscricoes i
        ON i.id = a.inscricao_id

    WHERE tr.id = p_treino_id

    AND tr.planilha_id = p.id

    AND i.user_id = v_user_id

    AND i.status_inscricao = 'CONFIRMADO'

    AND a.consentimento_revogado_em IS NULL

    AND a.necessita_avaliacao_profissional = false

    AND p.status = 'ATIVA'

    AND tr.status IN (
        'PROGRAMADO',
        'REALIZADO',
        'NAO_REALIZADO'
    )

    AND tr.tipo_treino <> 'DESCANSO'

    AND tr.data_treino <= (

        now() AT TIME ZONE 'America/Recife'

    )::date

    AND NOT EXISTS (

        SELECT 1

        FROM public.avaliacoes_esportivas nova

        WHERE nova.inscricao_id = a.inscricao_id

        AND (nova.criado_em, nova.id)
            > (a.criado_em, a.id)

    );


    IF NOT FOUND THEN

        RAISE EXCEPTION
            'Treino indisponivel para registro.';

    END IF;

END;

$$;


REVOKE ALL ON FUNCTION

public.registrar_execucao_treino(
    bigint,
    boolean,
    integer,
    text
)

FROM PUBLIC, anon, authenticated;


GRANT EXECUTE ON FUNCTION

public.registrar_execucao_treino(
    bigint,
    boolean,
    integer,
    text
)

TO authenticated;


COMMIT;