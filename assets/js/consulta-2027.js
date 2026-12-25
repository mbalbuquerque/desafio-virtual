(function () {

    'use strict';

    const $ = id => document.getElementById(id);

    const form = $('email-form');
    const input = $('email');
    const button = $('consultar');
    const result = $('success');
    const message = $('message');

    const format = new Intl.NumberFormat('pt-BR', {
        maximumFractionDigits: 2
    });

    let busy = false;

    function notify(text, error = false) {
        message.textContent = text;
        message.dataset.error = String(error);
    }

    function loading(active) {

        busy = active;

        button.disabled = active;
        input.disabled = active;

        form.setAttribute(
            'aria-busy',
            String(active)
        );

        button.textContent = active
            ? 'Consultando...'
            : 'Consultar desempenho';
    }

    function normalizeEmail(value) {
        return value.trim().toLowerCase();
    }

    async function consultar(email) {

        // Somente demonstracao local.
        // Nenhuma requisicao externa.

        await new Promise(resolve =>
            setTimeout(resolve, 500)
        );

        if (email !== 'atleta@teste.example') {
            return { disponivel: false };
        }

        return {
            disponivel: true,
            desempenho: {
                temporada: '2027-T1',
                modalidade: '100 KM',
                km_percorrido: 25.5
            }
        };
    }

    function render(data) {

        const metas = {
            '100 KM': 100,
            '200 KM': 200,
            '300 KM': 300,
            '400 KM': 400
        };

        const meta = metas[data.modalidade];
        const km = data.km_percorrido;

        if (
            !meta ||
            data.temporada !== '2027-T1' ||
            typeof km !== 'number' ||
            !Number.isFinite(km) ||
            km < 0
        ) {
            throw Error('Desempenho inválido.');
        }

        const percentual = (km / meta) * 100;

        $('resultado-modalidade').textContent =
            data.modalidade;

        $('resultado-temporada').textContent =
            'Temporada ' + data.temporada;

        $('resultado-km').textContent =
            format.format(km) + ' km';

        $('resultado-meta').textContent =
            'Meta: ' + meta + ' km';

        $('resultado-progresso').value =
            Math.min(percentual, 100);

        $('resultado-percentual').textContent =
            format.format(percentual) +
            '% da meta concluída';

        form.hidden = true;
        result.hidden = false;

        $('back').focus();
    }

    form.addEventListener('submit', async event => {

        event.preventDefault();

        if (busy) return;

        notify('');

        const email = normalizeEmail(input.value);

        if (
            email.length > 254 ||
            !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)
        ) {
            notify('Informe um e-mail válido.', true);
            return;
        }

        loading(true);

        try {

            const response = await consultar(email);

            if (!response.disponivel) {

                notify(
                    'Desempenho ainda indisponível. ' +
                    'Verifique o e-mail e a situação ' +
                    'da sua inscrição.',
                    true
                );

                return;
            }

            render(response.desempenho);

        } catch {

            notify(
                'Não foi possível realizar a consulta. ' +
                'Tente novamente.',
                true
            );

        } finally {
            loading(false);
        }

    });

    $('back').addEventListener('click', () => {

        result.hidden = true;
        form.hidden = false;

        form.reset();
        notify('');

        $('resultado-km').textContent = '';
        $('resultado-meta').textContent = '';
        $('resultado-modalidade').textContent = '';
        $('resultado-temporada').textContent = '';
        $('resultado-percentual').textContent = '';
        $('resultado-progresso').value = 0;

        input.focus();

    });

})();