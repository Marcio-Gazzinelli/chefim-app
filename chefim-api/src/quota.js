export async function quota(env, u, rid, op, payload = null) {
    const key = env.SUPABASE_SERVICE_ROLE_KEY;
    if (!key) throw new Error("Configuração do servidor incompleta");
    const response = await fetch(new URL("/rest/v1/rpc/chefim_quota", env.SUPABASE_URL), {
        method: "POST",
        headers: { apikey: key, Authorization: "Bearer " + key, "Content-Type": "application/json" },
        body: JSON.stringify({ u, rid, op, payload }),
        signal: AbortSignal.timeout(10000),
    });
    if (!response.ok) throw new Error("Falha ao consultar a assinatura");
    return response.json();
}

export async function checkAccess(request, env, userId, scale) {
    const id = request.headers.get("Idempotency-Key");
    if (!scale && !/^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/i.test(id ?? "")) {
        return { error: "Identificador de geração inválido.", status: 400 };
    }
    try {
        const r = await quota(env, userId, scale ? null : id, scale ? "scale" : "reserve");
        if (r.code === "ok") return { id };
        if (r.code === "replay" && r.result) return { result: r.result };
        if (r.code === "daily_limit") return { error: "Limite diário atingido. Tente após a meia-noite ou altere seu plano.", status: 409 };
        if (r.code === "premium") return { error: "Ajustar porções exige o plano Cozinheiro ou Chefe.", status: 403 };
        if (r.code === "plan") return { error: "Escolha um plano para continuar.", status: 403 };
        return { error: "Essa solicitação já foi recebida.", status: 409 };
    } catch {
        return { error: "Não foi possível verificar seu plano.", status: 503 };
    }
}
