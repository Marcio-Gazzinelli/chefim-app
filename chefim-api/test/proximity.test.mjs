import test from "node:test";
import assert from "node:assert/strict";

import worker, {
    chooseGenerationMode,
    parseRecipe,
    parseProximity,
    validateRecipeCoherence,
    incompleteSelectedComponents,
} from "../src/index.js";
import { sameIngredientIdentity } from "../src/recipe_identity.js";
import { scaleRecipe } from "../src/recipe_scaling.js";

const reference = {
    nome: "Chicken pasta in tomato sauce",
    ingredientes: ["Chicken", "Spaghetti", "Tomato sauce"],
    preparo: ["Cook the pasta.", "Brown the chicken.", "Add the sauce."],
};

test("arroz selecionado não cobre derivados de arroz", () => {
    for (const nome of ["Macarrão de arroz", "Vinagre de arroz", "Panqueca de arroz"]) {
        const recipe = { ingredientes: [{ nome, origem: "selecionado", funcao: "estrutural" }],
            preparo: [`Prepare ${nome}.`, "Misture.", "Sirva."], observacoes: [] };
        assert.throws(() => validateRecipeCoherence(recipe, [{ nome: "Arroz", categoria: "arroz" }]),
            /nenhum ingrediente selecionado/);
    }
});

const products = [
    { nome: "Frango", categoria: "frango" },
    { nome: "Macarrão", categoria: "macarrao" },
    { nome: "Molho de tomate", categoria: "molho_tomate" },
];

function goodRecipe() {
    return {
        nome: "Macarrão com frango ao molho de tomate",
        porcoes: 2,
        porcoes_por_leva: 4,
        ingredientes: [
            {
                nome: "Frango",
                quantidade: "300",
                unidade: "g",
                origem: "selecionado",
                funcao: "estrutural",
            },
            {
                nome: "Macarrão",
                quantidade: "200",
                unidade: "g",
                origem: "selecionado",
                funcao: "estrutural",
            },
            {
                nome: "Molho de tomate",
                quantidade: "250",
                unidade: "ml",
                origem: "selecionado",
                funcao: "estrutural",
            },
        ],
        preparo: [
            "Doure {{1}} em uma panela.",
            "Cozinhe {{2}} até ficar al dente.",
            "Junte {{3}} ao frango e misture com o macarrão.",
        ],
        observacoes: [],
    };
}

function carrotCake(withSauce) {
    const items = [
        ["Cenoura", "100", "g"], ["Fermento químico", "5", "g"], ["Chocolate em pó", "20", "g"],
    ].map(([nome, quantidade, unidade]) => ({ nome, quantidade, unidade, funcao: "estrutural", origem: "selecionado" }));
    if (withSauce) items.push({ nome: "Leite", quantidade: "50", unidade: "ml", funcao: "estrutural", origem: "adicional" });
    return {
        nome: "Bolo de cenoura com calda de chocolate", tipo_prato: "sobremesa", porcoes: 2, porcoes_por_leva: 4,
        ingredientes: items,
        preparo: ["Bata {{ingrediente:Cenoura}}.", "Adicione {{ingrediente:Fermento químico}} e asse no forno.",
            ...(withSauce ? ["Misture {{ingrediente:Chocolate em pó}} com {{ingrediente:Leite}} em uma panela, aqueça e mexa até engrossar.", "Distribua a calda sobre o bolo e sirva."] : ["Sirva em fatias, acompanhado de uma calda de chocolate, se desejar."])],
        observacoes: [],
    };
}

test("identifica componente sugerido sem preparo, mas aceita calda preparada", () => {
    assert.deepEqual(incompleteSelectedComponents(carrotCake(false)), ["Chocolate em pó"]);
    assert.deepEqual(incompleteSelectedComponents(carrotCake(true)), []);
    const ready = carrotCake(false);
    ready.ingredientes[2].nome = "Calda de chocolate";
    ready.ingredientes[2].estado = "pronto";
    assert.deepEqual(incompleteSelectedComponents(ready), []);
});

