import { quota, checkAccess } from "./quota.js";
import { BASE_SERVINGS, normalizeIngredientScaling, scaleRecipe } from "./recipe_scaling.js";
import { buildRecipePrompt } from "./recipe_prompt.js";
import { fitRecipeProportions } from "./recipe_proportions.js";
import { ingredientMarkers, normalizePreparation, recoverLiteralMeasures, recoverUnresolvedNamedMarkers, resolveIngredientIndex } from "./recipe_references.js";
import { parseRecipeJson } from "./recipe_json.js";
import { sameIngredientIdentity, vegetableKey } from "./recipe_identity.js";
import { localizeRecipeIngredients } from "./recipe_language.js";
import { brazilianMarketPlan, harmonizeReferenceRatios, missingCharacteristicIngredients, referenceIdentityPlan } from "./recipe_reference_ratios.js";

const MODEL = "@cf/openai/gpt-oss-20b";

function generationDiagnostic(message) {
    console.warn("Chefim: diagnóstico de geração:", message);
}

// Também limpa diagnósticos persistidos em receitas-base de versões anteriores.
function isGenerationDiagnostic(note) {
    return /^(?:Confira como utilizar .+: a lista inclui esse ingrediente|O preparo menciona .+mas (?:a lista não contém|os ingredientes dela não estão explícitos)|Confira a quantidade de .+: o preparo menciona|A formatação da resposta foi corrigida|Foram removidas etapas vazias|A adaptação alterou a técnica principal|Ingrediente selecionado coberto pela referência ficou fora|A receita utiliza poucos dos ingredientes selecionados|Receita criada diretamente com os ingredientes selecionados, pois não foi possível adaptar|A adaptação perdeu um componente essencial|O uso de .+no componente sugerido não teve preparo detalhado)/iu.test(note);
}

function json(data, status = 200, headers = {}) {
    return Response.json(data, {
        status,
        headers: {
            "Cache-Control": "no-store",
            ...headers,
        },
    });
}

// Valida a sessão Supabase junto ao servidor Auth (não confia em JWT decodificado).
async function authenticate(request, env) {
    if (!env.SUPABASE_URL || !env.SUPABASE_PUBLISHABLE_KEY) {
        return { error: json({ error: "Autenticação não configurada no servidor." }, 503) };
    }

    const match = /^Bearer\s+(.+)$/i.exec(request.headers.get("authorization") ?? "");
    const token = match?.[1]?.trim();
    if (!token || token.length > 8192) {
        return { error: json({ error: "Entre na sua conta para gerar receitas." }, 401) };
    }

    let authUrl;
    try {
        const base = new URL(env.SUPABASE_URL);
        if (base.protocol !== "https:" || base.username || base.password ||
            base.search || base.hash) throw new Error("URL inválida");
        authUrl = new URL("/auth/v1/user", base.origin);
    } catch (_) {
        return { error: json({ error: "Configuração de autenticação inválida." }, 503) };
    }

    let response;
    try {
        response = await fetch(authUrl, {
            headers: {
                apikey: env.SUPABASE_PUBLISHABLE_KEY,
                Authorization: `Bearer ${token}`,
            },
            signal: AbortSignal.timeout(10000),
        });
    } catch (_) {
        return { error: json({ error: "Serviço de autenticação indisponível." }, 503) };
    }

    if (response.status === 401 || response.status === 403) {
        return { error: json({ error: "Sessão inválida ou expirada. Entre novamente." }, 401) };
    }
    if (!response.ok) {
        return { error: json({ error: "Não foi possível validar sua sessão." }, 503) };
    }

    let user;
    try { user = await response.json(); } catch (_) {
        return { error: json({ error: "Resposta de autenticação inválida." }, 503) };
    }
    if (!validText(user?.id) || user.is_anonymous || !validText(user.email)) {
        return { error: json({ error: "Usuário não autenticado." }, 401) };
    }
    return { userId: user.id };
}

function validText(value) {
    return typeof value === "string" &&
        value.trim().length > 0;
}

const REFERENCE_CONFIDENCE_THRESHOLD = 0.62;

function normalizeText(value) {
    return String(value ?? "")
        .toLowerCase()
        .normalize("NFD")
        .replace(/\p{M}/gu, "")
        .replace(/[^a-z0-9{}]+/g, " ")
        .replace(/\s+/g, " ")
        .trim();
}

function requiresMeasuredUnit(name) {
    const normalized = normalizeText(name);
    return /\b(?:farinha|acucar|amido|fuba|cacau|bicarbonato|fermento)\b/.test(normalized) ||
        /\b(?:chocolate|leite|gelatina) em po\b/.test(normalized);
}

function isCountUnit(unit) {
    return /^(?:un|und|unidade|unidades|pacotes?|embalage(?:m|ns)|caixas?|potes?|saches?)$/.test(normalizeText(unit));
}

// Uma contagem de embalagens de pó não representa peso culinário conhecido.
// Não converta uma unidade em gramas sem conhecer o conteúdo da embalagem.
function productsForGeneration(products) {
    return products.map(product => {
        if (!requiresMeasuredUnit(product.nome)) return product;
        const countOnly = isCountUnit(product.unidade);
        return {
            ...product,
            ...(countOnly ? {
                estoque_embalagens: { quantidade: product.quantidade, unidade: product.unidade },
                quantidade_informada: false,
                quantidade: null,
                unidade: null,
            } : {}),
            unidades_culinarias_permitidas: ["g", "kg", "colher de sopa", "colher de chá", "xícara"],
        };
    });
}

function containsPhrase(text, phrase) {
    return (" " + text + " ").includes(" " + phrase + " ");
}

function validReference(reference) {
    return reference &&
        typeof reference === "object" &&
        !Array.isArray(reference) &&
        validText(reference.nome) &&
        (reference.id === undefined || (validText(reference.id) && reference.id.length <= 120)) &&
        Array.isArray(reference.ingredientes) &&
        Array.isArray(reference.preparo) &&
        reference.nome.length <= 200 &&
        reference.ingredientes.length <= 60 &&
        reference.preparo.length <= 60 &&
        reference.ingredientes.every(
            name => validText(name) && name.length <= 200
        ) &&
        (reference.medidas_originais === undefined ||
            (Array.isArray(reference.medidas_originais) &&
                reference.medidas_originais.length === reference.ingredientes.length &&
                reference.medidas_originais.every((item, index) => item &&
                    item.nome === reference.ingredientes[index] &&
                    typeof item.medida === "string" && item.medida.length <= 300))) &&
        (reference.rendimento_original == null ||
            (Number.isInteger(reference.rendimento_original) &&
                reference.rendimento_original > 0 && reference.rendimento_original <= 1000)) &&
        reference.preparo.every(
            step => validText(step) && step.length <= 1500
        );
}

