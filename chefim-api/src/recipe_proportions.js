import { roundCulinaryQuantity, formatCulinaryQuantity } from "./recipe_quantities.js";
import { volumeFactor } from "./recipe_units.js";

// Heurísticas de plausibilidade da receita inteira, não limites individuais
// de alimentos. São faixas de triagem conservadoras sobre medidas conhecidas,
// não uma estimativa nutricional ou uma garantia de rendimento cozido.
const BANDS = {
    principal: { mass: [450, 600], volume: [500, 900], dry: [120, 160] },
    acompanhamento: { mass: [250, 400], volume: [300, 600], dry: [100, 160] },
    entrada: { mass: [250, 400], volume: [300, 600], dry: [100, 160] },
    sobremesa: { mass: [300, 500], volume: [400, 700], dry: [150, 250] },
    sopa: { mass: [450, 600], volume: [700, 1200], dry: [120, 200] },
    bebida: { mass: [400, 600], volume: [700, 1200], dry: [150, 250] },
    panificacao: { mass: [350, 600], volume: [400, 800], dry: [150, 250] },
    outro: { mass: [450, 600], volume: [600, 1200], dry: [120, 160] },
};

// Fonte única para os limites do prompt e do validador, evitando divergência.
export function proportionLimitsMarkdown(servings) {
    return [
        "| Tipo | Massa estrutural máxima (g) | Líquidos incorporados máximos (ml) | Bases secas hidratáveis máximas (g) |",
        "| --- | ---: | ---: | ---: |",
        ...Object.entries(BANDS).map(([type, limits]) =>
            `| ${type} | ${limits.mass[1] * servings} | ${limits.volume[1] * servings} | ${limits.dry[1] * servings} |`),
    ].join("\n");
}

function number(value) {
    const text = String(value ?? "").trim().replace(",", ".");
    if (/^\d+(?:\.\d+)?$/.test(text)) return Number(text);
    const fraction = /^(?:(\d+)\s+)?(\d+)\/(\d+)$/.exec(text);
    return fraction ? Number(fraction[1] ?? 0) + Number(fraction[2]) / Number(fraction[3]) : NaN;
}

function normalized(value) {
    return String(value ?? "").trim().toLowerCase().normalize("NFD").replace(/\p{M}/gu, "");
}

function bandsFor(recipe) {
    const type = normalized(recipe.tipo_prato);
    return Object.hasOwn(BANDS, type) ? BANDS[type] : BANDS.outro;
}

export function assessRecipeProportions(recipe) {
    const errors = [], warnings = [];
    const servings = recipe.porcoes;
    if (!Number.isInteger(servings) || servings < 1) return { errors, warnings };
    const type = normalized(recipe.tipo_prato);
    const bands = bandsFor(recipe);
    const totals = { mass: 0, volume: 0, dry: 0 };
    let classifiedMass = 0, complementaryMass = 0;

    for (const item of recipe.ingredientes ?? []) {
        // Não contabilize óleo de untar, água de imersão ou ajustes a gosto.
        if (item.funcao !== "estrutural") continue;
        const amount = number(item.quantidade);
        if (!Number.isFinite(amount) || amount <= 0) continue;
        const unit = normalized(item.unidade);
        const mass = /^(g|gr|grs|gramas?)$/.test(unit) ? amount :
            /^(kg|quilos?|quilogramas?)$/.test(unit) ? amount * 1000 :
            /^(mg|miligramas?)$/.test(unit) ? amount / 1000 : 0;
        const liquid = /\b(?:caldo|agua|azeite|oleo|suco|vinagre|leite|vinho|molho)\b/.test(normalized(item.nome)) && !/\b(?:em po|em cubo|em cubos|concentrado seco)\b/.test(normalized(item.nome));
        const volume = /^(ml|mililitros?)$/.test(unit) ? amount :
            /^(l|litros?)$/.test(unit) ? amount * 1000 : liquid ? amount * (volumeFactor(item.unidade) ?? 0) : 0;
        totals.mass += mass;
        totals.volume += volume;
        const role = normalized(item.papel_culinario);
        if (["base_hidratavel", "principal", "complemento", "tempero"].includes(role)) classifiedMass += mass;
        if (["complemento", "tempero"].includes(role)) complementaryMass += mass;
        if (role === "base_hidratavel" &&
            !/^(cozido|pronto|fresco)$/.test(normalized(item.estado))) totals.dry += mass;
    }
    // Um prato principal dominado por complementos pode estar correto (por
    // exemplo um prato com molho abundante). Apenas sinalize quando há dados
    // suficientes para comparar, sem alterar a receita ou pedir outra chamada.
    if (type === "principal" && totals.mass > 0 && classifiedMass / totals.mass >= 0.8 &&
        complementaryMass / totals.mass > 0.7 && complementaryMass / servings > 150) {
        warnings.push("Confira o equilíbrio do prato: a maior parte do peso conhecido está em molhos, guarnições ou temperos.");
    }

    const labels = { mass: "massa estrutural conhecida", volume: "líquidos incorporados", dry: "bases secas hidratáveis" };
    for (const [key, total] of Object.entries(totals)) {
        const perPerson = total / servings;
        const [warning, maximum] = bands[key];
        const unit = key === "volume" ? "ml" : "g";
        const description = `${Math.round(perPerson)} ${unit} por pessoa de ${labels[key]}`;
        if (perPerson > maximum) errors.push(`${description}: limite ${maximum} ${unit} por pessoa; reveja o rendimento e as proporções de todo o prato`);
        else if (perPerson > warning) warnings.push(`Confira o tamanho das porções: a receita prevê ${description}.`);
    }
    return { errors, warnings, totals };
}

const adjustmentNote = "As quantidades da fórmula foram ajustadas proporcionalmente para o rendimento informado, preservando as relações entre os ingredientes.";

// Redimensionamento determinístico da fórmula completa antes de escalonar.
// Os limites são os mesmos da avaliação; as faixas de aviso são o alvo
// quando há excesso para evitar que o máximo seja tratado como porção ideal.
export function fitRecipeProportions(recipe) {
    const initial = assessRecipeProportions(recipe);
    if (!initial.errors.length) return { recipe, factor: 1, assessment: initial };
    const bands = bandsFor(recipe);
    let factor = 1;
    for (const [key, total] of Object.entries(initial.totals)) {
        const [target, maximum] = bands[key];
        if (total > maximum * recipe.porcoes) factor = Math.min(factor, target * recipe.porcoes / total);
    }
    // Não altere medidas fixas de processo nem ajustes sem quantidades.
    const ingredients = recipe.ingredientes.map(item => {
        const amount = number(item.quantidade);
        if (!["estrutural", "ajuste"].includes(item.funcao) || !Number.isFinite(amount) || amount <= 0) return item;
        return { ...item, quantidade: formatCulinaryQuantity(roundCulinaryQuantity(amount * factor, item.unidade), item.unidade) };
    });
    // Quantidades citadas nas observações originais podem ter sido alteradas.
    // Mantenha orientações qualitativas e deixe o estoque ser recalculado.
    const notes = (recipe.observacoes ?? []).filter(note =>
        !/^Confira o tamanho das porções:/u.test(note) &&
        !/\d+(?:[.,]\d+)?\s*(?:kg|g|mg|ml|l|gramas?|quilos?|litros?|unidades?|colher(?:es)?|x[ií]caras?)\b/iu.test(note));
    if (!notes.includes(adjustmentNote)) notes.push(adjustmentNote);
    const adjusted = { ...recipe, ingredientes: ingredients, observacoes: notes };
    return { recipe: adjusted, factor, assessment: assessRecipeProportions(adjusted) };
}
