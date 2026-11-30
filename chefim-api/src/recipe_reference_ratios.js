import { sameIngredientIdentity } from "./recipe_identity.js";
import { translateName } from "./recipe_language.js";
import marketRules from "../../meu_app/assets/mercado_br.json" with { type: "json" };
import { canonicalCulinaryUnit, measureDimension } from "./recipe_units.js";
import { formatCulinaryQuantity, roundCulinaryQuantity } from "./recipe_quantities.js";

function number(value) {
    const text = String(value ?? "").trim().replace(",", ".");
    if (/^\d+(?:\.\d+)?$/u.test(text)) return Number(text);
    const fraction = /^(?:(\d+)\s+)?(\d+)\/(\d+)$/u.exec(text);
    return fraction ? Number(fraction[1] ?? 0) + Number(fraction[2]) / Number(fraction[3]) : NaN;
}

function parseMeasure(value) {
    const text = String(value ?? "").trim().replace(/(\d)½/gu, "$1 1/2").replace(/½/gu, "1/2").replace(/¼/gu, "1/4").replace(/¾/gu, "3/4");
    const match = /^((?:\d+\s+)?\d+\/\d+|\d+(?:[.,]\d+)?)(?:\s*(.*))$/u.exec(text);
    if (!match) return null;
    const amount = number(match[1]);
    let unit = match[2]?.trim() ?? "";
    if (!unit || /^(?:small|medium|large|whole|large size|medium size|pequeno|medio|grande)$/iu.test(unit)) unit = "unidade";
    const dimension = measureDimension(unit);
    if (!Number.isFinite(amount) || amount <= 0 || !dimension) return null;
    return { amount, unit: canonicalCulinaryUnit(unit), dimension: dimension[0], factor: dimension[1] };
}

// A referência desconhece o rendimento em muitos casos. Somente harmonize
// proporções quando várias medidas comparáveis revelarem uma escala comum.
// Nunca utilize quantidades de estoque para definir essa escala.
export function harmonizeReferenceRatios(recipe, reference) {
    if (!reference?.medidas_originais?.length) return recipe;
    const candidates = [];
    for (const [index, item] of recipe.ingredientes.entries()) {
        if (item.funcao !== "estrutural") continue;
        const originals = reference.medidas_originais.filter(entry => sameIngredientIdentity(translateName(entry.nome), item.nome));
        if (originals.length !== 1) continue;
        if (recipe.ingredientes.filter(other => sameIngredientIdentity(other.nome, item.nome)).length !== 1) continue;
        const original = parseMeasure(originals[0].medida);
        const current = number(item.quantidade);
        const dimension = measureDimension(item.unidade);
        if (!original || !dimension || original.dimension !== dimension[0] || !(current > 0)) continue;
        const ratio = current * dimension[1] / (original.amount * original.factor);
        if (Number.isFinite(ratio) && ratio > 0) candidates.push({ index, item, original, dimension, ratio });
    }
    let factor;
    if (Number.isInteger(reference.rendimento_original) && reference.rendimento_original > 0) {
        factor = recipe.porcoes / reference.rendimento_original;
    } else {
        if (candidates.length < 3) return recipe;
        const ordered = candidates.map(candidate => candidate.ratio).sort((a, b) => a - b);
        const middle = Math.floor(ordered.length / 2);
        factor = ordered.length % 2 ? ordered[middle] : (ordered[middle - 1] + ordered[middle]) / 2;
        const agreeing = candidates.filter(candidate => Math.abs(candidate.ratio / factor - 1) <= 0.2);
        if (agreeing.length < Math.max(2, Math.ceil(candidates.length * 0.6))) return recipe;
    }
    const adjusted = new Map();
    for (const candidate of candidates) {
        if (Math.abs(candidate.ratio / factor - 1) <= 0.2) continue;
        const quantity = candidate.original.amount * candidate.original.factor * factor / candidate.dimension[1];
        adjusted.set(candidate.index, { ...candidate.item, quantidade: formatCulinaryQuantity(roundCulinaryQuantity(quantity, candidate.item.unidade), candidate.item.unidade) });
    }
    if (!adjusted.size) return recipe;
    return { ...recipe,
        ingredientes: recipe.ingredientes.map((item, index) => adjusted.get(index) ?? item),
        observacoes: [...recipe.observacoes.filter(note => !/\d+(?:[.,]\d+)?\s*(?:kg|g|ml|l|x[ií]caras?|cups?|colher(?:es)?|unidades?)\b/iu.test(note)),
            "As medidas comparáveis foram ajustadas para preservar a proporção da receita de referência."] };
}

function words(value) {
    return String(value ?? "").normalize("NFD").replace(/\p{M}/gu, "").toLowerCase().replace(/[^a-z0-9]+/gu, " ").trim();
}

