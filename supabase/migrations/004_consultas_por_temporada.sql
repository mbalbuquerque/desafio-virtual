-- =====================================================
-- CORRA POR VOCE 2.0
-- MIGRACAO 004 - CONSULTAS POR TEMPORADA
-- REVISAO: ISOLAMENTO TRIMESTRAL
-- =====================================================

BEGIN;

SET LOCAL lock_timeout = '5s';


-- =====================================================
-- 1. PRESERVAR RANKING LEGADO DE 2026
-- =====================================================

CREATE OR REPLACE VIEW public.ranking_publico

WITH (security_invoker = false)

AS

SELECT
    i.id,
    i.nome,
    i.equipe,
    i.modalidade,
    i.km_percorrido

FROM public.inscricoes i

JOIN public.temporadas t
    ON t.id = i.temporada_id

WHERE t.codigo = '2026-T4';


-- =====================================================
-- 2. PRESERVAR HISTORICO LEGADO DE 2026
-- =====================================================

CREATE OR REPLACE VIEW public.atividades_publicas

WITH (security_invoker = false)

AS

SELECT
    i.nome,
    i.modalidade,
    a.data_atividade,
    a.distancia_km,
    a.tempo,
    a.status

FROM public.atividades a

JOIN public.inscricoes i
    ON i.id = a.inscricao_id

JOIN public.temporadas t
    ON t.id = i.temporada_id

WHERE t.codigo = '2026-T4'

AND a.status IN (
    'APROVADA',
    'PENDENTE'
);


-- =====================================================
-- 3. PRESERVAR CONTADOR LEGADO
-- =====================================================

CREATE OR REPLACE FUNCTION public.total_participantes()

RETURNS bigint

LANGUAGE sql

STABLE

SECURITY DEFINER

SET search_path = ''

AS $$

    SELECT COUNT(*)

    FROM public.inscricoes i

    JOIN public.temporadas t
        ON t.id = i.temporada_id

    WHERE t.codigo = '2026-T4';

$$;


-- =====================================================
-- 4. PRESERVAR CONSULTA LEGADA POR EMAIL
-- =====================================================

CREATE OR REPLACE FUNCTION
public.buscar_participante_por_email(
    p_email text
)

RETURNS TABLE (

    nome text,

    equipe text,

    modalidade text,

    km_percorrido double precision

)

LANGUAGE sql

STABLE

SECURITY DEFINER

SET search_path = ''

AS $$

    SELECT

        i.nome,

        i.equipe,

        i.modalidade,

        COALESCE(i.km_percorrido, 0)

    FROM public.inscricoes i

    JOIN public.temporadas t
        ON t.id = i.temporada_id

    WHERE t.codigo = '2026-T4'

    AND lower(trim(i.email)) =
        lower(trim(p_email))

    ORDER BY i.id

    LIMIT 1;

$$;


-- =====================================================
-- 5. CONTADOR POR TEMPORADA
-- =====================================================

CREATE FUNCTION
public.total_participantes_temporada(
    p_codigo text
)

RETURNS bigint

LANGUAGE sql

STABLE

SECURITY DEFINER

SET search_path = ''

AS $$

    SELECT COUNT(*)

    FROM public.inscricoes i

    JOIN public.temporadas t
        ON t.id = i.temporada_id

    WHERE t.codigo =
        upper(trim(p_codigo))

    AND t.status IN (

        'INSCRICOES_ABERTAS',

        'EM_ANDAMENTO',

        'ENCERRADA'

    );

$$;


-- =====================================================
-- 6. RANKING POR TEMPORADA
-- VERSAO INICIAL
-- FILTRO DE PAGAMENTO SERA APLICADO NA MIGRACAO 011
-- =====================================================

CREATE FUNCTION
public.ranking_por_temporada(
    p_codigo text
)

RETURNS TABLE (

    id bigint,

    nome text,

    equipe text,

    modalidade text,

    km_percorrido double precision

)

LANGUAGE sql

STABLE

SECURITY DEFINER

SET search_path = ''

AS $$

    SELECT

        i.id,

        i.nome,

        i.equipe,

        i.modalidade,

        COALESCE(i.km_percorrido, 0)

    FROM public.inscricoes i

    JOIN public.temporadas t
        ON t.id = i.temporada_id

    WHERE t.codigo =
        upper(trim(p_codigo))

    AND t.status IN (

        'EM_ANDAMENTO',

        'ENCERRADA'

    )

    ORDER BY

        COALESCE(i.km_percorrido, 0) DESC,

        i.id ASC;

$$;


-- =====================================================
-- 7. PERMISSOES DAS FUNCOES LEGADAS
-- =====================================================

REVOKE ALL ON FUNCTION

public.total_participantes()

FROM PUBLIC, anon, authenticated;


GRANT EXECUTE ON FUNCTION

public.total_participantes()

TO anon, authenticated;


REVOKE ALL ON FUNCTION

public.buscar_participante_por_email(text)

FROM PUBLIC, anon, authenticated;


GRANT EXECUTE ON FUNCTION

public.buscar_participante_por_email(text)

TO anon, authenticated;


-- =====================================================
-- 8. PERMISSOES DAS NOVAS FUNCOES
-- =====================================================

REVOKE ALL ON FUNCTION

public.total_participantes_temporada(text)

FROM PUBLIC, anon, authenticated;


GRANT EXECUTE ON FUNCTION

public.total_participantes_temporada(text)

TO anon, authenticated;


REVOKE ALL ON FUNCTION

public.ranking_por_temporada(text)

FROM PUBLIC, anon, authenticated;


-- Ranking novo permanece bloqueado ate que
-- a migracao 011 aplique o filtro de pagamento.


-- =====================================================
-- 9. VIEWS LEGADAS: SOMENTE LEITURA
-- =====================================================

REVOKE ALL ON TABLE

public.ranking_publico

FROM PUBLIC, anon, authenticated;


GRANT SELECT ON TABLE

public.ranking_publico

TO anon, authenticated;


REVOKE ALL ON TABLE

public.atividades_publicas

FROM PUBLIC, anon, authenticated;


GRANT SELECT ON TABLE

public.atividades_publicas

TO anon, authenticated;


-- =====================================================
-- 10. VALIDACAO DAS ASSINATURAS
-- =====================================================

DO $$

BEGIN

    IF to_regprocedure(

        'public.ranking_por_temporada(text)'

    ) IS NULL THEN

        RAISE EXCEPTION

            'Funcao de ranking nao encontrada.';

    END IF;


    IF to_regprocedure(

        'public.total_participantes_temporada(text)'

    ) IS NULL THEN

        RAISE EXCEPTION

            'Funcao de contador nao encontrada.';

    END IF;


    RAISE NOTICE

        'Consultas trimestrais configuradas.';

END;

$$;


COMMIT;