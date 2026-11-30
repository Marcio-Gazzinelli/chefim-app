import test from "node:test";
import assert from "node:assert/strict";
import { brazilianMarketPlan, referenceIdentityPlan, missingCharacteristicIngredients } from "../src/recipe_reference_ratios.js";

const rolls = {
    nome: "Vietnamese veg parcels",
    ingredientes: ["Rice Flour Pancakes", "Rice Noodles", "Chicken Breast", "Carrots", "Fish Sauce", "Rice Vinegar", "Mint"],
    preparo: ["Arrange chicken and vegetables on the wrapper, fold the sides and roll up.", "Serve cold with the dipping sauce."],
};
const products = [{ nome: "Cenoura" }];

test("rolinho frio mantém frango e admite envoltório, fios e temperos locais", () => {
    const proximity = { missing: ["Rice Flour Pancakes", "Chicken Breast"] };
    const plan = brazilianMarketPlan(rolls, products, proximity);
    assert.deepEqual(plan.map(p => p.alternativa), ["alface americana", "macarrão cabelo de anjo", "shoyu", "vinagre de maçã"]);
    assert.equal(referenceIdentityPlan(rolls, products, proximity).find(p => p.original === "Chicken Breast").substituicao, null);
    const recipe = { ingredientes: [{ nome: "Alface americana" }, { nome: "Peito de frango" }] };
    assert.deepEqual(missingCharacteristicIngredients(recipe, rolls, products, proximity), []);
    assert.deepEqual(missingCharacteristicIngredients({ ingredientes: recipe.ingredientes.slice(0, 1) }, rolls, products, proximity), ["Peito de frango"]);
});

test("protege ingredientes disponíveis, o ingrediente do título e o envoltório de fritura", () => {
    const stocked = brazilianMarketPlan(rolls, [{ nome: "Molho de peixe 200 ml" }], { availableMarket: ["Rice Flour Pancakes"] });
    assert.ok(!stocked.some(p => ["Fish Sauce", "Rice Flour Pancakes"].includes(p.original)));
    const fried = { ...rolls, preparo: ["Roll tightly. Deep fry until crisp."] };
    assert.ok(!brazilianMarketPlan(fried, products).some(p => p.alternativa === "alface americana"));
    const named = { ...rolls, nome: "Rice noodles with chicken" };
    assert.ok(!brazilianMarketPlan(named, products).some(p => p.original === "Rice Noodles"));
});
