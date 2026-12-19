-- =====================================================
-- CORRA POR VOCE 2.0
-- MIGRACAO 014 - AVALIACAO ESPORTIVA
-- =====================================================

BEGIN;

SET LOCAL lock_timeout = '5s';


-- =====================================================
-- 1. TABELA DE AVALIACOES ESPORTIVAS
-- =====================================================

CREATE TABLE public.avaliacoes_esportivas (

    id bigint GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    inscricao_id bigint NOT NULL
        REFERENCES public.inscricoes(id)
        ON DELETE RESTRICT,

    faixa_etaria text NOT NULL,

    nivel_experiencia text NOT NULL,

    meses_corrida integer NOT NULL DEFAULT 0,

    distancia_habitual_km numeric(8,2),

    maior_distancia_km numeric(8,2),

    volume_semanal_km numeric(8,2),

    pace_medio_segundos integer,

    objetivo_principal text NOT NULL,

    dias_corrida integer NOT NULL,

    minutos_por_treino integer NOT NULL,

    pratica_fortalecimento boolean
        NOT NULL DEFAULT false,

    dias_fortalecimento integer
        NOT NULL DEFAULT 0,

    local_fortalecimento text NOT NULL,

    qualidade_sono integer,

    disposicao integer,

    necessita_avaliacao_profissional boolean
        NOT NULL,

    consentimento_personalizacao boolean
        NOT NULL,

    versao_consentimento text NOT NULL,

    consentimento_em timestamptz
        NOT NULL DEFAULT now(),

    consentimento_revogado_em timestamptz,

    criado_em timestamptz
        NOT NULL DEFAULT now(),


    -- VALIDACOES

    CONSTRAINT avaliacao_faixa_etaria_check

        CHECK (
            faixa_etaria IN (
                '18-29',
                '30-39',
                '40-49',
                '50-59',
                '60-69',
                '70+'
            )
        ),


    CONSTRAINT avaliacao_nivel_check

        CHECK (
            nivel_experiencia IN (
                'INICIANTE',
                'INTERMEDIARIO',
                'AVANCADO'
            )
        ),


    CONSTRAINT avaliacao_experiencia_check

        CHECK (meses_corrida BETWEEN 0 AND 1200),


    CONSTRAINT avaliacao_distancia_check

        CHECK (
            distancia_habitual_km BETWEEN 0 AND 999
            AND maior_distancia_km BETWEEN 0 AND 999
            AND volume_semanal_km BETWEEN 0 AND 999
        ),


    CONSTRAINT avaliacao_pace_check

        CHECK (
            pace_medio_segundos BETWEEN 120 AND 1800
        ),


    CONSTRAINT avaliacao_objetivo_check

        CHECK (
            objetivo_principal IN (
                'CONCLUIR_META',
                'MELHORAR_RESISTENCIA',
                'MELHORAR_VELOCIDADE',
                'CONDICIONAMENTO',
                'RETOMAR_TREINAMENTOS'
            )
        ),


    CONSTRAINT avaliacao_dias_corrida_check

        CHECK (dias_corrida BETWEEN 1 AND 7),


    CONSTRAINT avaliacao_tempo_check

        CHECK (minutos_por_treino BETWEEN 10 AND 240),


    CONSTRAINT avaliacao_fortalecimento_check

        CHECK (dias_fortalecimento BETWEEN 0 AND 7),


    CONSTRAINT avaliacao_local_check

        CHECK (
            local_fortalecimento IN (
                'CASA',
                'ACADEMIA',
                'AR_LIVRE',
                'NAO_DISPONIVEL'
            )
        ),


    CONSTRAINT avaliacao_sono_check

        CHECK (qualidade_sono BETWEEN 1 AND 5),


    CONSTRAINT avaliacao_disposicao_check

        CHECK (disposicao BETWEEN 1 AND 5),


    CONSTRAINT avaliacao_consentimento_check

        CHECK (
            consentimento_personalizacao = true
        )

);


-- =====================================================
-- 2. INDICE PARA HISTORICO DE AVALIACOES
-- =====================================================

CREATE INDEX idx_avaliacoes_inscricao

ON public.avaliacoes_esportivas (

    inscricao_id,
    criado_em DESC,
    id DESC

);


-- =====================================================
-- 3. SEGURANCA E PRIVACIDADE
-- =====================================================

