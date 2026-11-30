// Marcadores por nome eliminam a dependência da ordem da lista. Os marcadores
// numéricos antigos continuam aceitos, inclusive em receitas salvas.
import { sameIngredientIdentity } from "./recipe_identity.js";
import { measureDimension } from "./recipe_units.js";

export function ingredientMarkers() {
    return /\{\{\s*([^{}]+?)\s*\}\}/gu;
}

function normalized(value) {
    return String(value ?? "").normalize("NFD").replace(/\p{M}/gu, "")
        .toLowerCase().replace(/[^\p{L}\p{N}]+/gu, " ").trim();
}

export function resolveIngredientIndex(marker, ingredients) {
    const value = marker.trim();
    if (/^\d+$/.test(value)) {
        const index = Number(value) - 1;
        if (Number.isSafeInteger(index) && ingredients[index]) return index;
        throw new Error(`Referência numérica inválida a ingrediente: ${value}.`);
    }
    const match = /^ingrediente\s*:\s*(.+)$/iu.exec(value);
    if (!match) throw new Error("Marcador de ingrediente inválido; use {{ingrediente:Nome exato}}.");
    const name = normalized(match[1]);
    const matches = ingredients.flatMap((item, index) => normalized(item.nome) === name ? [index] : []);
    if (matches.length !== 1) throw new Error(`Marcador de ingrediente inexistente ou ambíguo: ${match[1]}. Use um nome exato e único da lista.`);
    return matches[0];
}

function tokens(text) {
    return [...text.matchAll(/[\p{L}\p{N}]+/gu)].map(match => ({
        value: normalized(match[0]), start: match.index, end: match.index + match[0].length,
    }));
}

const ignored = new Set(["de", "da", "do", "das", "dos", "e", "ou", "para", "com", "em", "a", "o", "os", "as", "um", "uma", "ao", "aos"]);
const preparationWord = /^(?:picad|fatiad|ralad|cortad|triturad|amassad|moid|cozid|descascad|refogad|dourad|desfiad|fresc|sec)[oa]s?$/u;

// Reconhece nomes explícitos imediatamente antes/depois de um marcador,
// sem tentar interpretar o prato inteiro. Nomes completos vencem abreviações.
function boundaryMatch(text, ingredients, side) {
    const words = tokens(text);
    const matches = [];
    for (const [index, item] of ingredients.entries()) {
        const parts = normalized(item.nome).split(" ").filter(Boolean);
        if (!parts.length) continue;
        const aliases = [{ words: parts, exact: true }];
        if (parts.length > 1) {
            for (const part of [parts[0], parts.at(-1)]) {
                if (part.length >= 3 && !ignored.has(part) && !preparationWord.test(part)) aliases.push({ words: [part], exact: false });
            }
        }
        for (const alias of aliases) {
            const selected = side === "prefix" ? words.slice(-alias.words.length) : words.slice(0, alias.words.length);
            if (selected.length !== alias.words.length || selected.some((word, i) => word.value !== alias.words[i])) continue;
            const start = selected[0].start, end = selected.at(-1).end;
            if (side === "prefix" && text.slice(end).trim()) continue;
            if (side === "suffix" && text.slice(0, start).trim()) continue;
            // Não atravesse pontuação entre tokens (ex.: nome de outra etapa).
            if (/[,;.!?\n]/u.test(text.slice(start, end))) continue;
            matches.push({ index, start, end, length: alias.words.length, exact: alias.exact,
                safe: alias.exact || !/\bpara\b/u.test(normalized(item.nome)) });
        }
    }
    matches.sort((a, b) => b.length - a.length || Number(b.exact) - Number(a.exact));
    const winner = matches[0];
    if (!winner) return null;
    const tied = matches.filter(match => match.length === winner.length && match.exact === winner.exact);
    return { indices: [...new Set(tied.map(match => match.index))], start: winner.start, end: winner.end,
        safeIndices: tied.filter(match => match.safe).map(match => match.index) };
}

function prefixWithModifier(text, ingredients) {
    const exact = boundaryMatch(text, ingredients, "prefix");
    if (exact) return { ...exact, modifier: "" };
    const modifier = /\s+((?:picad[oa]s?|fatiad[oa]s?|ralad[oa]s?|cortad[oa]s?|triturad[oa]s?|amassad[oa]s?)\s*)$/iu.exec(text);
    if (!modifier) return null;
    const partial = boundaryMatch(text.slice(0, modifier.index), ingredients, "prefix");
    return partial ? { ...partial, modifier: ` ${modifier[1].trim()}` } : null;
}

function articleStart(text) {
    const match = /(?:^|\s)(?:o|a|os|as|um|uma|uns|umas)\s*$/iu.exec(text);
    return match ? match.index + (match[0].startsWith(" ") ? 1 : 0) : text.length;
}

function canonicalMarker(index, ingredients) {
    const name = ingredients[index].nome;
    // Bases antigas podem ter duas ocorrências com o mesmo nome. Preserve o
    // índice nesse caso; receitas novas devem distinguir os usos na lista.
    const count = ingredients.filter(item => normalized(item.nome) === normalized(name)).length;
    return count === 1 && !/[{}]/u.test(name) ? `{{ingrediente:${name}}}` : `{{${index + 1}}}`;
}

