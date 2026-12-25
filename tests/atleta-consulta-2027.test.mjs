import test from 'node:test';
import assert from 'node:assert/strict';

import {
    normalizeEmail,
    validSeason,
    createHandler
} from '../netlify/functions/atleta-consulta-2027.mjs';

const env = {
    CPV2027_CONSULTA_ENABLED: 'true',
    SUPABASE_URL: 'https://teste.example',
    SUPABASE_SERVICE_ROLE_KEY: 'fake-key',
    UPSTASH_REDIS_REST_URL: 'https://redis.example',
    UPSTASH_REDIS_REST_TOKEN: 'fake-token'
};

const atleta = {
    temporada: '2027-T1',
    modalidade: '100 KM',
    km_percorrido: 25.5
};

const event = (body = {}) => ({
    httpMethod: 'POST',
    headers: {
        'x-nf-client-connection-ip': '192.0.2.1'
    },
    body: JSON.stringify({
        email: 'atleta@teste.example',
        temporada: '2027-T1',
        ...body
    })
});

function mock({
    limit = 1,
    rows = [atleta],
    redisOk = true,
    supabaseOk = true
} = {}) {
    const calls = [];

    const fetcher = async (url, options) => {
        calls.push({
            url,
            body: JSON.parse(options.body)
        });

        if (url === env.UPSTASH_REDIS_REST_URL) {
            return {
                ok: redisOk,
                json: async () => ({ result: limit })
            };
        }

        assert.equal(
            url,
            env.SUPABASE_URL +
            '/rest/v1/rpc/consultar_desempenho_por_email'
        );

        return {
            ok: supabaseOk,
            json: async () => rows
        };
    };

    return { fetcher, calls };
}

function noNetwork() {
    throw Error('Requisicao externa nao permitida');
}

test('T01 - Normalizacao de email', () => {
    assert.equal(
        normalizeEmail('  ATLETA@TESTE.EXAMPLE  '),
        'atleta@teste.example'
    );
});

test('T02 - Email invalido', async () => {
    const m = mock();
    const h = createHandler({ env, fetcher: m.fetcher });

    assert.equal(normalizeEmail('invalido'), null);
    assert.equal(normalizeEmail(null), null);
    assert.equal(normalizeEmail('a'.repeat(255)), null);

    const r = await h(event({ email: 'invalido' }));

    assert.equal(r.statusCode, 400);
    assert.equal(m.calls.length, 0);
});

test('T03 - Temporada invalida', async () => {
    const m = mock();
    const h = createHandler({ env, fetcher: m.fetcher });

    assert.equal(validSeason('2027-T5'), false);
    assert.equal(validSeason('2027-T1'), true);

    const r = await h(event({ temporada: '2027-T5' }));

    assert.equal(r.statusCode, 400);
    assert.equal(m.calls.length, 0);
});

test('T04 - Temporada 2026 bloqueada', async () => {
    const m = mock();
    const h = createHandler({ env, fetcher: m.fetcher });

    const r = await h(event({ temporada: '2026-T4' }));

    assert.equal(r.statusCode, 400);
    assert.equal(m.calls.length, 0);
});

test('T05 - Metodo HTTP invalido', async () => {
    const h = createHandler({ env, fetcher: noNetwork });

    const r = await h({
        ...event(),
        httpMethod: 'GET'
    });

    assert.equal(r.statusCode, 405);
});

test('T06 - Integracao desabilitada', async () => {
    const h = createHandler({
        env: {},
        fetcher: noNetwork
    });

    const r = await h(event());

    assert.equal(r.statusCode, 503);
});

test('T07 - Credenciais ausentes', async () => {
    const h = createHandler({
        env: {
            ...env,
            SUPABASE_SERVICE_ROLE_KEY: ''
        },
        fetcher: noNetwork
    });

    const r = await h(event());

    assert.equal(r.statusCode, 503);
});

test('T08 - Consulta bem-sucedida', async () => {
    const m = mock();
    const h = createHandler({ env, fetcher: m.fetcher });

    const r = await h(event({
        email: ' ATLETA@TESTE.EXAMPLE '
    }));

    assert.equal(r.statusCode, 200);

    assert.deepEqual(JSON.parse(r.body), {
        disponivel: true,
        desempenho: atleta
    });

    assert.equal(m.calls.length, 2);

    assert.deepEqual(m.calls[1].body, {
        p_email: 'atleta@teste.example',
        p_codigo: '2027-T1'
    });
});

test('T09 - Desempenho indisponivel', async () => {
    const m = mock({ rows: [] });
    const h = createHandler({ env, fetcher: m.fetcher });

    const r = await h(event());

    assert.equal(r.statusCode, 200);
    assert.equal(JSON.parse(r.body).disponivel, false);
});

test('T10 - Limite de consultas excedido', async () => {
    const m = mock({ limit: 0 });
    const h = createHandler({ env, fetcher: m.fetcher });

    const r = await h(event());

    assert.equal(r.statusCode, 429);
    assert.equal(m.calls.length, 1);
});

test('T11 - Redis indisponivel', async () => {
    const m = mock({ redisOk: false });
    const h = createHandler({ env, fetcher: m.fetcher });

    const r = await h(event());

    assert.equal(r.statusCode, 503);
    assert.equal(m.calls.length, 1);
});

test('T12 - Supabase indisponivel', async () => {
    const m = mock({ supabaseOk: false });
    const h = createHandler({ env, fetcher: m.fetcher });

    const r = await h(event());

    assert.equal(r.statusCode, 503);
    assert.equal(m.calls.length, 2);
});

test('T13 - Campos privados removidos', async () => {
    const m = mock({
        rows: [{
            ...atleta,
            email: 'privado@teste.example',
            whatsapp: '000000000',
            user_id: 'privado',
            comprovante_pagamento: 'privado.pdf'
        }]
    });

    const h = createHandler({ env, fetcher: m.fetcher });
    const r = await h(event());

    assert.deepEqual(
        JSON.parse(r.body).desempenho,
        atleta
    );
});

test('T14 - Resposta sem cache', async () => {
    const m = mock();
    const h = createHandler({ env, fetcher: m.fetcher });

    const r = await h(event());

    assert.match(
        r.headers['Cache-Control'],
        /no-store/
    );

    assert.equal(
        r.headers['X-Content-Type-Options'],
        'nosniff'
    );
});

test('T15 - Respostas invalidas do backend', async () => {
    const invalidas = [
        null,
        {},
        [null],
        [atleta, atleta],
        [{ ...atleta, km_percorrido: -1 }],
        [{ ...atleta, km_percorrido: '25' }],
        [{ ...atleta, temporada: '2026-T4' }]
    ];

    for (const rows of invalidas) {
        const m = mock({ rows });

        const h = createHandler({
            env,
            fetcher: m.fetcher
        });

        const r = await h(event());

        assert.equal(r.statusCode, 503);
    }
});