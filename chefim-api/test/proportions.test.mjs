import test from "node:test";
import assert from "node:assert/strict";
import worker from "../src/index.js";
import { assessRecipeProportions, fitRecipeProportions } from "../src/recipe_proportions.js";
import { buildRecipePrompt } from "../src/recipe_prompt.js";
import { scaleRecipe } from "../src/recipe_scaling.js";
import { harmonizeReferenceRatios, missingCharacteristicIngredients, referenceIdentityPlan } from "../src/recipe_reference_ratios.js";
import { parseRecipe } from "../src/index.js";

const item = (nome, quantidade, unidade = "g", papel_culinario = "outro", estado = "cru", funcao = "estrutural") => ({ nome, quantidade: String(quantidade), unidade, papel_culinario, estado, funcao, origem: "selecionado" });
const recipe = (tipo_prato, ingredientes) => ({ nome: "Prato de teste", tipo_prato, porcoes: 2, porcoes_por_leva: 4, ingredientes, preparo: ["Prepare {{1}}.", "Cozinhe até o ponto.", "Sirva."], observacoes: [] });

test("trocar pão por arroz não autoriza remover carne ou molho característico", () => {
    const original = { nome: "Sloppy Joes", ingredientes: ["Pork mince", "Barbeque Sauce", "Burger Buns", "Onion"] };
    const selected = [{ nome: "Arroz" }, { nome: "Batata" }];
    const proximity = { missing: ["Pork mince"], substitutions: ["Burger Buns → Arroz", "Pork mince → Batata"] };
    const base = recipe("principal", [item("Arroz", 150), item("Batata", 2, "unidade"), item("Molho barbecue", 60)]);
    assert.deepEqual(missingCharacteristicIngredients(base, original, selected, proximity), ["Carne suína moída"]);
    assert.equal(referenceIdentityPlan(original, selected, proximity).find(entry => entry.original === "Burger Buns").substituicao, "Arroz");
    base.ingredientes.push(item("Carne de porco moída", 200));
    assert.deepEqual(missingCharacteristicIngredients(base, original, selected, proximity), []);
    base.ingredientes = base.ingredientes.filter(i => i.nome !== "Molho barbecue");
    assert.deepEqual(missingCharacteristicIngredients(base, original, selected, proximity), ["Molho barbecue"]);
});

test("preserva proteína e permite substituição realmente selecionada da mesma função", () => {
    const ref = { nome: "Ensopado", ingredientes: ["Beef", "Potatoes", "Tomato Sauce"] };
    const products = [{ nome: "Peito de frango" }];
    const base = recipe("principal", [item("Peito de frango", 200), item("Batata", 100)]);
    assert.deepEqual(missingCharacteristicIngredients(base, ref, products, { missing: ["Tomato Sauce"], substitutions: ["Beef → Peito de frango"] }), ["Molho de tomate"]);
    assert.deepEqual(missingCharacteristicIngredients(base, ref, products), ["Carne bovina"]);
});

test("rota revisa Sloppy Joes quando o recheio desaparece, mantendo arroz e batata", async () => {
    const originalFetch = globalThis.fetch;
    globalThis.fetch = async url => Response.json(String(url).includes("rpc") ? {code:"ok"} : {id:"user-1", email:"test@example.com"});
    const calls = [];
    const products = [{ nome: "Arroz" }, { nome: "Batata" }];
    const reference = { nome: "Sloppy Joes", ingredientes: ["Pork mince", "Barbeque Sauce", "Burger Buns"], preparo: ["Cook pork with barbecue sauce and serve on buns."] };
    const env = { SUPABASE_URL: "https://example.supabase.co", SUPABASE_PUBLISHABLE_KEY: "public-key", SUPABASE_SERVICE_ROLE_KEY: "test", RECIPE_RATE_LIMITER: { limit: async () => ({ success: true }) }, AI: { run: async (_, input) => {
        calls.push(JSON.parse(input.messages[1].content));
        const base = recipe("principal", [item("Arroz", 150), item("Batata", 2, "unidade"), { ...item("Molho barbecue", 60), origem: "adicional" }]);
        base.preparo = ["Cozinhe {{1}}.", "Corte e cozinhe {{2}}.", "Misture {{3}} com os legumes e sirva."];
        if (calls.length === 2) {
            base.ingredientes.push({ ...item("Carne suína moída", 200), origem: "adicional" });
            base.preparo[2] = "Cozinhe {{4}} em panela até ficar bem cozida, misture {{3}} e sirva sobre o arroz com as batatas.";
        }
        return { response: base };
    } } };
    try {
        const response = await worker.fetch(new Request("https://chefim.test/recipes/adapt", { method: "POST", headers: { Authorization: "Bearer valid-token", "Idempotency-Key": crypto.randomUUID(), "Content-Type": "application/json" }, body: JSON.stringify({ modo: "referencia", produtos: products, porcoes: 2, referencia: reference, proximidade: { confianca: 0.9, metodo: "molho/panela", ingredientes_cobertos: ["Arroz", "Batata"], ingredientes_essenciais_ausentes: ["Pork mince"], substituicoes: ["Burger Buns → Arroz"] } }) }), env);
        assert.equal(response.status, 200);
        assert.equal(calls.length, 2);
        assert.match(calls[1].erro_validacao, /Carne suína moída/);
        const body = await response.json();
        assert.equal(body.receita.ingredientes.find(i => i.nome === "Carne suína moída").origem, "adicional");
        assert.match(body.receita.preparo.join(" "), /Carne suína moída/);
        assert.doesNotMatch(body.receita.observacoes.join(" "), /perdeu um componente essencial/);
    } finally { globalThis.fetch = originalFetch; }
});