function parseProximity(value) {
    if (!value || typeof value !== "object" || Array.isArray(value)) {
        return null;
    }
    const confidence = Number(value.confianca);
    const method = validText(value.metodo)
        ? value.metodo.trim().slice(0, 80)
        : "não identificado";
    const covered = Array.isArray(value.ingredientes_cobertos)
        ? value.ingredientes_cobertos
            .filter(validText)
            .slice(0, 3)
            .map(name => name.slice(0, 200))
        : [];
    const missing = Array.isArray(value.ingredientes_essenciais_ausentes)
        ? value.ingredientes_essenciais_ausentes
            .filter(validText)
            .slice(0, 20)
            .map(name => name.slice(0, 200))
        : [];
    const substitutions = Array.isArray(value.substituicoes)
        ? value.substituicoes
            .filter(validText)
            .slice(0, 3)
            .map(name => name.slice(0, 400))
        : [];

    if (!Number.isFinite(confidence) || confidence < 0 || confidence > 1) {
        return null;
    }
    return {
        confidence,
        method,
        covered,
        missing,
        substitutions,
        techniqueConflict: value.conflito_tecnica === true,
        availableMarket: Array.isArray(value.disponiveis_mercado)
            ? value.disponiveis_mercado.filter(validText).slice(0, 40).map(name => name.slice(0, 160)) : [],
    };
}

function chooseGenerationMode(requestedMode, reference, proximity) {
    if (requestedMode !== "referencia" ||
        !validReference(reference) ||
        !proximity ||
        proximity.techniqueConflict ||
        proximity.confidence < REFERENCE_CONFIDENCE_THRESHOLD) {
        return "direta";
    }
    return "referencia";
}

const COHERENCE_INGREDIENT_GROUPS = [
    ["frango", ["frango", "chicken"]],
    ["macarrao", ["macarrao", "espaguete", "spaghetti", "pasta", "penne", "fusilli", "linguine"]],
    ["arroz", ["arroz", "rice"]],
    ["molho_tomate", ["molho de tomate", "tomato sauce", "passata", "pure de tomate", "tomato puree", "extrato de tomate"]],
    ["creme", ["creme de leite", "nata", "heavy cream", "sour cream"]],
    ["queijo", ["queijo", "cheese", "parmesao", "mussarela", "mozzarella"]],
    ["ovo", ["ovo", "ovos", "egg", "eggs"]],
    ["leite", ["leite", "milk"]],
    ["farinha", ["farinha", "flour"]],
    ["fermento", ["fermento", "baking powder", "yeast"]],
    ["canela", ["canela", "cinnamon"]],
    ["carne", ["carne", "beef", "pork"]],
    ["peixe", ["peixe", "fish", "salmao", "tilapia"]],
    ["batata", ["batata", "potato"]],
    ["bacon", ["bacon", "pancetta"]],
    ["cogumelo", ["cogumelo", "mushroom", "champignon"]],
    ["cebola", ["cebola", "onion"]],
    ["alho", ["alho", "garlic"]],
    ["manteiga", ["manteiga", "butter"]],
    ["oleo", ["oleo", "azeite", "oil"]],
    ["acucar", ["acucar", "sugar"]],
    ["chocolate", ["chocolate", "cacau", "cocoa"]],
    ["mostarda", ["mostarda", "mustard"]],
    ["ketchup", ["ketchup"]],
];

function phrasePresent(text, aliases) {
    return aliases.some(alias => containsPhrase(text, normalizeText(alias)));
}

function ingredientKeywords(name) {
    const ignored = new Set([
        "de", "da", "do", "das", "dos", "para", "com", "sem", "em",
        "a", "o", "e", "the", "of", "to", "for", "fresh", "dried",
        "picado", "picada", "ralado", "ralada", "cozido", "cozida",
    ]);
    return normalizeText(name)
        .split(" ")
        .filter(token => token.length >= 3 && !ignored.has(token));
}

function itemAppearsInPreparation(item, index, preparationText, referencedIndices) {
    if (referencedIndices.has(index)) return true;
    return ingredientKeywords(item.nome)
        .some(token => containsPhrase(preparationText, token));
}

// Preserve ingredientes realmente utilizados, mesmo quando a IA usa uma
// abreviação no texto. Remova somente adicionais comprovadamente supérfluos.
function pruneUnusedAdditionalIngredients(recipe, products) {
    const referencedIndices = new Set(recipe.preparo.flatMap(step =>
        [...step.matchAll(ingredientMarkers())].map(match => resolveIngredientIndex(match[1], recipe.ingredientes))));
    const plainPreparation = normalizeText(recipe.preparo.map(step => step.replace(ingredientMarkers(), " ")).join(" "));
    // Uma instrução coletiva pode incluir itens não nomeados. Não elimine
    // partes da fórmula às cegas quando o texto não permite distingui-las.
    if (/\b(?:(?:todos|demais|restantes|outros) (?:os )?ingredientes|ingredientes (?:restantes|secos|liquidos|umidos)|restante (?:dos|de) ingredientes)\b/.test(plainPreparation)) return;
    const original = recipe.ingredientes;
    const retained = [], indexMap = new Map(), removedNames = [];
    for (const [index, item] of original.entries()) {
        const used = itemAppearsInPreparation(item, index, plainPreparation, referencedIndices) ||
            COHERENCE_INGREDIENT_GROUPS.some(([, aliases]) =>
                phrasePresent(normalizeText(item.nome), aliases) && phrasePresent(plainPreparation, aliases));
        const selectedOrSubstitute = item.origem !== "adicional" || products.some(product => productMatchesIngredient(product, item));
        if (!used && !selectedOrSubstitute) {
            removedNames.push(item.nome);
            continue;
        }
        indexMap.set(index, retained.length);
        retained.push(item);
    }
    if (!removedNames.length || !retained.length) return;
    // Marcadores por nome são estáveis. Índices legados, quando restarem
    // (por exemplo nomes duplicados), precisam ser remapeados.
    recipe.preparo = recipe.preparo.map(step => step.replace(ingredientMarkers(), (marker, value) => {
        if (!/^\d+$/.test(value.trim())) return marker;
        const index = resolveIngredientIndex(value, original);
        return `{{${indexMap.get(index) + 1}}}`;
    }));
    recipe.ingredientes = retained;
    const obsolete = new Set(removedNames.map(name => `Confira como utilizar ${name}: a lista inclui esse ingrediente, mas seu uso não está explícito no preparo.`));
    recipe.observacoes = recipe.observacoes.filter(note => !obsolete.has(note));
}

