import test from "node:test";
import assert from "node:assert/strict";

import { scaleRecipe } from "../src/recipe_scaling.js";
import { roundCulinaryQuantity, formatCulinaryQuantity } from "../src/recipe_quantities.js";

function ingredient(recipe, name) {
    return recipe.ingredientes.find(item => item.nome === name);
}

test("recalcula calorias a partir da receita-base e aceita receitas antigas", () => {
    const base = spaghettiBase();
    assert.equal(scaleRecipe(base, 5, []).calorias_totais_estimadas, undefined);
    base.calorias_totais_estimadas = 900;
    const scaled = scaleRecipe(base, 5, []);
    assert.equal(scaled.calorias_totais_estimadas, 2250);
    assert.equal(scaled.calorias_por_porcao, 450);
});

function spaghettiBase() {
    return {
        nome: "Espaguete ao Molho de Frango",
        porcoes: 2,
        porcoes_por_leva: 4,
        ingredientes: [
            {
                nome: "Macarrão Espaguete",
                quantidade: "120",
                unidade: "g",
                origem: "selecionado",
                funcao: "estrutural",
            },
            {
                nome: "Molho de Tomate",
                quantidade: "210",
                unidade: "g",
                origem: "selecionado",
                funcao: "estrutural",
            },
            {
                nome: "Peito de Frango",
                quantidade: "500",
                unidade: "g",
                origem: "selecionado",
                funcao: "estrutural",
            },
            // Compatibilidade: uma base antiga podia classificar estes itens
            // como processo sem repetição, embora façam parte do sabor-base.
            {
                nome: "Azeite de Oliva",
                quantidade: "2",
                unidade: "colher de sopa",
                origem: "adicional",
                funcao: "processo",
                por_leva: false,
            },
            {
                nome: "Alho",
                quantidade: "2",
                unidade: "dentes",
                origem: "adicional",
                funcao: "processo",
                por_leva: false,
            },
            {
                nome: "Cebola",
                quantidade: "1",
                unidade: "unidade",
                origem: "adicional",
                funcao: "processo",
                por_leva: false,
            },
            {
                nome: "Sal",
                quantidade: "a gosto",
                unidade: "",
                origem: "adicional",
                funcao: "ajuste",
            },
            {
                nome: "Pimenta-do-reino",
                quantidade: "a gosto",
                unidade: "",
                origem: "adicional",
                funcao: "ajuste",
            },
            {
                nome: "Folha de Louro",
                quantidade: "1",
                unidade: "unidade",
                origem: "adicional",
                funcao: "processo",
                por_leva: false,
            },
        ],
        preparo: [
            "Em uma panela média, aqueça {{4}} de azeite. Refogue {{5}} picado e {{6}} cortada em cubos.",
            "Adicione {{3}}, tempere e cozinhe até dourar.",
            "Despeje {{2}} de molho de tomate sobre o frango, acrescente {{9}} e cozinhe por 15 minutos.",
            "Cozinhe {{1}} em água suficiente por 8 a 10 minutos e escorra.",
            "Misture o espaguete ao molho e sirva.",
        ],
        observacoes: [],
    };
}

test("escala a base de sabor e aplica os ingredientes por leva", () => {
    const recipe = scaleRecipe(spaghettiBase(), 50, [
        {
            nome: "Macarrão Espaguete",
            quantidade: 1200,
            unidade: "g",
        },
        {
            nome: "Molho de Tomate",
            quantidade: 420,
            unidade: "g",
        },
        {
            nome: "Peito de Frango",
            quantidade: 12500,
            unidade: "g",
        },
    ]);

    assert.deepEqual(ingredient(recipe, "Azeite de Oliva"), {
        nome: "Azeite de Oliva",
        origem: "adicional",
        quantidade: "50",
        unidade: "colheres de sopa",
    });
    assert.equal(ingredient(recipe, "Alho").quantidade, "50");
    assert.equal(ingredient(recipe, "Cebola").quantidade, "25");
    assert.deepEqual(ingredient(recipe, "Folha de Louro"), {
        nome: "Folha de Louro",
        origem: "adicional",
        quantidade: "25",
        unidade: "folhas",
    });
    assert.equal(ingredient(recipe, "Sal").quantidade, "a gosto");

    assert.match(recipe.preparo[0], /13 levas: 12 levas de 4 porções e 1 leva final de 2 porções/);
    assert.match(recipe.preparo[0], /não use de uma só vez os totais/);
    assert.ok(recipe.preparo.slice(1).every(step => step.startsWith("Para cada leva,")));

    const sauceStep = recipe.preparo.find(step => step.includes("Molho de Tomate"));
    assert.match(sauceStep, /420 g de Molho de Tomate/);
    assert.match(sauceStep, /210 g de Molho de Tomate na última leva/);
    assert.doesNotMatch(sauceStep, /5250 g/);

    const preparation = recipe.preparo.join(" ");
    assert.doesNotMatch(preparation, /Azeite de Oliva de azeite/i);
    assert.doesNotMatch(preparation, /Molho de Tomate de molho de tomate/i);
    assert.match(recipe.observacoes.at(-1), /os totais da lista não devem ser despejados de uma só vez/);
});

test("mantém item técnico por leva sem transformá-lo em proporção por pessoa", () => {
    const base = spaghettiBase();
    base.ingredientes[3] = {
        nome: "Óleo para untar",
        quantidade: "1",
        unidade: "colher de chá",
        origem: "adicional",
        funcao: "processo",
        por_leva: true,
    };
    base.preparo[0] = "Unte o utensílio com {{4}}.";

    const recipe = scaleRecipe(base, 5, []);
    assert.deepEqual(ingredient(recipe, "Óleo para untar"), {
        nome: "Óleo para untar",
        origem: "adicional",
        quantidade: "2",
        unidade: "colheres de chá",
    });
    assert.match(recipe.preparo[1], /1 colher de chá de Óleo para untar por leva/);
});

