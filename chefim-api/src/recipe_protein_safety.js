// Verificação conservadora de cocção, independente do texto de instruções da IA.
// Não substitui a avaliação culinária nem garante segurança microbiológica.
const normalize = value => String(value ?? '').normalize('NFD').replace(/\p{M}/gu, '').toLowerCase();
const protein = /\b(?:tilapia|peixe|salmao|atum|merluza|sardinha|bacalhau|pescada|file de peixe|frango|galinha|peru|carne|bife|patinho|alcatra|picanha|costela|lombo|porco|suino|camarao|lula|polvo|linguica|fish|chicken|beef|pork|shrimp|salmon|tuna)\b/;
const derivative = /\b(?:caldo|extrato|molho|tempero|sabor|farinha|oleo)\b/;
const ready = /\b(?:cozid[oa]s?|assad[oa]s?|grelhad[oa]s?|enlatad[oa]s?|em conserva|defumad[oa]s? a quente|canned|cooked)\b/;
const cook = /\b(?:cozinhe|cozinhar|cozinhando|grelhe|grelhar|asse|assar|frite|fritar|refogue|refogar|salteie|saltear|ferva|ferver|ensope|ensopar|leve ao forno|deixe cozinhar|cook|grill|bake|fry|roast)\b/;
const finish = /\b(?:sirva|servir|refrigere|refrigerar|leve a geladeira|decore|consuma)\b/;
const negative = /\b(?:nao|sem|evite)\s+(?:\w+\s+){0,2}(?:cozinh\w*|grelh\w*|ass\w*|frit\w*)\b/;

export function missingProteinCooking(recipe, { markers, resolve }) {
    const steps = recipe.preparo ?? [];
    return (recipe.ingredientes ?? []).filter((item, index) => {
        const name = normalize(item.nome);
        if (!protein.test(name) || derivative.test(name) || ready.test(name)) return false;
        // Não confie somente no estado declarado pela IA: ela pode marcar
        // peixe cru como pronto. Exija cocção salvo nome explicitamente pronto.
        const keywords = name.match(new RegExp(protein.source, 'g')) ?? [];
        for (const step of steps) {
            // Separe ações independentes, inclusive a cocção de outro alimento.
            const clauses = step.split(/(?:[.;!?\n]|,|\s+e\s+(?=(?:cozinhe|grelhe|asse|frite|corte|misture|adicione|sirva|reserve|escorra)\b))/iu);
            for (const clause of clauses) {
                const refs = [...clause.matchAll(markers())].map(m => resolve(m[1], recipe.ingredientes));
                const plain = normalize(clause.replace(markers(), ' '));
                const mentions = refs.includes(index) || keywords.some(k => new RegExp(`\\b${k}\\b`).test(plain));
                if (finish.test(plain) && mentions && !cook.test(plain)) return true;
                if (mentions && cook.test(plain) && !negative.test(plain)) return false;
            }
        }
        return true;
    }).map(item => item.nome);
}
