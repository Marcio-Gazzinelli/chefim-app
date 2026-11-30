import { ingredientMarkers, normalizePreparation, recoverLiteralMeasures, resolveIngredientIndex, stepReferencesIngredient } from "./recipe_references.js";
import { roundCulinaryQuantity, formatCulinaryQuantity } from "./recipe_quantities.js";
import { sameIngredientIdentity } from "./recipe_identity.js";

export const BASE_SERVINGS = 2;

const TASTE_QUANTITIES = new Set([
    "a gosto",
    "à gosto",
    "quanto baste",
    "q.b.",
    "qb",
]);

function numericQuantity(value) {
    const text = String(value ?? "").trim().replace(",", ".");
    if (/^\d+(?:\.\d+)?$/.test(text)) return Number(text);
    const fraction = /^(?:(\d+)\s+)?(\d+)\/(\d+)$/.exec(text);
    return fraction
        ? Number(fraction[1] ?? 0) + Number(fraction[2]) / Number(fraction[3])
        : NaN;
}

function isTasteQuantity(value) {
    return TASTE_QUANTITIES.has(
        String(value ?? "").trim().toLowerCase()
    );
}

function ingredientName(name) {
    return String(name ?? "")
        .toLowerCase()
        .normalize("NFD")
        .replace(/\p{M}/gu, "")
        .trim();
}

function isPlainWater(name) {
    return /^agua(?:$| (?:para|do cozimento|de cozimento|quente|fria|gelada|morna|fervente|filtrada|potavel)\b)/.test(name);
}

function standardUnit(unit) {
    const name = ingredientName(unit);
    if (/^(?:g|gr|grs|gramas?)$/.test(name)) return "g";
    if (/^(?:kg|quilos?|quilogramas?)$/.test(name)) return "kg";
    if (/^(?:ml|mililitros?)$/.test(name)) return "ml";
    if (/^(?:l|litros?)$/.test(name)) return "L";
    if (/^(?:un|und|unidades?)$/.test(name)) return "unidade";
    if (/^colher(?:es)? de (?:cha|sopa)$/.test(name)) {
        return name.endsWith("cha") ? "colher de chá" : "colher de sopa";
    }
    if (/^xicaras?$/.test(name)) return "xícara";
    if (/^dentes?$/.test(name)) return "dente";
    if (/^folhas?$/.test(name)) return "folha";
    if (/^pitadas?$/.test(name)) return "pitada";
    if (/^copos?$/.test(name)) return "copo";
    if (/^latas?$/.test(name)) return "lata";
    if (/^fatias?$/.test(name)) return "fatia";
    return String(unit ?? "").trim();
}

function displayUnit(unit, amount) {
    if (Math.abs(amount - 1) < 1e-9) return unit;
    const plurals = new Map([
        ["unidade", "unidades"],
        ["colher de chá", "colheres de chá"],
        ["colher de sopa", "colheres de sopa"],
        ["xícara", "xícaras"],
        ["dente", "dentes"],
        ["folha", "folhas"],
        ["pitada", "pitadas"],
        ["copo", "copos"],
        ["lata", "latas"],
        ["fatia", "fatias"],
    ]);
    return plurals.get(unit) ?? unit;
}

function stockAmountInUnit(product, recipeUnit) {
    const stockUnit = standardUnit(product.unidade);
    const amount = product.quantidade;
    if (product.quantidade_informada === false || typeof amount !== "number" ||
        !Number.isFinite(amount) || amount < 0) return null;
    if (stockUnit === recipeUnit) return amount;
    const factors = { g: ["mass", 1], kg: ["mass", 1000], ml: ["volume", 1], L: ["volume", 1000] };
    const source = factors[stockUnit], target = factors[recipeUnit];
    return source && target && source[0] === target[0]
        ? amount * source[1] / target[1] : null;
}

function measuredAmount(amount, unit) {
    return `${formatCulinaryQuantity(amount, unit)} ${displayUnit(unit, amount)}`;
}

function contextualUnit(name, unit) {
    if (unit === "unidade" && /^folhas? de\b/i.test(name)) return "folha";
    if (unit === "unidade" && /^dentes? de\b/i.test(name)) return "dente";
    return unit;
}

function ingredientLabel(name, unit) {
    if (unit === "folha") return name.replace(/^folhas? de\s+/i, "");
    if (unit === "dente") return name.replace(/^dentes? de\s+/i, "");
    return name;
}

