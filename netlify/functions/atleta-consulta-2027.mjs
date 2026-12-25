import { createHash } from 'node:crypto';

const reply = (statusCode, data) => ({
    statusCode,
    headers: {
        'Content-Type': 'application/json; charset=utf-8',
        'Cache-Control': 'no-store, private',
        'X-Content-Type-Options': 'nosniff'
    },
    body: JSON.stringify(data)
});

export function normalizeEmail(value) {
    if (typeof value !== 'string') return null;

    const email = value.trim().toLowerCase();

    if (
        email.length < 5 ||
        email.length > 254 ||
        !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)
    ) return null;

    return email;
}

export function validSeason(value) {
    return typeof value === 'string' &&
        /^20(?:2[7-9]|[3-9]\d)-T[1-4]$/.test(value);
}

const hash = value =>
    createHash('sha256').update(value).digest('hex');

export async function checkLimit(
    email, ip, env, fetcher
) {
    const script = `
        local allowed = 1
        for i = 1, #KEYS do
            local count = redis.call('INCR', KEYS[i])
            if count == 1 then
                redis.call('EXPIRE', KEYS[i], 60)
            end
            if count > tonumber(ARGV[i]) then
                allowed = 0
            end
        end
        return allowed
    `;

    const response = await fetcher(
        env.UPSTASH_REDIS_REST_URL,
        {
            method: 'POST',
            headers: {
                Authorization:
                    'Bearer ' + env.UPSTASH_REDIS_REST_TOKEN,
                'Content-Type': 'application/json'
            },
            body: JSON.stringify([
                'EVAL', script, '3',
                'cpv2027:consulta:global',
                'cpv2027:consulta:ip:' + hash(ip),
                'cpv2027:consulta:email:' + hash(email),
                '100', '10', '5'
            ]),
            signal: AbortSignal.timeout(5000)
        }
    );

    if (!response.ok) {
        throw Error('Limitador indisponivel');
    }

    const data = await response.json();

    if (data.result !== 0 && data.result !== 1) {
        throw Error('Resposta invalida do limitador');
    }

    return data.result === 1;
}

export function createHandler({
    env = process.env,
    fetcher = fetch
} = {}) {
    return async function(event) {

        if (event.httpMethod !== 'POST') {
            return reply(405, {
                error: 'Metodo nao permitido.'
            });
        }

        if (env.CPV2027_CONSULTA_ENABLED !== 'true') {
            return reply(503, {
                error: 'Consulta temporariamente indisponivel.'
            });
        }

        let input;

        try {
            if (
                typeof event.body !== 'string' ||
                event.body.length > 2000 ||
                event.isBase64Encoded
            ) throw Error();

            input = JSON.parse(event.body);

            if (!input || typeof input !== 'object') {
                throw Error();
            }
        } catch {
            return reply(400, {
                error: 'Entrada invalida.'
            });
        }

        const email = normalizeEmail(input.email);
        const temporada = input.temporada;

        if (!email || !validSeason(temporada)) {
            return reply(400, {
                error: 'Email ou temporada invalida.'
            });
        }

        const required = [
            'SUPABASE_URL',
            'SUPABASE_SERVICE_ROLE_KEY',
            'UPSTASH_REDIS_REST_URL',
            'UPSTASH_REDIS_REST_TOKEN'
        ];

        if (required.some(key => !env[key])) {
            return reply(503, {
                error: 'Servico indisponivel.'
            });
        }

        const ip =
            event.headers?.['x-nf-client-connection-ip']
            || 'unknown';

        try {
            const allowed = await checkLimit(
                email, ip, env, fetcher
            );

            if (!allowed) {
                return reply(429, {
                    error: 'Aguarde antes de consultar novamente.'
                });
            }

            const url =
                env.SUPABASE_URL.replace(/\/$/, '') +
                '/rest/v1/rpc/consultar_desempenho_por_email';

            const response = await fetcher(url, {
                method: 'POST',
                headers: {
                    apikey: env.SUPABASE_SERVICE_ROLE_KEY,
                    Authorization:
                        'Bearer ' + env.SUPABASE_SERVICE_ROLE_KEY,
                    'Content-Type': 'application/json'
                },
                body: JSON.stringify({
                    p_email: email,
                    p_codigo: temporada
                }),
                signal: AbortSignal.timeout(8000)
            });

            if (!response.ok) {
                throw Error('Consulta indisponivel');
            }

            const rows = await response.json();

            if (!Array.isArray(rows) || rows.length > 1) {
                throw Error('Resposta invalida');
            }

            if (rows.length === 0) {
                return reply(200, {
                    disponivel: false,
                    mensagem: 'Desempenho ainda indisponivel.'
                });
            }

            const row = rows[0];

            if (
                row.temporada !== temporada ||
                typeof row.modalidade !== 'string' ||
                typeof row.km_percorrido !== 'number' ||
                !Number.isFinite(row.km_percorrido) ||
                row.km_percorrido < 0
            ) {
                throw Error('Dados invalidos');
            }

            return reply(200, {
                disponivel: true,
                desempenho: {
                    temporada: row.temporada,
                    modalidade: row.modalidade,
                    km_percorrido: row.km_percorrido
                }
            });

        } catch {
            return reply(503, {
                error: 'Consulta temporariamente indisponivel.'
            });
        }
    };
}

export const handler = createHandler();