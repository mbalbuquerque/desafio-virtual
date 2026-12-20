import { createClient } from "npm:@supabase/supabase-js@2";


/* =====================================================
   CORS
===================================================== */

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",

  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",

  "Access-Control-Allow-Methods":
    "POST, OPTIONS",
};


/* =====================================================
   RESPOSTA JSON
===================================================== */

function jsonResponse(
  data: unknown,
  status = 200
) {

  return new Response(
    JSON.stringify(data),
    {
      status,

      headers: {
        ...corsHeaders,
        "Content-Type": "application/json",
      },
    }
  );
}


/* =====================================================
   EDGE FUNCTION
===================================================== */

Deno.serve(async (req) => {

  /* ===================================================
     CORS
  =================================================== */

  if (req.method === "OPTIONS") {

    return new Response(
      null,
      {
        status: 204,
        headers: corsHeaders,
      }
    );
  }


  if (req.method !== "POST") {

    return jsonResponse(
      {
        success: false,
        error: "Método não permitido.",
      },
      405
    );
  }


  try {

    /* =================================================
       CONFIGURAÇÃO
    ================================================= */

    const supabaseUrl =
      Deno.env.get(
        "SUPABASE_URL"
      );


    const serviceRoleKey =
      Deno.env.get(
        "SUPABASE_SERVICE_ROLE_KEY"
      );


    if (
      !supabaseUrl ||
      !serviceRoleKey
    ) {

      return jsonResponse(
        {
          success: false,
          error:
            "Configuração interna incompleta.",
        },
        500
      );
    }


    const supabase =
      createClient(
        supabaseUrl,
        serviceRoleKey,
        {
          auth: {
            persistSession: false,
            autoRefreshToken: false,
          },
        }
      );

      /* =================================================
   AUTENTICACAO E AUTORIZACAO ADMINISTRATIVA
================================================= */

const authorization =
  req.headers.get("Authorization");

const tokenMatch =
  authorization?.match(/^Bearer\s+(\S+)$/i);

if (!tokenMatch) {

  return jsonResponse(
    {
      success: false,
      error: "Autenticação obrigatória.",
    },
    401
  );

}

const token = tokenMatch[1];

const {
  data: { user },
  error: authError,
} = await supabase.auth.getUser(token);

if (authError || !user) {

  return jsonResponse(
    {
      success: false,
      error: "Sessão inválida ou expirada.",
    },
    401
  );

}


/* =================================================
   VERIFICAR ADMINISTRADOR ATIVO
================================================= */

const {
  data: admin,
  error: adminError,
} = await supabase

  .from("admin_users")

  .select("id,ativo")

  .eq("id", user.id)

  .eq("ativo", true)

  .maybeSingle();


if (adminError) {

  console.error(
    "Erro verificando autorização administrativa."
  );

  return jsonResponse(
    {
      success: false,
      error: "Não foi possível verificar a autorização.",
    },
    500
  );

}


if (!admin) {

  return jsonResponse(
    {
      success: false,
      error: "Acesso administrativo não autorizado.",
    },
    403
  );

}


    /* =================================================
       FILTRO
    ================================================= */

    let body: any = {};


    try {

      body =
        await req.json();

    } catch {

      body = {};

    }


    const status =
      String(
        body?.status ||
        "PENDENTE"
      )
        .trim()
        .toUpperCase();


    const statusPermitidos = [
      "PENDENTE",
      "APROVADA",
      "REJEITADA",
      "TODAS",
    ];


    if (
      !statusPermitidos.includes(
        status
      )
    ) {

      return jsonResponse(
        {
          success: false,
          error:
            "Filtro de status inválido.",
        },
        400
      );
    }


    /* =================================================
       CONSULTAR ATIVIDADES
    ================================================= */

    let query =
      supabase

        .from("atividades")

        .select(
          `
          id,
          inscricao_id,
          data_atividade,
          distancia_km,
          tempo,
          comprovante_url,
          status,
          observacao_admin,
          criado_em,
          validado_em
          `
        )

        .order(
          "criado_em",
          {
            ascending: false,
          }
        );


    if (
      status !== "TODAS"
    ) {

      query =
        query.eq(
          "status",
          status
        );

    }


    const {
      data: atividades,
      error: atividadesError,
    } =
      await query;


    if (atividadesError) {

      console.error(
        "Erro consultando atividades:",
        atividadesError
      );


      return jsonResponse(
        {
          success: false,
          error:
            "Não foi possível consultar as atividades.",
        },
        500
      );
    }


    /* =================================================
       IDs DAS INSCRIÇÕES
    ================================================= */

    const inscricaoIds =
      [
        ...new Set(
          (
            atividades || []
          )
            .map(
              (atividade: any) =>
                atividade.inscricao_id
            )
            .filter(Boolean)
        ),
      ];


    /* =================================================
       PARTICIPANTES
    ================================================= */

    let participantes:
      any[] = [];


    if (
      inscricaoIds.length > 0
    ) {

      const {
        data,
        error,
      } =
        await supabase

          .from("inscricoes")

          .select(
            `
            id,
            nome,
            email,
            modalidade,
            km_percorrido
            `
          )

          .in(
            "id",
            inscricaoIds
          );


      if (error) {

        console.error(
          "Erro buscando participantes:",
          error
        );


        return jsonResponse(
          {
            success: false,
            error:
              "Não foi possível carregar os participantes.",
          },
          500
        );
      }


      participantes =
        data || [];

    }


    /* =================================================
       MAPA DE PARTICIPANTES
    ================================================= */

    const participantesMap =
      new Map();


    participantes.forEach(
      (participante: any) => {

        participantesMap.set(
          participante.id,
          participante
        );

      }
    );


    /* =================================================
       GERAR SIGNED URL DOS COMPROVANTES

       URL válida por 10 minutos.
    ================================================= */

    const resultado =
      [];


    for (
      const atividade
      of atividades || []
    ) {

      let comprovanteUrl =
        null;


      if (
        atividade.comprovante_url
      ) {

        const {
          data: signedData,
          error: signedError,
        } =
          await supabase

            .storage

            .from(
              "comprovantes-atividades"
            )

            .createSignedUrl(
              atividade.comprovante_url,
              600
            );


        if (signedError) {

          console.error(
            "Erro gerando URL do comprovante:",
            atividade.id,
            signedError
          );

        } else {

          comprovanteUrl =
            signedData?.signedUrl ||
            null;

        }

      }


      const participante =
        participantesMap.get(
          atividade.inscricao_id
        );


      resultado.push({

        id:
          atividade.id,

        inscricao_id:
          atividade.inscricao_id,

        data_atividade:
          atividade.data_atividade,

        distancia_km:
          atividade.distancia_km,

        tempo:
          atividade.tempo,

        status:
          atividade.status,

        observacao_admin:
          atividade.observacao_admin,

        criado_em:
          atividade.criado_em,

        validado_em:
          atividade.validado_em,

        comprovante_url:
          comprovanteUrl,

        participante: {

          nome:
            participante?.nome ||
            "Participante",

          email:
            participante?.email ||
            null,

          modalidade:
            participante?.modalidade ||
            null,

          km_percorrido:
            Number(
              participante?.km_percorrido ||
              0
            ),

        },

      });

    }


    /* =================================================
       CONTADORES
    ================================================= */

    const [
      pendentes,
      aprovadas,
      rejeitadas,
    ] =
      await Promise.all([

        supabase
          .from("atividades")
          .select(
            "id",
            {
              count: "exact",
              head: true,
            }
          )
          .eq(
            "status",
            "PENDENTE"
          ),

        supabase
          .from("atividades")
          .select(
            "id",
            {
              count: "exact",
              head: true,
            }
          )
          .eq(
            "status",
            "APROVADA"
          ),

        supabase
          .from("atividades")
          .select(
            "id",
            {
              count: "exact",
              head: true,
            }
          )
          .eq(
            "status",
            "REJEITADA"
          ),

      ]);

      /* =================================================
   VALIDAR RESULTADO DOS CONTADORES
================================================= */

if (
  pendentes.error ||
  aprovadas.error ||
  rejeitadas.error
) {

  console.error(
    "Erro consultando contadores administrativos."
  );

  return jsonResponse(
    {
      success: false,
      error: "Não foi possível carregar os contadores.",
    },
    500
  );

}


    /* =================================================
       SUCESSO
    ================================================= */

    return jsonResponse(
      {
        success: true,

        total:
          resultado.length,

        contadores: {

          pendentes:
            pendentes.count || 0,

          aprovadas:
            aprovadas.count || 0,

          rejeitadas:
            rejeitadas.count || 0,

        },

        atividades:
          resultado,
      }
    );


  } catch (error) {

    console.error(
      "Erro atividades-admin:",
      error
    );


    return jsonResponse(
      {
        success: false,
        error:
          "Erro interno ao carregar atividades.",
      },
      500
    );
  }

});