test("sopa preserva proporção comum de vegetais e caldo sem copiar o estoque", () => {
    const original = { nome: "Cabbage Soup (Shchi)", ingredientes: ["Potatoes", "Carrots", "Tomatoes", "Vegetable Stock", "Cabbage"], medidas_originais: [{ nome: "Potatoes", medida: "2" }, { nome: "Carrots", medida: "1" }, { nome: "Tomatoes", medida: "2" }, { nome: "Vegetable Stock", medida: "8 cups" }, { nome: "Cabbage", medida: "200 g" }] };
    const selected = [{ nome: "Batata", quantidade: 10 }, { nome: "Cenoura", quantidade: 8 }, { nome: "Tomate", quantidade: 12 }];
    const base = recipe("sopa", [item("Batata", 2, "unidade"), item("Cenoura", 1, "unidade"), item("Tomate", 2, "unidade"), { ...item("Caldo de legumes", 4, "cups"), origem: "adicional" }]);
    assert.deepEqual(missingCharacteristicIngredients(base, original, selected), ["Repolho"]);
    const adjusted = harmonizeReferenceRatios(base, original);
    assert.equal(adjusted.ingredientes[3].quantidade, "8");
    const half = recipe("sopa", [item("Batata", 1, "unidade"), item("Cenoura", 0.5, "unidade"), item("Tomate", 1, "unidade"), item("Caldo de legumes", 4, "cups")]);
    assert.equal(harmonizeReferenceRatios(half, original).ingredientes[3].quantidade, "4");
});

test("duplicata exata sem uso separado é removida antes da resolução de marcadores", () => {
    const carrot = item("Cenoura", 1, "unidade");
    const base = recipe("sopa", [carrot, { ...carrot }, { ...item("Caldo de Legumes", 4, "cups"), origem: "adicional" }]);
    base.preparo = ["Pique {{ingrediente:Cenoura}}.", "Aqueça {{3}} e cozinhe a cenoura.", "Sirva quente."];
    const parsed = parseRecipe({ response: base }, 2, [{ nome: "Cenoura" }], { mode: "direta" });
    assert.equal(parsed.ingredientes.filter(i => i.nome === "Cenoura").length, 1);
    assert.equal(parsed.ingredientes[1].unidade, "xícara");
    assert.ok(!parsed.observacoes.some(note => /medida inequívoca/.test(note)));
});

