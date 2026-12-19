-- =====================================================
-- CORRA POR VOCE 2.0
-- MIGRACAO 004 - CONSULTAS POR TEMPORADA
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
WHERE t.ano = 2026
AND a.status IN ('APROVADA', 'PENDENTE');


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
    WHERE t.ano = 2026;
$$;


-- =====================================================
-- 4. PRESERVAR CONSULTA LEGADA POR EMAIL
-- =====================================================

CREATE OR REPLACE FUNCTION
public.buscar_participante_por_email(p_email text)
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
    WHERE t.ano = 2026
    AND lower(trim(i.email)) = lower(trim(p_email))
    LIMIT 1;
$$;


-- =====================================================
-- 5. NOVO CONTADOR POR TEMPORADA
-- =====================================================

CREATE FUNCTION
public.total_participantes_temporada(p_codigo text)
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
    WHERE t.codigo = p_codigo
    AND t.status IN (
        'INSCRICOES_ABERTAS',
        'EM_ANDAMENTO',
        'ENCERRADA'
    );
$$;


-- =====================================================
-- 6. NOVO RANKING POR TEMPORADA
-- =====================================================

CREATE FUNCTION
public.ranking_por_temporada(p_ano integer)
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
    WHERE t.ano = p_ano
    AND t.status IN (
        'EM_ANDAMENTO',
        'ENCERRADA'
    )
    ORDER BY
        COALESCE(i.km_percorrido, 0) DESC,
        i.id ASC;
$$;


-- =====================================================
-- 7. CONTROLE DE PERMISSOES
-- =====================================================

REVOKE ALL ON FUNCTION
public.total_participantes_temporada(text)
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION
public.total_participantes_temporada(integer)
TO anon, authenticated;


REVOKE ALL ON FUNCTION
public.ranking_por_temporada(integer)
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION
public.ranking_por_temporada(text)
TO anon, authenticated;


-- VIEWS LEGADAS: SOMENTE LEITURA

REVOKE ALL ON TABLE public.ranking_publico
FROM PUBLIC, anon, authenticated;

GRANT SELECT ON TABLE public.ranking_publico
TO anon, authenticated;


REVOKE ALL ON TABLE public.atividades_publicas
FROM PUBLIC, anon, authenticated;

GRANT SELECT ON TABLE public.atividades_publicas
TO anon, authenticated;


COMMIT;