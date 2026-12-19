-- =====================================================
-- CORRA POR VOCE 2.0
-- MIGRACAO 011 - COMPROVANTE DE PAGAMENTO
-- =====================================================

BEGIN;

SET LOCAL lock_timeout = '5s';


-- =====================================================
-- 1. CAMPOS DE CONTROLE DA INSCRICAO
-- =====================================================

ALTER TABLE public.inscricoes

ADD COLUMN valor_inscricao numeric(10,2),

ADD COLUMN status_inscricao text
    NOT NULL DEFAULT 'AGUARDANDO_PAGAMENTO',

ADD COLUMN comprovante_pagamento text,

ADD COLUMN comprovante_enviado_em timestamptz,

ADD COLUMN pagamento_confirmado_em timestamptz,

ADD COLUMN pagamento_confirmado_por uuid,

ADD COLUMN observacao_pagamento text;


ALTER TABLE public.inscricoes

ADD CONSTRAINT inscricoes_status_check

CHECK (
    status_inscricao IN (
        'AGUARDANDO_PAGAMENTO',
        'COMPROVANTE_ENVIADO',
        'CONFIRMADO',
        'CANCELADO',
        'LEGADO'
    )
);


ALTER TABLE public.inscricoes

ADD CONSTRAINT inscricoes_valor_check

CHECK (valor_inscricao >= 0);


-- =====================================================
-- 2. PRESERVAR HISTORICO DE 2026
-- =====================================================

UPDATE public.inscricoes i

SET status_inscricao = 'LEGADO'

FROM public.temporadas t

WHERE t.id = i.temporada_id

AND t.codigo = '2026-T4';


-- =====================================================
-- 3. REGISTRAR VALOR AUTOMATICAMENTE
-- =====================================================

CREATE FUNCTION public.definir_pagamento_inscricao()

RETURNS trigger

LANGUAGE plpgsql

SECURITY DEFINER

SET search_path = ''

AS $$

DECLARE

    v_temporada public.temporadas%ROWTYPE;

BEGIN

    SELECT t.*

    INTO STRICT v_temporada

    FROM public.temporadas t

    WHERE t.id = NEW.temporada_id;


    IF v_temporada.codigo = '2026-T4' THEN

        NEW.status_inscricao := 'LEGADO';

        NEW.valor_inscricao := NULL;

    ELSE

        NEW.status_inscricao :=
            'AGUARDANDO_PAGAMENTO';

        NEW.valor_inscricao :=
            v_temporada.valor_inscricao;

    END IF;

    RETURN NEW;

END;

$$;


REVOKE ALL ON FUNCTION
public.definir_pagamento_inscricao()

FROM PUBLIC, anon, authenticated;


CREATE TRIGGER trg_definir_pagamento_inscricao

BEFORE INSERT ON public.inscricoes

FOR EACH ROW

EXECUTE FUNCTION
public.definir_pagamento_inscricao();


-- =====================================================
-- 4. INDICE PARA CONSULTAS ADMINISTRATIVAS
-- =====================================================

CREATE INDEX idx_inscricoes_status

ON public.inscricoes (
    temporada_id,
    status_inscricao
);


-- =====================================================
-- 5. BUCKET PRIVADO PARA COMPROVANTES
-- =====================================================

INSERT INTO storage.buckets (

    id,
    name,
    public,
    file_size_limit,
    allowed_mime_types

)

VALUES (

    'comprovantes-pagamento',
    'comprovantes-pagamento',
    false,
    5242880,

    ARRAY[
        'image/jpeg',
        'image/png',
        'image/webp',
        'application/pdf'
    ]

);


-- =====================================================
-- 6. ATLETA ENVIA SEU PROPRIO COMPROVANTE
-- =====================================================

CREATE POLICY atleta_enviar_comprovante_pagamento

ON storage.objects

FOR INSERT

TO authenticated

WITH CHECK (

    bucket_id = 'comprovantes-pagamento'

    AND (storage.foldername(name))[1]
        = (SELECT auth.uid())::text

    AND EXISTS (

        SELECT 1

        FROM public.inscricoes i

        WHERE i.user_id = (SELECT auth.uid())

        AND i.id::text =
            (storage.foldername(name))[2]

        AND i.status_inscricao =
            'AGUARDANDO_PAGAMENTO'

    )

);


-- =====================================================
-- 7. ATLETA CONSULTA SEUS COMPROVANTES
-- =====================================================

CREATE POLICY atleta_consultar_comprovante_pagamento

ON storage.objects

