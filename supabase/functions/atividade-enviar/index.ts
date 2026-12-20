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
     CORS PREFLIGHT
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
       CONFIGURAÇÃO SUPABASE
    ================================================= */

    const supabaseUrl =
      Deno.env.get("SUPABASE_URL");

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
            "Erro de configuração do servidor.",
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
       RECEBER FORM DATA
    ================================================= */

    const formData =
      await req.formData();


    const email =
      String(
        formData.get("email") || ""
      )
        .trim()
        .toLowerCase();


    const dataAtividade =
      String(
        formData.get("data_atividade") || ""
      ).trim();


    const distanciaTexto =
      String(
        formData.get("distancia_km") || ""
      )
        .trim()
        .replace(",", ".");


    const tempo =
      String(
        formData.get("tempo") || ""
      ).trim();


    const comprovante =
      formData.get("comprovante");


    /* =================================================
       VALIDAÇÕES
    ================================================= */

   if (
  !email ||
  email.length > 254 ||
  !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)
) {

  return jsonResponse(
    {
      success: false,
      error: "Informe um e-mail válido.",
    },
    400
  );

}


    /* =================================================
   VALIDAR DATA DA ATIVIDADE
================================================= */

const inicioDesafio = "2026-10-05";
const fimDesafio = "2026-12-31";

const hoje = new Intl.DateTimeFormat(
  "en-CA",
  {
    timeZone: "America/Recife",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }
).format(new Date());

const dataConvertida =
  new Date(`${dataAtividade}T00:00:00Z`);

if (
  !/^\d{4}-\d{2}-\d{2}$/.test(dataAtividade) ||
  !Number.isFinite(dataConvertida.getTime()) ||
  dataConvertida.toISOString().slice(0, 10) !== dataAtividade
) {

  return jsonResponse(
    {
      success: false,
      error: "Informe uma data válida.",
    },
    400
  );

}

if (
  dataAtividade < inicioDesafio ||
  dataAtividade > fimDesafio
) {

  return jsonResponse(
    {
      success: false,
      error: "A atividade está fora do período do desafio.",
    },
    400
  );

}

if (dataAtividade > hoje) {

  return jsonResponse(
    {
      success: false,
      error: "Não é permitido registrar atividades futuras.",
    },
    400
  );

}


    const distancia =
      Number(distanciaTexto);


    if (
  !/^\d{1,6}(\.\d{1,2})?$/.test(distanciaTexto) ||
  !Number.isFinite(distancia) ||
  distancia < 0.01 ||
  distancia > 999999.99
) {

      return jsonResponse(
        {
          success: false,
          error:
            "Informe uma distância válida.",
        },
        400
      );
    }


    if (
      !(comprovante instanceof File)
    ) {

      return jsonResponse(
        {
          success: false,
          error:
            "Envie o comprovante da atividade.",
        },
        400
      );
    }

/* =================================================
   VALIDAR TEMPO DA ATIVIDADE
================================================= */

if (tempo.length > 20) {

  return jsonResponse(
    {
      success: false,
      error: "Tempo da atividade inválido.",
    },
    400
  );

}

    /* =================================================
       VALIDAR TIPO DO ARQUIVO
    ================================================= */

    const tiposPermitidos = [
      "image/jpeg",
      "image/png",
      "image/webp",
    ];


    if (
      !tiposPermitidos.includes(
        comprovante.type
      )
    ) {

      return jsonResponse(
        {
          success: false,
          error:
            "Formato de imagem não permitido. Use JPG, PNG ou WEBP.",
        },
        400
      );
    }


   /* =================================================
   LIMITE DE TAMANHO — 5 MB
================================================= */

const limiteArquivo =
  5 * 1024 * 1024;

if (
  comprovante.size === 0 ||
  comprovante.size > limiteArquivo
) {

  return jsonResponse(
    {
      success: false,
      error:
        "Envie uma imagem válida de até 5 MB.",
    },
    400
  );

}

/* =================================================
   LOCALIZAR PARTICIPANTE
================================================= */

const {
  data: participante,
  error: participanteError,
} = await supabase
  .from("inscricoes")
  .select("id")
  .eq("email", email)
  .maybeSingle();

if (participanteError) {

  console.error(
    "Erro ao consultar inscrição:",
    participanteError
  );

  return jsonResponse(
    {
      success: false,
      error: "Não foi possível consultar a inscrição.",
    },
    500
  );
}