function measuredIngredient(amount, unit, name) {
    return `${measuredAmount(amount, unit)} de ${ingredientLabel(name, unit)}`;
}

function isProportionalFlavor(name) {
    // Compatibilidade com receitas-base antigas: esses itens às vezes eram
    // classificados como "processo", embora façam parte do sabor do prato e
    // precisem acompanhar o rendimento.
    if (/\b(?:para|de) (?:untar|fritar|imersao|cozimento)\b/.test(name)) {
        return false;
    }
    return /\b(?:azeite|oleo|manteiga|margarina|alho|cebola|cebolinha|alho-poro|salsa|salsinha|coentro|manjericao|oregano|tomilho|alecrim|louro|cominho|paprica|acafrao|curry|gengibre|noz moscada|cheiro verde)\b/.test(name);
}

// Canonicaliza formato sem trocar a classificação culinária. Um ingrediente
// estrutural é sempre proporcional, independentemente da flag redundante.
export function normalizeIngredientScaling(item, index) {
    const normalized = { ...item, funcao: ingredientName(item.funcao) };
    if (!["estrutural", "processo", "ajuste"].includes(normalized.funcao)) {
        throw new Error(`Ingrediente ${index + 1}: função inválida; use estrutural, processo ou ajuste.`);
    }
    if (normalized.funcao !== "processo") {
        delete normalized.por_leva;
        return normalized;
    }
    const value = normalized.por_leva;
    if (value == null) normalized.por_leva = false; // compatibilidade com bases anteriores
    else if (typeof value === "boolean") normalized.por_leva = value;
    else if (["string", "number"].includes(typeof value) && ["true", "sim", "1"].includes(ingredientName(value))) normalized.por_leva = true;
    else if (["string", "number"].includes(typeof value) && ["false", "nao", "0"].includes(ingredientName(value))) normalized.por_leva = false;
    else throw new Error(`Ingrediente ${index + 1}: por_leva inválido para processo; use true ou false.`);
    return normalized;
}

function scalingMode(item, normalizedName, index) {
    const { funcao, por_leva } = item;

    if (isTasteQuantity(item.quantidade)) return "a_gosto";
    if (funcao === "estrutural") return "proporcional";

    // Um ajuste com medida numérica é uma base de sabor, não um acerto final.
    // Ele acompanha as porções; sal e pimenta de finalização continuam a gosto.
    if (funcao === "ajuste") return "proporcional";
    if (por_leva) return "por_leva";
    if (isProportionalFlavor(normalizedName)) return "proporcional";
    return "uso_unico";
}

function lowercaseFirst(text) {
    return text.length ? text[0].toLocaleLowerCase("pt-BR") + text.slice(1) : text;
}

function batchReference(entry, plan) {
    const { nome, mode, baseAmount, unit, total, fullAmount, finalAmount } = entry;
    if (mode === "a_gosto") return `${nome} a gosto em cada leva`;
    if (mode === "uso_unico") {
        return `${measuredIngredient(total, unit, nome)} no total`;
    }
    if (mode === "por_leva") {
        return `${measuredIngredient(baseAmount, unit, nome)} por leva`;
    }

    const fullReference = measuredIngredient(fullAmount, unit, nome);
    if (!plan.remainder) {
        return `a porção de ${fullReference} reservada para cada leva`;
    }
    return `a porção de ${fullReference} reservada para cada leva completa ` +
        `(${measuredIngredient(finalAmount, unit, nome)} na última leva)`;
}

function regularReference(entry) {
    if (entry.mode === "a_gosto") return `${entry.nome} a gosto`;
    return measuredIngredient(entry.total, entry.unit, entry.nome);
}

