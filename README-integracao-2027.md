# Corra Por Você 2027
## Pacote 07.1 — Consulta Simplificada v1.0

### Objetivo

Permitir a consulta de desempenho pelo e-mail
utilizado na inscrição trimestral, sem senha ou OTP.

### Funcionalidades implementadas

- Consulta simplificada por e-mail.
- Interface responsiva Sport Tech Premium.
- Compatibilidade com tema claro e escuro.
- Compatibilidade com PWA 2027.
- Indicador de quilômetros percorridos.
- Indicador percentual da meta.
- Tratamento de erros e carregamento.
- Netlify Function de consulta.
- Controle persistente de consultas previsto via Redis.
- Isolamento da temporada 2026.

### Arquivos principais

- acesso-2027.html
- temporada-2027/acesso-2027.html
- assets/js/consulta-2027.js
- assets/css/acesso-2027.css
- netlify/functions/atleta-consulta-2027.mjs
- tests/atleta-consulta-2027.test.mjs
- supabase/migrations/019_consulta_simplificada_atleta.sql

### Segurança

- Credenciais restritas ao backend.
- Respostas sem cache.
- Validação de entradas.
- Filtragem de campos retornados.
- Integração desabilitada por padrão.
- Limitação de consultas por IP, e-mail e volume global.
- Nenhuma sessão autenticada criada pela consulta.

### Qualidade

- Migration 019: 16 testes aprovados.
- Netlify Function: 15 testes aprovados com mocks.
- Interface demonstrativa validada.
- Regressão automatizada aprovada.

### Demonstração

E-mail: atleta@teste.example
Modalidade: 100 KM
Distância: 25,5 KM
Progresso: 25,5%

### Pendências para produção

- Configurar Redis.
- Validar credenciais e conexão real com Supabase.
- Integrar frontend à Netlify Function.
- Validar identificação confiável do IP.
- Testar concorrência e limitação real de consultas.
- Definir autorização para operações privadas.
- Automatizar testes da nova interface.
- Homologar em ambiente integrado.

### Status

Versão de desenvolvimento.
Nenhuma alteração no banco de produção.
Nenhum deploy oficial da temporada 2027.