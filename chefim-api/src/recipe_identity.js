// Equivalências de identidade, não substituições culinárias. Não confunda
// variedades diferentes (batata-doce) nem derivados (molho de tomate).
const VEGETABLES = {
    batata: ["batata", "batatas", "potato", "potatoes"],
    batata_doce: ["batata doce", "batatas doces", "sweet potato", "sweet potatoes"],
    tomate: ["tomate", "tomates", "tomato", "tomatoes"],
    cenoura: ["cenoura", "cenouras", "carrot", "carrots"],
    cebola: ["cebola", "cebolas", "onion", "onions"],
    repolho: ["repolho", "repolhos", "cabbage"],
    abobrinha: ["abobrinha", "abobrinhas", "zucchini", "courgette", "courgettes"],
    abobora: ["abobora", "aboboras", "pumpkin", "pumpkins"],
    berinjela: ["berinjela", "berinjelas", "aubergine", "eggplant"],
    pimentao: ["pimentao", "pimentoes", "bell pepper", "bell peppers"],
    aipo: ["aipo", "salsao", "celery"],
    beterraba: ["beterraba", "beterrabas", "beetroot"],
    brocolis: ["brocolis", "broccoli"],
    couve_flor: ["couve flor", "cauliflower"],
    chuchu: ["chuchu", "chuchus", "chayote"],
    pepino: ["pepino", "pepinos", "cucumber", "cucumbers"],
    alho_poro: ["alho poro", "leek", "leeks"],
};

function basicName(value) {
    return String(value ?? "").normalize("NFD").replace(/\p{M}/gu, "").toLowerCase()
        .replace(/[^\p{L}\p{N}]+/gu, " ").trim();
}

export function ingredientIdentity(value) {
    let name = basicName(value);
    // Esses qualificadores descrevem a preparação, não outra variedade.
    let previous;
    do {
        previous = name;
        name = name.replace(/\s+(?:picad[oa]s?|cortad[oa]s?|ralad[oa]s?|descascad[oa]s?|fatiad[oa]s?|fresc[oa]s?|cru[as]?|em (?:cubos|rodelas|fatias|tiras)|chopped|diced|sliced|peeled|fresh|raw)$/u, "");
    } while (name !== previous);
    return name.trim();
}

export function vegetableKey(value) {
    const name = ingredientIdentity(value);
    return Object.keys(VEGETABLES).find(key => VEGETABLES[key].includes(name)) ?? null;
}

export function sameIngredientIdentity(a, b) {
    const first = ingredientIdentity(a), second = ingredientIdentity(b);
    if (first && first === second) return true;
    const key = vegetableKey(first);
    return key !== null && key === vegetableKey(second);
}