function renderStep(step, entries, plan) {
    const placeholder = ingredientMarkers();
    let rendered = "";
    let cursor = 0;
    const referencedModes = new Set();
    placeholder.lastIndex = 0;
    for (let match = placeholder.exec(step); match; match = placeholder.exec(step)) {
        const index = resolveIngredientIndex(match[1], entries);
        const entry = entries[index];
        if (!entry) throw new Error("Referência inválida a ingrediente no preparo.");

        rendered += step.slice(cursor, match.index);
        rendered += plan.batches > 1
            ? batchReference(entry, plan)
            : regularReference(entry);
        referencedModes.add(entry.mode);

        // O marcador de ajuste já inclui "a gosto"; remova a repetição
        // escrita pela IA imediatamente após ele, inclusive em levas.
        const repeatedTaste = entry.mode === "a_gosto" ? /^(?:\s+a\s+gosto\b)+/iu.exec(step.slice(placeholder.lastIndex)) : null;
        cursor = placeholder.lastIndex + (repeatedTaste?.[0].length ?? 0);
    }
    rendered += step.slice(cursor);
    rendered = rendered.replace(/\ba\s+gosto(?:\s+a\s+gosto\b)+/giu, "a gosto");

    if (/\{[{}]?|[{}]?\}/.test(rendered)) {
        throw new Error("Referência malformada a ingrediente no preparo.");
    }
    if (plan.batches > 1) {
        const hasSingleUse = referencedModes.has("uso_unico");
        const hasBatchUse = [...referencedModes]
            .some(mode => mode !== "uso_unico");
        if (hasSingleUse && hasBatchUse) {
            throw new Error(
                "Separe o ingrediente de uso único dos ingredientes usados por leva."
            );
        }
        if (hasSingleUse) {
            rendered = `Uma única vez, ${lowercaseFirst(rendered.trim())}`;
        } else if (!/^\s*(?:em|para) cada leva\b/i.test(rendered)) {
            rendered = `Para cada leva, ${lowercaseFirst(rendered.trim())}`;
        }
    }
    return rendered;
}

function batchIntroduction(plan, hasTasteAdjustments) {
    const fullDescription = plan.fullBatches === 1
        ? `1 leva de ${plan.capacity} porções`
        : `${plan.fullBatches} levas de ${plan.capacity} porções`;
    const split = plan.remainder
        ? `${fullDescription} e 1 leva final de ${plan.remainder} ` +
            `${plan.remainder === 1 ? "porção" : "porções"}`
        : fullDescription;
    const tasteRule = hasTasteAdjustments
        ? " Ajuste separadamente, em cada leva, os ingredientes indicados como a gosto."
        : "";
    return `Antes de começar, organize o preparo em ${plan.batches} levas: ${split}. ` +
        "Separe as quantidades indicadas e execute com uma leva por vez todas as " +
        "etapas marcadas como 'Para cada leva'; não use de uma só vez os totais " +
        "mostrados na lista. Uma etapa marcada como 'Uma única vez' não deve ser repetida." +
        tasteRule;
}

function renderSteps(steps, entries, plan) {
    const rendered = steps.map(step => renderStep(step, entries, plan));
    if (plan.batches <= 1) return rendered;

    const introduction = batchIntroduction(
        plan,
        entries.some(entry => entry.mode === "a_gosto")
    );
    if (rendered.length < 6) return [introduction, ...rendered];
    rendered[0] = `${introduction} Em seguida, ${lowercaseFirst(rendered[0])}`;
    return rendered;
}