test("rota pede a recuperação do repolho sem descartar a referência", async () => {
    const originalFetch = globalThis.fetch;
    globalThis.fetch = async url => Response.json(String(url).includes("rpc") ? {code:"ok"} : {id:"user-1", email:"test@example.com"});
    const calls = [];
    const reference = { id: "53077", nome: "Cabbage Soup (Shchi)", ingredientes: ["Potatoes", "Carrots", "Tomatoes", "Vegetable Stock", "Cabbage"], preparo: ["Chop vegetables", "Simmer in stock", "Serve"], medidas_originais: [{ nome: "Potatoes", medida: "2" }, { nome: "Carrots", medida: "1" }, { nome: "Tomatoes", medida: "2" }, { nome: "Vegetable Stock", medida: "8 cups" }, { nome: "Cabbage", medida: "200 g" }] };
    const products = ["Batata", "Cenoura", "Tomate"].map(nome => ({ nome, quantidade: 10, unidade: "unidade", quantidade_informada: true }));
    const env = { SUPABASE_URL: "https://example.supabase.co", SUPABASE_PUBLISHABLE_KEY: "public-key", SUPABASE_SERVICE_ROLE_KEY: "test", RECIPE_RATE_LIMITER: { limit: async () => ({ success: true }) }, AI: { run: async (_, input) => {
        calls.push(JSON.parse(input.messages[1].content));
        const base = recipe("sopa", [item("Batata", 2, "unidade"), item("Cenoura", 1, "unidade"), item("Tomate", 2, "unidade"), { ...item("Caldo de legumes", 4, "cups"), origem: "adicional" }]);
        base.preparo = ["Pique {{1}}, {{2}} e {{3}}.", "Aqueça {{4}} e cozinhe os legumes.", "Sirva quente."];
        if (calls.length === 2) {
            base.ingredientes.push({ ...item("Repolho", 200), origem: "adicional" });
            base.preparo[1] = "Aqueça {{4}} e cozinhe os legumes com {{5}} picado.";
            base.observacoes.push("Se preferir, substitua o repolho por cenoura extra.");
        }
        return { response: base };
    } } };
    try {
        const response = await worker.fetch(new Request("https://chefim.test/recipes/adapt", { method: "POST", headers: { Authorization: "Bearer valid-token", "Idempotency-Key": crypto.randomUUID(), "Content-Type": "application/json" }, body: JSON.stringify({ modo: "referencia", produtos: products, porcoes: 2, referencia: reference, proximidade: { confianca: 0.9, metodo: "molho/panela", ingredientes_cobertos: products.map(p => p.nome) } }) }), env);
        assert.equal(response.status, 200);
        assert.equal(calls.length, 2);
        assert.equal(calls[1].modo, "referencia");
        assert.match(calls[1].erro_validacao, /Repolho/);
        assert.equal(calls[0].produtos[0].quantidade, undefined);
        assert.equal(calls[0].estoque[0].quantidade, 10);
        const body = await response.json();
        assert.equal(body.receita.ingredientes.find(i => i.nome === "Caldo de legumes").quantidade, "8");
        assert.equal(body.receita.ingredientes.find(i => i.nome === "Repolho").origem, "adicional");
    } finally { globalThis.fetch = originalFetch; }
});

test("detecta excesso de bases hidratáveis sem depender do nome do alimento", () => {
    for (const [name, qty, unit] of [["Espaguete", 400, "g"], ["Arroz", 1, "kg"], ["Lentilha", 400, "g"], ["Cuscuz", 1200, "g"], ["Quinoa", 400, "g"]]) {
        const result = assessRecipeProportions(recipe("principal", [item(name, qty, unit, "base_hidratavel", "seco")]));
        assert.ok(result.errors.length, name);
    }
    assert.ok(assessRecipeProportions(recipe("principal", [item("Base A", 200, "g", "base_hidratavel", "seco"), item("Base B", 200, "g", "base_hidratavel", "seco")])).errors.length);
});

test("detecta excesso agregado de ingredientes e distingue pratos e estados", () => {
    assert.ok(assessRecipeProportions(recipe("principal", [item("Carne", 900), item("Batata", 700)])).errors.length);
    assert.ok(assessRecipeProportions(recipe("bebida", [item("Líquido", 3, "L")])).errors.length);
    assert.ok(assessRecipeProportions(recipe("acompanhamento", [item("Legumes", 1100)])).errors.length);
    const cases = [
        recipe("principal", [item("Arroz", 160, "g", "base_hidratavel", "seco"), item("Frango", 250)]),
        recipe("principal", [item("Espaguete cozido", 400, "g", "base_hidratavel", "cozido")]),
        recipe("sopa", [item("Caldo", 1.2, "L"), item("Legumes", 250)]),
        recipe("sobremesa", [item("Farinha", 160), item("Chocolate", 80)]),
        recipe("panificacao", [item("Farinha", 220), item("Água", 140, "ml")]),
        recipe("principal", [item("Massa", 160), item("Água", 5, "L", "outro", "pronto", "processo")]),
    ];
    for (const candidate of cases) assert.deepEqual(assessRecipeProportions(candidate).errors, []);
});