test("arredonda 7,132 g de alho na lista e no preparo e soma as doses das levas", () => {
    const base = spaghettiBase();
    base.ingredientes[4].quantidade = "7,132";
    base.ingredientes[4].unidade = "g";
    const two = scaleRecipe(base, 2, []);
    assert.equal(ingredient(two, "Alho").quantidade, "7");
    assert.match(two.preparo.join(" "), /7 g de Alho/);
    assert.doesNotMatch(two.preparo.join(" "), /7,132/);
    const five = scaleRecipe(base, 5, []);
    assert.equal(ingredient(five, "Alho").quantidade, "18");
    assert.match(five.preparo.join(" "), /14 g de Alho/);
    assert.match(five.preparo.join(" "), /4 g de Alho na última leva/);
});

test("preserva pequenas quantidades e frações culinárias", () => {
    assert.equal(roundCulinaryQuantity(0.25, "g"), 0.25);
    assert.equal(roundCulinaryQuantity(0.007132, "kg"), 0.007);
    assert.equal(roundCulinaryQuantity(20.42, "ml"), 20);
    assert.equal(formatCulinaryQuantity(roundCulinaryQuantity(1.29, "xícara"), "xícara"), "1 1/4");
    assert.equal(formatCulinaryQuantity(roundCulinaryQuantity(1 / 3, "colher de chá"), "colher de chá"), "1/3");
});

test("remove repetição de a gosto causada pelo texto junto ao marcador", () => {
    const base = spaghettiBase();
    base.preparo[1] = "Adicione {{3}} e tempere com {{7}} a gosto e {{8}} a gosto a gosto.";
    for (const servings of [2, 5]) {
        const text = scaleRecipe(base, servings, []).preparo.join(" ");
        assert.doesNotMatch(text, /a gosto a gosto|em cada leva a gosto/);
        assert.match(text, /Sal a gosto/);
        assert.match(text, /Pimenta-do-reino a gosto/i);
    }
});

test("normaliza flags redundantes e valores booleanos em texto sem mudar escalonamento", () => {
    const base = spaghettiBase();
    base.ingredientes[0].por_leva = true;
    base.ingredientes[6].por_leva = "true";
    base.ingredientes[3] = { nome: "Óleo para untar", quantidade: "1", unidade: "colher de chá", origem: "adicional", funcao: "processo", por_leva: "true" };
    base.preparo[0] = "Unte o utensílio com {{4}}.";
    const recipe = scaleRecipe(base, 5, []);
    assert.equal(ingredient(recipe, "Macarrão Espaguete").quantidade, "300");
    assert.equal(ingredient(recipe, "Sal").quantidade, "a gosto");
    assert.equal(ingredient(recipe, "Óleo para untar").quantidade, "2");
    base.ingredientes[3].por_leva = "false";
    assert.equal(ingredient(scaleRecipe(base, 5, []), "Óleo para untar").quantidade, "1");
    base.ingredientes[3].por_leva = "talvez";
    assert.throws(() => scaleRecipe(base, 5, []), /por_leva inválido para processo/);
    base.ingredientes[0].funcao = "principal";
    assert.throws(() => scaleRecipe(base, 5, []), /função inválida/);
});

test("não calcula falta a partir da quantidade padrão não informada", () => {
    const base = {
        nome: "Omelete simples",
        porcoes: 2,
        porcoes_por_leva: 4,
        ingredientes: [
            {
                nome: "Ovos",
                quantidade: "2",
                unidade: "unidade",
                origem: "selecionado",
                funcao: "estrutural",
            },
        ],
        preparo: [
            "Bata {{1}}.",
            "Aqueça uma frigideira antiaderente.",
            "Cozinhe a mistura até os ovos ficarem firmes.",
        ],
        observacoes: [],
    };

    const recipe = scaleRecipe(base, 2, [
        {
            nome: "Ovos",
            quantidade_informada: false,
            quantidade: 1,
            unidade: "unidade",
        },
    ]);

    assert.equal(ingredient(recipe, "Ovos").quantidade, "2");
    assert.doesNotMatch(
        recipe.observacoes.join(" "),
        /além do estoque informado/,
    );
});

test("preserva a fórmula validada e calcula falta convertendo kg em g", () => {
    const base = spaghettiBase();
    const result = scaleRecipe(base, 5, [{ nome: "Macarrão Espaguete", quantidade: 0.2, unidade: "kg", quantidade_informada: true }]);
    assert.equal(ingredient(result, "Macarrão Espaguete").quantidade, "300");
    assert.match(result.observacoes.join(" "), /100 g além do estoque informado/);
});

test("compara litros e ml sem inventar equivalência de volume com massa", () => {
    const base = spaghettiBase();
    base.ingredientes[1].unidade = "ml";
    const result = scaleRecipe(base, 2, [{ nome: "Molho de Tomate", quantidade: 0.1, unidade: "L" }]);
    assert.match(result.observacoes.join(" "), /110 ml além do estoque informado/);
    const incompatible = scaleRecipe(base, 2, [{ nome: "Molho de Tomate", quantidade: 0.1, unidade: "kg" }]);
    assert.doesNotMatch(incompatible.observacoes.join(" "), /além do estoque informado/);
});