if (!participante) {

  return jsonResponse(
    {
      success: false,
      error: "Participante não encontrado.",
    },
    404
  );
}


    /* =================================================
       DEFINIR EXTENSÃO
    ================================================= */

    let extensao = "jpg";


    if (
      comprovante.type ===
      "image/png"
    ) {

      extensao = "png";

    } else if (
      comprovante.type ===
      "image/webp"
    ) {

      extensao = "webp";
    }


    /* =================================================
       NOME SEGURO DO ARQUIVO
    ================================================= */

    const arquivoId =
      crypto.randomUUID();


    const caminhoArquivo =
      `${participante.id}/${arquivoId}.${extensao}`;


    /* =================================================
       UPLOAD STORAGE
    ================================================= */

    const arquivoBuffer =
      await comprovante.arrayBuffer();

      /* =================================================
   VALIDAR ASSINATURA BINARIA DA IMAGEM
================================================= */

const bytes = new Uint8Array(arquivoBuffer);

const isJpeg =
  bytes.length >= 3 &&
  bytes[0] === 0xFF &&
  bytes[1] === 0xD8 &&
  bytes[2] === 0xFF;

const isPng =
  bytes.length >= 8 &&
  bytes[0] === 0x89 &&
  bytes[1] === 0x50 &&
  bytes[2] === 0x4E &&
  bytes[3] === 0x47 &&
  bytes[4] === 0x0D &&
  bytes[5] === 0x0A &&
  bytes[6] === 0x1A &&
  bytes[7] === 0x0A;

const isWebp =
  bytes.length >= 12 &&
  bytes[0] === 0x52 &&
  bytes[1] === 0x49 &&
  bytes[2] === 0x46 &&
  bytes[3] === 0x46 &&
  bytes[8] === 0x57 &&
  bytes[9] === 0x45 &&
  bytes[10] === 0x42 &&
  bytes[11] === 0x50;

const imagemValida =
  (comprovante.type === "image/jpeg" && isJpeg) ||
  (comprovante.type === "image/png" && isPng) ||
  (comprovante.type === "image/webp" && isWebp);

if (!imagemValida) {

  return jsonResponse(
    {
      success: false,
      error: "O conteúdo do arquivo não corresponde a uma imagem válida.",
    },
    400
  );

}


    const {
      error: uploadError
    } = await supabase
      .storage
      .from(
        "comprovantes-atividades"
      )
      .upload(
        caminhoArquivo,
        arquivoBuffer,
        {
          contentType:
            comprovante.type,

          upsert: false,
        }
      );


    if (uploadError) {

      console.error(
        "Erro upload comprovante:",
        uploadError
      );

      return jsonResponse(
        {
          success: false,
          error:
            "Não foi possível enviar o comprovante.",
        },
        500
      );
    }


    console.log(
      "Comprovante enviado:",
      caminhoArquivo
    );


    /* =================================================
       CRIAR ATIVIDADE

       Guardamos o CAMINHO do arquivo.
       Não uma URL pública.
    ================================================= */

    const {
      data: atividade,
      error: atividadeError,
    } = await supabase

      .from("atividades")

      .insert({

        inscricao_id:
          participante.id,

        data_atividade:
          dataAtividade,

        distancia_km:
          distancia,

        tempo:
          tempo || null,

        comprovante_url:
          caminhoArquivo,

        status:
          "PENDENTE",

      })

      .select(
        `
        id,
        inscricao_id,
        data_atividade,
        distancia_km,
        tempo,
        status,
        criado_em
        `
      )

      .single();


    /* =================================================
       ERRO AO CRIAR ATIVIDADE

       REMOVE IMAGEM PARA NÃO DEIXAR
       ARQUIVO ÓRFÃO.
    ================================================= */

    if (atividadeError) {

      console.error(
        "Erro criando atividade:",
        atividadeError
      );


      await supabase
        .storage
        .from(
          "comprovantes-atividades"
        )
        .remove([
          caminhoArquivo
        ]);


      return jsonResponse(
        {
          success: false,
          error:
            "Não foi possível registrar a atividade.",
        },
        500
      );
    }


    /* =================================================
       SUCESSO
    ================================================= */

    console.log(
      "Atividade criada:",
      atividade.id
    );


    return jsonResponse(
      {
        success: true,

        message:
          "Atividade enviada para validação.",

        atividade: {
          id:
            atividade.id,

          data_atividade:
            atividade.data_atividade,

          distancia_km:
            atividade.distancia_km,

          tempo:
            atividade.tempo,

          status:
            atividade.status,
        },
      },
      201
    );


  } catch (error) {

    console.error(
      "Erro atividade-enviar:",
      error
    );


    return jsonResponse(
      {
        success: false,
        error:
          "Erro interno ao enviar atividade.",
      },
      500
    );
  }

});