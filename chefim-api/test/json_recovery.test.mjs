import test from "node:test";
import assert from "node:assert/strict";
import { parseRecipeJson } from "../src/recipe_json.js";
import worker from "../src/index.js";

test("repara vírgulas ausentes e finais sem modificar o texto das etapas", () => {
    const source = '{"preparo":["Lave, corte e reserve." "Misture \\"com cuidado\\"." "Sirva.",],"porcoes":2,}';
    const result = parseRecipeJson(source);
    assert.equal(result.repaired, true);
    assert.deepEqual(result.value.preparo, ['Lave, corte e reserve.', 'Misture "com cuidado".', 'Sirva.']);
    assert.equal(result.value.porcoes, 2);
    assert.throws(() => parseRecipeJson('{"preparo":["Corte"'), /JSON/);
});

test("uma resposta com vírgula ausente e marcador não listado é entregue com diagnóstico", async () => {
    const originalFetch = globalThis.fetch;
    const originalLog = console.log;
    const logs = [];
    globalThis.fetch = async url => Response.json(String(url).includes("rpc") ? {code:"ok"} : {id:"user-1", email:"test@example.com"});
    console.log = (...args) => { logs.push(args); };
    let calls = 0;
    const recipe = {
        nome: "Legumes na panela", tipo_prato: "principal", porcoes: 2, porcoes_por_leva: 4,
        ingredientes: ["Batata", "Tomate", "Cenoura"].map(nome => ({ nome, quantidade: "150", unidade: "g", origem: "selecionado", funcao: "estrutural" })),
        preparo: ["Corte {{ingrediente:Batata}}.", "Junte {{ingrediente:Tomate}} e {{ingrediente:Cenoura}}.", "Adicione {{ingrediente:Caldo de Legumes}} e cozinhe em panela até ficarem macios.", "Sirva."], observacoes: [],
    };
    const invalid = JSON.stringify(recipe).replace('Corte {{ingrediente:Batata}}.","Junte', 'Corte {{ingrediente:Batata}}." "Junte');
    const env = {
        SUPABASE_URL: "https://example.supabase.co", SUPABASE_PUBLISHABLE_KEY: "public-key", SUPABASE_SERVICE_ROLE_KEY: "test",
        RECIPE_RATE_LIMITER: { limit: async () => ({ success: true }) },
        AI: { run: async () => { calls++; return { choices: [{ finish_reason: "stop", message: { content: invalid } }] }; } },
    };
    try {
        const selected = recipe.ingredientes.map(({ nome }) => ({ nome }));
        const response = await worker.fetch(new Request("https://chefim.test/recipes/adapt", {
            method: "POST", headers: { Authorization: "Bearer valid-token", "Idempotency-Key": crypto.randomUUID(), "Content-Type": "application/json" },
            body: JSON.stringify({ modo: "referencia", produtos: selected, porcoes: 2,
                referencia: { id: "themealdb_12345", nome: "Legumes de referência", ingredientes: ["Potato", "Tomato", "Carrot"], preparo: ["Cook in a pan."] },
                proximidade: { confianca: 0.9, metodo: "molho/panela", ingredientes_cobertos: selected.map(p => p.nome) } }),
        }), env);
        assert.equal(response.status, 200);
        assert.equal(calls, 1);
        const body = await response.json();
        assert.match(body.receita.preparo.join(" "), /Adicione Caldo de Legumes/);
        assert.doesNotMatch(body.receita.preparo.join(" "), /\{\{/);
        assert.ok(!body.receita.ingredientes.some(item => item.nome === "Caldo de Legumes"));
        assert.doesNotMatch(body.receita.observacoes.join(" "), /formatação da resposta foi corrigida/);
        assert.doesNotMatch(body.receita.observacoes.join(" "), /Confira a quantidade de Caldo de Legumes/);
        assert.deepEqual(logs.find(entry => entry[0] === "Receita de referência:")[1], { id: "12345", nome: "Legumes de referência" });
    } finally { globalThis.fetch = originalFetch; console.log = originalLog; }
});
