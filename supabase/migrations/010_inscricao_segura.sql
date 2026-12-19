-- =====================================================
-- CORRA POR VOCE 2.0
-- MIGRACAO 010 - INSCRICAO SEGURA POR EDICAO
-- =====================================================

BEGIN;

SET LOCAL lock_timeout = '5s';


-- =====================================================
-- 1. GARANTIR CATEGORIA E USUARIO NAS NOVAS EDICOES
-- =====================================================

DO $$
DECLARE

    v_temporada_legada bigint;

BEGIN

    SELECT id
    INTO STRICT v_temporada_legada
    FROM public.temporadas
    WHERE codigo = '2026-T4';

    EXECUTE format(

        'ALTER TABLE public.inscricoes
         ADD CONSTRAINT inscricoes_novas_edicoes_check
         CHECK (
             temporada_id = %L
             OR (
                 user_id IS NOT NULL
                 AND modalidade_id IS NOT NULL
             )
         )',

        v_temporada_legada

    );

END;
$$;


-- =====================================================
-- 2. CRIAR FUNCAO DE INSCRICAO SEGURA
-- =====================================================

CREATE FUNCTION public.realizar_inscricao(

    p_codigo text,
    p_modalidade_id bigint

)

RETURNS TABLE (

    inscricao_id bigint,
    codigo_temporada text,
    categoria text,
    meta_km numeric,
    valor_inscricao numeric

)

LANGUAGE plpgsql

SECURITY DEFINER

SET search_path = ''

AS $$

DECLARE

    v_user_id uuid;

    v_email text;

    v_perfil public.perfis_atletas%ROWTYPE;

    v_temporada public.temporadas%ROWTYPE;

    v_modalidade public.modalidades%ROWTYPE;

    v_inscricao_id bigint;

    v_hoje date;

BEGIN


    -- =================================================
    -- 3. VALIDAR AUTENTICACAO
    -- =================================================

    v_user_id := auth.uid();

    IF v_user_id IS NULL THEN

        RAISE EXCEPTION
            'Usuario nao autenticado.';

    END IF;


    -- =================================================
    -- 4. OBTER EMAIL CONFIRMADO
    -- =================================================

    SELECT lower(trim(u.email))

    INTO v_email

    FROM auth.users u

    WHERE u.id = v_user_id

    AND u.email_confirmed_at IS NOT NULL;


    IF v_email IS NULL OR v_email = '' THEN

        RAISE EXCEPTION
            'Confirme seu email antes de continuar.';

    END IF;


    -- =================================================
    -- 5. CONSULTAR PERFIL DO ATLETA
    -- =================================================

    SELECT p.*

    INTO v_perfil

    FROM public.perfis_atletas p

    WHERE p.user_id = v_user_id;


    IF NOT FOUND THEN

        RAISE EXCEPTION
            'Complete seu perfil antes da inscricao.';

    END IF;


    -- =================================================
    -- 6. VALIDAR TEMPORADA
    -- =================================================

    SELECT t.*

    INTO v_temporada

    FROM public.temporadas t

    WHERE t.codigo = p_codigo

    FOR SHARE;


    IF NOT FOUND THEN

        RAISE EXCEPTION
            'Desafio nao encontrado.';

    END IF;


    IF v_temporada.codigo = '2026-T4' THEN

        RAISE EXCEPTION
            'Edicao legada indisponivel neste cadastro.';

    END IF;


    IF v_temporada.status NOT IN (

        'INSCRICOES_ABERTAS',
        'EM_ANDAMENTO'

    ) THEN

        RAISE EXCEPTION
            'Inscricoes indisponiveis.';

    END IF;


    -- =================================================
    -- 7. VALIDAR PERIODO DE INSCRICAO
    -- =================================================

    v_hoje := (

        now() AT TIME ZONE 'America/Recife'

    )::date;


    IF v_temporada.inscricoes_inicio IS NULL

    OR v_hoje < v_temporada.inscricoes_inicio THEN

        RAISE EXCEPTION
            'As inscricoes ainda nao comecaram.';

    END IF;


    IF v_temporada.inscricoes_fim IS NULL THEN

        RAISE EXCEPTION
            'Periodo de inscricao nao configurado.';

    END IF;


    IF v_hoje > v_temporada.inscricoes_fim

    OR v_hoje > v_temporada.data_fim THEN

        RAISE EXCEPTION
            'Periodo de inscricao encerrado.';

    END IF;


    -- =================================================
    -- 8. VALIDAR CATEGORIA
    -- =================================================

    SELECT m.*

    INTO v_modalidade

    FROM public.modalidades m

    WHERE m.id = p_modalidade_id

    AND m.temporada_id = v_temporada.id

    AND m.ativa = true

    FOR SHARE;


    IF NOT FOUND THEN

        RAISE EXCEPTION
            'Categoria indisponivel para este desafio.';

    END IF;


    -- =================================================
    -- 9. VERIFICAR DUPLICIDADE
    -- =================================================

    IF EXISTS (

        SELECT 1

        FROM public.inscricoes i

        WHERE i.temporada_id = v_temporada.id

        AND (

            i.user_id = v_user_id

            OR lower(trim(i.email)) = v_email

        )

    ) THEN

        RAISE EXCEPTION
            'Voce ja possui uma inscricao nesta edicao.';

    END IF;


    -- =================================================
    -- 10. REGISTRAR INSCRICAO
    -- =================================================

    INSERT INTO public.inscricoes (

        nome,
        email,
        whatsapp,
        equipe,
        modalidade,
        modalidade_id,
        temporada_id,
        user_id,
        km_percorrido

    )

    VALUES (

        v_perfil.nome,
        v_email,
        v_perfil.whatsapp,
        v_perfil.equipe,
        v_modalidade.nome,
        v_modalidade.id,
        v_temporada.id,
        v_user_id,
        0

    )

    RETURNING id

    INTO v_inscricao_id;


    -- =================================================
    -- 11. RETORNAR DADOS DA INSCRICAO
    -- =================================================

    RETURN QUERY

    SELECT

        v_inscricao_id,
        v_temporada.codigo,
        v_modalidade.nome,
        v_modalidade.meta_km,
        v_temporada.valor_inscricao;


EXCEPTION

    WHEN unique_violation THEN

        RAISE EXCEPTION
            'Voce ja possui uma inscricao nesta edicao.'

        USING ERRCODE = '23505';

END;

$$;


-- =====================================================
-- 12. RESTRINGIR ACESSO A FUNCAO
-- =====================================================

REVOKE ALL ON FUNCTION
public.realizar_inscricao(text, bigint)

FROM PUBLIC, anon, authenticated;


GRANT EXECUTE ON FUNCTION
public.realizar_inscricao(text, bigint)

TO authenticated;


COMMIT;