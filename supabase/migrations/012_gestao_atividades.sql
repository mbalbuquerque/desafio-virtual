-- =====================================================
-- CORRA POR VOCE 2.0
-- MIGRACAO 012 - GESTAO DE ATIVIDADES
-- =====================================================

BEGIN;

SET LOCAL lock_timeout = '5s';


-- =====================================================
-- 1. NOVOS CAMPOS
-- =====================================================

ALTER TABLE public.atividades

ADD COLUMN realizada_em timestamptz,

ADD COLUMN comprovante_path text,

ADD COLUMN validado_por_id uuid;


ALTER TABLE public.inscricoes

ADD COLUMN meta_atingida_em timestamptz;


-- =====================================================
-- 2. IMPEDIR REUTILIZACAO DO MESMO ARQUIVO
-- =====================================================

CREATE UNIQUE INDEX uq_atividades_comprovante_path

ON public.atividades (comprovante_path)

WHERE comprovante_path IS NOT NULL;


-- =====================================================
-- 3. INDICE PARA CALCULO DE DESEMPENHO
-- =====================================================

CREATE INDEX idx_atividades_desempenho

ON public.atividades (

    inscricao_id,
    realizada_em,
    id

)

WHERE status = 'APROVADA';


-- =====================================================
-- 4. BUCKET PRIVADO PARA COMPROVANTES ESPORTIVOS
-- =====================================================

INSERT INTO storage.buckets (
    id,
    name,
    public,
    file_size_limit,
    allowed_mime_types
)
VALUES (
    'comprovantes-atividades',
    'comprovantes-atividades',
    false,
    5242880,
    ARRAY[
        'image/jpeg',
        'image/png',
        'image/webp'
    ]
)
ON CONFLICT (id)
DO UPDATE SET
    public = EXCLUDED.public,
    file_size_limit = EXCLUDED.file_size_limit,
    allowed_mime_types = EXCLUDED.allowed_mime_types;


-- =====================================================
-- 5. PERMITIR UPLOAD PELO ATLETA
-- =====================================================

CREATE POLICY atleta_enviar_comprovante_atividade

ON storage.objects

FOR INSERT

TO authenticated

WITH CHECK (

    bucket_id = 'comprovantes-atividades'

    AND (storage.foldername(name))[1]
        = (SELECT auth.uid())::text

    AND EXISTS (

        SELECT 1

        FROM public.inscricoes i

        WHERE i.user_id = (SELECT auth.uid())

        AND i.id::text =
            (storage.foldername(name))[2]

        AND i.status_inscricao = 'CONFIRMADO'

    )

);


-- =====================================================
-- 6. ATLETA CONSULTA SEUS COMPROVANTES
-- =====================================================

CREATE POLICY atleta_consultar_comprovante_atividade

ON storage.objects

FOR SELECT

TO authenticated

USING (

    bucket_id = 'comprovantes-atividades'

    AND (storage.foldername(name))[1]
        = (SELECT auth.uid())::text

);


-- =====================================================
-- 7. ADMIN CONSULTA COMPROVANTES
-- =====================================================

CREATE POLICY admin_consultar_comprovante_atividade

ON storage.objects

FOR SELECT

TO authenticated

USING (

    bucket_id = 'comprovantes-atividades'

    AND (SELECT public.eh_admin())

);


-- =====================================================
-- 8. REGISTRO SEGURO DA ATIVIDADE
-- =====================================================

