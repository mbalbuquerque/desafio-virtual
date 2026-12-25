BEGIN;

SET LOCAL lock_timeout = '5s';

CREATE TABLE public.solicitacoes_inscricao (

    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),

    temporada_id bigint NOT NULL,

    modalidade_id bigint NOT NULL,

    nome text NOT NULL,

    email text NOT NULL,

    whatsapp text,

    equipe text,

    valor_inscricao numeric NOT NULL,

    status text NOT NULL
        DEFAULT 'AGUARDANDO_PAGAMENTO',

    criado_em timestamptz NOT NULL DEFAULT now(),

    atualizado_em timestamptz NOT NULL DEFAULT now(),

    validado_em timestamptz,

    validado_por uuid REFERENCES auth.users(id),

    observacao_admin text,

    inscricao_id bigint UNIQUE
        REFERENCES public.inscricoes(id),

    CONSTRAINT solicitacao_temporada_fk
        FOREIGN KEY (temporada_id)
        REFERENCES public.temporadas(id),

    CONSTRAINT solicitacao_modalidade_fk
        FOREIGN KEY (temporada_id, modalidade_id)
        REFERENCES public.modalidades(temporada_id, id),

    CONSTRAINT solicitacao_nome_check
        CHECK (length(trim(nome)) BETWEEN 2 AND 150),

    CONSTRAINT solicitacao_email_check
        CHECK (
            length(email) BETWEEN 5 AND 254
            AND email = lower(trim(email))
            AND email ~
                '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
        ),

    CONSTRAINT solicitacao_whatsapp_check
        CHECK (
            whatsapp IS NULL
            OR whatsapp ~ '^[0-9]{10,15}$'
        ),

    CONSTRAINT solicitacao_equipe_check
        CHECK (
            equipe IS NULL
            OR length(equipe) <= 150
        ),

    CONSTRAINT solicitacao_valor_check
        CHECK (
            valor_inscricao >= 0
            AND valor_inscricao::text NOT IN (
                'NaN', 'Infinity', '-Infinity'
            )
        ),

    CONSTRAINT solicitacao_status_check
        CHECK (
            status IN (
                'AGUARDANDO_PAGAMENTO',
                'COMPROVANTE_ENVIADO',
                'PAGAMENTO_APROVADO',
                'REJEITADA',
                'CANCELADA',
                'CONVERTIDA'
            )
        ),

    CONSTRAINT solicitacao_conversao_check
        CHECK (
            (status = 'CONVERTIDA')
            = (inscricao_id IS NOT NULL)
        )

);

CREATE INDEX solicitacao_email_temporada_idx
ON public.solicitacoes_inscricao (
    temporada_id,
    email
);

CREATE INDEX solicitacao_status_idx
ON public.solicitacoes_inscricao (
    temporada_id,
    status,
    criado_em
);

ALTER TABLE public.solicitacoes_inscricao
ENABLE ROW LEVEL SECURITY;

REVOKE ALL
ON public.solicitacoes_inscricao
FROM PUBLIC, anon, authenticated, service_role;

GRANT SELECT
ON public.solicitacoes_inscricao
TO authenticated;

CREATE POLICY admin_consultar_solicitacoes
ON public.solicitacoes_inscricao
FOR SELECT
TO authenticated
USING ((SELECT public.eh_admin()));

COMMENT ON TABLE public.solicitacoes_inscricao IS
'Fila privada de solicitacoes nao autenticadas.
Nao comprova identidade nem representa inscricao oficial.';

COMMIT;