ALTER TABLE public.avaliacoes_esportivas

ENABLE ROW LEVEL SECURITY;


REVOKE ALL ON TABLE

public.avaliacoes_esportivas

FROM PUBLIC, anon, authenticated;


REVOKE ALL ON SEQUENCE

public.avaliacoes_esportivas_id_seq

FROM PUBLIC, anon, authenticated;


GRANT SELECT ON TABLE

public.avaliacoes_esportivas

TO authenticated;


-- =====================================================
-- 4. ATLETA CONSULTA APENAS SUAS AVALIACOES
-- =====================================================

CREATE POLICY atleta_consultar_avaliacoes

ON public.avaliacoes_esportivas

FOR SELECT

TO authenticated

USING (

    EXISTS (

        SELECT 1

        FROM public.inscricoes i

        WHERE i.id =
            avaliacoes_esportivas.inscricao_id

        AND i.user_id = (SELECT auth.uid())

    )

);


-- =====================================================
-- 5. REGISTRAR AVALIACAO ESPORTIVA
-- =====================================================

CREATE FUNCTION public.registrar_avaliacao_esportiva(

    p_inscricao_id bigint,
    p_faixa_etaria text,
    p_nivel_experiencia text,
    p_meses_corrida integer,
    p_distancia_habitual_km numeric,
    p_maior_distancia_km numeric,
    p_volume_semanal_km numeric,
    p_pace_medio_segundos integer,
    p_objetivo_principal text,
    p_dias_corrida integer,
    p_minutos_por_treino integer,
    p_pratica_fortalecimento boolean,
    p_dias_fortalecimento integer,
    p_local_fortalecimento text,
    p_qualidade_sono integer,
    p_disposicao integer,
    p_necessita_avaliacao_profissional boolean,
    p_consentimento boolean,
    p_versao_consentimento text

)

RETURNS bigint

LANGUAGE plpgsql

SECURITY DEFINER

SET search_path = ''

AS $$

DECLARE

    v_user_id uuid := auth.uid();

    v_inscricao public.inscricoes%ROWTYPE;

    v_temporada public.temporadas%ROWTYPE;

    v_avaliacao_id bigint;

BEGIN


    -- VALIDAR AUTENTICACAO

    IF v_user_id IS NULL THEN

        RAISE EXCEPTION
            'Usuario nao autenticado.';

    END IF;


    -- VALIDAR CONSENTIMENTO

    IF p_consentimento IS DISTINCT FROM true THEN

        RAISE EXCEPTION
            'A personalizacao exige consentimento.';

    END IF;


    IF p_versao_consentimento IS DISTINCT FROM '1.0' THEN

        RAISE EXCEPTION
            'Versao de consentimento invalida.';

    END IF;


    -- VALIDAR INSCRICAO

    SELECT i.*

    INTO v_inscricao

    FROM public.inscricoes i

    WHERE i.id = p_inscricao_id

    AND i.user_id = v_user_id

    FOR UPDATE;


    IF NOT FOUND THEN

        RAISE EXCEPTION
            'Inscricao nao encontrada.';

    END IF;


    IF v_inscricao.status_inscricao
        <> 'CONFIRMADO' THEN

        RAISE EXCEPTION
            'Sua inscricao precisa estar confirmada.';

    END IF;


    -- VALIDAR TEMPORADA

    SELECT t.*

    INTO STRICT v_temporada

    FROM public.temporadas t

    WHERE t.id = v_inscricao.temporada_id

    FOR SHARE;


    IF v_temporada.status NOT IN (

        'INSCRICOES_ABERTAS',
        'EM_ANDAMENTO'

    )

    OR v_temporada.data_fim < (
        now() AT TIME ZONE 'America/Recife'
    )::date

    THEN

        RAISE EXCEPTION
            'Temporada indisponivel para avaliacao.';

    END IF;


    -- LIMITAR FREQUENCIA DE NOVAS AVALIACOES

    IF EXISTS (

        SELECT 1

        FROM public.avaliacoes_esportivas a

        WHERE a.inscricao_id = p_inscricao_id

        AND a.criado_em >
            now() - interval '1 minute'

    ) THEN

        RAISE EXCEPTION
            'Aguarde um minuto para uma nova avaliacao.';

    END IF;


    -- REGISTRAR AVALIACAO

    INSERT INTO public.avaliacoes_esportivas (

        inscricao_id,
        faixa_etaria,
        nivel_experiencia,
        meses_corrida,
        distancia_habitual_km,
        maior_distancia_km,
        volume_semanal_km,
        pace_medio_segundos,
        objetivo_principal,
        dias_corrida,
        minutos_por_treino,
        pratica_fortalecimento,
        dias_fortalecimento,
        local_fortalecimento,
        qualidade_sono,
        disposicao,
        necessita_avaliacao_profissional,
        consentimento_personalizacao,
        versao_consentimento

    )

    VALUES (

        p_inscricao_id,
        p_faixa_etaria,
        p_nivel_experiencia,
        p_meses_corrida,
        p_distancia_habitual_km,
        p_maior_distancia_km,
        p_volume_semanal_km,
        p_pace_medio_segundos,
        p_objetivo_principal,
        p_dias_corrida,
        p_minutos_por_treino,
        p_pratica_fortalecimento,
        p_dias_fortalecimento,
        p_local_fortalecimento,
        p_qualidade_sono,
        p_disposicao,
        p_necessita_avaliacao_profissional,
        true,
        p_versao_consentimento

    )

    RETURNING id

    INTO v_avaliacao_id;


    RETURN v_avaliacao_id;