// Uma simples menção a "calda de chocolate" ao servir não explica como usar
// o chocolate em pó selecionado. Verifique componentes anunciados na montagem
// que não possuem uma etapa de preparo com o ingrediente correspondente.
export function incompleteSelectedComponents(recipe) {
    const componentPattern = /\b(?:calda|cobertura|recheio|molho|guarnicao|acompanhamento|creme)s?\b/;
    const servingPattern = /\b(?:sirva|servir|acompanhe|acompanhad[oa]|finalize|decore|regue|polvilhe)\b/;
    const actionPattern = /\b(?:mistur\w*|adicion\w*|incorpor\w*|bat[ae]\w*|aquec\w*|cozinh\w*|ferv\w*|dissolv\w*|derret\w*|refog\w*|reduz\w*|mex\w*|peneir\w*|tritur\w*|amass\w*|temper\w*|assar|asse|grelh\w*|frit\w*)\b/;
    const steps = recipe.preparo.map(step => ({
        text: normalizeText(step.replace(ingredientMarkers(), " ")),
        refs: new Set([...step.matchAll(ingredientMarkers())].map(match => resolveIngredientIndex(match[1], recipe.ingredientes))),
    }));
    const missing = [];
    for (const [index, item] of recipe.ingredientes.entries()) {
        if (item.origem !== "selecionado" || item.funcao !== "estrutural") continue;
        const name = normalizeText(item.nome);
        const keywords = ingredientKeywords(item.nome);
        const used = steps.some(step => actionPattern.test(step.text) &&
            (step.refs.has(index) || containsPhrase(step.text, name)));
        if (used) continue;
        const finalMention = steps.some(step => componentPattern.test(step.text) && servingPattern.test(step.text) &&
            (step.refs.has(index) || keywords.some(word => containsPhrase(step.text, word))));
        if (!finalMention) continue;
        const ready = normalizeText(item.estado) === "pronto" && steps.some(step => step.refs.has(index) || containsPhrase(step.text, name));
        if (!ready) missing.push(item.nome);
    }
    return missing;
}

function productMatchesIngredient(product, ingredient) {
    const productName = normalizeText(product.nome);
    const ingredientName = normalizeText(ingredient.nome);
    if (sameIngredientIdentity(product.nome, ingredient.nome)) return true;
    const riceForm = /\b(?:macarrao|massa|panquecas?|vinagre|farinha|papel|folhas?|oleo|leite|bebida|biscoitos?|bolachas?|creme|flocos|farelo|amido) de arroz\b|\brice (?:flour pancakes?|flour|pancakes?|noodles?|vinegar|paper|milk|oil|cakes?)\b/;
    if (productName.match(riceForm)?.[0] !== ingredientName.match(riceForm)?.[0]) return false;
    // Não conte um derivado ou outra variedade como o legume selecionado.
    if (vegetableKey(product.nome)) return false;
    if (productName === ingredientName ||
        productName.includes(ingredientName) ||
        ingredientName.includes(productName)) {
        return true;
    }

    const categoryAliases = {
        frango: ["frango", "chicken"],
        macarrao: ["macarrao", "espaguete", "spaghetti", "pasta", "penne"],
        macarrao_arroz: ["macarrao de arroz", "rice noodles"],
        arroz: ["arroz", "rice"],
        molho_tomate: ["molho de tomate", "tomato sauce", "passata", "pure de tomate"],
        extrato_tomate: ["extrato de tomate", "tomato paste"],
        tomate: ["tomate", "tomato"],
        creme_de_leite: ["creme de leite", "nata", "cream"],
        carne_bovina: ["carne", "beef"],
        carne_suina: ["porco", "carne suina", "pork"],
        peixe: ["peixe", "fish"],
        ovo: ["ovo", "egg"],
        queijo: ["queijo", "cheese"],
    };
    const aliases = categoryAliases[product.categoria] ?? [];
    return phrasePresent(ingredientName, aliases);
}

function detectGeneratedTechnique(recipe) {
    const text = normalizeText(recipe.preparo.join(" "));
    if (/\b(forno|assar|asse|assado|bake|baked|oven)\w*\b/.test(text)) {
        return "forno";
    }
    if (/\b(frit|fried|fry)\w*\b/.test(text)) return "fritura";
    if (/\b(grelh|grill)\w*\b/.test(text)) return "grelha";
    if (/\b(ensop|stew|curry|simmer)\w*\b/.test(text)) return "ensopado";
    if (/\b(molho|refog|panela|sauce|saute)\w*\b/.test(text)) {
        return "molho/panela";
    }
    if (/\b(cozinh|ferv|boil)\w*\b/.test(text)) {
        return "cozimento em água";
    }
    return "não identificado";
}

function reconcileSelectedOrigins(recipe, products) {
    for (const item of recipe.ingredientes) {
        if (item.origem === "adicional" && products.some(product => sameIngredientIdentity(product.nome, item.nome))) {
            item.origem = "selecionado";
        }
    }
}