test("adaptação corrige calda ausente da referência dentro das duas tentativas", async () => {
    const originalFetch = globalThis.fetch;
    globalThis.fetch = async url => Response.json(String(url).includes("rpc") ? {code:"ok"} : {id:"user-1", email:"test@example.com"});
    const calls = [];
    const selected = [{ nome: "Cenoura" }, { nome: "Fermento químico" }, { nome: "Chocolate em pó" }];
    const env = {
        SUPABASE_URL: "https://example.supabase.co", SUPABASE_PUBLISHABLE_KEY: "public-key", SUPABASE_SERVICE_ROLE_KEY: "test",
        RECIPE_RATE_LIMITER: { limit: async () => ({ success: true }) },
        AI: { run: async (_model, request) => { calls.push(JSON.parse(request.messages[1].content)); return { response: carrotCake(calls.length === 2) }; } },
    };
    try {
        const response = await worker.fetch(new Request("https://chefim.test/recipes/adapt", {
            method: "POST", headers: { Authorization: "Bearer valid-token", "Idempotency-Key": crypto.randomUUID(), "Content-Type": "application/json" },
            body: JSON.stringify({ modo: "referencia", produtos: selected, porcoes: 2,
                referencia: { nome: "Carrot cake", ingredientes: ["Carrot", "Baking powder", "Chocolate powder"], preparo: ["Bake the cake."] },
                proximidade: { confianca: 0.9, metodo: "massa/forno", ingredientes_cobertos: selected.map(p => p.nome) } }),
        }), env);
        assert.equal(response.status, 200);
        assert.equal(calls.length, 2);
        assert.match(calls[1].erro_validacao, /Componente não preparado.*Chocolate em pó/);
        const body = await response.json();
        assert.match(body.receita.preparo.join(" "), /20 g de Chocolate em pó.*50 ml de Leite/);
        assert.doesNotMatch(body.receita.observacoes.join(" "), /não teve preparo detalhado/);
    } finally { globalThis.fetch = originalFetch; }
});

test("componente ainda incompleto não bloqueia a receita inteira nem cria terceira tentativa", async () => {
    const originalFetch = globalThis.fetch;
    globalThis.fetch = async url => Response.json(String(url).includes("rpc") ? {code:"ok"} : {id:"user-1", email:"test@example.com"});
    let calls = 0;
    const selected = [{ nome: "Cenoura" }, { nome: "Fermento químico" }, { nome: "Chocolate em pó" }];
    const env = {
        SUPABASE_URL: "https://example.supabase.co", SUPABASE_PUBLISHABLE_KEY: "public-key", SUPABASE_SERVICE_ROLE_KEY: "test",
        RECIPE_RATE_LIMITER: { limit: async () => ({ success: true }) },
        AI: { run: async () => { calls++; return { response: carrotCake(false) }; } },
    };
    try {
        const response = await worker.fetch(new Request("https://chefim.test/recipes/adapt", {
            method: "POST", headers: { Authorization: "Bearer valid-token", "Idempotency-Key": crypto.randomUUID(), "Content-Type": "application/json" },
            body: JSON.stringify({ modo: "direta", produtos: selected, porcoes: 2 }),
        }), env);
        assert.equal(response.status, 200);
        assert.equal(calls, 2);
        const body = await response.json();
        assert.doesNotMatch(body.receita.observacoes.join(" "), /Chocolate em pó.*não teve preparo detalhado/);
    } finally { globalThis.fetch = originalFetch; }
});

test("rota normaliza a flag por_leva sem repetir a consulta ao modelo", async () => {
    const originalFetch = globalThis.fetch;
    globalThis.fetch = async url => Response.json(String(url).includes("rpc") ? {code:"ok"} : {id:"user-1", email:"test@example.com"});
    let calls = 0;
    const recipe = goodRecipe();
    recipe.ingredientes[0].por_leva = true;
    recipe.ingredientes.push({ nome: "Sal", quantidade: "a gosto", unidade: "", origem: "adicional", funcao: "ajuste", por_leva: "false" });
    const env = {
        SUPABASE_URL: "https://example.supabase.co", SUPABASE_PUBLISHABLE_KEY: "public-key", SUPABASE_SERVICE_ROLE_KEY: "test",
        RECIPE_RATE_LIMITER: { limit: async () => ({ success: true }) },
        AI: { run: async () => { calls++; return { response: recipe }; } },
    };
    try {
        const response = await worker.fetch(new Request("https://chefim.test/recipes/adapt", {
            method: "POST", headers: { Authorization: "Bearer valid-token", "Idempotency-Key": crypto.randomUUID(), "Content-Type": "application/json" },
            body: JSON.stringify({ modo: "direta", produtos: products, porcoes: 5 }),
        }), env);
        assert.equal(response.status, 200);
        assert.equal(calls, 1);
        const body = await response.json();
        assert.equal(body.receita.ingredientes[0].quantidade, "750");
        assert.equal(body.receita_base.ingredientes[0].por_leva, undefined);
        assert.equal(body.receita_base.ingredientes.at(-1).por_leva, undefined);
    } finally { globalThis.fetch = originalFetch; }
});

test("aceita referência acima do limite de confiança", () => {
    const proximity = parseProximity({
        confianca: 0.82,
        metodo: "molho/panela",
        ingredientes_cobertos: products.map(item => item.nome),
        ingredientes_essenciais_ausentes: [],
        conflito_tecnica: false,
    });

    assert.equal(
        chooseGenerationMode("referencia", reference, proximity),
        "referencia",
    );
});

