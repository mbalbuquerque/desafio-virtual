-- =====================================================
-- CORRA POR VOCE 2.0
-- MIGRACAO 007 - UNICIDADE POR TEMPORADA
-- =====================================================

BEGIN;

SET LOCAL lock_timeout = '5s';

-- =====================================================
-- 1. BLOQUEAR ESCRITAS CONCORRENTES DURANTE A MIGRACAO
-- =====================================================

LOCK TABLE public.inscricoes
IN SHARE ROW EXCLUSIVE MODE;

-- =====================================================
-- 2. VERIFICAR DUPLICIDADES EXISTENTES
-- =====================================================

DO $$
BEGIN

    IF EXISTS (
        SELECT 1
        FROM public.inscricoes
        GROUP BY
            temporada_id,
            lower(trim(email))
        HAVING COUNT(*) > 1
    ) THEN

        RAISE EXCEPTION
            'Existem emails duplicados na mesma temporada.';

    END IF;

END;
$$;


-- =====================================================
-- 3. VERIFICAR EMAILS VAZIOS
-- =====================================================

DO $$
BEGIN

    IF EXISTS (
        SELECT 1
        FROM public.inscricoes
        WHERE email IS NULL
        OR trim(email) = ''
    ) THEN

        RAISE EXCEPTION
            'Existem inscricoes com emails invalidos.';

    END IF;

END;
$$;


-- =====================================================
-- 4. CRIAR UNICIDADE POR TEMPORADA
-- =====================================================

CREATE UNIQUE INDEX
uq_inscricoes_temporada_email

ON public.inscricoes (
    temporada_id,
    lower(trim(email))
);


-- =====================================================
-- 5. REMOVER RESTRICAO GLOBAL DE EMAIL
-- =====================================================

ALTER TABLE public.inscricoes
DROP CONSTRAINT inscricoes_email_key;


-- =====================================================
-- 6. IMPEDIR MAIS DE UMA INSCRICAO POR CONTA
-- NA MESMA TEMPORADA
-- =====================================================

CREATE UNIQUE INDEX
uq_inscricoes_temporada_usuario

ON public.inscricoes (
    temporada_id,
    user_id
)

WHERE user_id IS NOT NULL;


-- =====================================================
-- 7. IMPEDIR EMAIL VAZIO
-- =====================================================

ALTER TABLE public.inscricoes
ADD CONSTRAINT inscricoes_email_nao_vazio
CHECK (
    length(trim(email)) > 0
);


-- =====================================================
-- 8. VALIDACAO FINAL
-- =====================================================

DO $$
BEGIN

    RAISE NOTICE
        'Unicidade por temporada configurada com sucesso.';

END;
$$;

COMMIT;