// Sopas e ensopados devem indicar o corte de legumes crus, mesmo quando
// a referência pressupõe que eles já estão picados.
function ensureVegetablePreparation(recipe) {
    const type = normalizeText(recipe.tipo_prato);
    if (type !== "sopa" && !/\b(?:sopa|ensopado|caldo)\b/.test(normalizeText(recipe.nome))) return;
    // "Batatas em cubos" descreve o estado, mas não ensina o corte.
    const cutting = /\b(?:pique|picar|picando|corte|cortar|cortando|fatie|fatiar|fatiando|rale|ralar|ralando|triture|triturar|triturando)\b/;
    const steps = recipe.preparo.map(step => ({
        text: normalizeText(step.replace(ingredientMarkers(), " ")),
        indices: new Set([...step.matchAll(ingredientMarkers())].map(match => resolveIngredientIndex(match[1], recipe.ingredientes))),
    }));
    if (steps.some(step => cutting.test(step.text) && /\b(?:legumes|vegetais|hortalicas)\b/.test(step.text))) return;
    const missing = recipe.ingredientes.filter((item, index) => {
        if (!vegetableKey(item.nome) || /^(?:cozido|pronto|seco)$/.test(normalizeText(item.estado)) ||
            /\b(?:cozid[oa]s?|congelad[oa]s?|pront[oa]s?)\b/.test(normalizeText(item.nome))) return false;
        return !steps.some(step => (cutting.test(step.text) || /\b(?:inteir[oa]s?)\b/.test(step.text)) &&
            (step.indices.has(index) || containsPhrase(step.text, normalizeText(item.nome))));
    });
    if (!missing.length) return;
    const names = missing.map(item => item.nome.toLocaleLowerCase("pt-BR"));
    const list = names.length > 1 ? `${names.slice(0, -1).join(", ")} e ${names.at(-1)}` : names[0];
    recipe.preparo.unshift(`Lave ${list}, descasque quando necessário e corte em pedaços de tamanho semelhante antes de cozinhar.`);
}

function longestOvenMinutes(steps) {
    let longest = 0;
    for (const step of steps) {
        const text = normalizeText(step);
        if (!/\b(forno|assar|asse|bake|oven)\w*\b/.test(text)) continue;
        for (const match of text.matchAll(/\b(\d{1,3})\s*(?:minutos?|minutes?|mins?)\b/g)) {
            longest = Math.max(longest, Number(match[1]));
        }
        if (/\b(?:uma|one)\s+hora\b|\b1\s+hora\b/.test(text)) {
            longest = Math.max(longest, 60);
        }
    }
    return longest;
}

function validateRecipeCoherence(recipe, products, context = {}) {
    const preparationText = normalizeText(recipe.preparo.join(" "));
    const referencedIndices = new Set();
    for (const step of recipe.preparo) {
        for (const match of step.matchAll(ingredientMarkers())) {
            referencedIndices.add(resolveIngredientIndex(match[1], recipe.ingredientes));
        }
    }
    // Use somente o texto livre no teste por palavras: nomes dentro dos
    // marcadores já estão associados ao ingrediente exato por resolvedor.
    const plainPreparation = normalizeText(recipe.preparo.map(step => step.replace(ingredientMarkers(), " ")).join(" "));
    const ingredientText = normalizeText(
        recipe.ingredientes.map(item => item.nome).join(" ")
    );

    // Divergências textuais são avisos, não motivos para rejeitar a receita.
    // Preserve as medidas geradas: não invente quantidade de ingrediente ausente.
    function warnIngredient(message) {
        generationDiagnostic(message);
    }

    for (const [index, item] of recipe.ingredientes.entries()) {
        const message = `Confira como utilizar ${item.nome}: a lista inclui esse ingrediente, mas seu uso não está explícito no preparo.`;
        if (item.funcao === "estrutural" || item.funcao === "processo") {
            if (!itemAppearsInPreparation(item, index, plainPreparation, referencedIndices)) {
                warnIngredient(message);
            } else if (Array.isArray(recipe.observacoes)) {
                // Remove apenas o aviso automático obsoleto, inclusive ao
                // recalcular porções de uma receita salva na versão anterior.
                recipe.observacoes = recipe.observacoes.filter(note => note !== message);
            }
        }
    }

    for (const [group, aliases] of COHERENCE_INGREDIENT_GROUPS) {
        if (phrasePresent(preparationText, aliases) &&
            !phrasePresent(ingredientText, aliases)) {
            warnIngredient(
                `O preparo menciona ${aliases[0]}, mas a lista não contém uma medida para esse ingrediente. Confira a quantidade adequada antes de preparar.`
            );
        }
    }

    const coverageIngredients = ["queijo", "creme", "farinha", "ovo", "chocolate"];
    if (containsPhrase(preparationText, "cobertura") &&
        !coverageIngredients.some(group => {
            const entry = COHERENCE_INGREDIENT_GROUPS
                .find(([name]) => name === group);
            return entry && phrasePresent(ingredientText, entry[1]);
        })) {
        warnIngredient(
            "O preparo menciona uma cobertura, mas os ingredientes dela não estão explícitos na lista. Confira se ela é necessária antes de preparar."
        );
    }

    const generatedTechnique = detectGeneratedTechnique(recipe);
    if (context.mode === "referencia" &&
        context.proximity?.method &&
        context.proximity.method !== "não identificado") {
        // O Flutter classifica bolos e pães como massa/forno, e não apenas forno.
        const expected = context.proximity.method === "massa/forno"
            ? "forno" : context.proximity.method;
        const changedToOven = expected !== "forno" &&
            generatedTechnique === "forno";
        const removedOven = expected === "forno" &&
            generatedTechnique !== "forno";
        if (changedToOven || removedOven) {
            warnIngredient(
                `A adaptação alterou a técnica principal da referência: ${expected} → ${generatedTechnique}. Confira se o preparo adaptado é adequado ao prato.`
            );
        }
    }

    const categories = new Set(products.map(product => product.categoria));
    const simplePastaCombination =
        categories.has("frango") &&
        (categories.has("macarrao") || categories.has("macarrao_arroz")) &&
        (categories.has("molho_tomate") ||
            categories.has("extrato_tomate") ||
            categories.has("tomate"));
    if (context.mode === "direta" &&
        simplePastaCombination &&
        generatedTechnique === "forno") {
        const note = "A receita utiliza forno; confira se uma preparação mais simples em panela seria adequada aos ingredientes selecionados.";
        if (!recipe.observacoes.includes(note)) recipe.observacoes.push(note);
    }

    const hasPasta = phrasePresent(ingredientText, [
        "macarrao", "espaguete", "spaghetti", "pasta", "penne",
    ]);
    const pastaWasCooked = /\b(cozinh|ferv|boil)\w*\b/.test(preparationText);
    if (hasPasta && pastaWasCooked && longestOvenMinutes(recipe.preparo) > 30) {
        const note = "O preparo prevê tempo prolongado de forno após cozinhar a massa. Confira o ponto para evitar que ela cozinhe demais.";
        if (!recipe.observacoes.includes(note)) recipe.observacoes.push(note);
    }

    for (const match of preparationText.matchAll(/\b(\d{2,3})\s*graus?\b/g)) {
        const temperature = Number(match[1]);
        if (temperature < 70 || temperature > 300) {
            throw new Error("Temperatura de preparo incoerente.");
        }
    }

    const selectedItems = recipe.ingredientes.filter(
        item => item.origem === "selecionado"
    );
    const matchingItemsFor = product => {
        const name = normalizeText(product.nome);
        return name === "chocolate" || name === "fermento"
            ? recipe.ingredientes
            : selectedItems;
    };
    const requiredNames = context.mode === "referencia"
        ? context.proximity?.covered ?? []
        : [];
    for (const name of requiredNames) {
        const product = products.find(
            item => normalizeText(item.nome) === normalizeText(name)
        );
        if (product &&
            !matchingItemsFor(product)
                .some(item => productMatchesIngredient(product, item))) {
            warnIngredient(
                `Ingrediente selecionado coberto pela referência ficou fora da receita: ${name}.`
            );
        }
    }

    const minimumSelected = Math.min(products.length, 2);
    const usedProducts = products.filter(product =>
        matchingItemsFor(product)
            .some(item => productMatchesIngredient(product, item))
    );
    if (usedProducts.length === 0) {
        throw new Error(
            "A receita não utilizou nenhum ingrediente selecionado."
        );
    } else if (usedProducts.length < minimumSelected) {
        warnIngredient("A receita utiliza poucos dos ingredientes selecionados. Confira a combinação de alimentos.");
    }
}