test("troca para geração direta quando a confiança é baixa", () => {
    const proximity = parseProximity({
        confianca: 0.48,
        metodo: "forno",
        ingredientes_cobertos: ["Frango"],
        ingredientes_essenciais_ausentes: ["Queijo", "Ovo"],
        conflito_tecnica: true,
    });

    assert.equal(
        chooseGenerationMode("referencia", reference, proximity),
        "direta",
    );
});

test("aprova preparo simples de frango, macarrão e molho", () => {
    assert.doesNotThrow(() => {
        validateRecipeCoherence(goodRecipe(), products, { mode: "direta" });
    });
});

test("avisa sobre forno para a combinação simples sem bloquear", () => {
    const recipe = goodRecipe();
    recipe.preparo[2] =
        "Misture {{3}}, coloque em uma forma e leve ao forno por 60 minutos.";

    assert.doesNotThrow(
        () => validateRecipeCoherence(recipe, products, { mode: "direta" }),
    );
    assert.ok(recipe.observacoes.some(note => /utiliza forno/.test(note)));
});

test("avisa sobre ingrediente ausente da lista sem rejeitar receita", () => {
    const recipe = goodRecipe();
    recipe.preparo[2] =
        "Junte {{3}}, acrescente canela e misture com o macarrão.";

    const logs = [];
    const originalWarn = console.warn;
    try {
        console.warn = (...args) => logs.push(args.join(" "));
        assert.doesNotThrow(
            () => validateRecipeCoherence(recipe, products, { mode: "direta" }),
        );
    } finally {
        console.warn = originalWarn;
    }
    assert.match(logs.join(" "), /menciona canela/);
    assert.ok(!recipe.observacoes.some(note => /menciona canela/.test(note)));
    assert.equal(recipe.ingredientes.length, 3);
    validateRecipeCoherence(recipe, products, { mode: "direta" });
    assert.equal(recipe.observacoes.filter(note => /menciona canela/.test(note)).length, 0);
});

test("avisa sobre ingrediente estrutural que não aparece explicitamente no preparo", () => {
    const recipe = goodRecipe();
    recipe.ingredientes.push({
        nome: "Queijo",
        quantidade: "50",
        unidade: "g",
        origem: "adicional",
        funcao: "estrutural",
    });

    assert.doesNotThrow(
        () => validateRecipeCoherence(recipe, products, { mode: "direta" }),
    );
    assert.ok(!recipe.observacoes.some(note => /Confira como utilizar Queijo/.test(note)));
});

test("reconhece alho e cebola pelos marcadores nominais e remove observações obsoletas", () => {
    const recipe = goodRecipe();
    recipe.ingredientes.push(
        { nome: "Alho", quantidade: "10", unidade: "g", origem: "adicional", funcao: "estrutural" },
        { nome: "Cebola", quantidade: "50", unidade: "g", origem: "adicional", funcao: "estrutural" },
        { nome: "Queijo", quantidade: "20", unidade: "g", origem: "adicional", funcao: "estrutural" },
    );
    recipe.preparo[0] = "Refogue {{ingrediente:Alho}} e {{ingrediente:Cebola}}. Doure {{1}} em uma panela.";
    recipe.observacoes = ["Confira como utilizar Alho: a lista inclui esse ingrediente, mas seu uso não está explícito no preparo.", "Mantenha o molho quente."];
    const parsed = parseRecipe({ response: recipe }, 2, products, { mode: "direta" });
    assert.doesNotMatch(parsed.observacoes.join(" "), /Confira como utilizar (?:Alho|Cebola):/);
    assert.doesNotMatch(parsed.observacoes.join(" "), /Confira como utilizar Queijo:/);
    assert.ok(!parsed.ingredientes.some(item => item.nome === "Queijo"));
    assert.ok(parsed.observacoes.includes("Mantenha o molho quente."));
});

test("remove azeite adicional sem uso e conserva o ingrediente quando referenciado", () => {
    const recipe = goodRecipe();
    recipe.ingredientes.push({ nome: "Azeite de Oliva", quantidade: "15", unidade: "ml", origem: "adicional", funcao: "estrutural" });
    const warning = "Confira como utilizar Azeite de Oliva: a lista inclui esse ingrediente, mas seu uso não está explícito no preparo.";
    recipe.observacoes = [warning];
    const pruned = parseRecipe({ response: recipe }, 2, products, { mode: "direta" });
    assert.ok(!pruned.ingredientes.some(item => item.nome === "Azeite de Oliva"));
    assert.ok(!pruned.observacoes.includes(warning));
    recipe.preparo[0] = "Aqueça {{ingrediente:Azeite de Oliva}} e doure {{1}}.";
    const used = parseRecipe({ response: recipe }, 2, products, { mode: "direta" });
    assert.ok(used.ingredientes.some(item => item.nome === "Azeite de Oliva"));
    assert.ok(!used.observacoes.includes(warning));
});