test("avisos não modificam medidas e o escalonamento permanece determinístico", () => {
    const base = recipe("principal", [item("Base", 260, "g", "base_hidratavel", "seco")]);
    const assessed = assessRecipeProportions(base);
    assert.equal(assessed.errors.length, 0);
    assert.ok(assessed.warnings.length);
    for (const servings of [1, 2, 5, 10, 50]) {
        assert.equal(Number(scaleRecipe(base, servings, []).ingredientes[0].quantidade), 130 * servings);
    }
});

test("proporção dominada por complementos é aviso, não bloqueio", () => {
    const base = recipe("principal", [item("Proteína", 100, "g", "principal"), item("Molho", 400, "g", "complemento")]);
    const result = assessRecipeProportions(base);
    assert.equal(result.errors.length, 0);
    assert.ok(result.warnings.some(note => /equilíbrio do prato/.test(note)));
});

test("655 g de ingredientes estruturais por pessoa é rejeitado em qualquer tipo de prato", () => {
    for (const type of ["principal", "acompanhamento", "entrada", "sobremesa", "sopa", "bebida", "panificacao", "outro"]) {
        const base = recipe(type, [item("Carne", 610), item("Vegetais", 700)]);
        const result = assessRecipeProportions(base);
        assert.ok(result.errors.some(note => /655 g por pessoa/.test(note)), type);
    }
});

test("a rota rejeita menos de três etapas e aceita a revisão completa", async () => {
    const originalFetch = globalThis.fetch;
    globalThis.fetch = async url => Response.json(String(url).includes("rpc") ? {code:"ok"} : {id:"user-1", email:"test@example.com"});
    let calls = 0;
    const base = recipe("principal", [item("Carne", 250), item("Vegetais", 300)]);
    const env = {
        SUPABASE_URL: "https://example.supabase.co", SUPABASE_PUBLISHABLE_KEY: "public-key", SUPABASE_SERVICE_ROLE_KEY: "test",
        RECIPE_RATE_LIMITER: { limit: async () => ({ success: true }) },
        AI: { run: async () => {
            calls++;
            const candidate = structuredClone(base);
            candidate.preparo = ["Cozinhe {{1}} até o ponto seguro.", "Cozinhe {{2}}."];
            if (calls === 2) candidate.preparo.push("Sirva os ingredientes juntos.");
            return { response: candidate };
        } },
    };
    try {
        const response = await worker.fetch(new Request("https://chefim.test/recipes/adapt", {
            method: "POST", headers: { Authorization: "Bearer valid-token", "Idempotency-Key": crypto.randomUUID(), "Content-Type": "application/json" },
            body: JSON.stringify({ modo: "direta", produtos: [{ nome: "Carne" }, { nome: "Vegetais" }], porcoes: 2 }),
        }), env);
        assert.equal(response.status, 200);
        assert.equal(calls, 2);
        const body = await response.json();
        assert.equal(body.receita.preparo.length, 3);
    } finally { globalThis.fetch = originalFetch; }
});

