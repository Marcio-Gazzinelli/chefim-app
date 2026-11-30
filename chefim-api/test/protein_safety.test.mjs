import test from 'node:test';
import assert from 'node:assert/strict';
import { missingProteinCooking } from '../src/recipe_protein_safety.js';
const markers = () => /\{\{(.*?)\}\}/g;
const resolve = (marker, items) => /^\d+$/.test(marker) ? Number(marker)-1 : items.findIndex(x => x.nome === marker.replace(/^ingrediente:\s*/, ''));
const check = (preparo, nome = 'Tilápia') => missingProteinCooking({ ingredientes: [{ nome }, { nome: 'Macarrão Penne' }], preparo }, { markers, resolve });
test('rejeita tilápia cortada e misturada com macarrão cozido', () => {
    assert.deepEqual(check(['Corte {{1}} em cubos.', 'Cozinhe {{2}}.', 'Misture {{1}} e {{2}}.', 'Sirva.']), ['Tilápia']);
});
test('aceita etapa específica de cocção da tilápia', () => {
    assert.deepEqual(check(['Corte {{1}}.', 'Grelhe {{1}} até atingir 63 °C no centro.', 'Misture com {{2}} e sirva.']), []);
});
test('não exige cozinhar novamente peixe explicitamente pronto', () => {
    assert.deepEqual(check(['Misture {{1}} e {{2}}.', 'Sirva.'], 'Atum em conserva'), []);
});
test('não confunde cocção do macarrão com cocção da proteína', () => {
    assert.deepEqual(check(['Cozinhe {{2}} e corte {{1}}.', 'Sirva.']), ['Tilápia']);
});