test("preserva ingrediente selecionado ou potencialmente incluído em instrução coletiva", () => {
    const recipe = goodRecipe();
    recipe.ingredientes.push({ nome: "Azeite de Oliva", quantidade: "15", unidade: "ml", origem: "adicional", funcao: "estrutural" });
    recipe.preparo[0] = "Misture os demais ingredientes e doure {{1}}.";
    const parsed = parseRecipe({ response: recipe }, 2, products, { mode: "direta" });
    assert.ok(parsed.ingredientes.some(item => item.nome === "Azeite de Oliva"));
    recipe.preparo[0] = "Doure {{1}}.";
    recipe.ingredientes[3].origem = "selecionado";
    const selected = parseRecipe({ response: recipe }, 2, [...products, { nome: "Azeite de Oliva" }], { mode: "direta" });
    assert.ok(selected.ingredientes.some(item => item.nome === "Azeite de Oliva"));
});

test("rota entrega receita com os dois avisos sem realizar outra chamada à IA", async () => {
    const originalFetch = globalThis.fetch;
    globalThis.fetch = async url => Response.json(String(url).includes("rpc") ? {code:"ok"} : {id:"user-1", email:"test@example.com"});
    let aiCalls = 0;
    const recipe = {
        nome: "Chocolate quente", porcoes: 2, porcoes_por_leva: 4,
        ingredientes: [
            { nome: "Leite", quantidade: "400", unidade: "ml", origem: "selecionado", funcao: "estrutural" },
            { nome: "Chocolate em pó", quantidade: "30", unidade: "g", origem: "selecionado", funcao: "estrutural" },
        ],
        preparo: ["Aqueça {{1}} com manteiga.", "Misture os ingredientes secos.", "Mexa até dissolver e sirva."],
        observacoes: [],
    };
    const env = {
        SUPABASE_URL: "https://example.supabase.co",
        SUPABASE_PUBLISHABLE_KEY: "public-key", SUPABASE_SERVICE_ROLE_KEY: "test",
        RECIPE_RATE_LIMITER: { limit: async () => ({ success: true }) },
        AI: { run: async () => { aiCalls++; return { response: recipe }; } },
    };
    try {
        const response = await worker.fetch(new Request("https://chefim.test/recipes/adapt", {
            method: "POST", headers: { Authorization: "Bearer valid-token", "Idempotency-Key": crypto.randomUUID(), "Content-Type": "application/json" },
            body: JSON.stringify({ modo: "direta", porcoes: 2, produtos: [{ nome: "Leite" }, { nome: "Chocolate em pó" }] }),
        }), env);
        assert.equal(response.status, 200);
        assert.equal(aiCalls, 1);
        const body = await response.json();
        assert.equal(body.receita.ingredientes.length, 2);
        assert.ok(!body.receita.observacoes.some(note => /Confira como utilizar Chocolate em pó/.test(note)));
        assert.ok(!body.receita.observacoes.some(note => /menciona manteiga/.test(note)));
    } finally {
        globalThis.fetch = originalFetch;
    }
});

test("rejeita unidade como medida de ingrediente em pó", () => {
    const invalidRecipe = {
        nome: "Bolo de chocolate",
        porcoes: 2,
        porcoes_por_leva: 4,
        ingredientes: [
            {
                nome: "Chocolate em pó",
                quantidade: "1",
                unidade: "unidade",
                origem: "selecionado",
                funcao: "estrutural",
            },
        ],
        preparo: [
            "Misture {{1}}.",
            "Coloque a mistura em uma forma.",
            "Asse até ficar completamente cozido.",
        ],
        observacoes: [],
    };

    assert.throws(
        () => parseRecipe(
            {
                choices: [{
                    message: { content: JSON.stringify(invalidRecipe) },
                }],
            },
            2,
            [{
                nome: "Chocolate em pó",
                categoria: "chocolate",
                variedade: "em_po",
                quantidade_informada: false,
                quantidade: null,
                unidade: null,
            }],
            { mode: "direta" },
        ),
        /precisa de uma medida culinária; não use unidade/,
    );
});

test("avisa sobre mudança da técnica principal da referência", () => {
    const recipe = goodRecipe();
    recipe.preparo[2] =
        "Junte {{3}}, coloque em uma forma e asse por 20 minutos.";

    assert.doesNotThrow(
        () => validateRecipeCoherence(recipe, products, {
            mode: "referencia",
            proximity: {
                method: "molho/panela",
                covered: products.map(item => item.nome),
            },
        }),
    );
    assert.ok(!recipe.observacoes.some(note => /alterou a técnica principal/.test(note)));
});