function extractText(result) {
    // Formato Chat Completions, retornado pelo
    // @cf/openai/gpt-oss-20b nos nossos testes.
    const choiceContent = result?.choices?.[0]?.message?.content;

    if (typeof choiceContent === "string" &&
        choiceContent.trim().length > 0) {
        return choiceContent;
    }

    // Formato alternativo de algumas APIs.
    if (typeof result?.response === "string") {
        return result.response;
    }

    if (result?.response &&
        typeof result.response === "object") {
        return JSON.stringify(result.response);
    }

    // Formato de respostas com blocos de saída.
    const parts = [];

    for (const item of result?.output ?? []) {
        if (item.type !== "message") continue;

        for (const content of item.content ?? []) {
            if (typeof content.text === "string") {
                parts.push(content.text);
            }
        }
    }

    if (parts.length > 0) {
        return parts.join("\n");
    }

    throw new Error(
        "A IA não retornou conteúdo em um formato reconhecido."
    );
}


function parseRecipe(result, expectedServings, products, context = {}) {
    const text = extractText(result).trim();
    const cleaned = text
        .replace(/^```(?:json)?\s*/i, "")
        .replace(/\s*```$/, "");

    // Respostas válidas às vezes contêm texto antes/depois do objeto.
    // Usamos somente o bloco JSON caso o texto completo não seja JSON.
    const parsed = parseRecipeJson(cleaned);
    const recipe = parsed.value;

    if (!recipe || typeof recipe !== "object" || Array.isArray(recipe)) {
        throw new Error("Resposta não é um objeto de receita.");
    }
    if (parsed.repaired) {
        generationDiagnostic("A formatação da resposta foi corrigida automaticamente, sem alterar o conteúdo dos ingredientes e etapas.");
    }

    // O modelo pode gerar quantidade como número; o Flutter espera String.
    if (Array.isArray(recipe.ingredientes)) {
        recipe.ingredientes = recipe.ingredientes.map((item, index) => {
            if (!item || typeof item !== "object" || Array.isArray(item)) {
                return item;
            }
            const normalized = { ...item };
            if (typeof normalized.quantidade === "number" &&
                Number.isFinite(normalized.quantidade) &&
                normalized.quantidade > 0) {
                normalized.quantidade = String(normalized.quantidade);
            }
            return normalizeIngredientScaling(normalized, index);
        });
    }

    // Validacao explicita: facilita diagnosticar o campo que o modelo errou,
    // sem registrar o conteudo da receita nem dados do usuario.
    if (!validText(recipe.nome)) {
        throw new Error("Campo nome ausente ou vazio.");
    }
    if (!Number.isInteger(recipe.porcoes) ||
        recipe.porcoes !== expectedServings) {
        throw new Error(
            "A quantidade de porções não corresponde à solicitada."
        );
    }
    if (!Array.isArray(recipe.ingredientes) ||
        recipe.ingredientes.length === 0) {
        throw new Error("Campo ingredientes ausente ou vazio.");
    }
    if (!Array.isArray(recipe.preparo)) {
        throw new Error("Campo preparo com menos de 3 etapas.");
    }
    const stepCount = recipe.preparo.length;
    recipe.preparo = recipe.preparo.map(step => {
        if (validText(step)) return step.trim();
        // Alguns modelos eventualmente devolvem uma etapa como objeto.
        if (step && typeof step === "object" && !Array.isArray(step)) {
            return [step.texto, step.instrucao, step.etapa, step.descricao].find(validText)?.trim() ?? "";
        }
        return "";
    }).filter(validText).map(step => step.replace(/\{\{\s*(\d+)\s*\}\}/g, "{{$1}}"));
    if (recipe.preparo.length < 3) {
        throw new Error("Campo preparo com menos de 3 etapas.");
    }
    if (recipe.preparo.length !== stepCount) {
        generationDiagnostic("Foram removidas etapas vazias ou sem texto do preparo gerado.");
    }
    for (const [index, item] of recipe.ingredientes.entries()) {
        if (!item || typeof item !== "object" || Array.isArray(item)) {
            throw new Error(`Ingrediente ${index + 1}: objeto invalido.`);
        }
        if (!validText(item.nome)) {
            throw new Error(`Ingrediente ${index + 1}: nome invalido.`);
        }
        if (!validText(item.quantidade)) {
            throw new Error(`Ingrediente ${index + 1}: quantidade invalida.`);
        }


        if (!validText(item.unidade)) {
            const quantidade = String(item.quantidade ?? '')
                .trim()
                .toLowerCase();

            const quantidadeSemMedida = [
                'a gosto',
                'à gosto',
                'quanto baste',
                'q.b.',
                'qb',
            ].includes(quantidade);

            if (quantidadeSemMedida) {

                item.unidade = '';
            } else {
                console.warn('Chefim: unidade inválida detectada', {
                    ingredienteNumero: index + 1,
                    tipoUnidade: typeof item.unidade,
                });

                throw new Error(
                    `Ingrediente ${index + 1}: unidade invalida.`
                );
            }
        }

        if (requiresMeasuredUnit(item.nome) && isCountUnit(item.unidade)) {
            throw new Error(
                `Ingrediente ${index + 1}: ${item.nome} precisa de uma medida ` +
                "culinária; não use unidade."
            );
        }


        if (!["selecionado", "adicional"].includes(item.origem)) {
            throw new Error(`Ingrediente ${index + 1}: origem invalida.`);
        }
    }

    // Observações são opcionais. Ignora entradas vazias.
    recipe.observacoes = Array.isArray(recipe.observacoes)
        ? recipe.observacoes.filter(note => {
            if (!validText(note)) return false;
            if (!isGenerationDiagnostic(note)) return true;
            generationDiagnostic(note);
            return false;
        })
        : [];

    // Uma variedade não confirmada fica entre os ingredientes adicionais,
    // preservando o tipo pedido pela receita e as instruções de preparo.
    localizeRecipeIngredients(recipe);
    for (const [index, item] of recipe.ingredientes.entries()) {
        if (requiresMeasuredUnit(item.nome) && isCountUnit(item.unidade)) {
            throw new Error(`Ingrediente ${index + 1}: ${item.nome} precisa de uma medida culinária; não use unidade.`);
        }
    }
    reconcileSelectedOrigins(recipe, products);
    const genericChocolateSelected = products.some(
        ({ nome }) => nome.trim().toLowerCase() === "chocolate"
    );
    if (genericChocolateSelected) {
        const specificChocolateSelected = products.some(({ nome, categoria }) => {
            const name = nome.trim().toLowerCase();
            return name !== "chocolate" &&
                (categoria === "chocolate" || /\bchocolate\b/.test(name));
        });

        if (!specificChocolateSelected) {
            const unconfirmedIngredients = recipe.ingredientes.filter(({ nome, origem }) => {
                const name = nome.trim().toLowerCase();
                return origem === "selecionado" &&
                    /\bchocolate\b/.test(name) && name !== "chocolate";
            });

            for (const ingredient of unconfirmedIngredients) {
                ingredient.origem = "adicional";
            }

            if (unconfirmedIngredients.length > 0) {
                recipe.observacoes.unshift(
                    "Confira no rótulo se o chocolate da sua despensa corresponde " +
                    "ao tipo indicado na lista de ingredientes antes de preparar."
                );
            }
        }
    }

    const genericYeastSelected = products.some(
        ({ nome }) => nome.trim().toLowerCase() === "fermento"
    );
    if (genericYeastSelected) {
        // A lista de ingredientes informa o tipo exigido pela receita.
        // Para o cadastro genérico, use uma observação fixa sobre o rótulo.
        const yeastIngredients = recipe.ingredientes.filter(
            ({ nome }) => /^fermento (qu[ií]mico|biol[oó]gico)\b/i.test(nome.trim())
        );
        if (yeastIngredients.length === 1) {
            const yeast = yeastIngredients[0];
            const yeastType = /^fermento qu[ií]mico/i.test(yeast.nome.trim())
                ? { name: "fermento químico", category: "fermento_quimico" }
                : { name: "fermento biológico", category: "fermento_biologico" };
            const requiredTypeSelected = products.some(({ nome, categoria }) =>
                nome.trim().toLowerCase() !== "fermento" &&
                (categoria === yeastType.category ||
                    nome.trim().toLowerCase().startsWith(yeastType.name))
            );
            if (!requiredTypeSelected) {
                yeast.origem = "adicional";
                recipe.observacoes = recipe.observacoes.filter(
                    note => !/ferment|biol[oó]gic|qu[ií]mic/i.test(note)
                );
                recipe.observacoes.unshift(
                    `Esta receita exige ${yeastType.name}. Confira o tipo no rótulo antes de preparar.`
                );
            }
        }
    }

    // Ocorrências idênticas não são doses adicionais. Preserve usos distintos
    // explicitamente separados por marcadores numéricos.
    const explicit = new Set(recipe.preparo.flatMap(step => [...step.matchAll(ingredientMarkers())].filter(m => /^\d+$/.test(m[1].trim())).map(m => Number(m[1]) - 1)));
    const unique = [], remap = [], keys = new Map();
    for (const [i, item] of recipe.ingredientes.entries()) {
        const key = JSON.stringify([normalizeText(item.nome), item.quantidade, item.unidade, item.origem, item.funcao, item.por_leva]);
        const prior = keys.get(key);
        if (prior && !(explicit.has(prior.original) && explicit.has(i))) {
            remap[i] = prior.index;
        } else {
            remap[i] = unique.length;
            keys.set(key, { original: i, index: unique.length });
            unique.push(item);
        }
    }
    if (unique.length !== recipe.ingredientes.length) {
        recipe.preparo = recipe.preparo.map(step => step.replace(ingredientMarkers(), (all, marker) => /^\d+$/.test(marker.trim()) && remap[Number(marker) - 1] !== undefined ? `{{${remap[Number(marker) - 1] + 1}}}` : all));
        recipe.ingredientes = unique;
    }
    const recovered = recoverUnresolvedNamedMarkers(recipe.preparo, recipe.ingredientes);
    for (const name of recovered.missing) {
        generationDiagnostic(`Confira a quantidade de ${name}: o preparo menciona esse ingrediente, mas não há uma medida inequívoca na lista.`);
    }
    const measures = recoverLiteralMeasures(recovered.steps, recipe.ingredientes);
    recipe.preparo = normalizePreparation(measures.steps, recipe.ingredientes);
    pruneUnusedAdditionalIngredients(recipe, products);
    ensureVegetablePreparation(recipe);
    validateRecipeCoherence(recipe, products, context);

    return recipe;
}

