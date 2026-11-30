import test from "node:test";
import assert from "node:assert/strict";
import { normalizePreparationStep } from "../src/recipe_references.js";
import { scaleRecipe } from "../src/recipe_scaling.js";
import { buildRecipePrompt } from "../src/recipe_prompt.js";
import { parseRecipe } from "../src/index.js";

const item = (nome, quantidade, unidade = "g") => ({ nome, quantidade: String(quantidade), unidade, origem: "adicional", funcao: "estrutural" });
const ingredients = [item("Peito de Frango", 200), item("Molho de Tomate", 200), item("Macarrão Espaguete", 200), item("Cebola", 100), item("Azeite de Oliva", 30, "ml"), item("Alho", 10), item("Cogumelos", 50), item("Orégano Seco", 2), item("Tomate", 200), item("Caldo de Carne", 200, "ml"), item("Purê de Tomate", 100), item("Molho Worcestershire", 15, "ml"), item("Parmesão", 30)];
const reference = (name) => `{{ingrediente:${name}}}`;
const base = (preparo, list = ingredients) => ({ nome: "Espaguete ao molho", porcoes: 2, porcoes_por_leva: 4, ingredientes: list, preparo, observacoes: [] });

test("distingue indicação de corte sliced de uma medida em slices", () => {
    const list = [item("Cebola", 1, "sliced"), item("Queijo", 2, "slices")];
    list[0].origem = "selecionado";
    const parsed = parseRecipe({ response: base(
        ["Refogue {{ingrediente:Cebola}}.", "Junte {{ingrediente:Queijo}}.", "Sirva."],
        list,
    ) }, 2, [{ nome: "Cebola" }]);
    const scaled = scaleRecipe(parsed, 4, []);
    assert.equal(scaled.ingredientes[0].unidade, "unidades");
    assert.equal(scaled.ingredientes[0].quantidade, "2");
    assert.equal(scaled.ingredientes[1].unidade, "fatias");
    assert.equal(scaled.ingredientes[1].quantidade, "4");
    assert.match(scaled.observacoes.join(" "), /Cebola em fatias/);
    assert.doesNotMatch(JSON.stringify(scaled), /\bsliced?\b/i);
});

test("repara marcadores antigos deslocados explicitamente segundo os nomes do exemplo", () => {
    const steps = ["Aqueça {{4}} de azeite de oliva e refogue a {{2}} de cebola picada. Adicione o {{3}} de alho picado.", "Cozinhe o {{11}} de macarrão em água.", "Polvilhe com {{12}} de parmesão."];
    const result = scaleRecipe(base(steps), 2, []);
    assert.equal(result.preparo[0], "Aqueça 30 ml de Azeite de Oliva e refogue 100 g de Cebola picada. Adicione 10 g de Alho picado.");
    assert.match(result.preparo[1], /200 g de Macarrão Espaguete/);
    assert.match(result.preparo[2], /30 g de Parmesão/);
    const scaled = scaleRecipe(base(steps), 5, []);
    assert.match(scaled.preparo.join(" "), /60 ml de Azeite de Oliva/);
    assert.doesNotMatch(scaled.preparo.join(" "), /Cebola de azeite|Macarrão Espaguete de alho/);
});

test("corrige nomes antes do marcador e preserva a indicação de corte", () => {
    const step = "Junte os cogumelos {{8}}, o tomate picado {{10}} e o molho Worcestershire {{13}}.";
    assert.equal(normalizePreparationStep(step, ingredients), `Junte ${reference("Cogumelos")}, ${reference("Tomate")} picado e ${reference("Molho Worcestershire")}.`);
});

test("referências por nome não mudam com a ordenação da lista nem com a porção", () => {
    const steps = [`Aqueça ${reference("Azeite de Oliva")}.`, `Refogue ${reference("Cebola")} e ${reference("Alho")}.`, `Junte ${reference("Peito de Frango")}.`];
    const forward = scaleRecipe(base(steps), 2, []);
    const reversed = scaleRecipe(base(steps, [...ingredients].reverse()), 2, []);
    assert.deepEqual(forward.preparo, reversed.preparo);
    assert.match(forward.preparo[0], /30 ml de Azeite de Oliva/);
    assert.match(scaleRecipe(base(steps), 4, []).preparo[1], /200 g de Cebola e 20 g de Alho/);
});

test("a receita-base validada guarda os nomes, sem depender dos índices originais", () => {
    const list = [item("Cebola", 30), item("Azeite", 15, "ml")];
    list[0].origem = "selecionado";
    const parsed = parseRecipe({ response: base(["Aqueça {{1}} de azeite.", "Refogue {{2}} de cebola.", "Sirva."], list) }, 2, [{ nome: "Cebola" }]);
    assert.equal(parsed.preparo[0], `Aqueça ${reference("Azeite")}.`);
    assert.equal(parsed.preparo[1], `Refogue ${reference("Cebola")}.`);
    assert.deepEqual(scaleRecipe(parsed, 2, []).preparo, ["Aqueça 15 ml de Azeite.", "Refogue 30 g de Cebola.", "Sirva."]);
});