test("massa/forno é uma técnica de forno compatível com o backend", () => {
    const recipe = {
        nome: "Bolo de chocolate", porcoes: 2, porcoes_por_leva: 4,
        ingredientes: [{ nome: "Chocolate em pó", quantidade: "30", unidade: "g", origem: "selecionado", funcao: "estrutural" }],
        preparo: ["Misture {{ 1 }}.", "Coloque em uma forma.", "Asse no forno por 20 minutos."],
        observacoes: [],
    };
    const parsed = parseRecipe({ response: recipe }, 2, [{ nome: "Chocolate em pó" }], {
        mode: "referencia", proximity: { method: "massa/forno", covered: ["Chocolate em pó"] },
    });
    assert.equal(parsed.preparo[0], "Misture {{ingrediente:Chocolate em pó}}.");
    const withoutExplicitUse = { ...parsed, observacoes: [], preparo: ["Misture a massa.", "Coloque na forma.", "Asse no forno."] };
    assert.doesNotThrow(() => validateRecipeCoherence(withoutExplicitUse, [{ nome: "Chocolate em pó" }], {
        mode: "referencia", proximity: { method: "massa/forno" },
    }));
    assert.ok(!withoutExplicitUse.observacoes.some(note => /Confira como utilizar Chocolate em pó/.test(note)));
});

test("aceita adaptação com técnica diferente sem nova chamada à IA", async () => {
    const originalFetch = globalThis.fetch;
    globalThis.fetch = async url => Response.json(String(url).includes("rpc") ? {code:"ok"} : {id:"user-1", email:"test@example.com"});
    const calls = [];
    const env = {
        SUPABASE_URL: "https://example.supabase.co",
        SUPABASE_PUBLISHABLE_KEY: "public-key", SUPABASE_SERVICE_ROLE_KEY: "test",
        RECIPE_RATE_LIMITER: { limit: async () => ({ success: true }) },
        AI: { run: async (_model, request) => {
            calls.push(JSON.parse(request.messages[1].content));
            const recipe = goodRecipe();
            if (calls.length === 1) recipe.preparo[2] = "Junte {{3}} e asse no forno.";
            return { response: recipe };
        } },
    };
    try {
        const response = await worker.fetch(new Request("https://chefim.test/recipes/adapt", {
            method: "POST", headers: { Authorization: "Bearer valid-token", "Idempotency-Key": crypto.randomUUID(), "Content-Type": "application/json" },
            body: JSON.stringify({ modo: "referencia", produtos: products, porcoes: 4, referencia: reference,
                proximidade: { confianca: 0.9, metodo: "molho/panela", ingredientes_cobertos: products.map(p => p.nome) } }),
        }), env);
        assert.equal(response.status, 200);
        assert.equal(calls.length, 1);
        assert.equal(calls[0].modo, "referencia");
        const parsed = await response.json();
        assert.equal(parsed.modo, "referencia");
        assert.ok(!parsed.receita.observacoes.some(note => /alterou a técnica principal/.test(note)));
    } finally {
        globalThis.fetch = originalFetch;
    }
});

test("entrega batata, tomate e cenoura mesmo com a nona etapa vazia e técnica diferente", async () => {
    const originalFetch = globalThis.fetch;
    globalThis.fetch = async url => Response.json(String(url).includes("rpc") ? {code:"ok"} : {id:"user-1", email:"test@example.com"});
    let calls = 0;
    const selected = ["Batata", "Tomate", "Cenoura"].map(nome => ({ nome }));
    const recipe = {
        nome: "Legumes na panela", tipo_prato: "principal", porcoes: 2, porcoes_por_leva: 4,
        ingredientes: selected.map(({ nome }) => ({ nome, quantidade: "150", unidade: "g", origem: "selecionado", funcao: "estrutural" })),
        preparo: ["Descasque {{ingrediente:Batata}}.", "Lave {{ingrediente:Cenoura}}.", "Pique {{ingrediente:Tomate}}.",
            "Corte os legumes em cubos.", "Aqueça uma panela.", "Junte os legumes.", "Cozinhe até ficarem macios.", "Sirva.", "   "],
        observacoes: [],
    };
    const env = {
        SUPABASE_URL: "https://example.supabase.co", SUPABASE_PUBLISHABLE_KEY: "public-key", SUPABASE_SERVICE_ROLE_KEY: "test",
        RECIPE_RATE_LIMITER: { limit: async () => ({ success: true }) },
        AI: { run: async () => { calls++; return { response: recipe }; } },
    };
    try {
        const response = await worker.fetch(new Request("https://chefim.test/recipes/adapt", {
            method: "POST", headers: { Authorization: "Bearer valid-token", "Idempotency-Key": crypto.randomUUID(), "Content-Type": "application/json" },
            body: JSON.stringify({ modo: "referencia", produtos: selected, porcoes: 2,
                referencia: { nome: "Roasted vegetables", ingredientes: ["Potato", "Tomato", "Carrot"], preparo: ["Roast in the oven."] },
                proximidade: { confianca: 0.9, metodo: "forno", ingredientes_cobertos: selected.map(p => p.nome) } }),
        }), env);
        assert.equal(response.status, 200);
        assert.equal(calls, 1);
        const body = await response.json();
        assert.equal(body.receita.preparo.length, 8);
        assert.doesNotMatch(body.receita.observacoes.join(" "), /removidas etapas vazias/);
        assert.doesNotMatch(body.receita.observacoes.join(" "), /forno → molho\/panela/);
    } finally { globalThis.fetch = originalFetch; }
});

