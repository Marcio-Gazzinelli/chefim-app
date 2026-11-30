function normalized(unit) {
    return String(unit ?? "").trim().toLowerCase().normalize("NFD").replace(/\p{M}/gu, "").replace(/\.$/u, "");
}

const preparationDescriptors = new Map([
    ["sliced", "em fatias"],
    ["chopped", "picado"],
    ["diced", "em cubos"],
    ["minced", "bem picado"],
    ["grated", "ralado"],
]);

export function culinaryPreparationDescriptor(unit) {
    return preparationDescriptors.get(normalized(unit)) ?? null;
}

export function canonicalCulinaryUnit(unit) {
    const name = normalized(unit);
    // "1 sliced" indica uma unidade fatiada; "1 slice" é uma fatia.
    if (preparationDescriptors.has(name)) return "unidade";
    if (/^(?:cup|cups|xicaras?)$/.test(name)) return "xícara";
    if (/^(?:tbsp|tbs|tbsps|tablespoons?|colher(?:es)? de sopa)$/.test(name)) return "colher de sopa";
    if (/^(?:tsp|tsps|teaspoons?|colher(?:es)? de cha)$/.test(name)) return "colher de chá";
    if (/^(?:unit|units|piece|pieces|un|und|unidades?)$/.test(name)) return "unidade";
    if (/^(?:cloves?|dentes?)$/.test(name)) return "dente";
    if (/^(?:leaf|leaves|folhas?)$/.test(name)) return "folha";
    if (/^(?:pinches?|pitadas?)$/.test(name)) return "pitada";
    if (/^(?:slice|slices|fatias?)$/.test(name)) return "fatia";
    if (/^(?:g|gr|grs|grams?|gramas?)$/.test(name)) return "g";
    if (/^(?:kg|kilograms?|quilogramas?|quilos?)$/.test(name)) return "kg";
    if (/^(?:ml|milliliters?|millilitres?|mililitros?)$/.test(name)) return "ml";
    if (/^(?:l|litres?|liters?|litros?)$/.test(name)) return "L";
    return String(unit ?? "").trim();
}

// Conversões de volume, nunca de volume para peso sem densidade conhecida.
// Xícara de referência convencional: 240 ml; colheres: 15 e 5 ml.
export function volumeFactor(unit) {
    return new Map([["ml", 1], ["L", 1000], ["xícara", 240], ["colher de sopa", 15], ["colher de chá", 5]]).get(canonicalCulinaryUnit(unit)) ?? null;
}

export function measureDimension(unit) {
    const value = canonicalCulinaryUnit(unit);
    if (value === "g") return ["mass", 1];
    if (value === "kg") return ["mass", 1000];
    const volume = volumeFactor(value);
    if (volume !== null) return ["volume", volume];
    if (["unidade", "dente", "folha", "fatia", "pitada"].includes(value)) return [value, 1];
    return null;
}
