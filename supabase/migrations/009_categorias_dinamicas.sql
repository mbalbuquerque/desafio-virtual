-- =====================================================
-- CORRA POR VOCE 2.0
-- MIGRACAO 009 - CATEGORIAS DINAMICAS
-- =====================================================

BEGIN;

SET LOCAL lock_timeout = '5s';

-- =====================================================
-- 1. CRIAR TABELA DE MODALIDADES
-- =====================================================

CREATE TABLE public.modalidades (

    id bigint GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    temporada_id bigint NOT NULL
        REFERENCES public.temporadas(id)
        ON DELETE RESTRICT,

    nome text NOT NULL,

    descricao text,

    meta_km numeric(10,2) NOT NULL,

    quantidade_trofeus integer NOT NULL DEFAULT 3,

    medalha_concluinte boolean NOT NULL DEFAULT true,

    ativa boolean NOT NULL DEFAULT true,

    ordem integer NOT NULL DEFAULT 0,

    criado_em timestamptz NOT NULL DEFAULT now(),

    atualizado_em timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT modalidades_nome_check
        CHECK (length(trim(nome)) > 0),

    CONSTRAINT modalidades_meta_check
        CHECK (meta_km > 0),

    CONSTRAINT modalidades_trofeus_check
        CHECK (quantidade_trofeus >= 0),

    CONSTRAINT modalidades_ordem_check
        CHECK (ordem >= 0),

    CONSTRAINT modalidades_temporada_id_unique
        UNIQUE (temporada_id, id)

);


-- =====================================================
-- 2. IMPEDIR CATEGORIAS DUPLICADAS
-- =====================================================

CREATE UNIQUE INDEX uq_modalidades_temporada_nome

ON public.modalidades (
    temporada_id,
    lower(trim(nome))
);


-- =====================================================
-- 3. HABILITAR SEGURANCA
-- =====================================================

ALTER TABLE public.modalidades
ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.modalidades
FROM PUBLIC, anon, authenticated;

REVOKE ALL ON SEQUENCE public.modalidades_id_seq
FROM PUBLIC, anon, authenticated;

GRANT SELECT ON TABLE public.modalidades
TO authenticated;


-- =====================================================
-- 4. ADMINISTRADOR CONSULTA TODAS AS MODALIDADES
-- =====================================================

CREATE POLICY admin_consultar_modalidades

ON public.modalidades

FOR SELECT

TO authenticated

USING (
    (SELECT public.eh_admin())
);


-- =====================================================
-- 5. CADASTRAR CATEGORIAS DE 2027-T1
-- =====================================================

INSERT INTO public.modalidades (

    temporada_id,
    nome,
    meta_km,
    quantidade_trofeus,
    medalha_concluinte,
    ordem

)

SELECT

    t.id,
    m.nome,
    m.meta_km,
    3,
    true,
    m.ordem

FROM public.temporadas t

CROSS JOIN (

    VALUES
        ('100 KM', 100, 1),
        ('200 KM', 200, 2),
        ('300 KM', 300, 3),
        ('400 KM', 400, 4)

) AS m(nome, meta_km, ordem)

WHERE t.codigo = '2027-T1';


-- =====================================================
-- 6. VINCULAR INSCRICOES AS MODALIDADES
-- =====================================================

ALTER TABLE public.inscricoes

ADD COLUMN modalidade_id bigint;


-- GARANTIR QUE A CATEGORIA PERTENCE
-- A MESMA TEMPORADA DA INSCRICAO

ALTER TABLE public.inscricoes

ADD CONSTRAINT inscricoes_modalidade_temporada_fk

FOREIGN KEY (
    temporada_id,
    modalidade_id
)

REFERENCES public.modalidades (
    temporada_id,
    id
)

ON DELETE RESTRICT;


CREATE INDEX idx_inscricoes_modalidade

ON public.inscricoes (modalidade_id);


-- =====================================================
-- 7. CONSULTA PUBLICA DE CATEGORIAS POR EDICAO
-- =====================================================

CREATE FUNCTION public.modalidades_por_temporada(
    p_codigo text
)

RETURNS TABLE (

    id bigint,
    nome text,
    descricao text,
    meta_km numeric,
    quantidade_trofeus integer,
    medalha_concluinte boolean

)

LANGUAGE sql

STABLE

SECURITY DEFINER

SET search_path = ''

AS $$

    SELECT

        m.id,
        m.nome,
        m.descricao,
        m.meta_km,
        m.quantidade_trofeus,
        m.medalha_concluinte

    FROM public.modalidades m

    INNER JOIN public.temporadas t
        ON t.id = m.temporada_id

    WHERE t.codigo = p_codigo

    AND m.ativa = true

    AND t.status IN (
        'INSCRICOES_ABERTAS',
        'EM_ANDAMENTO'
    )

    ORDER BY m.ordem, m.meta_km, m.id;

$$;


REVOKE ALL ON FUNCTION
public.modalidades_por_temporada(text)

FROM PUBLIC, anon, authenticated;


GRANT EXECUTE ON FUNCTION
public.modalidades_por_temporada(text)

TO anon, authenticated;


-- =====================================================
-- 8. VALIDAR CADASTRO INICIAL
-- =====================================================

DO $$
BEGIN

    IF (

        SELECT COUNT(*)

        FROM public.modalidades m

        INNER JOIN public.temporadas t
            ON t.id = m.temporada_id

        WHERE t.codigo = '2027-T1'

    ) <> 4 THEN

        RAISE EXCEPTION
            'Falha no cadastro das categorias iniciais.';

    END IF;

    RAISE NOTICE
        'Categorias dinamicas configuradas com sucesso.';

END;
$$;

COMMIT;
