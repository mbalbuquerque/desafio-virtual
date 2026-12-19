-- =====================================================
-- CORRA POR VOCE 2.0
-- MIGRACAO 016 - CALENDARIO ESPORTIVO
-- =====================================================

BEGIN;

SET LOCAL lock_timeout = '5s';


-- =====================================================
-- 1. PREFERENCIAS DO CALENDARIO
-- =====================================================

CREATE TABLE public.preferencias_calendario (

    user_id uuid PRIMARY KEY
        REFERENCES auth.users(id)
        ON DELETE CASCADE,

    visualizacao text NOT NULL DEFAULT 'SEMANAL',

    lembretes_ativos boolean NOT NULL DEFAULT false,

    horario_lembrete time NOT NULL DEFAULT '19:00',

    antecedencia_minutos integer NOT NULL DEFAULT 60,

    criado_em timestamptz NOT NULL DEFAULT now(),

    atualizado_em timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT calendario_visualizacao_check

        CHECK (
            visualizacao IN (
                'SEMANAL',
                'MENSAL'
            )
        ),

    CONSTRAINT calendario_antecedencia_check

        CHECK (
            antecedencia_minutos IN (
                15, 30, 60, 120, 1440
            )
        )

);


-- =====================================================
-- 2. SEGURANCA DAS PREFERENCIAS
-- =====================================================

ALTER TABLE public.preferencias_calendario

ENABLE ROW LEVEL SECURITY;


REVOKE ALL ON TABLE

public.preferencias_calendario

FROM PUBLIC, anon, authenticated;


GRANT SELECT ON TABLE

public.preferencias_calendario

TO authenticated;


CREATE POLICY atleta_consultar_preferencias

ON public.preferencias_calendario

FOR SELECT

TO authenticated

USING (

    user_id = (SELECT auth.uid())

);


-- =====================================================
-- 3. SALVAR PREFERENCIAS
-- =====================================================

