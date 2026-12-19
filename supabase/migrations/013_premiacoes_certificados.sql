-- =====================================================
-- CORRA POR VOCE 2.0
-- MIGRACAO 013 - PREMIACOES E CERTIFICADOS
-- =====================================================

BEGIN;

SET LOCAL lock_timeout = '5s';


-- =====================================================
-- 1. CONTROLE DE HOMOLOGACAO DA TEMPORADA
-- =====================================================

ALTER TABLE public.temporadas

ADD COLUMN homologado_em timestamptz,

ADD COLUMN homologado_por uuid;


-- =====================================================
-- 2. TABELA DE PREMIACOES
-- =====================================================

CREATE TABLE public.premiacoes (

    id bigint GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    inscricao_id bigint NOT NULL UNIQUE
        REFERENCES public.inscricoes(id)
        ON DELETE RESTRICT,

    colocacao integer NOT NULL,

    medalha boolean NOT NULL DEFAULT true,

    trofeu boolean NOT NULL DEFAULT false,

    medalha_entregue boolean NOT NULL DEFAULT false,

    trofeu_entregue boolean NOT NULL DEFAULT false,

    medalha_entregue_em timestamptz,

    trofeu_entregue_em timestamptz,

    observacao text,

    criado_em timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT premiacoes_colocacao_check
        CHECK (colocacao > 0),

    CONSTRAINT premiacoes_medalha_check
        CHECK (NOT medalha_entregue OR medalha),

    CONSTRAINT premiacoes_trofeu_check
        CHECK (NOT trofeu_entregue OR trofeu)

);


-- =====================================================
-- 3. TABELA DE CERTIFICADOS
-- =====================================================

CREATE TABLE public.certificados (

    id bigint GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    inscricao_id bigint NOT NULL UNIQUE
        REFERENCES public.inscricoes(id)
        ON DELETE RESTRICT,

    codigo_validacao uuid NOT NULL UNIQUE
        DEFAULT gen_random_uuid(),

    nome_atleta text NOT NULL,

    codigo_temporada text NOT NULL,

    categoria text NOT NULL,

    meta_km numeric(10,2) NOT NULL,

    distancia_concluida numeric(14,2) NOT NULL,

    concluido_em timestamptz NOT NULL,

    emitido_em timestamptz NOT NULL DEFAULT now(),

    ativo boolean NOT NULL DEFAULT true

);


-- =====================================================
-- 4. SEGURANCA DAS TABELAS
-- =====================================================

ALTER TABLE public.premiacoes
ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.certificados
ENABLE ROW LEVEL SECURITY;


REVOKE ALL ON TABLE

    public.premiacoes,
    public.certificados

FROM PUBLIC, anon, authenticated;


REVOKE ALL ON SEQUENCE

    public.premiacoes_id_seq,
    public.certificados_id_seq

FROM PUBLIC, anon, authenticated;


GRANT SELECT ON TABLE

    public.premiacoes,
    public.certificados

TO authenticated;


-- =====================================================
-- 5. ADMINISTRADOR CONSULTA PREMIACOES
-- =====================================================

CREATE POLICY admin_consultar_premiacoes

ON public.premiacoes

FOR SELECT

TO authenticated

USING (
    (SELECT public.eh_admin())
);


-- =====================================================
-- 6. ATLETA CONSULTA SUA PREMIACAO
-- =====================================================

CREATE POLICY atleta_consultar_premiacao

ON public.premiacoes

FOR SELECT

TO authenticated

USING (

    EXISTS (

        SELECT 1

        FROM public.inscricoes i

        WHERE i.id = premiacoes.inscricao_id

        AND i.user_id = (SELECT auth.uid())

    )

);


-- =====================================================
-- 7. ADMINISTRADOR CONSULTA CERTIFICADOS
-- =====================================================

CREATE POLICY admin_consultar_certificados

ON public.certificados

FOR SELECT

TO authenticated

USING (
    (SELECT public.eh_admin())
);


-- =====================================================
-- 8. ATLETA CONSULTA SEU CERTIFICADO
-- =====================================================

CREATE POLICY atleta_consultar_certificado

ON public.certificados

FOR SELECT

TO authenticated

USING (

    ativo = true

    AND EXISTS (

        SELECT 1

        FROM public.inscricoes i

        WHERE i.id = certificados.inscricao_id

        AND i.user_id = (SELECT auth.uid())

    )

);


-- =====================================================
-- 9. CLASSIFICACAO PROVISORIA DOS CONCLUINTES
-- =====================================================

CREATE FUNCTION public.classificacao_concluintes(

    p_codigo text

)

