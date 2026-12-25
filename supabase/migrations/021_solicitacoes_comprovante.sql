BEGIN;

SET LOCAL lock_timeout = '5s';

CREATE TABLE public.solicitacoes_comprovante (

    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),

    solicitacao_id uuid NOT NULL
        REFERENCES public.solicitacoes_inscricao(id)
        ON DELETE RESTRICT,

    arquivo_path text NOT NULL UNIQUE,

    arquivo_nome text NOT NULL,

    arquivo_mime text NOT NULL,

    arquivo_bytes bigint NOT NULL,

    arquivo_sha256 text NOT NULL,

    status text NOT NULL DEFAULT 'PENDENTE',

    criado_em timestamptz NOT NULL DEFAULT now(),

    validado_em timestamptz,

    validado_por uuid REFERENCES auth.users(id),

    observacao_admin text,

    CONSTRAINT comprovante_nome_check
        CHECK (
            length(trim(arquivo_nome)) BETWEEN 1 AND 255
        ),

    CONSTRAINT comprovante_path_check
        CHECK (
            arquivo_path ~ (
                '^2027-mais/pagamentos/' ||
                solicitacao_id::text ||
                '/[a-f0-9-]{36}\.(jpg|png|webp|pdf)$'
            )
        ),

    CONSTRAINT comprovante_mime_check
        CHECK (
            arquivo_mime IN (
                'image/jpeg',
                'image/png',
                'image/webp',
                'application/pdf'
            )
        ),

    CONSTRAINT comprovante_tamanho_check
        CHECK (
            arquivo_bytes BETWEEN 1 AND 5242880
        ),

    CONSTRAINT comprovante_hash_check
        CHECK (
            arquivo_sha256 ~ '^[a-f0-9]{64}$'
        ),

    CONSTRAINT comprovante_status_check
        CHECK (
            status IN (
                'PENDENTE',
                'APROVADO',
                'REJEITADO'
            )
        ),

    CONSTRAINT comprovante_validacao_check
        CHECK (
            (
                status = 'PENDENTE'
                AND validado_em IS NULL
                AND validado_por IS NULL
            )
            OR
            (
                status IN ('APROVADO', 'REJEITADO')
                AND validado_em IS NOT NULL
                AND validado_por IS NOT NULL
            )
        ),

    CONSTRAINT comprovante_rejeicao_check
        CHECK (
            status <> 'REJEITADO'
            OR length(
                trim(coalesce(observacao_admin, ''))
            ) > 0
        )

);

-- Apenas um comprovante pendente por solicitacao

CREATE UNIQUE INDEX comprovante_pendente_unique
ON public.solicitacoes_comprovante (
    solicitacao_id
)
WHERE status = 'PENDENTE';

-- Apenas um comprovante aprovado por solicitacao

CREATE UNIQUE INDEX comprovante_aprovado_unique
ON public.solicitacoes_comprovante (
    solicitacao_id
)
WHERE status = 'APROVADO';

-- Apoio a deteccao de arquivos repetidos

CREATE INDEX comprovante_hash_idx
ON public.solicitacoes_comprovante (
    arquivo_sha256
);

CREATE INDEX comprovante_status_idx
ON public.solicitacoes_comprovante (
    status,
    criado_em
);

-- Seguranca

ALTER TABLE public.solicitacoes_comprovante
ENABLE ROW LEVEL SECURITY;

REVOKE ALL
ON public.solicitacoes_comprovante
FROM PUBLIC, anon, authenticated, service_role;

GRANT SELECT
ON public.solicitacoes_comprovante
TO authenticated;

CREATE POLICY admin_consultar_comprovantes
ON public.solicitacoes_comprovante
FOR SELECT
TO authenticated
USING ((SELECT public.eh_admin()));

COMMENT ON TABLE public.solicitacoes_comprovante IS
'Fila privada de comprovantes de pagamento.
Recebimento nao comprova identidade ou pagamento.
Validacao administrativa obrigatoria.';

COMMIT;