// A seleção é uma prioridade, não uma autorização para eliminar funções
// culinárias. Considere também os essenciais informados pelo ranking, mesmo
// quando os produtos selecionados não existem na referência.
function proteinKind(name) {
    const text = words(translateName(name));
    if (/\b(?:caldo|molho|stock|broth|sauce|tempero|gordura|fat|banha|lard)\b/.test(text)) return null;
    if (/\b(?:pork|porco|suin[oa]s?|pernil|bacon|presunto|ham|sausage|linguica)\b/.test(text)) return /\b(?:bacon|presunto|ham|sausage|linguica)\b/.test(text) ? text : "suina";
    if (/\b(?:beef|bovina|bovino|steak|alcatra|patinho|ac[eé]m)\b/.test(text)) return "bovina";
    if (/\b(?:chicken|frango|galinha|turkey|peru)\b/.test(text)) return /\b(?:turkey|peru)\b/.test(text) ? "peru" : "frango";
    if (/\b(?:fish|peixe|salmon|salmao|tuna|atum|cod|bacalhau|tilapia|shrimp|prawns?|camarao|camaroes|squid|lula|tofu|eggs?|ovos?)\b/.test(text)) return text;
    return null;
}

function role(name) {
    if (proteinKind(name)) return "proteina";
    const text = words(translateName(name));
    if (/\b(?:arroz|rice|pao|paes|bread|bun|buns|rolls|batatas?|potatoes?|macarrao|espaguete|pasta|quinoa|mandioca|tapioca|cuscuz|couscous)\b/.test(text) && !/\b(?:farinha|flour|molho|sauce|amido|starch)\b/.test(text)) return "base";
    return null;
}

function sameReferenceFood(first, second) {
    if (sameIngredientIdentity(translateName(first), translateName(second))) return true;
    if (marketRules.some(rule => rule.nomes.some(alias => words(alias) === words(first)) &&
        rule.nomes.some(alias => words(alias) === words(second)))) return true;
    const a = words(translateName(first)), b = words(translateName(second));
    if (a === b || a + "s" === b || a === b + "s") return true;
    // A espécie e a função principal permanecem; não confunda caldo ou bacon
    // com carne suína, nem um molho com o alimento que lhe dá nome.
    const protein = proteinKind(first);
    return Boolean(protein && protein === proteinKind(second) && ["suina", "bovina", "frango", "peru"].includes(protein));
}

export function brazilianMarketPlan(reference, products, proximity = {}) {
    if (!reference?.ingredientes) return [];
    const stocked = [...products.map(p => words(p.nome)), ...(proximity?.availableMarket ?? []).map(words)];
    const method = words(reference.preparo?.join(" "));
    const coldRoll = /\b(?:roll|wrap|fold|enrole|envolva)\w*/.test(method) &&
        !/\b(?:fry|fried|deep fry|bake|frite|asse)\w*/.test(method);
    return reference.ingredientes.flatMap(original => {
        const rule = marketRules.find(r => r.nomes.some(alias => words(alias) === words(original)));
        if (!rule || !rule.alternativa || (rule.rolinho_frio && !coldRoll)) return [];
        if (rule.nomes.some(alias => stocked.some(name => (' ' + name + ' ').includes(' ' + words(alias) + ' ')))) return [];
        if ((' ' + words(reference.nome) + ' ').includes(' ' + words(original) + ' ')) return [];
        return [{ original, alternativa: rule.alternativa, uso: rule.uso }];
    });
}

export function referenceIdentityPlan(reference, products, proximity = {}) {
    if (!reference?.ingredientes?.length) return [];
    const title = ` ${words(reference.nome)} `;
    const essential = proximity?.missing ?? [];
    const market = brazilianMarketPlan(reference, products, proximity);
    const replacements = (proximity?.substitutions ?? []).map(value => value.split(/\s*→\s*/u)).filter(parts => parts.length === 2);
    return reference.ingredientes.flatMap(name => {
        const text = words(translateName(name));
        const required = title.includes(` ${words(name)} `) || essential.some(item => sameReferenceFood(item, name)) || Boolean(proteinKind(name)) || /\b(?:barbecue|barbeque|bbq|pesto|tahini|curry paste|pasta de curry)\b/.test(text);
        // Somente uma troca declarada pelo ranking e realmente escolhida pode
        // substituir o original; não reutilize ingrediente já presente nela.
        const replacement = replacements.find(([original, target]) => sameReferenceFood(original, name) &&
            products.some(product => sameReferenceFood(product.nome, target)) &&
            !reference.ingredientes.some(other => sameReferenceFood(other, target)) &&
            role(name) !== null && role(name) === role(target));
        if (!required && !replacement) return [];
        const local = market.find(entry => entry.original === name);
        return [{ original: name, preservar: translateName(name), substituicao: replacement ? translateName(replacement[1]) : local?.alternativa ?? null }];
    });
}

export function missingCharacteristicIngredients(recipe, reference, products, proximity = {}) {
    return referenceIdentityPlan(reference, products, proximity).filter(entry => !recipe.ingredientes.some(item =>
        sameReferenceFood(item.nome, entry.original) || (entry.substituicao && sameReferenceFood(item.nome, entry.substituicao))))
        .map(entry => entry.preservar);
}
