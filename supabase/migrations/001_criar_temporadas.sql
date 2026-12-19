-- =====================================================
-- CORRA POR VOCE 2.0
-- MIGRACAO 001 - TEMPORADAS TRIMESTRAIS
-- =====================================================

BEGIN;

CREATE TABLE public.temporadas (

    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    ano integer NOT NULL,

    trimestre integer NOT NULL,

    codigo text GENERATED ALWAYS AS (
        ano::text || '-T' || trimestre::text
    ) STORED UNIQUE,

    nome text NOT NULL,

    descricao text,

    inscricoes_inicio date,

    inscricoes_fim date,

    data_inicio date NOT NULL,

    data_fim date NOT NULL,

    valor_inscricao numeric(10,2) NOT NULL,

    status text NOT NULL DEFAULT 'PLANEJAMENTO',

    criado_em timestamptz NOT NULL DEFAULT now(),

    atualizado_em timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT temporadas_ano_check
        CHECK (ano >= 2026),

    CONSTRAINT temporadas_trimestre_check
        CHECK (trimestre BETWEEN 1 AND 4),

    CONSTRAINT temporadas_ano_trimestre_unique
        UNIQUE (ano, trimestre),

    CONSTRAINT temporadas_valor_check
        CHECK (valor_inscricao >= 0),

    CONSTRAINT temporadas_datas_check
        CHECK (data_fim >= data_inicio),

    CONSTRAINT temporadas_inscricoes_check
        CHECK (inscricoes_fim >= inscricoes_inicio),

    CONSTRAINT temporadas_periodo_check
        CHECK (
            EXTRACT(YEAR FROM data_inicio) = ano
            AND EXTRACT(YEAR FROM data_fim) = ano
            AND EXTRACT(QUARTER FROM data_inicio) = trimestre
            AND EXTRACT(QUARTER FROM data_fim) = trimestre
        ),

    CONSTRAINT temporadas_status_check
        CHECK (
            status IN (
                'PLANEJAMENTO',
                'INSCRICOES_ABERTAS',
                'EM_ANDAMENTO',
                'ENCERRADA',
                'CANCELADA'
            )
        )
);

ALTER TABLE public.temporadas
ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.temporadas
FROM PUBLIC, anon, authenticated;

REVOKE ALL ON SEQUENCE public.temporadas_id_seq
FROM PUBLIC, anon, authenticated;

COMMIT;