export {
    chooseGenerationMode,
    parseProximity,
    parseRecipe,
    validateRecipeCoherence,
};

export default {
    async fetch(request, env) {
        const url = new URL(request.url);

        if (url.pathname === "/health" &&
            request.method === "GET") {
            return json({ status: "ok", app: "Chefim" });
        }

        if (url.pathname !== "/recipes/adapt") {
            return json({ error: "Rota não encontrada." }, 404);
        }

        if (request.method !== "POST") {
            return json({ error: "Método não permitido." }, 405);
        }

        // Somente usuários autenticados podem consumir Workers AI.
        const auth = await authenticate(request, env);
        if (auth.error) return auth.error;

        // Ajustes de porções não chamam a IA, mas também têm limite próprio.
        // A escolha do limitador ocorre após a leitura e validação básica do corpo.
        if (!env.RECIPE_RATE_LIMITER) {
            return json({ error: "Limite de requisições não configurado." }, 503);
        }

        // Proteção contra corpos grandes, inclusive quando Content-Length está ausente.
        const contentLength = Number(request.headers.get("content-length") ?? 0);
        if (contentLength > 20000) {
            return json({ error: "Requisição muito grande." }, 413);
        }

        const reader = request.body?.getReader();
        if (!reader) return json({ error: "Corpo da requisição ausente." }, 400);
        const chunks = [];
        let size = 0;
        try {
            while (true) {
                const { done, value } = await reader.read();
                if (done) break;
                size += value.byteLength;
                if (size > 20000) {
                    await reader.cancel();
                    return json({ error: "Requisição muito grande." }, 413);
                }
                chunks.push(value);
            }
        } catch (_) {
            return json({ error: "Falha ao ler a requisição." }, 400);
        }
        const bytes = new Uint8Array(size);
        let offset = 0;
        for (const chunk of chunks) {
            bytes.set(chunk, offset);
            offset += chunk.byteLength;
        }
        const rawBody = new TextDecoder().decode(bytes);

        let body;

        try {
            body = JSON.parse(rawBody);
        } catch (_) {
            return json({ error: "JSON inválido." }, 400);
        }

        const products = body?.produtos;
        const reference = body?.referencia;
        const proximity = parseProximity(body?.proximidade);
        if (proximity?.method === "massa/forno" && validReference(reference)) {
            // Nem todo bolo ou massa identificado pelo título usa forno (ex.: cheesecake frio).
            proximity.method = detectGeneratedTechnique({ preparo: reference.preparo });
        }
        const servings = body?.porcoes === undefined
            ? 2
            : body.porcoes;

        if (!Number.isInteger(servings) || servings < 1 || servings > 50) {
            return json({
                error: "A quantidade de pessoas deve ser de 1 a 50."
            }, 400);
        }

        if (!Array.isArray(products) ||
            products.length < 1 || products.length > 3 ||
            products.some((p) => !p || typeof p !== "object" ||
                !validText(p.nome) || p.nome.length > 200)) {
            return json({ error: "Dados inválidos." }, 400);
        }

        const isScaling = body.receita_base !== undefined;
        const limiter = isScaling ? env.SCALE_RATE_LIMITER : env.RECIPE_RATE_LIMITER;
        try {
            if (!limiter) throw new Error("Limitador não configurado");
            const { success } = await limiter.limit({ key: auth.userId });
            if (!success) {
                return json({
                    error: "Limite de uso atingido. Aguarde 60 segundos antes de tentar novamente.",
                    codigo: "rate_limit",
                }, 429, { "Retry-After": "60" });
            }
        } catch (_) {
            return json({ error: "Não foi possível validar o limite de uso." }, 503);
        }

        if (!isScaling && ((reference !== undefined && !validReference(reference)) ||
            (body.proximidade !== undefined && proximity === null))) {
            return json({ error: "Dados inválidos." }, 400);
        }
        const access = await checkAccess(request, env, auth.userId, isScaling);
        if (access.error) return json({ error: access.error }, access.status);
        if (access.result) return json(access.result);
        if (isScaling) {
            try {
                let base = parseRecipe(
                    { response: body.receita_base },
                    BASE_SERVINGS,
                    products,
                    { mode: "escala" }
                );
                const adjusted = fitRecipeProportions(base);
                base = adjusted.recipe;
                if (adjusted.assessment.errors.length) throw new Error("Não foi possível recalcular as proporções.");
                for (const warning of adjusted.assessment.warnings) if (!base.observacoes.includes(warning)) base.observacoes.push(warning);
                return json({ receita: scaleRecipe(base, servings, products), receita_base: base });
            } catch (_) {
                return json({ error: "Não foi possível ajustar as porções desta receita." }, 400);
            }
        }

        let generationMode = chooseGenerationMode(
            body?.modo,
            reference,
            proximity
        );
        const startTime = Date.now();
        try {
            const initialMode = generationMode;
            const usesReference = generationMode === "referencia";
            console.log("Chefim: iniciando geração com IA");
            console.log("Modo de geração:", generationMode);
            if (usesReference) {
                console.log("Receita de referência:", { id: reference.id?.replace(/^themealdb_/i, "") ?? "não informado", nome: reference.nome });
                console.log(
                    "Ingredientes de referência:",
                    reference.ingredientes.length
                );
                console.log(
                    "Etapas de referência:",
                    reference.preparo.length
                );
                console.log("Medidas originais recebidas:", reference.medidas_originais?.filter(item => item.medida.trim()).length ?? 0);
            }

            console.log(
                "Tamanho dos dados enviados:",
                JSON.stringify({
                    produtos: products,
                    modo: generationMode,
                    referencia: usesReference ? reference : undefined,
                }).length
            );
            let recipe;
            let base;
            let lastValidationError = null;
            let previousResponse = null;
            let incompleteFallback = null;
            const generationProducts = productsForGeneration(products);
            const identities = generationProducts.map(({ quantidade, unidade, quantidade_informada, estoque_embalagens, ...identity }) => identity);
            const inventory = generationProducts.map(({ nome, quantidade, unidade, quantidade_informada, estoque_embalagens }) => ({ nome, quantidade, unidade, quantidade_informada, estoque_embalagens }));
            for (let attempt = 1; attempt <= 2; attempt++) {
                const usesReference = generationMode === "referencia";
                const instructions = buildRecipePrompt(usesReference, BASE_SERVINGS);
                const repairing = lastValidationError && previousResponse !== null;
                const result = await env.AI.run(MODEL, {
                    messages: [
                        {
                            role: "system",
                            content: repairing
                                ? `${instructions}\n\n<revisao>## Correção obrigatória\nA resposta anterior está nos dados abaixo. Erro: ${lastValidationError}. Revise a fórmula inteira para duas porções, mantendo as proporções coerentes entre ingredientes e as etapas correspondentes. Confira cada marcador pelo nome exato da lista, nunca pela posição, e remova nomes repetidos ao redor dele. Não apenas diminua um ingrediente ou troque o nome da unidade. Devolva o JSON completo e respeite todas as demais regras.</revisao>`
                                : instructions,
                        },
                        {
                            role: "user",
                            content: JSON.stringify({
                                porcoes_base: BASE_SERVINGS,
                                produtos: identities,
                                estoque: inventory,
                                modo: generationMode,
                                proximidade: usesReference ? proximity : null,
                                identidade_referencia: usesReference ? referenceIdentityPlan(reference, products, proximity) : null,
                                adaptacoes_mercado: usesReference ? brazilianMarketPlan(reference, products, proximity) : [],
                                referencia: usesReference ? reference : null,
                                ...(repairing ? {
                                    erro_validacao: lastValidationError,
                                    resposta_anterior: previousResponse,
                                } : {}),
                            }),
                        },
                    ],
                    temperature: 0.2,
                    max_tokens: 3500,
                    reasoning_effort: "low",
                });

                const finishReason = result?.choices?.[0]?.finish_reason;
                try {
                    if (finishReason === "length") {
                        throw new Error("Resposta truncada por limite de tokens.");
                    }
                    base = parseRecipe(
                        result,
                        BASE_SERVINGS,
                        products,
                        {
                            mode: generationMode,
                            proximity: usesReference ? proximity : null,
                        }
                    );
                    if (usesReference) base = harmonizeReferenceRatios(base, reference);
                    const adjusted = fitRecipeProportions(base);
                    base = adjusted.recipe;
                    const proportions = adjusted.assessment;
                    if (adjusted.factor < 1) console.log("Chefim: fórmula redimensionada proporcionalmente", { fator: adjusted.factor });
                    if (proportions.errors.length) {
                        throw new Error("Proporções culinárias incoerentes: " + proportions.errors.join("; "));
                    }
                    for (const warning of proportions.warnings) {
                        if (!base.observacoes.includes(warning)) base.observacoes.push(warning);
                    }
                    if (initialMode === "referencia" && !usesReference) {
                        generationDiagnostic("Receita criada diretamente com os ingredientes selecionados, pois não foi possível adaptar a referência com coerência.");
                    }
                    const missingComponents = incompleteSelectedComponents(base);
                    const missingCharacteristic = usesReference ? missingCharacteristicIngredients(base, reference, products, proximity) : [];
                    for (const name of missingCharacteristic) generationDiagnostic(`A adaptação perdeu um componente essencial da referência: ${name}.`);
                    for (const name of missingComponents) {
                        const note = `O uso de ${name} no componente sugerido não teve preparo detalhado. Confira como preparar esse componente antes de executar a receita.`;
                        generationDiagnostic(note);
                    }
                    recipe = scaleRecipe(base, servings, products);
                    if ((missingComponents.length || missingCharacteristic.length) && attempt === 1) {
                        incompleteFallback = { base, recipe, generationMode };
                        lastValidationError = [missingComponents.length && `Componente não preparado para ingrediente selecionado: ${missingComponents.join(", ")}. Inclua uma etapa completa de preparo e aplicação.`, missingCharacteristic.length && `Preserve na lista e no preparo os ingredientes característicos da referência: ${missingCharacteristic.join(", ")}. Inclua-os como adicionais quando necessário. Só use substituição expressamente indicada em identidade_referencia, da mesma função culinária e realmente utilizada no preparo; uma troca de acompanhamento não permite remover a proteína ou o recheio. Uma substituição opcional pode ser sugerida somente nas observações. Mantenha o núcleo e sua técnica, ajustando guarnição, montagem e quantidades.`].filter(Boolean).join(" ");
                        previousResponse = extractText(result).slice(0, 12000);
                        console.warn("Chefim: revisando preparo de componente incompleto");
                        continue;
                    }
                    console.log("Chefim: receita validada", {
                        tentativa: attempt,
                        duracaoMs: Date.now() - startTime,
                    });
                    break;
                } catch (error) {
                    // Não registre o texto completo da resposta: pode conter
                    // nomes de produtos e informações do usuário.
                    console.warn("Chefim: resposta de IA inválida", {
                        tentativa: attempt,
                        motivo: String(error?.message ?? error),
                        finishReason: finishReason ?? "desconhecido",
                        tamanhoResposta: result?.choices?.[0]?.message?.content?.length ?? 0,
                    });
                    lastValidationError = String(error?.message ?? error);
                    try {
                        previousResponse = extractText(result).slice(0, 12000);
                    } catch (_) {
                        previousResponse = null;
                    }
                    if (attempt === 2) {
                        if (incompleteFallback) {
                            ({ base, recipe, generationMode } = incompleteFallback);
                            console.warn("Chefim: revisão indisponível; mantendo receita com componente incompleto.");
                            break;
                        }
                        throw error;
                    }
                    if (usesReference && /não utilizou nenhum ingrediente selecionado/i.test(lastValidationError)) {
                        generationMode = "direta";
                        previousResponse = null;
                        console.log("Chefim: referência descartada; próxima tentativa em modo direto.");
                    }
                }
            }

            console.log(
                "Chefim: receita validada em",
                Date.now() - startTime,
                "ms"
            );

            const result = {
                receita: recipe,
                receita_base: base,
                modelo: MODEL,
                modo: generationMode,
            };
            const debit = await quota(env, auth.userId, access.id, "commit", result);
            if (debit.code === "replay" && debit.result) return json(debit.result);
            if (debit.code !== "ok") throw new Error("Reserva expirada");
            return json({ ...result, remaining: debit.remaining });
        } catch (error) {
            try {
                await quota(env, auth.userId, access.id, "release");
            } catch {
                console.warn("Reserva pendente de expiração automática");
            }
            console.error("Chefim: falha na geração:", error);
            console.error(
                "Tempo até a falha:",
                Date.now() - startTime,
                "ms"
            );

            // Não tente novamente quando o próprio provedor sinaliza limite.
            const providerStatus = Number(error?.status ?? error?.statusCode);
            const providerMessage = String(error?.message ?? "");
            if (providerStatus === 429 || /\b429\b|too many requests|rate limit/i.test(providerMessage)) {
                return json({
                    error: "O serviço de IA atingiu o limite de uso. Aguarde antes de tentar novamente.",
                    codigo: "ai_rate_limit",
                }, 429, { "Retry-After": "60" });
            }

            return json(
                {
                    error: "Não foi possível gerar uma receita válida.",
                },
                502
            );
        }
    },
};