RETURNS TABLE (

    inscricao_id bigint,
    modalidade_id bigint,
    nome text,
    categoria text,
    meta_km numeric,
    km_percorrido double precision,
    concluido_em timestamptz,
    colocacao bigint,
    quantidade_trofeus integer

)

LANGUAGE sql

STABLE

SECURITY DEFINER

SET search_path = ''

AS $$

    SELECT

        i.id,

        m.id,

        i.nome,

        m.nome,

        m.meta_km,

        i.km_percorrido,

        i.meta_atingida_em,

        rank() OVER (

            PARTITION BY m.id

            ORDER BY i.meta_atingida_em

        ),

        m.quantidade_trofeus

    FROM public.inscricoes i

    INNER JOIN public.temporadas t
        ON t.id = i.temporada_id

    INNER JOIN public.modalidades m
        ON m.id = i.modalidade_id
        AND m.temporada_id = i.temporada_id

    WHERE t.codigo = p_codigo

    AND t.status IN (
        'EM_ANDAMENTO',
        'ENCERRADA'
    )

    AND i.status_inscricao = 'CONFIRMADO'

    AND i.meta_atingida_em IS NOT NULL

    AND i.km_percorrido >= m.meta_km;

$$;


REVOKE ALL ON FUNCTION

public.classificacao_concluintes(text)

FROM PUBLIC, anon, authenticated;


-- Consulta interna, usada pelas funcoes
-- controladas de premiacao e podio.


-- =====================================================
-- 10. CONSULTAR PODIO
-- =====================================================

CREATE FUNCTION public.podio_temporada(

    p_codigo text

)

RETURNS TABLE (

    nome text,
    categoria text,
    colocacao bigint,
    concluido_em timestamptz,
    oficial boolean

)

LANGUAGE sql

STABLE

SECURITY DEFINER

SET search_path = ''

AS $$

    -- PODIO PROVISORIO

    SELECT

        c.nome,

        c.categoria,

        c.colocacao,

        c.concluido_em,

        false

    FROM public.classificacao_concluintes(
        p_codigo
    ) c

    INNER JOIN public.temporadas t
        ON t.codigo = p_codigo

    WHERE t.homologado_em IS NULL

    AND c.colocacao <= c.quantidade_trofeus


    UNION ALL


    -- PODIO OFICIAL HOMOLOGADO

    SELECT

        c.nome_atleta,

        c.categoria,

        p.colocacao::bigint,

        c.concluido_em,

        true

    FROM public.premiacoes p

    INNER JOIN public.certificados c
        ON c.inscricao_id = p.inscricao_id

    INNER JOIN public.temporadas t
        ON t.codigo = c.codigo_temporada

    WHERE c.codigo_temporada = p_codigo

    AND t.homologado_em IS NOT NULL

    AND p.trofeu = true

    AND c.ativo = true

    ORDER BY 2, 3;

$$;


REVOKE ALL ON FUNCTION

public.podio_temporada(text)

FROM PUBLIC, anon, authenticated;


GRANT EXECUTE ON FUNCTION

public.podio_temporada(text)

TO anon, authenticated;


-- =====================================================
-- 11. HOMOLOGACAO ADMINISTRATIVA
-- =====================================================

CREATE FUNCTION public.homologar_temporada(

    p_codigo text

)

RETURNS void

LANGUAGE plpgsql

SECURITY DEFINER

SET search_path = ''

AS $$

DECLARE

    v_temporada public.temporadas%ROWTYPE;

