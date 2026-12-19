-- =====================================================
-- CORRA POR VOCE 2.0
-- MIGRACAO 017 - CONQUISTAS E GAMIFICACAO
-- =====================================================

BEGIN;

SET LOCAL lock_timeout = '5s';


-- =====================================================
-- 1. CATALOGO DE CONQUISTAS
-- =====================================================

CREATE TABLE public.conquistas (

    id bigint GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    codigo text NOT NULL UNIQUE,

    nome text NOT NULL,

    descricao text NOT NULL,

    tipo text NOT NULL,

    percentual_meta integer,

    icone text NOT NULL,

    ordem integer NOT NULL DEFAULT 0,

    ativa boolean NOT NULL DEFAULT true,

    criado_em timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT conquistas_tipo_check

        CHECK (
            tipo IN (
                'PRIMEIRA_ATIVIDADE',
                'PERCENTUAL_META',
                'PODIO_OFICIAL'
            )
        ),

    CONSTRAINT conquistas_percentual_check

        CHECK (

            (
                tipo = 'PERCENTUAL_META'

                AND percentual_meta IS NOT NULL

                AND percentual_meta BETWEEN 1 AND 100
            )

            OR

            (
                tipo <> 'PERCENTUAL_META'

                AND percentual_meta IS NULL
            )

        ),

    CONSTRAINT conquistas_ordem_check

        CHECK (ordem >= 0)

);


-- =====================================================
-- 2. CADASTRAR CONQUISTAS INICIAIS
-- =====================================================

INSERT INTO public.conquistas (

    codigo,
    nome,
    descricao,
    tipo,
    percentual_meta,
    icone,
    ordem

)

VALUES

(
    'PRIMEIROS_PASSOS',
    'Primeiros passos',
    'Primeira atividade aprovada.',
    'PRIMEIRA_ATIVIDADE',
    NULL,
    'footprints',
    1
),

(
    'META_25',
    'Rumo a meta',
    'Concluiu 25% da meta.',
    'PERCENTUAL_META',
    25,
    'target',
    2
),

(
    'META_50',
    'Meio do caminho',
    'Concluiu 50% da meta.',
    'PERCENTUAL_META',
    50,
    'zap',
    3
),

(
    'META_75',
    'Reta final',
    'Concluiu 75% da meta.',
    'PERCENTUAL_META',
    75,
    'flag',
    4
),

(
    'META_100',
    'Missao cumprida',
    'Concluiu 100% da meta.',
    'PERCENTUAL_META',
    100,
    'medal',
    5
),

(
    'PODIO_OFICIAL',
    'Lugar no podio',
    'Conquistou um trofeu oficial.',
    'PODIO_OFICIAL',
    NULL,
    'trophy',
    6
);


-- =====================================================
-- 3. SEGURANCA DO CATALOGO
-- =====================================================

ALTER TABLE public.conquistas

ENABLE ROW LEVEL SECURITY;


REVOKE ALL ON TABLE

public.conquistas

FROM PUBLIC, anon, authenticated;


REVOKE ALL ON SEQUENCE

public.conquistas_id_seq

FROM PUBLIC, anon, authenticated;


GRANT SELECT ON TABLE

public.conquistas

TO authenticated;


CREATE POLICY consultar_conquistas_ativas

ON public.conquistas

FOR SELECT

TO authenticated

USING (ativa = true);


-- =====================================================
-- 4. CONSULTAR CONQUISTAS DO ATLETA
-- =====================================================

CREATE FUNCTION public.minhas_conquistas(

    p_inscricao_id bigint

)

RETURNS TABLE (

    codigo text,

    nome text,

    descricao text,

    icone text,

    ordem integer,

    desbloqueada boolean,

    progresso_percentual numeric,

    desbloqueada_em timestamptz

)

LANGUAGE sql

STABLE

SECURITY DEFINER

SET search_path = ''