test("prompt usa XML e Markdown e mantém referência e estoque separados", () => {
    const prompt = buildRecipePrompt(true, 2);
    assert.match(prompt, /<dados>/);
    assert.match(prompt, /<proporcoes>\s*##/);
    assert.match(prompt, /medidas_originais/);
    assert.match(prompt, /quantidade_informada/);
    assert.match(prompt, /no mínimo 3 etapas/);
    assert.match(prompt, /Nunca ultrapasse 600 g de massa estrutural por pessoa/);
    assert.match(prompt, /\| principal \| 1200 \| 1800 \| 320 \|/);
    assert.match(prompt, /<completude_culinaria>/);
    assert.match(prompt, /não uma restrição de ingredientes/);
    assert.match(prompt, /origem "adicional"/);
    assert.match(prompt, /gordura de cocção, sal, pimenta, aromáticos/);
    assert.match(prompt, /finalize a montagem/);
    assert.match(prompt, /não invente adicionais apenas para preencher a lista/i);
});

test("rota ajusta a fórmula sem repetir a chamada, preserva estoque e referência", async () => {
    const originalFetch = globalThis.fetch;
    globalThis.fetch = async url => Response.json(String(url).includes("rpc") ? {code:"ok"} : {id:"user-1", email:"test@example.com"});
    const calls = [];
    const reference = { nome: "Rice", ingredientes: ["Rice"], medidas_originais: [{ nome: "Rice", medida: "2 cups" }], rendimento_original: null, preparo: ["Boil rice."] };
    const env = {
        SUPABASE_URL: "https://example.supabase.co", SUPABASE_PUBLISHABLE_KEY: "public-key", SUPABASE_SERVICE_ROLE_KEY: "test",
        RECIPE_RATE_LIMITER: { limit: async () => ({ success: true }) },
        AI: { run: async (_model, request) => {
            calls.push(JSON.parse(request.messages[1].content));
            const base = recipe("principal", [item("Arroz", 1000, "g", "base_hidratavel", "seco")]);
            return { response: base };
        } },
    };
    try {
        const response = await worker.fetch(new Request("https://chefim.test/recipes/adapt", {
            method: "POST", headers: { Authorization: "Bearer valid-token", "Idempotency-Key": crypto.randomUUID(), "Content-Type": "application/json" },
            body: JSON.stringify({ modo: "referencia", produtos: [{ nome: "Arroz", quantidade: 100, unidade: "g", quantidade_informada: true }], porcoes: 2, referencia: reference, proximidade: { confianca: 0.9, metodo: "cozimento em água", ingredientes_cobertos: ["Arroz"] } }),
        }), env);
        assert.equal(response.status, 200);
        assert.equal(calls.length, 1);
        assert.equal(calls[0].produtos[0].quantidade, undefined);
        assert.equal(calls[0].estoque[0].quantidade, 100);
        assert.deepEqual(calls[0].referencia.medidas_originais, reference.medidas_originais);
        const body = await response.json();
        assert.equal(body.receita.ingredientes[0].quantidade, "240");
        assert.equal(body.receita_base.ingredientes[0].quantidade, "240");
        assert.match(body.receita.observacoes.join(" "), /140 g além do estoque informado/);
        assert.match(body.receita.observacoes.join(" "), /ajustadas proporcionalmente/);
    } finally { globalThis.fetch = originalFetch; }
});

test("recalcula 791 g por pessoa para 450 g preservando as proporções completas", () => {
    const original = recipe("principal", [item("Carne", 900), item("Vegetais", 682), item("Óleo para untar", 5, "ml", "outro", "pronto", "processo"), item("Sal", "a gosto", "", "tempero", "pronto", "ajuste")]);
    original.preparo = ["Cozinhe {{1}}.", "Prepare {{2}}.", "Sirva."];
    original.ingredientes[2].por_leva = true;
    assert.equal(assessRecipeProportions(original).totals.mass / 2, 791);
    const result = fitRecipeProportions(original);
    assert.equal(result.assessment.errors.length, 0);
    assert.ok(Math.abs(result.assessment.totals.mass / 2 - 450) < 0.2);
    const amounts = result.recipe.ingredientes.map(entry => Number(entry.quantidade.replace(",", ".")));
    assert.ok(Math.abs(amounts[0] / amounts[1] - 900 / 682) < 0.001);
    assert.equal(result.recipe.ingredientes[2].quantidade, "5");
    assert.equal(result.recipe.ingredientes[3].quantidade, "a gosto");
    assert.equal(original.ingredientes[0].quantidade, "900");
    assert.equal(fitRecipeProportions(result.recipe).factor, 1);
});

test("mantém fórmula já coerente e corrige simultaneamente massa e volume", () => {
    const valid = recipe("principal", [item("Arroz", 160, "g", "base_hidratavel", "seco"), item("Carne", 250)]);
    assert.equal(fitRecipeProportions(valid).recipe, valid);
    const oversized = recipe("principal", [item("Carne", 1600), item("Molho", 3, "L")]);
    const adjusted = fitRecipeProportions(oversized);
    assert.equal(adjusted.assessment.errors.length, 0);
    assert.ok(adjusted.assessment.totals.mass <= 1200);
    assert.ok(adjusted.assessment.totals.volume <= 1800);
});

test("redimensionamento grava medidas culinárias arredondadas na receita-base", () => {
    const base = recipe("principal", [item("Carne", 1252), item("Alho", 10)]);
    const adjusted = fitRecipeProportions(base);
    assert.equal(adjusted.recipe.ingredientes[1].quantidade, "7");
    assert.equal(adjusted.assessment.errors.length, 0);
});