export function normalizePreparationStep(step, ingredients) {
    let result = "", cursor = 0;
    for (const match of step.matchAll(ingredientMarkers())) {
        const marker = match[1];
        const numeric = /^\d+$/.test(marker.trim());
        let index = resolveIngredientIndex(marker, ingredients);
        const markerEnd = match.index + match[0].length;
        const before = step.slice(cursor, match.index);
        const after = step.slice(markerEnd);
        const prefix = prefixWithModifier(before, ingredients);
        const preposition = /^\s+(?:de|da|do|das|dos)\s+/iu.exec(after);
        const suffixOffset = preposition?.[0].length ?? 0;
        const suffix = /^\s+/u.test(after) ? boundaryMatch(after.slice(suffixOffset), ingredients, "suffix") : null;
        const evidence = [prefix, suffix].filter(Boolean);
        if (evidence.length) {
            const possible = evidence.reduce((indices, evidence) => indices.filter(i => evidence.indices.includes(i)), evidence[0].indices);
            if (!possible.includes(index)) {
                // Repare referências numéricas antigas somente com evidência
                // inequívoca. Não adivinhe se dois nomes forem plausíveis.
                if (numeric && possible.length === 1 && evidence.every(item => item.safeIndices.includes(possible[0]))) index = possible[0];
                else if (!numeric) {
                    // Em "aqueça {{ingrediente:cebola}} de azeite", a ação
                    // escrita continua válida sem atribuir a dose da cebola ao azeite.
                    console.warn("Chefim: marcador nominal em conflito; mantido o ingrediente escrito na etapa.", { marcador: marker });
                    result += prefix ? before.trimEnd() : before;
                    cursor = markerEnd;
                    if (!prefix && suffix) cursor += suffixOffset || (after.match(/^\s+/u)?.[0].length ?? 0);
                    continue;
                }
                else throw new Error(`Marcador incompatível com o ingrediente citado no preparo: ${marker}. Use somente {{ingrediente:Nome exato}} sem repetir o nome.`);
            }
        }
        const prefixEnd = prefix && prefix.indices.includes(index) ? prefix.start : before.length;
        const cleanBefore = before.slice(0, prefixEnd);
        result += cleanBefore.slice(0, articleStart(cleanBefore)) + canonicalMarker(index, ingredients) + (prefix?.modifier ?? "");
        cursor = markerEnd + (suffix && suffix.indices.includes(index) ? suffixOffset + suffix.end : 0);
    }
    return result + step.slice(cursor);
}

export function normalizePreparation(steps, ingredients) {
    return steps.map(step => normalizePreparationStep(step, ingredients));
}

// Medidas literais geradas pela IA são convertidas antes de ajustar as
// proporções. Não use a posição da lista para identificar o alimento.
const literalAmount = /(?<![\p{L}\p{N}/.,])(?:\d+\s+\d+\/\d+|\d+\/\d+|\d+(?:[.,]\d+)?|[½¼¾])\s*/gu;
const literalUnit = /^(?:colher(?:es)?\s+de\s+(?:sopa|ch[aá])|x[ií]caras?|cups?|tbsp|tbs|tsp|mililitros?|litros?|gramas?|quilos?|kg|mg|ml|g|l|unidades?|dentes?|folhas?|pitadas?|copos?|latas?|fatias?|peitos?|fil[eé]s?)\b\s*(?:d(?:e|a|o|as|os)\s+)?/iu;
const explicitMeasurement = /(?:colher(?:es)?\s+de\s+(?:sopa|ch[aá])|x[ií]caras?|cups?|tbsp|tbs|tsp|mililitros?|litros?|gramas?|quilos?|kg|mg|ml|g|l)\b/iu;

function literalNumber(value) {
    const text = String(value).trim().replace(",", ".").replace(/½/g, "1/2").replace(/¼/g, "1/4").replace(/¾/g, "3/4");
    const fraction = /^(?:(\d+)\s+)?(\d+)\/(\d+)$/u.exec(text);
    return fraction ? Number(fraction[1] ?? 0) + Number(fraction[2]) / Number(fraction[3]) : Number(text);
}

function sameDose(amount, unit, item) {
    const written = literalNumber(amount), declared = literalNumber(item.quantidade);
    const source = measureDimension(unit?.[0].trim().replace(/\s+d(?:e|a|o|as|os)$/iu, "") || "unidade");
    const target = measureDimension(item.unidade);
    if (source && target && source[0] === target[0]) return Math.abs(written * source[1] - declared * target[1]) < 1e-6;
    return written === declared;
}