AS $$

    WITH atleta AS (

        SELECT

            i.id,

            m.meta_km,

            t.homologado_em

        FROM public.inscricoes i

        INNER JOIN public.modalidades m

            ON m.id = i.modalidade_id

            AND m.temporada_id = i.temporada_id

        INNER JOIN public.temporadas t

            ON t.id = i.temporada_id

        WHERE i.id = p_inscricao_id

        AND i.user_id = (SELECT auth.uid())

        AND i.status_inscricao = 'CONFIRMADO'

        AND t.codigo <> '2026-T4'

        AND t.status IN (

            'EM_ANDAMENTO',

            'ENCERRADA'

        )

    ),

    atividades_aprovadas AS (

        SELECT

            a.id,

            a.realizada_em,

            a.distancia_km,

            SUM(a.distancia_km) OVER (

                ORDER BY a.realizada_em, a.id

                ROWS BETWEEN

                    UNBOUNDED PRECEDING

                    AND CURRENT ROW

            ) AS acumulado

        FROM public.atividades a

        INNER JOIN atleta i

            ON i.id = a.inscricao_id

        WHERE a.status = 'APROVADA'

        AND a.realizada_em IS NOT NULL

    ),

    desempenho AS (

        SELECT

            coalesce(

                SUM(a.distancia_km),

                0

            ) AS total_km,

            MIN(a.realizada_em)
                AS primeira_atividade

        FROM atividades_aprovadas a

    ),

    resultados AS (

        SELECT

            c.codigo,

            c.nome,

            c.descricao,

            c.icone,

            c.ordem,

            CASE

                WHEN c.tipo = 'PRIMEIRA_ATIVIDADE'

                THEN d.primeira_atividade


                WHEN c.tipo = 'PERCENTUAL_META'

                THEN (

                    SELECT MIN(a.realizada_em)

                    FROM atividades_aprovadas a

                    WHERE a.acumulado >=

                        i.meta_km

                        * c.percentual_meta

                        / 100.0

                )


                WHEN c.tipo = 'PODIO_OFICIAL'

                AND i.homologado_em IS NOT NULL

                AND EXISTS (

                    SELECT 1

                    FROM public.premiacoes p

                    WHERE p.inscricao_id = i.id

                    AND p.trofeu = true

                )

                THEN i.homologado_em


                ELSE NULL

            END AS data_conquista,

            CASE

                WHEN c.tipo = 'PRIMEIRA_ATIVIDADE'

                THEN CASE

                    WHEN d.primeira_atividade
                        IS NOT NULL

                    THEN 100::numeric

                    ELSE 0::numeric

                END


                WHEN c.tipo = 'PERCENTUAL_META'

                THEN least(

                    100::numeric,

                    round(

                        d.total_km

                        / (

                            i.meta_km

                            * c.percentual_meta

                            / 100.0

                        )

                        * 100,

                        2

                    )

                )


                WHEN c.tipo = 'PODIO_OFICIAL'

                THEN CASE

                    WHEN i.homologado_em IS NOT NULL

                    AND EXISTS (

                        SELECT 1

                        FROM public.premiacoes p

                        WHERE p.inscricao_id = i.id

                        AND p.trofeu = true

                    )

                    THEN 100::numeric

                    ELSE 0::numeric

                END


                ELSE 0::numeric

            END AS progresso

        FROM atleta i

        CROSS JOIN desempenho d

        CROSS JOIN public.conquistas c

        WHERE c.ativa = true

    )

    SELECT

        r.codigo,

        r.nome,

        r.descricao,

        r.icone,

        r.ordem,

        r.data_conquista IS NOT NULL,

        r.progresso,

        r.data_conquista

    FROM resultados r

    ORDER BY r.ordem;

$$;


REVOKE ALL ON FUNCTION

public.minhas_conquistas(bigint)

FROM PUBLIC, anon, authenticated;


GRANT EXECUTE ON FUNCTION

public.minhas_conquistas(bigint)

TO authenticated;


-- =====================================================
-- 5. RESUMO DAS CONQUISTAS
-- =====================================================

CREATE FUNCTION public.meu_resumo_conquistas(

    p_inscricao_id bigint

)

RETURNS TABLE (

    total_conquistas bigint,

    desbloqueadas bigint,

    bloqueadas bigint,

    percentual_conquistas numeric

)

LANGUAGE sql

STABLE

SECURITY INVOKER

SET search_path = ''

AS $$

    SELECT

        COUNT(*),

        COUNT(*) FILTER (

            WHERE c.desbloqueada = true

        ),

        COUNT(*) FILTER (

            WHERE c.desbloqueada = false

        ),

        CASE

            WHEN COUNT(*) = 0

            THEN 0::numeric

            ELSE round(

                COUNT(*) FILTER (

                    WHERE c.desbloqueada = true

                )::numeric

                / COUNT(*) * 100,

                2

            )

        END

    FROM public.minhas_conquistas(

        p_inscricao_id

    ) c;

$$;


REVOKE ALL ON FUNCTION

public.meu_resumo_conquistas(bigint)

FROM PUBLIC, anon, authenticated;


GRANT EXECUTE ON FUNCTION

public.meu_resumo_conquistas(bigint)

TO authenticated;


-- =====================================================
-- 6. VALIDAR CATALOGO INICIAL
-- =====================================================

DO $$

BEGIN

    IF (

        SELECT COUNT(*)

        FROM public.conquistas

        WHERE ativa = true

    ) <> 6 THEN

        RAISE EXCEPTION

            'Catalogo inicial de conquistas invalido.';

    END IF;

END;

$$;


COMMIT;