-- =====================================================
-- CORRA POR VOCE 2.0
-- MIGRACAO 008 - REMOCAO DO STRAVA
-- =====================================================

BEGIN;

SET LOCAL lock_timeout = '5s';

-- =====================================================
-- 1. IMPEDIR NOVAS ESCRITAS DURANTE A REMOCAO
-- =====================================================

LOCK TABLE
    public.atividades_strava,
    public.strava_conexoes,
    public.strava_oauth_states
IN ACCESS EXCLUSIVE MODE;


-- =====================================================
-- 2. GARANTIR QUE AS TABELAS ESTEJAM VAZIAS
-- =====================================================

DO $$
BEGIN

    IF EXISTS (
        SELECT 1
        FROM public.atividades_strava
    ) THEN

        RAISE EXCEPTION
            'Existem registros em atividades_strava.';

    END IF;


    IF EXISTS (
        SELECT 1
        FROM public.strava_conexoes
    ) THEN

        RAISE EXCEPTION
            'Existem registros em strava_conexoes.';

    END IF;


    IF EXISTS (
        SELECT 1
        FROM public.strava_oauth_states
    ) THEN

        RAISE EXCEPTION
            'Existem registros em strava_oauth_states.';

    END IF;

    RAISE NOTICE
        'Todas as tabelas do Strava estao vazias.';

END;
$$;


-- =====================================================
-- 3. REMOVER ESTRUTURAS LEGADAS
-- =====================================================

DROP TABLE public.atividades_strava RESTRICT;

DROP TABLE public.strava_oauth_states RESTRICT;

DROP TABLE public.strava_conexoes RESTRICT;


-- =====================================================
-- 4. VALIDACAO FINAL
-- =====================================================

DO $$
BEGIN

    IF to_regclass('public.atividades_strava') IS NOT NULL
    OR to_regclass('public.strava_conexoes') IS NOT NULL
    OR to_regclass('public.strava_oauth_states') IS NOT NULL
    THEN

        RAISE EXCEPTION
            'Falha na remocao das tabelas do Strava.';

    END IF;


    IF to_regclass('public.atividades') IS NULL
    OR to_regclass('public.inscricoes') IS NULL
    OR to_regclass('public.admin_users') IS NULL
    THEN

        RAISE EXCEPTION
            'Estrutura operacional comprometida.';

    END IF;

    RAISE NOTICE
        'Estruturas legadas removidas com sucesso.';

END;
$$;

COMMIT;