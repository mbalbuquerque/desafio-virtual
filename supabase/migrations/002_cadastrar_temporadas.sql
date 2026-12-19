-- =====================================================
-- CORRA POR VOCE 2.0
-- MIGRACAO 002 - CADASTRO DOS DESAFIOS
-- =====================================================

BEGIN;

-- DESAFIO 2026 - QUARTO TRIMESTRE

INSERT INTO public.temporadas (
    ano,
    trimestre,
    nome,
    descricao,
    data_inicio,
    data_fim,
    valor_inscricao,
    status
)
VALUES (
    2026,
    4,
    'Corra Por Voce 2026 - T4',
    'Temporada original do desafio virtual.',
    '2026-10-05',
    '2026-12-31',
    20.00,
    'EM_ANDAMENTO'
);

-- DESAFIO 2027 - PRIMEIRO TRIMESTRE

INSERT INTO public.temporadas (
    ano,
    trimestre,
    nome,
    descricao,
    inscricoes_inicio,
    data_inicio,
    data_fim,
    valor_inscricao,
    status
)
VALUES (
    2027,
    1,
    'Corra Por Voce 2027 - T1',
    'Primeiro desafio trimestral de 2027.',
    '2026-12-20',
    '2027-01-10',
    '2027-03-31',
    30.00,
    'PLANEJAMENTO'
);

COMMIT;