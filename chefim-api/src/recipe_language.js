import { ingredientMarkers, resolveIngredientIndex } from "./recipe_references.js";
import { canonicalCulinaryUnit, culinaryPreparationDescriptor } from "./recipe_units.js";

// Equivalências exatas de nomes culinários comuns da TheMealDB. A IA realiza
// a tradução geral; esta camada corrige termos residuais sem trocar alimentos.
const ENGLISH = {
    potato: "Batata", potatoes: "Batatas", "sweet potato": "Batata-doce", "sweet potatoes": "Batatas-doces",
    tomato: "Tomate", tomatoes: "Tomates", "chopped tomatoes": "Tomates picados", "canned tomatoes": "Tomates enlatados", "cherry tomatoes": "Tomates-cereja",
    carrot: "Cenoura", carrots: "Cenouras", onion: "Cebola", onions: "Cebolas", "red onion": "Cebola roxa", "spring onions": "Cebolinhas",
    garlic: "Alho", "garlic clove": "Dente de alho", "garlic cloves": "Dentes de alho",
    cabbage: "Repolho", "white cabbage": "Repolho branco", "red cabbage": "Repolho roxo", celery: "Aipo", leek: "Alho-poró", leeks: "Alhos-porós",
    zucchini: "Abobrinha", courgette: "Abobrinha", pumpkin: "Abóbora", eggplant: "Berinjela", aubergine: "Berinjela", broccoli: "Brócolis", cauliflower: "Couve-flor", cucumber: "Pepino", beetroot: "Beterraba",
    "bell pepper": "Pimentão", "red bell pepper": "Pimentão vermelho", "green bell pepper": "Pimentão verde", "red pepper": "Pimenta vermelha", "green pepper": "Pimenta verde", mushrooms: "Cogumelos", mushroom: "Cogumelo",
    salt: "Sal", "sea salt": "Sal marinho", pepper: "Pimenta", "black pepper": "Pimenta-do-reino", "ground black pepper": "Pimenta-do-reino moída",
    "bay leaf": "Folha de louro", "bay leaves": "Folhas de louro", dill: "Endro", parsley: "Salsinha", coriander: "Coentro", cilantro: "Coentro", basil: "Manjericão", thyme: "Tomilho", rosemary: "Alecrim", oregano: "Orégano", chives: "Cebolinha", cumin: "Cominho", cinnamon: "Canela", turmeric: "Cúrcuma", ginger: "Gengibre", nutmeg: "Noz-moscada",
    "olive oil": "Azeite de oliva", "vegetable oil": "Óleo vegetal", "sunflower oil": "Óleo de girassol", oil: "Óleo", butter: "Manteiga", "unsalted butter": "Manteiga sem sal", margarine: "Margarina",
    "vegetable stock": "Caldo de legumes", "vegetable broth": "Caldo de legumes", "vegetable stock cube": "Cubo de caldo de legumes", "chicken stock": "Caldo de frango", "chicken broth": "Caldo de frango", "beef stock": "Caldo de carne", "beef broth": "Caldo de carne", stock: "Caldo", broth: "Caldo", water: "Água",
    "tomato sauce": "Molho de tomate", "tomato paste": "Extrato de tomate", "tomato puree": "Purê de tomate", "soy sauce": "Molho de soja", "worcestershire sauce": "Molho inglês", vinegar: "Vinagre", "lemon juice": "Suco de limão", "lemon zest": "Raspas de limão", lemon: "Limão",
    milk: "Leite", "whole milk": "Leite integral", "milk powder": "Leite em pó", "powdered milk": "Leite em pó", "condensed milk": "Leite condensado", "coconut milk": "Leite de coco", "sour cream": "Creme azedo", "heavy cream": "Creme de leite fresco", "double cream": "Creme de leite com alto teor de gordura", "cream cheese": "Cream cheese", yoghurt: "Iogurte", yogurt: "Iogurte",
    cheese: "Queijo", "parmesan cheese": "Queijo parmesão", parmesan: "Parmesão", mozzarella: "Muçarela", egg: "Ovo", eggs: "Ovos", "egg yolk": "Gema de ovo", "egg whites": "Claras de ovo",
    flour: "Farinha", "plain flour": "Farinha de trigo", "all purpose flour": "Farinha de trigo", "self raising flour": "Farinha de trigo com fermento", sugar: "Açúcar", "white sugar": "Açúcar branco", "brown sugar": "Açúcar mascavo", "icing sugar": "Açúcar de confeiteiro", "baking powder": "Fermento químico", "baking soda": "Bicarbonato de sódio", yeast: "Fermento biológico",
    "cocoa powder": "Cacau em pó", "chocolate powder": "Chocolate em pó", "dark chocolate": "Chocolate amargo", chocolate: "Chocolate", "vanilla extract": "Extrato de baunilha", honey: "Mel",
    chicken: "Frango", "chicken breast": "Peito de frango", "chicken breasts": "Peitos de frango", beef: "Carne bovina", "ground beef": "Carne bovina moída", "minced beef": "Carne bovina moída", pork: "Carne suína", fish: "Peixe", salmon: "Salmão", tuna: "Atum", shrimp: "Camarão", prawns: "Camarões",
    rice: "Arroz", "white rice": "Arroz branco", "brown rice": "Arroz integral", spaghetti: "Espaguete", lentils: "Lentilhas", beans: "Feijão", "black beans": "Feijão preto", peas: "Ervilhas", chickpeas: "Grão-de-bico",
    "pork mince": "Carne suína moída", "minced pork": "Carne suína moída", "ground pork": "Carne suína moída", "pork shoulder": "Paleta suína", "pork loin": "Lombo suíno", "pork chops": "Bistecas de porco", "pulled pork": "Carne suína desfiada", "barbecue sauce": "Molho barbecue", "barbeque sauce": "Molho barbecue", "bbq sauce": "Molho barbecue", bread: "Pão", "bread rolls": "Pães", buns: "Pães", "burger buns": "Pães de hambúrguer", "hamburger buns": "Pães de hambúrguer",
};