test("mantém referência Shchi quando a IA marcou os legumes selecionados como adicionais", async () => {
    const originalFetch = globalThis.fetch;
    globalThis.fetch = async url => Response.json(String(url).includes("rpc") ? {code:"ok"} : {id:"user-1", email:"test@example.com"});
    let calls = 0;
    const selected = [{ nome: "Batata", categoria: "batata", quantidade: 100, unidade: "g" }, { nome: "Tomate", categoria: "tomate" }, { nome: "Cenoura", categoria: "cenoura" }];
    const recipe = {
        nome: "Sopa de legumes", tipo_prato: "sopa", porcoes: 2, porcoes_por_leva: 4,
        ingredientes: ["Batatas", "Tomate fresco", "Cenouras"].map(nome => ({ nome, quantidade: "150", unidade: "g", origem: "adicional", funcao: "estrutural", estado: "cru" })),
        preparo: ["Aqueça uma panela.", "Adicione {{ingrediente:Batatas}} em cubos, {{ingrediente:Tomate fresco}} e {{ingrediente:Cenouras}}.", "Cozinhe até ficarem macias e sirva."], observacoes: [],
    };
    const env = {
        SUPABASE_URL: "https://example.supabase.co", SUPABASE_PUBLISHABLE_KEY: "public-key", SUPABASE_SERVICE_ROLE_KEY: "test",
        RECIPE_RATE_LIMITER: { limit: async () => ({ success: true }) },
        AI: { run: async () => { calls++; return { response: recipe }; } },
    };
    try {
        const response = await worker.fetch(new Request("https://chefim.test/recipes/adapt", {
            method: "POST", headers: { Authorization: "Bearer valid-token", "Idempotency-Key": crypto.randomUUID(), "Content-Type": "application/json" },
            body: JSON.stringify({ modo: "referencia", produtos: selected, porcoes: 2,
                referencia: { id: "themealdb_53077", nome: "Cabbage Soup (Shchi)", ingredientes: ["Potatoes", "Tomatoes", "Carrots"], preparo: ["Cook in a pan."] },
                proximidade: { confianca: 0.9, metodo: "molho/panela", ingredientes_cobertos: selected.map(p => p.nome) } }),
        }), env);
        assert.equal(response.status, 200);
        assert.equal(calls, 1);
        const body = await response.json();
        assert.equal(body.modo, "referencia");
        assert.ok(body.receita.ingredientes.every(item => item.origem === "selecionado"));
        assert.match(body.receita.preparo[0], /Lave batatas, tomate fresco e cenouras.*corte/);
        assert.match(body.receita.observacoes.join(" "), /50 g além do estoque informado/);
        assert.doesNotMatch(body.receita.observacoes.join(" "), /ficou fora da receita/);
    } finally { globalThis.fetch = originalFetch; }
});

test("equivalências de identidade não confundem derivados ou variedades", () => {
    assert.equal(sameIngredientIdentity("Batata", "Potatoes"), true);
    assert.equal(sameIngredientIdentity("Cenoura", "Cenouras picadas"), true);
    assert.equal(sameIngredientIdentity("Tomate", "Tomates frescos"), true);
    assert.equal(sameIngredientIdentity("Batata", "Batata-doce"), false);
    assert.equal(sameIngredientIdentity("Tomate", "Molho de tomate"), false);
    assert.equal(sameIngredientIdentity("Chocolate", "Chocolate em pó"), false);
});