test("preserva texto em conflito nominal e não adivinha entre usos diferentes", () => {
    assert.equal(normalizePreparationStep(`Aqueça ${reference("Cebola")} de azeite de oliva.`, ingredients), "Aqueça azeite de oliva.");
    assert.throws(() => normalizePreparationStep(`Aqueça ${reference("Não listado")}.`, ingredients), /inexistente ou ambíguo/);
    const list = [...ingredients, item("Óleo para untar a panela", 5)];
    assert.throws(() => normalizePreparationStep("Aqueça o óleo {{7}}.", list), /incompatível/);
    const duplicate = [...ingredients, item("Cebola", 5)];
    assert.throws(() => normalizePreparationStep(`Refogue ${reference("Cebola")}.`, duplicate), /ambíguo/);
});

test("bolonhesa: picada qualifica a cebola sem puxar o marcador para carne picada", () => {
    const list = [item("Cebola", 80), item("Carne picada", 200)];
    list[0].origem = "selecionado";
    const parsed = parseRecipe({ response: base(["Refogue {{ingrediente:cebola}} picada.",
        "Adicione {{ingrediente:Carne picada}}.", "Cozinhe e sirva."], list) }, 2, [{ nome: "Cebola" }]);
    assert.equal(scaleRecipe(parsed, 2, []).preparo[0], "Refogue 80 g de Cebola picada.");
    assert.equal(scaleRecipe(parsed, 4, []).preparo[0], "Refogue 160 g de Cebola picada.");
});

test("prompt conserva alterações do usuário e exige referência nominal", () => {
    const prompt = buildRecipePrompt(true, 2);
    assert.match(prompt, /perdem cerca de 25%/);
    assert.match(prompt, /rendimento pós-cozimento/);
    assert.match(prompt, /preferencialmente 6 etapas/);
    assert.match(prompt, /todos os ingredientes do preparo estão na lista/);
    assert.match(prompt, /\{\{ingrediente:Nome exato\}\}/);
});

test("recupera medidas literais e usa os valores da lista ao redimensionar", () => {
    const list = [item("Cenoura", 2, "unidade"), item("Caldo de legumes", 8, "xícara"), item("Azeite de oliva", 2, "colher de sopa"), item("Folha de Louro", 1, "folha")];
    list[0].origem = "selecionado";
    const parsed = parseRecipe({ response: base(["Corte 2 cenouras em cubos.", "Aqueça 2 colheres de sopa de azeite de oliva e adicione 4 cups de caldo de legumes.", "Junte 1 folha de louro e cozinhe por 20 minutos a 180 °C."], list) }, 2, [{ nome: "Cenoura" }]);
    assert.match(parsed.preparo[0], /\{\{ingrediente:Cenoura\}\} em cubos/);
    assert.match(parsed.preparo[1], /\{\{ingrediente:Caldo de legumes\}\}/);
    const scaled = scaleRecipe(parsed, 4, []);
    assert.match(scaled.preparo[0], /4 unidades de Cenoura/);
    assert.match(scaled.preparo[1], /16 xícaras de Caldo de legumes/);
    assert.match(scaled.preparo[2], /2 folhas de Louro/);
    assert.match(scaled.preparo[2], /20 minutos a 180 °C/);
});

test("medidas sem correspondência inequívoca não impedem a entrega e geram diagnóstico", () => {
    const list = [item("Cenoura", 2, "unidade"), item("Azeite", 10, "ml")];
    const recipe = base(["Corte 2 cenouras em 3 fatias.", "Aqueça 10 ml de azeite e 500 ml de água.", "Cozinhe por 15 minutos."], list);
    const scaled = scaleRecipe(recipe, 4, []);
    assert.match(scaled.preparo[0], /4 unidades de Cenoura em 3 fatias/);
    assert.match(scaled.preparo[1], /20 ml de Azeite e 500 ml de água/);
    assert.match(scaled.observacoes.join(" "), /etapas 2.*não foram redimensionadas/);
    assert.match(scaled.preparo[2], /15 minutos/);
});

test("não transforma duas doses parciais em duas doses totais", () => {
    const list = [item("Farinha de trigo", 200), item("Manteiga", 50)];
    const recipe = base(["Misture 100 g de farinha de trigo com 50 g de manteiga.", "Adicione 100 g de farinha de trigo aos poucos.", "Asse por 30 minutos."], list);
    const scaled = scaleRecipe(recipe, 4, []);
    assert.match(scaled.preparo[0], /100 g de farinha de trigo com 100 g de Manteiga/);
    assert.match(scaled.preparo[1], /100 g de farinha de trigo/);
    assert.match(scaled.observacoes.join(" "), /etapas 1, 2.*não foram redimensionadas/);
});