CREATE FUNCTION public.salvar_preferencias_calendario(

    p_visualizacao text,

    p_lembretes_ativos boolean,

    p_horario_lembrete time,

    p_antecedencia_minutos integer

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


    INSERT INTO public.preferencias_calendario (

        user_id,
        visualizacao,
        lembretes_ativos,
        horario_lembrete,
        antecedencia_minutos

    )

    VALUES (

        v_user_id,
        p_visualizacao,
        p_lembretes_ativos,
        p_horario_lembrete,
        p_antecedencia_minutos

    )

    ON CONFLICT (user_id)

    DO UPDATE SET

        visualizacao =
            EXCLUDED.visualizacao,

        lembretes_ativos =
            EXCLUDED.lembretes_ativos,

        horario_lembrete =
            EXCLUDED.horario_lembrete,

        antecedencia_minutos =
            EXCLUDED.antecedencia_minutos,

        atualizado_em = now();

END;

$$;


REVOKE ALL ON FUNCTION

public.salvar_preferencias_calendario(
    text,
    boolean,
    time,
    integer
)

FROM PUBLIC, anon, authenticated;


GRANT EXECUTE ON FUNCTION

public.salvar_preferencias_calendario(
    text,
    boolean,
    time,
    integer
)

TO authenticated;


-- =====================================================
-- 4. CONSULTAR CALENDARIO INDIVIDUAL
-- =====================================================

CREATE FUNCTION public.meu_calendario(

    p_inscricao_id bigint,

    p_data_inicio date,

    p_data_fim date

)

RETURNS TABLE (

    treino_id bigint,

    planilha_id bigint,

    data_treino date,

    ordem integer,

    tipo_planilha text,

    tipo_treino text,

    titulo text,

    descricao text,

    distancia_km numeric,

    duracao_minutos integer,

    intensidade text,

    status text,

    realizado_em timestamptz

)

LANGUAGE plpgsql

STABLE

SECURITY INVOKER

SET search_path = ''

AS $$

BEGIN

    IF auth.uid() IS NULL THEN

        RAISE EXCEPTION
            'Usuario nao autenticado.';

    END IF;


    IF p_data_inicio IS NULL

    OR p_data_fim IS NULL

    OR NOT isfinite(p_data_inicio)

    OR NOT isfinite(p_data_fim)

    OR p_data_fim < p_data_inicio

    OR p_data_fim - p_data_inicio > 41

    THEN

        RAISE EXCEPTION
            'Periodo de consulta invalido.';

    END IF;


    RETURN QUERY

    SELECT

        tr.id,

        p.id,

        tr.data_treino,

        tr.ordem,

        p.tipo,

        tr.tipo_treino,

        tr.titulo,

        tr.descricao,

        tr.distancia_km,

        tr.duracao_minutos,

        tr.intensidade,

        tr.status,

        tr.realizado_em

    FROM public.treinos_programados tr

    INNER JOIN public.planilhas_treino p
        ON p.id = tr.planilha_id

    INNER JOIN public.avaliacoes_esportivas a
        ON a.id = p.avaliacao_id

    INNER JOIN public.inscricoes i
        ON i.id = a.inscricao_id

    WHERE i.id = p_inscricao_id

    AND i.user_id = (SELECT auth.uid())

    AND i.status_inscricao = 'CONFIRMADO'

    AND p.status IN (
        'ATIVA',
        'CONCLUIDA'
    )

    AND tr.status <> 'CANCELADO'

    AND tr.data_treino BETWEEN
        p_data_inicio AND p_data_fim

    AND a.consentimento_revogado_em IS NULL

    AND a.necessita_avaliacao_profissional = false

    AND (

        -- Preservar sessoes historicas realizadas

        tr.status = 'REALIZADO'

        OR (

            p.status = 'ATIVA'

            AND NOT EXISTS (

                SELECT 1

                FROM public.avaliacoes_esportivas nova

                WHERE nova.inscricao_id = a.inscricao_id

                AND (nova.criado_em, nova.id)
                    > (a.criado_em, a.id)

            )

        )

    )

    ORDER BY

        tr.data_treino,

        tr.ordem,

        tr.id;

END;

$$;


REVOKE ALL ON FUNCTION

public.meu_calendario(
    bigint,
    date,
    date
)

FROM PUBLIC, anon, authenticated;


GRANT EXECUTE ON FUNCTION

public.meu_calendario(
    bigint,
    date,
    date
)

TO authenticated;


-- =====================================================
-- 5. CONSULTAR TREINOS DO DIA
-- =====================================================

CREATE FUNCTION public.meus_treinos_hoje(

    p_inscricao_id bigint

)

RETURNS TABLE (

    treino_id bigint,

    tipo_planilha text,

    tipo_treino text,

    titulo text,

    descricao text,

    distancia_km numeric,

    duracao_minutos integer,

    intensidade text,

    status text

)

LANGUAGE sql

STABLE

SECURITY INVOKER

SET search_path = ''

AS $$

    SELECT

        c.treino_id,

        c.tipo_planilha,

        c.tipo_treino,

        c.titulo,

        c.descricao,

        c.distancia_km,

        c.duracao_minutos,

        c.intensidade,

        c.status

    FROM public.meu_calendario(

        p_inscricao_id,

        (now() AT TIME ZONE 'America/Recife')::date,

        (now() AT TIME ZONE 'America/Recife')::date

    ) c

    ORDER BY c.ordem, c.treino_id;

$$;


REVOKE ALL ON FUNCTION

public.meus_treinos_hoje(bigint)

FROM PUBLIC, anon, authenticated;


GRANT EXECUTE ON FUNCTION

public.meus_treinos_hoje(bigint)

TO authenticated;


-- =====================================================
-- 6. RESUMO SEMANAL
-- =====================================================

CREATE FUNCTION public.meu_resumo_semanal(

    p_inscricao_id bigint,

    p_inicio_semana date

)

RETURNS TABLE (

    treinos_programados bigint,

    treinos_realizados bigint,

    treinos_pendentes bigint,

    treinos_nao_realizados bigint,

    dias_descanso bigint,

    percentual_execucao numeric,

    km_planejados numeric,

    km_aprovados numeric

)

LANGUAGE sql

STABLE

SECURITY INVOKER

SET search_path = ''

AS $$

    WITH calendario AS (

        SELECT c.*

        FROM public.meu_calendario(

            p_inscricao_id,

            p_inicio_semana,

            p_inicio_semana + 6

        ) c

    ),

    resumo AS (

        SELECT

            COUNT(*) FILTER (

                WHERE c.tipo_treino <> 'DESCANSO'

            ) AS programados,


            COUNT(*) FILTER (

                WHERE c.tipo_treino <> 'DESCANSO'

                AND c.status = 'REALIZADO'

            ) AS realizados,


            COUNT(*) FILTER (

                WHERE c.tipo_treino <> 'DESCANSO'

                AND c.status = 'PROGRAMADO'

            ) AS pendentes,


            COUNT(*) FILTER (

                WHERE c.tipo_treino <> 'DESCANSO'

                AND c.status = 'NAO_REALIZADO'

            ) AS nao_realizados,


            COUNT(DISTINCT c.data_treino) FILTER (

                WHERE c.tipo_treino = 'DESCANSO'

                AND NOT EXISTS (

                    SELECT 1

                    FROM calendario outro

                    WHERE outro.data_treino =
                        c.data_treino

                    AND outro.tipo_treino <>
                        'DESCANSO'

                )

            ) AS descanso,


            coalesce(

                SUM(c.distancia_km) FILTER (

                    WHERE c.tipo_planilha = 'CORRIDA'

                    AND c.tipo_treino <> 'DESCANSO'

                ),

                0

            ) AS distancia

        FROM calendario c

    )

    SELECT

        r.programados,

        r.realizados,

        r.pendentes,

        r.nao_realizados,

        r.descanso,

        CASE

            WHEN r.programados = 0 THEN 0::numeric

            ELSE round(

                r.realizados::numeric

                / r.programados * 100,

                2

            )

        END,

        r.distancia,

        (

            SELECT coalesce(

                SUM(at.distancia_km), 0

            )

            FROM public.atividades at

            INNER JOIN public.inscricoes i
                ON i.id = at.inscricao_id

            WHERE at.inscricao_id = p_inscricao_id

            AND i.user_id = (SELECT auth.uid())

            AND at.status = 'APROVADA'

            AND at.data_atividade BETWEEN

                p_inicio_semana

                AND p_inicio_semana + 6

        )

    FROM resumo r

    WHERE EXISTS (

        SELECT 1

        FROM public.inscricoes i

        WHERE i.id = p_inscricao_id

        AND i.user_id = (SELECT auth.uid())

    );

$$;


REVOKE ALL ON FUNCTION

public.meu_resumo_semanal(
    bigint,
    date
)

FROM PUBLIC, anon, authenticated;


GRANT EXECUTE ON FUNCTION

public.meu_resumo_semanal(
    bigint,
    date
)

TO authenticated;


-- =====================================================
-- 7. RESUMO DO DESAFIO INDIVIDUAL
-- =====================================================

CREATE FUNCTION public.meu_resumo_desafio(

    p_inscricao_id bigint

)

RETURNS TABLE (

    codigo_temporada text,

    categoria text,

    meta_km numeric,

    km_aprovados numeric,

    km_restantes numeric,

    percentual_meta numeric,

    dias_restantes integer,

    media_diaria_necessaria numeric,

    data_inicio date,

    data_fim date,

    meta_atingida_em timestamptz,

    status_inscricao text

)

LANGUAGE sql

STABLE

SECURITY DEFINER

SET search_path = ''

AS $$

    WITH dados AS (

        SELECT

            t.codigo,

            m.nome AS categoria,

            m.meta_km,

            coalesce(

                i.km_percorrido, 0

            )::numeric AS km,

            t.data_inicio,

            t.data_fim,

            i.meta_atingida_em,

            i.status_inscricao,

            greatest(

                t.data_fim - greatest(

                    t.data_inicio,

                    (
                        now() AT TIME ZONE
                        'America/Recife'
                    )::date

                ) + 1,

                0

            ) AS dias

        FROM public.inscricoes i

        INNER JOIN public.temporadas t
            ON t.id = i.temporada_id

        INNER JOIN public.modalidades m
            ON m.id = i.modalidade_id
            AND m.temporada_id = i.temporada_id

        WHERE i.id = p_inscricao_id

        AND i.user_id = (SELECT auth.uid())

    )

    SELECT

        d.codigo,

        d.categoria,

        d.meta_km,

        round(d.km, 2),

        greatest(

            d.meta_km - d.km, 0

        ),

        round(

            d.km / d.meta_km * 100,

            2

        ),

        d.dias,

        CASE

            WHEN d.dias = 0 THEN NULL

            ELSE round(

                greatest(

                    d.meta_km - d.km, 0

                ) / d.dias,

                2

            )

        END,

        d.data_inicio,

        d.data_fim,

        d.meta_atingida_em,

        d.status_inscricao

    FROM dados d;

$$;


REVOKE ALL ON FUNCTION

public.meu_resumo_desafio(bigint)

FROM PUBLIC, anon, authenticated;


GRANT EXECUTE ON FUNCTION

public.meu_resumo_desafio(bigint)

TO authenticated;


COMMIT;