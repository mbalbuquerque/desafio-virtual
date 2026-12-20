BEGIN;

/* MIGRACAO 018 - PRIVACIDADE E CONSENTIMENTO */

CREATE OR REPLACE FUNCTION
public.revogar_personalizacao_esportiva(
    p_inscricao_id bigint
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_usuario uuid;
    v_total integer;
BEGIN

    v_usuario := auth.uid();

    IF v_usuario IS NULL THEN
        RAISE EXCEPTION 'Autenticacao obrigatoria.';
    END IF;

    PERFORM 1
    FROM public.inscricoes i
    WHERE i.id = p_inscricao_id
    AND i.user_id = v_usuario
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Inscricao indisponivel.';
    END IF;

    UPDATE public.avaliacoes_esportivas
    SET consentimento_revogado_em = now()
    WHERE inscricao_id = p_inscricao_id
    AND consentimento_revogado_em IS NULL;

    GET DIAGNOSTICS v_total = ROW_COUNT;

    RETURN v_total;

END;
$$;

REVOKE ALL ON FUNCTION
public.revogar_personalizacao_esportiva(bigint)
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION
public.revogar_personalizacao_esportiva(bigint)
TO authenticated;


/* VISIBILIDADE DAS PLANILHAS */

DROP POLICY IF EXISTS atleta_consultar_planilhas
ON public.planilhas_treino;

CREATE POLICY atleta_consultar_planilhas
ON public.planilhas_treino
FOR SELECT
TO authenticated
USING (

    status <> 'RASCUNHO'

    AND EXISTS (

        SELECT 1
        FROM public.avaliacoes_esportivas a

        JOIN public.inscricoes i
        ON i.id = a.inscricao_id

        WHERE a.id = planilhas_treino.avaliacao_id

        AND i.user_id = (SELECT auth.uid())

        AND i.status_inscricao = 'CONFIRMADO'

        AND a.consentimento_personalizacao = true

        AND a.consentimento_revogado_em IS NULL

        AND a.necessita_avaliacao_profissional = false

        AND NOT EXISTS (

            SELECT 1
            FROM public.avaliacoes_esportivas nova

            WHERE nova.inscricao_id = a.inscricao_id

            AND (nova.criado_em, nova.id)
                > (a.criado_em, a.id)

        )

    )

);


/* PRESERVACAO DO HISTORICO REALIZADO */

CREATE OR REPLACE FUNCTION
public.pode_consultar_historico_treino(
    p_treino_id bigint
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$

    SELECT EXISTS (

        SELECT 1

        FROM public.treinos_programados t

        JOIN public.planilhas_treino p
        ON p.id = t.planilha_id

        JOIN public.avaliacoes_esportivas a
        ON a.id = p.avaliacao_id

        JOIN public.inscricoes i
        ON i.id = a.inscricao_id

        WHERE t.id = p_treino_id

        AND i.user_id = auth.uid()

        AND t.status = 'REALIZADO'

        AND t.realizado_em IS NOT NULL

        AND p.status <> 'RASCUNHO'

    );

$$;

REVOKE ALL ON FUNCTION
public.pode_consultar_historico_treino(bigint)
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION
public.pode_consultar_historico_treino(bigint)
TO authenticated;


/* VISIBILIDADE DOS TREINOS */

DROP POLICY IF EXISTS atleta_consultar_treinos
ON public.treinos_programados;

CREATE POLICY atleta_consultar_treinos
ON public.treinos_programados
FOR SELECT
TO authenticated
USING (

    EXISTS (

        SELECT 1
        FROM public.planilhas_treino p
        WHERE p.id = treinos_programados.planilha_id

    )

    OR (

        status = 'REALIZADO'

        AND public.pode_consultar_historico_treino(id)

    )

);


/* PROTECAO RLS */

ALTER TABLE public.avaliacoes_esportivas
ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.planilhas_treino
ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.treinos_programados
ENABLE ROW LEVEL SECURITY;

COMMIT;