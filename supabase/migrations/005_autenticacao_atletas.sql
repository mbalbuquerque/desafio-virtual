-- =====================================================
-- CORRA POR VOCE 2.0
-- MIGRACAO 005 - AUTENTICACAO DOS ATLETAS
-- =====================================================

BEGIN;

SET LOCAL lock_timeout = '5s';

-- =====================================================
-- 1. PERFIL INDIVIDUAL DO ATLETA
-- =====================================================

CREATE TABLE public.perfis_atletas (

    user_id uuid PRIMARY KEY
        REFERENCES auth.users(id)
        ON DELETE CASCADE,

    nome text NOT NULL,

    whatsapp text,

    equipe text,

    foto_url text,

    criado_em timestamptz NOT NULL DEFAULT now(),

    atualizado_em timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT perfis_atletas_nome_check
        CHECK (length(trim(nome)) >= 2)

);

-- =====================================================
-- 2. HABILITAR RLS
-- =====================================================

ALTER TABLE public.perfis_atletas
ENABLE ROW LEVEL SECURITY;

-- =====================================================
-- 3. REMOVER PERMISSOES AUTOMATICAS
-- =====================================================

REVOKE ALL ON TABLE public.perfis_atletas
FROM PUBLIC, anon, authenticated;

GRANT SELECT ON TABLE public.perfis_atletas
TO authenticated;

GRANT INSERT (
    user_id,
    nome,
    whatsapp,
    equipe,
    foto_url
)
ON public.perfis_atletas
TO authenticated;

GRANT UPDATE (
    nome,
    whatsapp,
    equipe,
    foto_url
)
ON public.perfis_atletas
TO authenticated;

-- =====================================================
-- 4. POLITICAS DE SEGURANCA
-- =====================================================

CREATE POLICY atleta_consultar_proprio_perfil
ON public.perfis_atletas
FOR SELECT
TO authenticated
USING (
    user_id = (SELECT auth.uid())
);

CREATE POLICY atleta_criar_proprio_perfil
ON public.perfis_atletas
FOR INSERT
TO authenticated
WITH CHECK (
    user_id = (SELECT auth.uid())
);

CREATE POLICY atleta_atualizar_proprio_perfil
ON public.perfis_atletas
FOR UPDATE
TO authenticated
USING (
    user_id = (SELECT auth.uid())
)
WITH CHECK (
    user_id = (SELECT auth.uid())
);

-- =====================================================
-- 5. ATUALIZACAO AUTOMATICA DO PERFIL
-- =====================================================

CREATE FUNCTION public.atualizar_perfil_atleta()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN

    NEW.atualizado_em = now();

    RETURN NEW;

END;
$$;

REVOKE ALL ON FUNCTION
public.atualizar_perfil_atleta()
FROM PUBLIC, anon, authenticated;

CREATE TRIGGER trg_atualizar_perfil_atleta
BEFORE UPDATE ON public.perfis_atletas
FOR EACH ROW
EXECUTE FUNCTION public.atualizar_perfil_atleta();

-- =====================================================
-- 6. INDICE PARA CONSULTAS AUTENTICADAS
-- =====================================================

CREATE INDEX idx_inscricoes_user_id
ON public.inscricoes (user_id);

-- =====================================================
-- 7. CONSULTAR INSCRICOES DO ATLETA AUTENTICADO
-- =====================================================

CREATE FUNCTION public.minhas_inscricoes()
RETURNS TABLE (

    inscricao_id bigint,
ano integer,
trimestre integer,
codigo text,
nome text,
    equipe text,
    modalidade text,
    km_percorrido double precision,
    data_inicio date,
    data_fim date,
    status_temporada text

)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$

    SELECT
        i.id,
        t.ano,
        t.trimestre,
        t.codigo,
        i.nome,
        i.equipe,
        i.modalidade,
        COALESCE(i.km_percorrido, 0),
        t.data_inicio,
        t.data_fim,
        t.status

    FROM public.inscricoes i

    JOIN public.temporadas t
        ON t.id = i.temporada_id

    WHERE i.user_id = (SELECT auth.uid())

    ORDER BY
    t.ano DESC,
    t.trimestre DESC;

$$;

-- =====================================================
-- 8. PROTEGER CONSULTA INDIVIDUAL
-- =====================================================

REVOKE ALL ON FUNCTION
public.minhas_inscricoes()
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION
public.minhas_inscricoes()
TO authenticated;

COMMIT;