function normalized(value) {
    return String(value ?? "").toLowerCase().replace(/[-–]/gu, " ").replace(/\s+/gu, " ").trim();
}

export function translateName(value) {
    const key = normalized(value);
    if (Object.hasOwn(ENGLISH, key)) return ENGLISH[key];
    // Qualificadores simples preservados sem inventar equivalência de variedade.
    const descriptor = /^(chopped|diced|sliced|minced|grated|fresh|dried|ground) (.+)$/u.exec(key) ?? /^(.+),? (chopped|diced|sliced|minced|grated|fresh|dried|ground)$/u.exec(key);
    if (descriptor) {
        const modifiers = { chopped: "em pedaços", diced: "em cubos", sliced: "em fatias", minced: "em pedaços pequenos", grated: "em raspas", fresh: "in natura", dried: "na forma seca", ground: "na forma moída" };
        const [modifier, base] = Object.hasOwn(modifiers, descriptor[1]) ? [descriptor[1], descriptor[2]] : [descriptor[2], descriptor[1]];
        const translated = ENGLISH[base.replace(/,$/u, "")];
        if (translated) return `${translated} (${modifiers[modifier]})`;
    }
    return value;
}

const escape = value => value.replace(/[.*+?^${}()|[\]\\]/gu, "\\$&");
const namesPattern = new RegExp(`(?<![\\p{L}\\p{N}])(?:${Object.keys(ENGLISH).sort((a, b) => b.length - a.length).map(escape).join("|")})(?![\\p{L}\\p{N}])`, "giu");

function translateText(text) {
    return text.replace(namesPattern, match => {
        const translation = ENGLISH[normalized(match)] ?? match;
        return /^[A-Z]/u.test(match) ? translation : translation.toLocaleLowerCase("pt-BR");
    });
}

export function localizeRecipeIngredients(recipe) {
    const original = recipe.ingredientes;
    const localized = original.map(item => {
        const nome = translateName(item.nome);
        const descriptor = culinaryPreparationDescriptor(item.unidade);
        if (descriptor) {
            const note = `Use ${nome} ${descriptor} no preparo.`;
            if (!recipe.observacoes.includes(note)) recipe.observacoes.push(note);
            console.warn("Chefim: descritor de corte recebido como unidade", { unidade: item.unidade });
        }
        return { ...item, nome, unidade: canonicalCulinaryUnit(item.unidade) };
    });
    recipe.preparo = recipe.preparo.map(step => {
        let result = "", cursor = 0;
        for (const match of step.matchAll(ingredientMarkers())) {
            result += translateText(step.slice(cursor, match.index));
            if (/^\d+$/.test(match[1].trim())) {
                // A normalização seguinte ainda precisa detectar índices
                // legados deslocados a partir dos nomes explícitos no texto.
                result += match[0];
                cursor = match.index + match[0].length;
                continue;
            }
            let index;
            try { index = resolveIngredientIndex(match[1], original); } catch (_) { /* marcador novo ou sem correspondência */ }
            if (index !== undefined) {
                const name = localized[index].nome;
                const count = localized.filter(item => normalized(item.nome) === normalized(name)).length;
                result += count === 1 ? `{{ingrediente:${name}}}` : `{{${index + 1}}}`;
            } else {
                const named = /^ingrediente\s*:\s*(.+)$/iu.exec(match[1]);
                result += named ? `{{ingrediente:${translateName(named[1].trim())}}}` : match[0];
            }
            cursor = match.index + match[0].length;
        }
        return result + translateText(step.slice(cursor));
    });
    recipe.ingredientes = localized;
    recipe.observacoes = recipe.observacoes.map(translateText);
}