BEGIN

    IF NOT public.eh_admin() THEN

        RAISE EXCEPTION
            'Acesso administrativo obrigatorio.';

    END IF;


    SELECT t.*

    INTO v_temporada

    FROM public.temporadas t

    WHERE t.codigo = p_codigo

    FOR UPDATE;


    IF NOT FOUND THEN

        RAISE EXCEPTION
            'Temporada nao encontrada.';

    END IF;


    IF v_temporada.codigo = '2026-T4' THEN

        RAISE EXCEPTION
            'Temporada legada nao suportada.';

    END IF;


    IF v_temporada.homologado_em IS NOT NULL THEN

        RAISE EXCEPTION
            'Temporada ja homologada.';

    END IF;


    IF v_temporada.status <> 'ENCERRADA' THEN

        RAISE EXCEPTION
            'Encerre a temporada antes da homologacao.';

    END IF;


    IF (

        now() AT TIME ZONE 'America/Recife'

    )::date <= v_temporada.data_fim THEN

        RAISE EXCEPTION
            'O periodo do desafio ainda nao terminou.';

    END IF;


    -- IMPEDIR HOMOLOGACAO COM ATIVIDADES PENDENTES

    IF EXISTS (

        SELECT 1

        FROM public.atividades a

        INNER JOIN public.inscricoes i
            ON i.id = a.inscricao_id

        WHERE i.temporada_id = v_temporada.id

        AND a.status = 'PENDENTE'

    ) THEN

        RAISE EXCEPTION
            'Existem atividades pendentes de validacao.';

    END IF;


    -- BLOQUEAR HOMOLOGACAO COM EMPATES
    -- QUE AFETEM O PODIO

    IF EXISTS (

        SELECT 1

        FROM public.classificacao_concluintes(
            p_codigo
        ) c

        WHERE c.colocacao <= c.quantidade_trofeus

        GROUP BY
            c.modalidade_id,
            c.colocacao

        HAVING COUNT(*) > 1

    ) THEN

        RAISE EXCEPTION
            'Existem empates no podio. Resolva antes da homologacao.';

    END IF;


    -- GERAR PREMIACOES

    INSERT INTO public.premiacoes (

        inscricao_id,
        colocacao,
        medalha,
        trofeu

    )

    SELECT

        c.inscricao_id,

        c.colocacao::integer,

        m.medalha_concluinte,

        c.colocacao <= c.quantidade_trofeus

    FROM public.classificacao_concluintes(
        p_codigo
    ) c

    INNER JOIN public.modalidades m
        ON m.id = c.modalidade_id;


    -- GERAR REGISTROS DOS CERTIFICADOS

    INSERT INTO public.certificados (

        inscricao_id,
        nome_atleta,
        codigo_temporada,
        categoria,
        meta_km,
        distancia_concluida,
        concluido_em

    )

    SELECT

        c.inscricao_id,

        c.nome,

        p_codigo,

        c.categoria,

        c.meta_km,

        c.km_percorrido::numeric,

        c.concluido_em

    FROM public.classificacao_concluintes(
        p_codigo
    ) c;


    -- REGISTRAR HOMOLOGACAO

    UPDATE public.temporadas

    SET

        homologado_em = now(),

        homologado_por = auth.uid(),

        atualizado_em = now()

    WHERE id = v_temporada.id;

END;

$$;


REVOKE ALL ON FUNCTION

public.homologar_temporada(text)

FROM PUBLIC, anon, authenticated;


GRANT EXECUTE ON FUNCTION

public.homologar_temporada(text)

TO authenticated;


-- =====================================================
-- 12. VALIDACAO PUBLICA DO CERTIFICADO
-- =====================================================

CREATE FUNCTION public.validar_certificado(

    p_codigo uuid

)

RETURNS TABLE (

    nome_atleta text,
    codigo_temporada text,
    categoria text,
    meta_km numeric,
    distancia_concluida numeric,
    concluido_em timestamptz,
    emitido_em timestamptz

)

LANGUAGE sql

STABLE

SECURITY DEFINER

SET search_path = ''

AS $$

    SELECT

        c.nome_atleta,

        c.codigo_temporada,

        c.categoria,

        c.meta_km,

        c.distancia_concluida,

        c.concluido_em,

        c.emitido_em

    FROM public.certificados c

    WHERE c.codigo_validacao = p_codigo

    AND c.ativo = true;

$$;


REVOKE ALL ON FUNCTION

public.validar_certificado(uuid)

FROM PUBLIC, anon, authenticated;


GRANT EXECUTE ON FUNCTION

public.validar_certificado(uuid)

TO anon, authenticated;


-- =====================================================
-- 13. REGISTRAR ENTREGA DE PREMIACAO
-- =====================================================

CREATE FUNCTION public.registrar_entrega_premiacao(

    p_premiacao_id bigint,
    p_tipo text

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


    IF p_tipo = 'MEDALHA' THEN

        UPDATE public.premiacoes

        SET

            medalha_entregue = true,

            medalha_entregue_em = now()

        WHERE id = p_premiacao_id

        AND medalha = true

        AND medalha_entregue = false;


    ELSIF p_tipo = 'TROFEU' THEN

        UPDATE public.premiacoes

        SET

            trofeu_entregue = true,

            trofeu_entregue_em = now()

        WHERE id = p_premiacao_id

        AND trofeu = true

        AND trofeu_entregue = false;


    ELSE

        RAISE EXCEPTION
            'Tipo de premiacao invalido.';

    END IF;


    IF NOT FOUND THEN

        RAISE EXCEPTION
            'Premiacao indisponivel ou ja entregue.';

    END IF;

END;

$$;


REVOKE ALL ON FUNCTION

public.registrar_entrega_premiacao(bigint, text)

FROM PUBLIC, anon, authenticated;


GRANT EXECUTE ON FUNCTION

public.registrar_entrega_premiacao(bigint, text)

TO authenticated;


COMMIT;