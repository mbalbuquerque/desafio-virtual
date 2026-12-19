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
   JSON RESPONSE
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


  /* ===================================================
     SOMENTE POST
  =================================================== */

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

      console.error(
        "Configuração Supabase ausente."
      );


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
       RECEBER DADOS
    ================================================= */

    const body =
      await req.json();


    const atividadeId =
      Number(
        body?.atividade_id
      );


    const acao =
      String(
        body?.acao || ""
      )
        .trim()
        .toUpperCase();


    const observacao =
      String(
        body?.observacao || ""
      ).trim();


    /* =================================================
       VALIDAÇÕES
    ================================================= */

    if (
  !Number.isSafeInteger(atividadeId) ||
  atividadeId <= 0
) {

  return jsonResponse(
    {
      success: false,
      error: "Atividade inválida.",
    },
    400
  );

}


if (
  acao !== "APROVAR" &&
  acao !== "REJEITAR"
) {

  return jsonResponse(
    {
      success: false,
      error: "Ação inválida.",
    },
    400
  );

}


/*
 * Se rejeitar, exigir uma justificativa.
 */

if (
  acao === "REJEITAR" &&
  !observacao
) {

  return jsonResponse(
    {
      success: false,
      error: "Informe o motivo da rejeição.",
    },
    400
  );

}


/* =================================================
   LIMITAR TAMANHO DA OBSERVACAO
================================================= */

if (observacao.length > 1000) {

  return jsonResponse(
    {
      success: false,
      error: "A observação deve possuir até 1000 caracteres.",
    },
    400
  );

}


    /* =================================================
       LOCALIZAR ATIVIDADE
    ================================================= */

    const {
      data: atividade,
      error: atividadeError,
    } = await supabase

      .from("atividades")

      .select(
        `
        id,
        inscricao_id,
        data_atividade,
        distancia_km,
        status
        `
      )

      .eq(
        "id",
        atividadeId
      )

      .maybeSingle();


    if (atividadeError) {

      console.error(
        "Erro buscando atividade:",
        atividadeError
      );


      return jsonResponse(
        {
          success: false,
          error:
            "Erro ao consultar atividade.",
        },
        500
      );
    }


    if (!atividade) {

      return jsonResponse(
        {
          success: false,
          error:
            "Atividade não encontrada.",
        },
        404
      );
    }


    /* =================================================
       SOMENTE PENDENTE PODE SER VALIDADA
    ================================================= */

    if (
      atividade.status !==
      "PENDENTE"
    ) {

      return jsonResponse(
        {
          success: false,
          error:
            "Esta atividade já foi analisada.",
        },
        409
      );
    }


    /* =================================================
       NOVO STATUS
    ================================================= */

    const novoStatus =
      acao === "APROVAR"
        ? "APROVADA"
        : "REJEITADA";


    /* =================================================
       ATUALIZAR ATIVIDADE
    ================================================= */

    const {
      data: atividadeAtualizada,
      error: updateError,
    } = await supabase

      .from("atividades")

      .update({

        status:
          novoStatus,

        observacao_admin:
          observacao || null,

        validado_em:
          new Date().toISOString(),

        validado_por:
          user.id,

      })

      .eq(
        "id",
        atividadeId
      )

      /*
       * Proteção contra duas aprovações
       * simultâneas.
       */
      .eq(
        "status",
        "PENDENTE"
      )

      .select(
        `
        id,
        inscricao_id,
        distancia_km,
        status,
        observacao_admin,
        validado_em
        `
      )

      .maybeSingle();


    if (updateError) {

      console.error(
        "Erro atualizando atividade:",
        updateError
      );


      return jsonResponse(
        {
          success: false,
          error:
            "Não foi possível validar a atividade.",
        },
        500
      );
    }


    if (!atividadeAtualizada) {

      return jsonResponse(
        {
          success: false,
          error:
            "A atividade já foi analisada por outro processo.",
        },
        409
      );
    }


    /* =================================================
       RECALCULAR KM DO PARTICIPANTE

       Não vamos simplesmente fazer:
       km_atual + distancia

       Recalculamos TODAS as atividades aprovadas.
       Isso evita duplicidade.
    ================================================= */

    const {
      data: atividadesAprovadas,
      error: somaError,
    } = await supabase

      .from("atividades")

      .select(
        "distancia_km"
      )

      .eq(
        "inscricao_id",
        atividade.inscricao_id
      )

      .eq(
        "status",
        "APROVADA"
      );


    if (somaError) {

      console.error(
        "Erro calculando quilômetros:",
        somaError
      );


      return jsonResponse(
        {
          success: false,
          error:
            "Atividade validada, mas houve erro ao recalcular o progresso.",
        },
        500
      );
    }


    const totalKm =
      (
        atividadesAprovadas || []
      )
        .reduce(
          (
            total,
            item
          ) => {

            return (
              total +
              Number(
                item.distancia_km || 0
              )
            );

          },
          0
        );


    /* =================================================
       ATUALIZAR INSCRIÇÃO
    ================================================= */

    const {
      error: inscricaoError,
    } = await supabase

      .from("inscricoes")

      .update({

        km_percorrido:
          totalKm,

      })

      .eq(
        "id",
        atividade.inscricao_id
      );


    if (inscricaoError) {

      console.error(
        "Erro atualizando inscrição:",
        inscricaoError
      );


      return jsonResponse(
        {
          success: false,

          error:
            "Atividade validada, mas o progresso do participante não foi atualizado.",
        },
        500
      );
    }


    /* =================================================
       SUCESSO
    ================================================= */

    console.log(
      "Atividade validada:",
      atividadeId,
      novoStatus
    );


    console.log(
      "Novo total do participante:",
      totalKm
    );


    return jsonResponse(
      {
        success: true,

        message:
          novoStatus === "APROVADA"
            ? "Atividade aprovada."
            : "Atividade rejeitada.",

        atividade: {
          id:
            atividadeAtualizada.id,

          status:
            atividadeAtualizada.status,

          distancia_km:
            atividadeAtualizada.distancia_km,
        },

        participante: {
          inscricao_id:
            atividade.inscricao_id,

          km_percorrido:
            totalKm,
        },
      }
    );


  } catch (error) {

    console.error(
      "Erro atividade-validar:",
      error
    );


    return jsonResponse(
      {
        success: false,

        error:
          "Erro interno ao validar atividade.",
      },
      500
    );
  }

});