FOR SELECT

TO authenticated

USING (

    bucket_id = 'comprovantes-pagamento'

    AND (storage.foldername(name))[1]
        = (SELECT auth.uid())::text

);


-- =====================================================
-- 8. ADMINISTRADOR CONSULTA COMPROVANTES
-- =====================================================

CREATE POLICY admin_consultar_comprovante_pagamento

ON storage.objects

FOR SELECT

TO authenticated

USING (

    bucket_id = 'comprovantes-pagamento'

    AND (SELECT public.eh_admin())

);


-- =====================================================
-- 9. REGISTRAR ENVIO DO COMPROVANTE
-- =====================================================

CREATE FUNCTION public.enviar_comprovante_pagamento(

    p_inscricao_id bigint,
    p_caminho text

)

RETURNS void

LANGUAGE plpgsql

SECURITY DEFINER

SET search_path = ''

AS $$

DECLARE

    v_user_id uuid := auth.uid();

    v_prefixo text;

BEGIN

    IF v_user_id IS NULL THEN

        RAISE EXCEPTION
            'Usuario nao autenticado.';

    END IF;


    v_prefixo :=

        v_user_id::text || '/' ||

        p_inscricao_id::text || '/';


    IF p_caminho IS NULL

    OR left(
        p_caminho,
        length(v_prefixo)
    ) <> v_prefixo THEN

        RAISE EXCEPTION
            'Caminho do comprovante invalido.';

    END IF;


    IF NOT EXISTS (

        SELECT 1

        FROM storage.objects o

        WHERE o.bucket_id =
            'comprovantes-pagamento'

        AND o.name = p_caminho

    ) THEN

        RAISE EXCEPTION
            'Arquivo do comprovante nao encontrado.';

    END IF;


    UPDATE public.inscricoes

    SET

        comprovante_pagamento = p_caminho,

        comprovante_enviado_em = now(),

        status_inscricao = 'COMPROVANTE_ENVIADO',

        observacao_pagamento = NULL

    WHERE id = p_inscricao_id

    AND user_id = v_user_id

    AND status_inscricao =
        'AGUARDANDO_PAGAMENTO';


    IF NOT FOUND THEN

        RAISE EXCEPTION
            'Inscricao indisponivel para envio.';

    END IF;

END;

$$;


REVOKE ALL ON FUNCTION
public.enviar_comprovante_pagamento(bigint, text)

FROM PUBLIC, anon, authenticated;


GRANT EXECUTE ON FUNCTION
public.enviar_comprovante_pagamento(bigint, text)

TO authenticated;


-- =====================================================
-- 10. VALIDACAO ADMINISTRATIVA
-- =====================================================

CREATE FUNCTION public.validar_pagamento(

    p_inscricao_id bigint,
    p_aprovado boolean,
    p_observacao text DEFAULT NULL

)

RETURNS void

LANGUAGE plpgsql

SECURITY DEFINER

SET search_path = ''

AS $$

BEGIN

    IF NOT public.eh_admin() THEN

        RAISE EXCEPTION
            'Acesso administrativo obrigatorio.';

    END IF;


    IF p_aprovado IS NULL THEN

        RAISE EXCEPTION
            'Informe a decisao da validacao.';

    END IF;


    IF p_aprovado = false

    AND coalesce(trim(p_observacao), '') = '' THEN

        RAISE EXCEPTION
            'Informe o motivo da devolucao.';

    END IF;


    UPDATE public.inscricoes

    SET

        status_inscricao = CASE

            WHEN p_aprovado
                THEN 'CONFIRMADO'

            ELSE 'AGUARDANDO_PAGAMENTO'

        END,

        pagamento_confirmado_em = CASE

            WHEN p_aprovado THEN now()

            ELSE NULL

        END,

        pagamento_confirmado_por = CASE

            WHEN p_aprovado THEN auth.uid()

            ELSE NULL

        END,

        observacao_pagamento = p_observacao

    WHERE id = p_inscricao_id

    AND status_inscricao =
        'COMPROVANTE_ENVIADO'

    AND comprovante_pagamento IS NOT NULL;


    IF NOT FOUND THEN

        RAISE EXCEPTION
            'Inscricao indisponivel para validacao.';

    END IF;

END;

$$;


REVOKE ALL ON FUNCTION
public.validar_pagamento(bigint, boolean, text)

FROM PUBLIC, anon, authenticated;


GRANT EXECUTE ON FUNCTION
public.validar_pagamento(bigint, boolean, text)

TO authenticated;


COMMIT;