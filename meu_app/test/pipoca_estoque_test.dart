import 'package:flutter_test/flutter_test.dart';
import 'package:meu_app/main.dart';

void main() {
  test('reconhece a pipoca pelo nome e calcula o saldo correto', () {
    final servico = RecipeIngredientAvailabilityService.instance;

    final produto = Product(
      'Pipoca Para Micro Ondas Manteiga Yoki Pacote 100g',
      null,
      id: 1,
      brand: 'Yoki',
      quantity: 400,
      unit: 'g',
    );
    final despensa = [produto];

    final pipoca = AiRecipeIngredient(
      name: 'Pipoca Para Micro Ondas Manteiga Yoki',
      quantity: '100',
      unit: 'g',
      origin: 'selecionado',
    );
    final manteiga = AiRecipeIngredient(
      name: 'Manteiga',
      quantity: '85',
      unit: 'g',
      origin: 'extra',
    );
    final receita = AiGeneratedRecipe(
      name: 'Receita com pipoca',
      servings: 2,
      ingredients: [pipoca, manteiga],
      steps: const [],
      notes: const [],
    );

    final encontrados = servico.availableIngredients(
      recipe: receita,
      pantryProducts: despensa,
    );
    final faltantes = servico.missingIngredients(
      recipe: receita,
      pantryProducts: despensa,
    );
    final previa = servico.preview(receita, despensa);

    expect(encontrados, [pipoca],
        reason: 'A pipoca cadastrada deve aparecer entre os encontrados.');
    expect(faltantes, [manteiga],
        reason: 'A manteiga pedida separadamente deve continuar faltando.');
    expect(previa.after[produto], 300.0,
        reason: 'Ao usar 100 g dos 400 g, devem sobrar 300 g de pipoca.');
  });
}