test("traduz ingredientes adicionais da referência inglesa e preserva seus marcadores", () => {
    const selected = ["Batata", "Tomate", "Cenoura"].map(nome => ({ nome }));
    const items = ["Potatoes", "Tomatoes", "Carrots", "Vegetable Stock", "Cabbage", "Bay Leaf", "Sour Cream", "Dill"];
    const recipe = {
        nome: "Sopa de legumes", tipo_prato: "sopa", porcoes: 2, porcoes_por_leva: 4,
        ingredientes: items.map((nome, index) => ({ nome, quantidade: index === 3 ? "300" : "20", unidade: index === 3 ? "ml" : "g", origem: index < 3 ? "selecionado" : "adicional", funcao: "estrutural" })),
        preparo: ["Corte {{ingrediente:Potatoes}}, {{ingrediente:Tomatoes}} e {{ingrediente:Carrots}}.",
            "Junte {{ingrediente:Vegetable Stock}}, {{ingrediente:Cabbage}} e {{ingrediente:Bay Leaf}} em uma panela.",
            "Cozinhe até amaciar e finalize com {{ingrediente:Sour Cream}} e dill."], observacoes: [],
    };
    const parsed = parseRecipe({ response: recipe }, 2, selected, { mode: "direta" });
    const scaled = scaleRecipe(parsed, 2, selected);
    assert.deepEqual(scaled.ingredientes.map(item => item.nome), ["Batatas", "Tomates", "Cenouras", "Caldo de legumes", "Repolho", "Folha de louro", "Creme azedo", "Endro"]);
    assert.match(scaled.preparo.join(" "), /300 ml de Caldo de legumes/);
    assert.match(scaled.preparo.join(" "), /20 g de Repolho/);
    assert.match(scaled.preparo.join(" "), /20 g de Creme azedo e endro/);
    assert.doesNotMatch(scaled.preparo.join(" "), /Vegetable Stock|Cabbage|Bay Leaf|Sour Cream|dill/i);
});

test("rota gera diretamente e escala a mesma receita-base", async () => {
    const originalFetch = globalThis.fetch;
    let requestSentToAi;
    globalThis.fetch = async url => Response.json(String(url).includes("rpc") ? {code:"ok"} : {id:"user-1", email:"test@example.com"});

    const env = {
        SUPABASE_URL: "https://example.supabase.co",
        SUPABASE_PUBLISHABLE_KEY: "public-key", SUPABASE_SERVICE_ROLE_KEY: "test",
        RECIPE_RATE_LIMITER: {
            limit: async () => ({ success: true }),
        },
        AI: {
            run: async (_model, request) => {
                requestSentToAi = JSON.parse(request.messages[1].content);
                return {
                    choices: [{
                        finish_reason: "stop",
                        message: {
                            content: JSON.stringify(goodRecipe()),
                        },
                    }],
                };
            },
        },
    };

    try {
        const response = await worker.fetch(
            new Request("https://chefim.test/recipes/adapt", {
                method: "POST",
                headers: {
                    Authorization: "Bearer valid-token", "Idempotency-Key": crypto.randomUUID(),
                    "Content-Type": "application/json",
                },
                body: JSON.stringify({
                    modo: "direta",
                    porcoes: 5,
                    produtos: [
                        { ...products[0], quantidade: 500, unidade: "g" },
                        { ...products[1], quantidade: 500, unidade: "g" },
                        { ...products[2], quantidade: 500, unidade: "ml" },
                    ],
                }),
            }),
            env,
        );
        const body = await response.json();

        assert.equal(response.status, 200);
        assert.equal(requestSentToAi.modo, "direta");
        assert.equal(requestSentToAi.referencia, null);
        assert.equal(body.receita.porcoes, 5);
        assert.equal(body.receita.ingredientes[0].quantidade, "750");
        assert.match(body.receita.preparo[0], /2 levas/);
        assert.match(body.receita.preparo[1], /600 g de Frango/);
        assert.match(body.receita.preparo[1], /150 g de Frango na última leva/);
        assert.doesNotMatch(body.receita.preparo[1], /750 g de Frango/);
    } finally {
        globalThis.fetch = originalFetch;
    }
});