END;

$$;


-- =====================================================
-- 6. PERMISSOES DA FUNCAO
-- =====================================================

REVOKE ALL ON FUNCTION

public.registrar_avaliacao_esportiva(

    bigint,
    text,
    text,
    integer,
    numeric,
    numeric,
    numeric,
    integer,
    text,
    integer,
    integer,
    boolean,
    integer,
    text,
    integer,
    integer,
    boolean,
    boolean,
    text

)

FROM PUBLIC, anon, authenticated;


GRANT EXECUTE ON FUNCTION

public.registrar_avaliacao_esportiva(

    bigint,
    text,
    text,
    integer,
    numeric,
    numeric,
    numeric,
    integer,
    text,
    integer,
    integer,
    boolean,
    integer,
    text,
    integer,
    integer,
    boolean,
    boolean,
    text

)

TO authenticated;


-- =====================================================
-- 7. CONSULTAR AVALIACAO MAIS RECENTE
-- =====================================================

CREATE FUNCTION public.minha_avaliacao_esportiva(

    p_inscricao_id bigint

)

RETURNS SETOF public.avaliacoes_esportivas

LANGUAGE sql

STABLE

SECURITY INVOKER

SET search_path = ''

AS $$

    SELECT a.*

    FROM public.avaliacoes_esportivas a

    INNER JOIN public.inscricoes i
        ON i.id = a.inscricao_id

    WHERE a.inscricao_id = p_inscricao_id

    AND i.user_id = (SELECT auth.uid())

    AND a.consentimento_revogado_em IS NULL

    ORDER BY a.criado_em DESC, a.id DESC

    LIMIT 1;

$$;


REVOKE ALL ON FUNCTION

public.minha_avaliacao_esportiva(bigint)

FROM PUBLIC, anon, authenticated;


GRANT EXECUTE ON FUNCTION

public.minha_avaliacao_esportiva(bigint)

TO authenticated;


-- =====================================================
-- 8. REVOGAR CONSENTIMENTO
-- =====================================================

CREATE FUNCTION public.revogar_consentimento_esportivo(

    p_inscricao_id bigint

)

RETURNS void

LANGUAGE plpgsql

SECURITY DEFINER

SET search_path = ''

AS $$

BEGIN

    PERFORM 1

    FROM public.inscricoes i

    WHERE i.id = p_inscricao_id

    AND i.user_id = (SELECT auth.uid())

    FOR UPDATE;


    IF NOT FOUND THEN

        RAISE EXCEPTION
            'Inscricao nao encontrada.';

    END IF;


    UPDATE public.avaliacoes_esportivas a

    SET consentimento_revogado_em = now()

    WHERE a.inscricao_id = p_inscricao_id

    AND a.consentimento_revogado_em IS NULL;

END;

$$;


REVOKE ALL ON FUNCTION

public.revogar_consentimento_esportivo(bigint)

FROM PUBLIC, anon, authenticated;


GRANT EXECUTE ON FUNCTION

public.revogar_consentimento_esportivo(bigint)

TO authenticated;


COMMIT;