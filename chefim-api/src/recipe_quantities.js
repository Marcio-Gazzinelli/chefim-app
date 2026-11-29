const decimalFormat = new Intl.NumberFormat("pt-BR", { useGrouping: false, maximumFractionDigits: 12 });

function normalize(unit) {
    return String(unit ?? "").trim().toLowerCase().normalize("NFD").replace(/\p{M}/gu, "");
}

function metricScale(unit) {
    const name = normalize(unit);
    if (/^(?:kg|quilos?|quilogramas?|l|litros?)$/.test(name)) return 1000;
    if (/^(?:g|gr|grs|gramas?|mg|miligramas?|ml|mililitros?)$/.test(name)) return 1;
    return null;
}

function roundSmall(amount) {
    // Preserve medidas inferiores a uma unidade, sem convertê-las em zero.
    const step = Math.pow(10, Math.floor(Math.log10(amount)) - 1);
    return Math.round(amount / step) * step;
}

function commonFraction(amount) {
    const whole = Math.floor(amount);
    for (const denominator of [2, 3, 4, 6, 8]) {
        const numerator = Math.round((amount - whole) * denominator);
        if (numerator > 0 && numerator < denominator && Math.abs(amount - whole - numerator / denominator) < 1e-9) {
            return `${whole ? `${whole} ` : ""}${numerator}/${denominator}`;
        }
    }
    return null;
}

export function roundCulinaryQuantity(amount, unit) {
    if (!Number.isFinite(amount) || amount <= 0) return amount;
    const scale = metricScale(unit);
    if (scale !== null) {
        const smallest = amount * scale;
        return (smallest >= 1 ? Math.round(smallest) : roundSmall(smallest)) / scale;
    }
    if (Number.isInteger(amount) || commonFraction(amount)) return amount;
    // Frações convenientes para medidores e alimentos inteiros. Quantidades
    // muito pequenas mantêm precisão em vez de serem arredondadas a zero.
    if (amount >= 0.25) return Math.round(amount * 4) / 4;
    if (amount >= 0.125) return Math.round(amount * 8) / 8;
    return roundSmall(amount);
}

export function formatCulinaryQuantity(amount, unit) {
    if (metricScale(unit) !== null) return decimalFormat.format(amount);
    return commonFraction(amount) ?? decimalFormat.format(amount);
}