export function recoverLiteralMeasures(steps, ingredients) {
    const unresolved = new Set();
    const mentions = new Map();
    const candidates = steps.map((step, stepIndex) => {
        const markers = [...step.matchAll(ingredientMarkers())];
        for (const marker of markers) {
            const index = resolveIngredientIndex(marker[1], ingredients);
            mentions.set(index, (mentions.get(index) ?? 0) + 1);
        }
        const edits = [];
        let cursor = 0;
        for (const amount of step.matchAll(literalAmount)) {
            if (amount.index < cursor || markers.some(m => amount.index >= m.index && amount.index < m.index + m[0].length)) continue;
            const end = amount.index + amount[0].length;
            const unit = literalUnit.exec(step.slice(end));
            // Primeiro tente o nome completo (2 folhas de louro), depois
            // o nome que segue a unidade (2 dentes de alho, 200 g de frango).
            const startPositions = unit ? [end, end + unit[0].length] : [end];
            const matches = [];
            for (const start of startPositions) {
                const following = step.slice(start);
                const existing = /^\{\{\s*([^{}]+?)\s*\}\}/u.exec(following);
                if (unit && existing) {
                    matches.push({ index: resolveIngredientIndex(existing[1], ingredients), end: start + existing[0].length });
                    continue;
                }
                const words = [...following.matchAll(/^[\p{L}\p{M}]+|(?<=\s|-)\p{L}[\p{L}\p{M}]*/gu)];
                if (!words.length || words[0].index !== 0) continue;
                for (const word of words.slice(0, 12)) {
                    const length = word.index + word[0].length;
                    const name = following.slice(0, length);
                    if (!/^[\p{L}\p{M}\s-]+$/u.test(name)) break;
                    for (const [index, item] of ingredients.entries()) {
                        // Permita plural simples de alimentos inteiros, sem
                        // confundir variedades ou derivados.
                        const a = normalized(name), b = normalized(item.nome);
                        const singularFirst = value => value.replace(/^(ovos|folhas|dentes|peitos|fatias|files)\b/u, word => word.replace(/s$/u, ""));
                        if (a === b || (a + "s") === b || a === (b + "s") || singularFirst(a) === singularFirst(b) || sameIngredientIdentity(a, b)) {
                            // Não consuma qualificadores de corte: ficam no texto.
                            if (a !== b && /\b(?:picad[oa]s?|cortad[oa]s?|ralad[oa]s?|fatiad[oa]s?|descascad[oa]s?|em cubos|em rodelas|em fatias)$/u.test(a)) continue;
                            matches.push({ index, end: start + length });
                        }
                    }
                }
            }
            const longest = Math.max(-1, ...matches.map(m => m.end));
            const best = matches.filter(m => m.end === longest);
            const unique = [...new Set(best.map(m => m.index))];
            const before = step.slice(cursor, amount.index);
            const partial = /\b(?:metade|parte|restante|resto|reserve|separe)\b[^.!?;]*$/iu.test(before);
            if (unique.length === 1 && !partial) {
                const index = unique[0];
                const includesMarker = markers.some(m => m.index >= amount.index && m.index < longest);
                edits.push({ start: amount.index, end: longest, index, identical: includesMarker || sameDose(amount[0], unit, ingredients[index]) });
                if (!includesMarker) mentions.set(index, (mentions.get(index) ?? 0) + 1);
                cursor = longest;
            } else if (unique.length || (unit && (explicitMeasurement.test(unit[0]) || /\s+d(?:e|a|o|as|os)\s*$/iu.test(unit[0])))) {
                unresolved.add(stepIndex + 1);
                for (const index of unique) mentions.set(index, (mentions.get(index) ?? 0) + 1);
            }
        }
        return edits;
    });
    const prepared = steps.map((step, stepIndex) => {
        let cursor = 0, result = "";
        for (const edit of candidates[stepIndex]) {
            if (!edit.identical && mentions.get(edit.index) > 1) {
                unresolved.add(stepIndex + 1);
                continue;
            }
            result += step.slice(cursor, edit.start) + canonicalMarker(edit.index, ingredients);
            cursor = edit.end;
        }
        return result + step.slice(cursor);
    });
    return { steps: prepared, unresolved: [...unresolved].sort((a, b) => a - b) };
}

// Se um marcador nominal não identifica medida única, mantenha o ingrediente
// como texto e comunique a lacuna. Não substitua por outro alimento nem
// invente uma quantidade. Marcadores numéricos inválidos continuam estritos.
export function recoverUnresolvedNamedMarkers(steps, ingredients) {
    const missing = new Set();
    const prepared = steps.map(step => step.replace(ingredientMarkers(), (marker, value) => {
        const match = /^ingrediente\s*:\s*(.+)$/iu.exec(value.trim());
        if (!match) return marker;
        const name = match[1].trim();
        const matches = ingredients.filter(item => normalized(item.nome) === normalized(name));
        if (matches.length === 1) return marker;
        // O texto precisa ser um nome recuperável, não um marcador incompleto.
        if (name.length > 200 || !/\p{L}/u.test(name) || /[\r\n{}]/u.test(name)) return marker;
        missing.add(name);
        return name;
    }));
    return { steps: prepared, missing: [...missing] };
}

export function stepReferencesIngredient(step, index, ingredients) {
    return [...step.matchAll(ingredientMarkers())].some(match => resolveIngredientIndex(match[1], ingredients) === index);
}