export function scaleRecipe(base, servings, products) {
    const capacity = base.porcoes_por_leva;
    if (!Number.isInteger(capacity) || capacity < BASE_SERVINGS || capacity > 50) {
        throw new Error("porcoes_por_leva deve ser um inteiro de 2 a 50.");
    }

    const fullBatches = Math.floor(servings / capacity);
    const remainder = servings % capacity;
    const batches = fullBatches + (remainder ? 1 : 0);
    const plan = { capacity, fullBatches, remainder, batches };
    const notes = [...base.observacoes];

    const entries = base.ingredientes.map((rawItem, index) => {
        const item = normalizeIngredientScaling(rawItem, index);
        const { nome, origem } = item;
        const normalizedName = ingredientName(nome);
        const finishingSalt = /^sal(?: marinho| fino| refinado| grosso| rosa| kosher)?$/.test(normalizedName);
        const inferredMode = scalingMode(item, normalizedName, index);
        const mode = finishingSalt
            ? "a_gosto"
            : inferredMode;

        if (item.funcao === "ajuste" &&
            /\b(frango|galinha|macarrao|arroz|ovos?|carne|peixe)\b/.test(normalizedName)) {
            throw new Error(`Ingrediente ${index + 1}: principal exige quantidade e unidade.`);
        }

        if (mode === "a_gosto") {
            return {
                nome,
                origem,
                mode,
                baseAmount: NaN,
                total: NaN,
                unit: "",
                output: { nome, origem, quantidade: "a gosto", unidade: "" },
            };
        }

        const unit = contextualUnit(nome, standardUnit(item.unidade));
        const originalAmount = numericQuantity(item.quantidade);
        const baseAmount = mode === "por_leva" ? roundCulinaryQuantity(originalAmount, unit) : originalAmount;
        const factor = mode === "proporcional"
            ? servings / BASE_SERVINGS
            : mode === "por_leva"
                ? batches
                : 1;
        const fullAmount = mode === "proporcional" ? roundCulinaryQuantity(baseAmount * capacity / BASE_SERVINGS, unit) : null;
        const finalAmount = mode === "proporcional" && remainder ? roundCulinaryQuantity(baseAmount * remainder / BASE_SERVINGS, unit) : 0;
        // O total exibido é a soma das doses mostradas para cada leva.
        const total = mode === "proporcional" && batches > 1
            ? fullAmount * fullBatches + finalAmount
            : mode === "por_leva" ? baseAmount * batches
            : roundCulinaryQuantity(baseAmount * factor, unit);
        if (!Number.isFinite(total) || total <= 0 || !unit) {
            throw new Error(`Ingrediente ${index + 1}: informe quantidade positiva e unidade.`);
        }

        const quantity = formatCulinaryQuantity(total, unit);
        if (mode === "proporcional" && /^(?:unidade|ovos?)$/i.test(unit) &&
            /\bovos?\b/i.test(nome) && !Number.isInteger(total)) {
            notes.push(`Para medir ${quantity} de ${nome.toLowerCase()}, bata o ovo que será dividido e use a fração indicada.`);
        }

        const product = products.find(({ nome: productName, unidade: stockUnit }) =>
            origem === "selecionado" &&
            sameIngredientIdentity(productName, nome) &&
            typeof stockUnit === "string"
        );
        const stock = product ? stockAmountInUnit(product, unit) : null;
        if (!isPlainWater(normalizedName) && stock !== null && total - stock > 1e-9) {
            const missing = total - stock;
            notes.push(`Para ${nome}, a receita pede ${measuredAmount(roundCulinaryQuantity(missing, unit), unit)} além do estoque informado.`);
        }

        return {
            nome,
            origem,
            mode,
            baseAmount,
            fullAmount,
            finalAmount,
            total,
            unit,
            output: {
                nome,
                origem,
                quantidade: quantity,
                unidade: displayUnit(unit, total),
            },
        };
    });

    if (batches > 1) {
        const split = remainder
            ? `${fullBatches} de ${capacity} porções e a última de ${remainder}`
            : `${batches} de ${capacity} porções`;
        notes.push(`Prepare em ${batches} levas (${split}). Use somente a quantidade reservada para a leva em execução; os totais da lista não devem ser despejados de uma só vez.`);
    }

    const recovered = recoverLiteralMeasures(base.preparo, base.ingredientes);
    const normalizedSteps = normalizePreparation(recovered.steps, base.ingredientes);
    if (recovered.unresolved.length) {
        const note = `Confira as medidas escritas diretamente nas etapas ${recovered.unresolved.join(", ")}: não foi possível associá-las inequivocamente à lista ou determinar se são doses parciais. Elas não foram redimensionadas.`;
        if (!notes.includes(note)) notes.push(note);
    }
    const steps = renderSteps(normalizedSteps, entries, plan);
    const visibleIngredients = entries.filter((entry, index) => {
        const isWater = isPlainWater(ingredientName(entry.nome));
        if (!isWater) return true;

        // Água avulsa aparece no preparo, inclusive quando compõe a massa.
        const reference = `{{ingrediente:${entry.nome}}}`;
        const alreadyShown = normalizedSteps.some(step => stepReferencesIngredient(step, index, base.ingredientes));
        if (!alreadyShown && base.ingredientes[index].funcao === "estrutural") {
            throw new Error(`Use ${reference} no preparo para a medida da água incorporada.`);
        }
        return false;
    }).map(entry => entry.output);
    if (!visibleIngredients.length) {
        throw new Error("A receita precisa de ingredientes além da água.");
    }

    return {
        nome: base.nome,
        porcoes: servings,
        ...(Number.isFinite(base.calorias_totais_estimadas) && base.calorias_totais_estimadas > 0 ? {
            calorias_totais_estimadas: Math.round(base.calorias_totais_estimadas * servings / BASE_SERVINGS),
            calorias_por_porcao: Math.round(base.calorias_totais_estimadas / BASE_SERVINGS),
        } : {}),
        ingredientes: visibleIngredients,
        preparo: steps,
        observacoes: notes,
    };
}
