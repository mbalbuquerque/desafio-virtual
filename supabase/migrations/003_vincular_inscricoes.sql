-- =====================================================
-- CORRA POR VOCE 2.0
-- MIGRACAO 003 - VINCULO DAS INSCRICOES
-- =====================================================

BEGIN;

SET LOCAL lock_timeout = '5s';

-- 1. VERIFICAR EXISTENCIA DA TEMPORADA 2026

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM public.temporadas
        WHERE codigo = '2026-T4'
    ) THEN
        RAISE EXCEPTION 'Temporada 2026 nao encontrada.';
    END IF;
END;
$$;

-- 2. ADICIONAR COLUNA DE TEMPORADA

ALTER TABLE public.inscricoes
ADD COLUMN temporada_id bigint;

-- 3. VINCULAR INSCRICOES EXISTENTES A 2026

UPDATE public.inscricoes
SET temporada_id = (
    SELECT id
    FROM public.temporadas
    WHERE codigo = '2026-T4'
)
WHERE temporada_id IS NULL;

-- 4. MANTER COMPATIBILIDADE COM FRONTEND 2026

DO $$
DECLARE
    v_temporada_id bigint;
BEGIN
    SELECT id
    INTO STRICT v_temporada_id
    FROM public.temporadas
    WHERE codigo = '2026-T4';

    EXECUTE format(
        'ALTER TABLE public.inscricoes
         ALTER COLUMN temporada_id SET DEFAULT %L',
        v_temporada_id
    );
END;
$$;

-- 5. TORNAR TEMPORADA OBRIGATORIA

ALTER TABLE public.inscricoes
ALTER COLUMN temporada_id SET NOT NULL;

-- 6. CRIAR CHAVE ESTRANGEIRA

ALTER TABLE public.inscricoes
ADD CONSTRAINT inscricoes_temporada_id_fkey
FOREIGN KEY (temporada_id)
REFERENCES public.temporadas(id)
ON DELETE RESTRICT;

-- 7. CRIAR INDICE

CREATE INDEX idx_inscricoes_temporada
ON public.inscricoes (temporada_id);

-- 8. VALIDAR INTEGRIDADE

DO $$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM public.inscricoes
        WHERE temporada_id IS NULL
    ) THEN
        RAISE EXCEPTION 'Existem inscricoes sem temporada.';
    END IF;

    RAISE NOTICE 'Vinculacao concluida com sucesso.';
END;
$$;

COMMIT;