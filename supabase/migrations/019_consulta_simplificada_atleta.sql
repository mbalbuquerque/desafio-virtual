BEGIN;

SET LOCAL lock_timeout = '5s';

CREATE FUNCTION public.consultar_desempenho_por_email(
    p_email text,
    p_codigo text
)
RETURNS TABLE (
    temporada text,
    modalidade text,
    km_percorrido double precision
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT
        t.codigo::text,
        i.modalidade::text,
        COALESCE(i.km_percorrido, 0)::double precision
    FROM public.inscricoes i
    JOIN public.temporadas t
        ON t.id = i.temporada_id
    WHERE lower(trim(i.email)) = lower(trim(p_email))
      AND t.codigo = upper(trim(p_codigo))
      AND t.ano >= 2027
      AND i.status_inscricao = 'CONFIRMADO'
      AND t.status IN (
          'INSCRICOES_ABERTAS',
          'EM_ANDAMENTO',
          'ENCERRADA'
      )
      AND length(trim(p_email)) BETWEEN 5 AND 254
      AND trim(p_email) ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
    LIMIT 1;
$$;

REVOKE ALL ON FUNCTION
    public.consultar_desempenho_por_email(text, text)
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION
    public.consultar_desempenho_por_email(text, text)
TO service_role;

COMMENT ON FUNCTION
    public.consultar_desempenho_por_email(text, text)
IS 'Consulta limitada de desempenho. Nao autentica a identidade do atleta. Acesso exclusivo pelo backend.';

COMMIT;