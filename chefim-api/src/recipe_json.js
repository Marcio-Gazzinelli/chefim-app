// Reparo limitado a pontuação entre tokens JSON completos. Não altera o
// conteúdo das strings nem inventa campos, valores ou fechamentos ausentes.
function repairSeparators(source) {
    const lexer = /\s+|"(?:\\.|[^"\\])*"|-?(?:0|[1-9]\d*)(?:\.\d+)?(?:[eE][+-]?\d+)?|true|false|null|[{}\[\],:]/gy;
    const tokens = [];
    let offset = 0;
    while (offset < source.length) {
        lexer.lastIndex = offset;
        const match = lexer.exec(source);
        if (!match) throw new SyntaxError("JSON contém token incompleto ou inválido.");
        offset = lexer.lastIndex;
        if (!/^\s+$/u.test(match[0])) tokens.push(match[0]);
    }
    const completeValue = token => token !== undefined && /^["\d-]|^(?:true|false|null|\]|\})$/u.test(token);
    const startsValue = token => /^["\d-]|^(?:true|false|null|\[|\{)$/u.test(token);
    const output = [];
    for (const token of tokens) {
        const previous = output.at(-1);
        if ((token === "]" || token === "}") && previous === ",") output.pop();
        // Não separe tokens numéricos ou literais adjacentes: um número com
        // sintaxe incorreta não deve se transformar em dois valores válidos.
        else if (completeValue(previous) && startsValue(token) &&
            (/^["\]}]/u.test(previous) || /^["\[{]/u.test(token))) output.push(",");
        output.push(token);
    }
    return output.join("");
}

export function parseRecipeJson(source) {
    try { return { value: JSON.parse(source), repaired: false }; } catch (originalError) {
        const start = source.indexOf("{");
        const end = source.lastIndexOf("}");
        if (start < 0 || end <= start) throw new Error("JSON ausente ou incompleto.");
        const candidate = source.slice(start, end + 1);
        try { return { value: JSON.parse(candidate), repaired: false }; } catch (_) {
            try { return { value: JSON.parse(repairSeparators(candidate)), repaired: true }; }
            catch { throw originalError; }
        }
    }
}