test("separa o limite de geração do ajuste de porções e informa Retry-After", async () => {
    const originalFetch = globalThis.fetch;
    globalThis.fetch = async url => Response.json(String(url).includes("rpc") ? {code:"ok"} : {id:"user-1", email:"test@example.com"});
    let generationChecks = 0;
    let scalingChecks = 0;
    let aiCalls = 0;
    const env = {
        SUPABASE_URL: "https://example.supabase.co",
        SUPABASE_PUBLISHABLE_KEY: "public-key", SUPABASE_SERVICE_ROLE_KEY: "test",
        RECIPE_RATE_LIMITER: { limit: async () => {
            generationChecks++;
            return { success: false };
        } },
        SCALE_RATE_LIMITER: { limit: async () => {
            scalingChecks++;
            return { success: true };
        } },
        AI: { run: async () => { aiCalls++; throw new Error("IA inesperada"); } },
    };
    const request = (body) => new Request("https://chefim.test/recipes/adapt", {
        method: "POST",
        headers: { Authorization: "Bearer valid-token", "Idempotency-Key": crypto.randomUUID(), "Content-Type": "application/json" },
        body: JSON.stringify(body),
    });
    try {
        const limited = await worker.fetch(request({ modo: "direta", produtos: products, porcoes: 4 }), env);
        assert.equal(limited.status, 429);
        assert.equal(limited.headers.get("Retry-After"), "60");
        const scaled = await worker.fetch(request({ modo: "escala", produtos: products, porcoes: 4, receita_base: goodRecipe() }), env);
        assert.equal(scaled.status, 200);
        assert.equal((await scaled.json()).receita.porcoes, 4);
        assert.equal(generationChecks, 1);
        assert.equal(scalingChecks, 1);
        assert.equal(aiCalls, 0);
        env.RECIPE_RATE_LIMITER.limit = async () => ({ success: true });
        env.AI.run = async () => { aiCalls++; throw Object.assign(new Error("Too many requests"), { status: 429 }); };
        const upstream = await worker.fetch(request({ modo: "direta", produtos: products, porcoes: 4 }), env);
        assert.equal(upstream.status, 429);
        assert.equal((await upstream.json()).codigo, "ai_rate_limit");
        assert.equal(aiCalls, 1);
    } finally {
        globalThis.fetch = originalFetch;
    }
});

test("corrige receita com chocolate em pó sem transformar embalagens em gramas", async () => {
    const originalFetch = globalThis.fetch;
    globalThis.fetch = async url => Response.json(String(url).includes("rpc") ? {code:"ok"} : {id:"user-1", email:"test@example.com"});
    const calls = [];
    const chocolate = {
        nome: "Chocolate em pó", categoria: "chocolate", variedade: "em_po",
        quantidade_informada: true, quantidade: 2, unidade: "unidade",
    };
    const milk = { nome: "Leite", categoria: "leite", quantidade_informada: true, quantidade: 600, unidade: "ml" };
    const recipe = {
        nome: "Chocolate quente", porcoes: 2, porcoes_por_leva: 4,
        ingredientes: [
            { nome: "Leite", quantidade: "400", unidade: "ml", origem: "selecionado", funcao: "estrutural" },
            { nome: "Chocolate em pó", quantidade: "2", unidade: "unidade", origem: "selecionado", funcao: "estrutural" },
        ],
        preparo: ["Aqueça {{1}} em uma panela.", "Misture {{2}}.", "Mexa até dissolver e sirva."],
        observacoes: [],
    };
    const env = {
        SUPABASE_URL: "https://example.supabase.co",
        SUPABASE_PUBLISHABLE_KEY: "public-key", SUPABASE_SERVICE_ROLE_KEY: "test",
        RECIPE_RATE_LIMITER: { limit: async () => ({ success: true }) },
        AI: { run: async (_model, request) => {
            calls.push(JSON.parse(request.messages[1].content));
            const result = structuredClone(recipe);
            if (calls.length === 2) {
                result.ingredientes[1].quantidade = "30";
                result.ingredientes[1].unidade = "g";
            }
            return { choices: [{ finish_reason: "stop", message: { content: JSON.stringify(result) } }] };
        } },
    };
    try {
        const response = await worker.fetch(new Request("https://chefim.test/recipes/adapt", {
            method: "POST", headers: { Authorization: "Bearer valid-token", "Idempotency-Key": crypto.randomUUID(), "Content-Type": "application/json" },
            body: JSON.stringify({
                modo: "referencia", produtos: [chocolate, milk], porcoes: 4,
                referencia: { nome: "Hot chocolate", ingredientes: ["Cocoa powder", "Milk"], preparo: ["Heat milk", "Add cocoa", "Stir"] },
                proximidade: { confianca: 0.9, metodo: "molho/panela", ingredientes_cobertos: [chocolate.nome, milk.nome] },
            }),
        }), env);
        assert.equal(response.status, 200);
        assert.equal(calls.length, 2);
        assert.equal(calls[0].modo, "referencia");
        assert.equal(calls[0].produtos[0].quantidade, undefined);
        assert.equal(calls[0].estoque[0].quantidade, null);
        assert.equal(calls[0].estoque[0].unidade, null);
        assert.equal(calls[0].estoque[0].quantidade_informada, false);
        assert.ok(calls[0].produtos[0].unidades_culinarias_permitidas.includes("g"));
        assert.equal(calls[0].estoque[1].quantidade, 600);
        assert.match(calls[1].erro_validacao, /Chocolate em pó precisa de uma medida culinária/);
        assert.equal(JSON.parse(calls[1].resposta_anterior).ingredientes[1].unidade, "unidade");
        const body = await response.json();
        assert.equal(body.receita.ingredientes[1].quantidade, "60");
        assert.equal(body.receita.ingredientes[1].unidade, "g");
    } finally {
        globalThis.fetch = originalFetch;
    }
});
