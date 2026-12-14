import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meu_app/main.dart';

void main() {
  test('Novas gerações recebem identificadores distintos', () {
    final keys = List.generate(250, (_) => AiRecipeService.newKey());
    expect(keys.toSet().length, 250);
    expect(
      keys.every(
        (k) =>
            RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$').hasMatch(k),
      ),
      isTrue,
    );
  });
  testWidgets('Tabela de planos em tela pequena e tema escuro', (tester) async {
    final plans = [
      for (final (name, n) in [
        ('Básico', 3),
        ('Cozinheiro', 10),
        ('Chefe', 50),
      ])
        {
          'name': name,
          'daily_limit': n,
          'save_recipes': n > 3,
          'shopping_list': n > 3,
          'recipe_scaling': n > 3,
          'show_ads': n == 3,
        },
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: SizedBox(width: 300, child: PlanComparison(plans: plans)),
        ),
      ),
    );
    for (final value in ['Básico', 'Cozinheiro', 'Chefe', '3', '10', '50']) {
      expect(find.text(value), findsOneWidget);
    }
    expect(find.byIcon(Icons.check_circle_outline), findsNWidgets(8));
    expect(find.byIcon(Icons.remove), findsNWidgets(4));
  });
}
