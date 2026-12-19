-- =====================================================
-- CORRA POR VOCE 2.0
-- MIGRACAO 006 - SEGURANCA E POLITICAS RLS
-- =====================================================

BEGIN;

SET LOCAL lock_timeout = '5s';

-- =====================================================
-- 1. VERIFICAR SE O USUARIO E ADMINISTRADOR ATIVO
-- =====================================================

CREATE FUNCTION public.eh_admin()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$

    SELECT EXISTS (
        SELECT 1
        FROM public.admin_users
        WHERE id = (SELECT auth.uid())
        AND ativo = true
    );

$$;

REVOKE ALL ON FUNCTION public.eh_admin()
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.eh_admin()
TO authenticated;


-- =====================================================
-- 2. GARANTIR RLS NAS TABELAS OPERACIONAIS
-- =====================================================

ALTER TABLE public.admin_users
ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.inscricoes
ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.atividades
ENABLE ROW LEVEL SECURITY;


-- =====================================================
-- 3. PROTEGER CADASTRO DE ADMINISTRADORES
-- =====================================================

REVOKE ALL ON TABLE public.admin_users
FROM PUBLIC, anon, authenticated;

GRANT SELECT ON TABLE public.admin_users
TO authenticated;


-- =====================================================
-- 4. PROTEGER INSCRICOES
-- =====================================================

REVOKE ALL ON TABLE public.inscricoes
FROM PUBLIC, anon, authenticated;

GRANT SELECT ON TABLE public.inscricoes
TO authenticated;

-- Manter somente os campos necessarios
-- para o cadastro legado de 2026.

GRANT INSERT (
    nome,
    email,
    whatsapp,
    equipe,
    modalidade
)
ON public.inscricoes
TO anon, authenticated;

REVOKE ALL ON SEQUENCE public.inscricoes_id_seq
FROM PUBLIC, anon, authenticated;

GRANT USAGE ON SEQUENCE public.inscricoes_id_seq
TO anon, authenticated;


-- =====================================================
-- 5. SUBSTITUIR POLITICA DE CADASTRO PUBLICO
-- =====================================================

DROP POLICY IF EXISTS insert_public
ON public.inscricoes;

CREATE FUNCTION public.temporada_legada_ativa(
    p_temporada_id bigint
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$

    SELECT EXISTS (
        SELECT 1
        FROM public.temporadas t
        WHERE t.id = p_temporada_id
        AND t.codigo = '2026-T4'
        AND t.status IN (
            'INSCRICOES_ABERTAS',
            'EM_ANDAMENTO'
        )
        AND t.data_fim >= (
            now() AT TIME ZONE 'America/Recife'
        )::date
    );

$$;

REVOKE ALL ON FUNCTION
public.temporada_legada_ativa(bigint)
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION
public.temporada_legada_ativa(bigint)
TO anon, authenticated;


CREATE POLICY cadastro_legado_2026
ON public.inscricoes
FOR INSERT
TO anon, authenticated
WITH CHECK (

    public.temporada_legada_ativa(temporada_id)

    AND user_id IS NULL

    AND km_percorrido = 0

    AND length(trim(nome)) BETWEEN 2 AND 150

    AND length(trim(email)) BETWEEN 5 AND 254

    AND email = lower(trim(email))

    AND lower(trim(modalidade)) IN (
        '100km',
        '200km',
        '300km',
        '400km'
    )

);

-- =====================================================
-- 6. ATLETA CONSULTA SOMENTE SUAS INSCRICOES
-- =====================================================

CREATE POLICY atleta_consultar_proprias_inscricoes
ON public.inscricoes
FOR SELECT
TO authenticated
USING (
    user_id = (SELECT auth.uid())
);


-- =====================================================
-- 7. PROTEGER ATIVIDADES
-- =====================================================

REVOKE ALL ON TABLE public.atividades
FROM PUBLIC, anon, authenticated;

GRANT SELECT ON TABLE public.atividades
TO authenticated;


-- =====================================================
-- 8. ADMINISTRADOR CONSULTA ATIVIDADES
-- =====================================================

CREATE POLICY admin_consultar_atividades
ON public.atividades
FOR SELECT
TO authenticated
USING (
    (SELECT public.eh_admin())
);


-- =====================================================
-- 9. ATLETA CONSULTA SUAS PROPRIAS ATIVIDADES
-- =====================================================

CREATE POLICY atleta_consultar_proprias_atividades
ON public.atividades
FOR SELECT
TO authenticated
USING (

    EXISTS (
        SELECT 1
        FROM public.inscricoes i
        WHERE i.id = atividades.inscricao_id
        AND i.user_id = (SELECT auth.uid())
    )

);


-- =====================================================
-- 10. PROTEGER SEQUENCIA DAS ATIVIDADES
-- =====================================================

REVOKE ALL ON SEQUENCE public.atividades_id_seq
FROM PUBLIC, anon, authenticated;


-- =====================================================
-- 11. RESTRINGIR FUNCAO INTERNA DO BANCO
-- =====================================================

REVOKE ALL ON FUNCTION public.rls_auto_enable()
FROM PUBLIC, anon, authenticated;


-- =====================================================
-- 12. LIBERAR CONSULTA INDIVIDUAL AUTENTICADA
-- =====================================================

GRANT EXECUTE ON FUNCTION
public.minhas_inscricoes()
TO authenticated;


-- =====================================================
-- 13. ADMINISTRADOR CONSULTA TEMPORADAS
-- =====================================================

GRANT SELECT ON TABLE public.temporadas
TO authenticated;

CREATE POLICY admin_consultar_temporadas
ON public.temporadas
FOR SELECT
TO authenticated
USING (
    (SELECT public.eh_admin())
);


COMMIT;