CREATE FUNCTION public.registrar_atividade(

    p_inscricao_id bigint,
    p_realizada_em timestamptz,
    p_distancia_km numeric,
    p_tempo text,
    p_comprovante_path text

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

    v_data_atividade date;

    v_prefixo text;

    v_atividade_id bigint;

BEGIN

    -- AUTENTICACAO

    IF v_user_id IS NULL THEN

        RAISE EXCEPTION
            'Usuario nao autenticado.';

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
            'Sua inscricao ainda nao esta confirmada.';

    END IF;


    -- VALIDAR TEMPORADA

    SELECT t.*

    INTO STRICT v_temporada

    FROM public.temporadas t

    WHERE t.id = v_inscricao.temporada_id

    FOR SHARE;


    IF v_temporada.status <> 'EM_ANDAMENTO' THEN

        RAISE EXCEPTION
            'O desafio nao esta em andamento.';

    END IF;


    -- VALIDAR DATA E HORARIO

    IF p_realizada_em IS NULL

    OR NOT isfinite(p_realizada_em)

    OR p_realizada_em > now() THEN

        RAISE EXCEPTION
            'Data ou horario da atividade invalido.';

    END IF;


    v_data_atividade := (

        p_realizada_em
        AT TIME ZONE 'America/Recife'

    )::date;


    IF v_data_atividade < v_temporada.data_inicio

    OR v_data_atividade > v_temporada.data_fim THEN

        RAISE EXCEPTION
            'Atividade fora do periodo do desafio.';

    END IF;


    IF (

        now() AT TIME ZONE 'America/Recife'

    )::date > v_temporada.data_fim THEN

        RAISE EXCEPTION
            'Prazo de envio encerrado.';

    END IF;


    -- VALIDAR DISTANCIA

    IF p_distancia_km IS NULL

    OR p_distancia_km::text IN (
        'NaN', 'Infinity', '-Infinity'
    )

    OR p_distancia_km < 0.01

    OR p_distancia_km > 999999.99

    OR p_distancia_km <> round(p_distancia_km, 2)

    THEN

        RAISE EXCEPTION
            'Distancia invalida.';

    END IF;


    -- VALIDAR DURACAO

    IF p_tempo IS NULL

    OR p_tempo !~ '^[0-9]{2,3}:[0-5][0-9]:[0-5][0-9]$'

    OR p_tempo IN ('00:00:00', '000:00:00')

    THEN

        RAISE EXCEPTION
            'Informe a duracao no formato HH:MM:SS.';

    END IF;


    -- VALIDAR COMPROVANTE

    v_prefixo :=

        v_user_id::text || '/' ||

        p_inscricao_id::text || '/';


    IF p_comprovante_path IS NULL

    OR left(

        p_comprovante_path,
        length(v_prefixo)

    ) <> v_prefixo THEN

        RAISE EXCEPTION
            'Comprovante invalido.';

    END IF;


    IF NOT EXISTS (

        SELECT 1

        FROM storage.objects o

        WHERE o.bucket_id =
            'comprovantes-atividades'

        AND o.name = p_comprovante_path

    ) THEN

        RAISE EXCEPTION
            'Comprovante nao encontrado.';

    END IF;


    -- REGISTRAR ATIVIDADE

    INSERT INTO public.atividades (

        inscricao_id,
        data_atividade,
        realizada_em,
        distancia_km,
        tempo,
        comprovante_url,
        comprovante_path,
        status

    )

    VALUES (

        p_inscricao_id,
        v_data_atividade,
        p_realizada_em,
        p_distancia_km,
        p_tempo,
        p_comprovante_path,
        p_comprovante_path,
        'PENDENTE'

    )

    RETURNING id

    INTO v_atividade_id;


    RETURN v_atividade_id;


EXCEPTION

    WHEN unique_violation THEN

        RAISE EXCEPTION
            'Este arquivo ja foi utilizado.'

        USING ERRCODE = '23505';

END;

$$;


REVOKE ALL ON FUNCTION

public.registrar_atividade(
    bigint,
    timestamptz,
    numeric,
    text,
    text
)

FROM PUBLIC, anon, authenticated;


GRANT EXECUTE ON FUNCTION

public.registrar_atividade(
    bigint,
    timestamptz,
    numeric,
    text,
    text
)

TO authenticated;


-- =====================================================
-- 9. RECALCULAR DESEMPENHO DO ATLETA
-- =====================================================

CREATE FUNCTION public.recalcular_desempenho(

    p_inscricao_id bigint

)

RETURNS void

LANGUAGE plpgsql

SECURITY DEFINER

SET search_path = ''

AS $$

DECLARE

    v_meta numeric;

    v_total numeric;

    v_meta_atingida_em timestamptz;

BEGIN

    -- SERIALIZAR RECALCULOS DA MESMA INSCRICAO

    PERFORM 1

    FROM public.inscricoes i

    WHERE i.id = p_inscricao_id

    FOR UPDATE;


    IF NOT FOUND THEN

        RAISE EXCEPTION
            'Inscricao nao encontrada.';

    END IF;


    -- OBTER META DA CATEGORIA

    SELECT m.meta_km

    INTO v_meta

    FROM public.inscricoes i

    INNER JOIN public.modalidades m
        ON m.id = i.modalidade_id
        AND m.temporada_id = i.temporada_id

    WHERE i.id = p_inscricao_id;


    -- SOMAR ATIVIDADES APROVADAS

    SELECT coalesce(
        SUM(a.distancia_km), 0
    )

    INTO v_total

    FROM public.atividades a

    WHERE a.inscricao_id = p_inscricao_id

    AND a.status = 'APROVADA';


    -- IDENTIFICAR MOMENTO DA CONCLUSAO

    IF v_meta IS NOT NULL

    AND v_total >= v_meta THEN

        SELECT resultado.realizada_em

        INTO v_meta_atingida_em

        FROM (

            SELECT

                a.id,

                a.realizada_em,

                SUM(a.distancia_km) OVER (

                    ORDER BY a.realizada_em, a.id

                    ROWS BETWEEN
                        UNBOUNDED PRECEDING
                        AND CURRENT ROW

                ) AS acumulado

            FROM public.atividades a

            WHERE a.inscricao_id = p_inscricao_id

            AND a.status = 'APROVADA'

            AND a.realizada_em IS NOT NULL

        ) resultado

        WHERE resultado.acumulado >= v_meta

        ORDER BY
            resultado.realizada_em,
            resultado.id

        LIMIT 1;

    END IF;


    -- ATUALIZAR DESEMPENHO

    UPDATE public.inscricoes

    SET

        km_percorrido = v_total,

        meta_atingida_em = v_meta_atingida_em

    WHERE id = p_inscricao_id;

END;

$$;


REVOKE ALL ON FUNCTION

public.recalcular_desempenho(bigint)

FROM PUBLIC, anon, authenticated;


-- =====================================================
-- 10. VALIDACAO ADMINISTRATIVA
-- =====================================================

CREATE FUNCTION public.validar_atividade(

    p_atividade_id bigint,
    p_aprovada boolean,
    p_observacao text DEFAULT NULL

)

RETURNS void

LANGUAGE plpgsql

SECURITY DEFINER

SET search_path = ''

AS $$

DECLARE

    v_inscricao_id bigint;

    v_inscricao public.inscricoes%ROWTYPE;

    v_temporada public.temporadas%ROWTYPE;

BEGIN

    -- VALIDAR ADMINISTRADOR

    IF NOT public.eh_admin() THEN

        RAISE EXCEPTION
            'Acesso administrativo obrigatorio.';

    END IF;


    IF p_aprovada IS NULL THEN

        RAISE EXCEPTION
            'Informe a decisao da validacao.';

    END IF;


    IF p_aprovada = false

    AND coalesce(trim(p_observacao), '') = '' THEN

        RAISE EXCEPTION
            'Informe o motivo da rejeicao.';

    END IF;


    -- IDENTIFICAR INSCRICAO

    SELECT a.inscricao_id

    INTO v_inscricao_id

    FROM public.atividades a

    WHERE a.id = p_atividade_id;


    IF NOT FOUND THEN

        RAISE EXCEPTION
            'Atividade nao encontrada.';

    END IF;


    -- BLOQUEAR VALIDACOES CONCORRENTES

    SELECT i.*

    INTO STRICT v_inscricao

    FROM public.inscricoes i

    WHERE i.id = v_inscricao_id

    FOR UPDATE;


    SELECT t.*

    INTO STRICT v_temporada

    FROM public.temporadas t

    WHERE t.id = v_inscricao.temporada_id

    FOR SHARE;


    IF v_inscricao.status_inscricao
        <> 'CONFIRMADO'

    OR v_temporada.status <> 'EM_ANDAMENTO'

    THEN

        RAISE EXCEPTION
            'Inscricao ou temporada indisponivel.';

    END IF;


    -- APROVAR OU REJEITAR

    UPDATE public.atividades

    SET

        status = CASE

            WHEN p_aprovada
                THEN 'APROVADA'

            ELSE 'REJEITADA'

        END,

        observacao_admin = p_observacao,

        validado_em = now(),

        validado_por = auth.uid()::text,

        validado_por_id = auth.uid()

    WHERE id = p_atividade_id

    AND inscricao_id = v_inscricao_id

    AND status = 'PENDENTE'

    AND realizada_em IS NOT NULL

    AND comprovante_path IS NOT NULL;


    IF NOT FOUND THEN

        RAISE EXCEPTION
            'Atividade indisponivel para validacao.';

    END IF;


    -- ATUALIZAR DESEMPENHO AUTOMATICAMENTE

    PERFORM public.recalcular_desempenho(

        v_inscricao_id

    );

END;

$$;


REVOKE ALL ON FUNCTION

public.validar_atividade(
    bigint,
    boolean,
    text
)

FROM PUBLIC, anon, authenticated;


GRANT EXECUTE ON FUNCTION

public.validar_atividade(
    bigint,
    boolean,
    text
)

TO authenticated;


COMMIT;