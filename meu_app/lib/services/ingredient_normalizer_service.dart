part of '../main.dart';

class NormalizedIngredient {
  const NormalizedIngredient({
    required this.key,
    required this.name,
    required this.searchTerms,
  });
  final String key;
  final String name;
  final List<String> searchTerms;
}

class IdentifiedIngredient {
  const IdentifiedIngredient({
    required this.originalName,
    required this.category,
    this.varietyKey,
    this.varietyName,
  });
  final String originalName;
  final NormalizedIngredient category;
  final String? varietyKey;
  final String? varietyName;
  String get categoryKey => category.key;
  String get categoryName => category.name;
  bool get hasVariety => varietyKey != null;
}

class IngredientVariety {
  const IngredientVariety({
    required this.key,
    required this.name,
    required this.aliases,
    required this.searchTerms,
  });
  final String key;
  final String name;
  final List<String> aliases;
  final List<String> searchTerms;
}

enum IngredientMatchType {
  exact,
  differentVariety,
  sameCategory,
  incompatible,
  unknown,
}

class IngredientMatch {
  const IngredientMatch({
    required this.type,
    this.pantryIngredient,
    this.recipeIngredient,
  });
  final IngredientMatchType type;
  final IdentifiedIngredient? pantryIngredient;
  final IdentifiedIngredient? recipeIngredient;
  bool get isCompatible =>
      type == IngredientMatchType.exact ||
      type == IngredientMatchType.differentVariety ||
      type == IngredientMatchType.sameCategory;
  bool get requiresAdaptation => type == IngredientMatchType.differentVariety;
}

class IngredientNormalizerService {
  IngredientNormalizerService._();
  static final instance = IngredientNormalizerService._();

  // Termos em inglês usados para pesquisar referências na TheMealDB.
  // O nome original do produto permanece preservado nos dados enviados à IA.
  static const List<NormalizedIngredient> _ingredients = [
    NormalizedIngredient(key: 'farinha', name: 'Farinha', searchTerms: []),
    NormalizedIngredient(key: 'carne', name: 'Carne', searchTerms: []),
    NormalizedIngredient(
      key: 'tomate',
      name: 'Tomate',
      searchTerms: ['tomato', 'tomatoes'],
    ),
    NormalizedIngredient(
      key: 'creme_de_leite',
      name: 'Creme de leite',
      searchTerms: [
        'double cream',
        'heavy cream',
        'single cream',
        'cream',
        'whipping cream',
      ],
    ),
    NormalizedIngredient(
      key: 'macarrao',
      name: 'Macarrão',
      searchTerms: [
        'spaghetti',
        'fettuccine',
        'macaroni',
        'penne',
        'fusilli',
        'linguine',
        'tagliatelle',
        'rigatoni',
        'farfalle',
        'pasta',
      ],
    ),
    NormalizedIngredient(
      key: 'frango',
      name: 'Frango',
      searchTerms: [
        'chicken',
        'chicken breast',
        'chicken thighs',
        'chicken legs',
      ],
    ),
    NormalizedIngredient(
      key: 'arroz',
      name: 'Arroz',
      searchTerms: ['rice', 'white rice', 'basmati rice', 'long grain rice'],
    ),
    NormalizedIngredient(
      key: 'batata',
      name: 'Batata',
      searchTerms: ['potatoes', 'potato'],
    ),
    NormalizedIngredient(
      key: 'batata_doce',
      name: 'Batata-doce',
      searchTerms: ['sweet potato', 'sweet potatoes'],
    ),
    NormalizedIngredient(
      key: 'cebola',
      name: 'Cebola',
      searchTerms: ['onion', 'onions', 'red onion'],
    ),
    NormalizedIngredient(
      key: 'alho',
      name: 'Alho',
      searchTerms: ['garlic', 'garlic cloves'],
    ),
    NormalizedIngredient(
      key: 'leite',
      name: 'Leite',
      searchTerms: ['milk', 'whole milk'],
    ),
    NormalizedIngredient(
      key: 'leite_condensado',
      name: 'Leite condensado',
      searchTerms: ['condensed milk', 'sweetened condensed milk'],
    ),
    NormalizedIngredient(
      key: 'leite_coco',
      name: 'Leite de coco',
      searchTerms: ['coconut milk'],
    ),
    NormalizedIngredient(
      key: 'leite_po',
      name: 'Leite em pó',
      searchTerms: ['milk powder', 'powdered milk'],
    ),
    NormalizedIngredient(
      key: 'queijo',
      name: 'Queijo',
      searchTerms: [
        'cheese',
        'cheddar cheese',
        'parmesan',
        'mozzarella',
        'feta cheese',
      ],
    ),
    NormalizedIngredient(
      key: 'cream_cheese',
      name: 'Cream cheese',
      searchTerms: ['cream cheese'],
    ),
    NormalizedIngredient(
      key: 'requeijao',
      name: 'Requeijão',
      searchTerms: ['cream cheese', 'soft cheese'],
    ),
    NormalizedIngredient(
      key: 'iogurte',
      name: 'Iogurte',
      searchTerms: ['yogurt', 'yoghurt', 'greek yogurt'],
    ),
    NormalizedIngredient(key: 'ovo', name: 'Ovo', searchTerms: ['eggs', 'egg']),
    NormalizedIngredient(
      key: 'carne_bovina',
      name: 'Carne bovina',
      searchTerms: ['beef', 'minced beef', 'ground beef', 'beef steak'],
    ),
    NormalizedIngredient(
      key: 'carne_suina',
      name: 'Carne suína',
      searchTerms: ['pork', 'pork chops', 'pork shoulder'],
    ),
    NormalizedIngredient(
      key: 'bacon',
      name: 'Bacon',
      searchTerms: ['bacon', 'pancetta'],
    ),
    NormalizedIngredient(
      key: 'linguica',
      name: 'Linguiça',
      searchTerms: ['sausage', 'sausages', 'chorizo'],
    ),
    NormalizedIngredient(
      key: 'presunto',
      name: 'Presunto',
      searchTerms: ['ham', 'cooked ham'],
    ),
    NormalizedIngredient(
      key: 'peixe',
      name: 'Peixe',
      searchTerms: ['fish', 'white fish', 'cod', 'salmon', 'tuna'],
    ),
    NormalizedIngredient(
      key: 'camarao',
      name: 'Camarão',
      searchTerms: ['prawns', 'shrimp', 'king prawns'],
    ),
    NormalizedIngredient(key: 'lula', name: 'Lula', searchTerms: ['squid']),
    NormalizedIngredient(
      key: 'cenoura',
      name: 'Cenoura',
      searchTerms: ['carrots', 'carrot'],
    ),
    NormalizedIngredient(
      key: 'feijao',
      name: 'Feijão',
      searchTerms: ['beans', 'black beans', 'kidney beans'],
    ),
    NormalizedIngredient(
      key: 'grao_bico',
      name: 'Grão-de-bico',
      searchTerms: ['chickpeas', 'chickpea'],
    ),
    NormalizedIngredient(
      key: 'lentilha',
      name: 'Lentilha',
      searchTerms: ['lentils', 'lentil'],
    ),
    NormalizedIngredient(
      key: 'ervilha',
      name: 'Ervilha',
      searchTerms: ['peas', 'garden peas', 'frozen peas'],
    ),
    NormalizedIngredient(
      key: 'milho',
      name: 'Milho',
      searchTerms: ['sweetcorn', 'corn'],
    ),
    NormalizedIngredient(
      key: 'manteiga',
      name: 'Manteiga',
      searchTerms: ['butter', 'unsalted butter'],
    ),
    NormalizedIngredient(
      key: 'margarina',
      name: 'Margarina',
      searchTerms: ['margarine'],
    ),
    NormalizedIngredient(
      key: 'farinha_trigo',
      name: 'Farinha de trigo',
      searchTerms: ['flour', 'plain flour', 'wheat flour'],
    ),
    NormalizedIngredient(
      key: 'farinha_milho',
      name: 'Farinha de milho',
      searchTerms: ['cornmeal', 'corn flour', 'polenta'],
    ),
    NormalizedIngredient(
      key: 'farinha_mandioca',
      name: 'Farinha de mandioca',
      searchTerms: ['cassava flour', 'manioc flour'],
    ),
    NormalizedIngredient(
      key: 'farinha_arroz',
      name: 'Farinha de arroz',
      searchTerms: ['rice flour'],
    ),
    NormalizedIngredient(
      key: 'farinha_aveia',
      name: 'Farinha de aveia',
      searchTerms: ['oat flour'],
    ),
    NormalizedIngredient(
      key: 'farinha_amendoa',
      name: 'Farinha de amêndoa',
      searchTerms: ['almond flour', 'ground almonds'],
    ),
    NormalizedIngredient(
      key: 'amido_milho',
      name: 'Amido de milho',
      searchTerms: ['corn starch', 'cornstarch'],
    ),
    NormalizedIngredient(
      key: 'aveia',
      name: 'Aveia',
      searchTerms: ['oats', 'rolled oats', 'oatmeal'],
    ),
    NormalizedIngredient(
      key: 'acucar',
      name: 'Açúcar',
      searchTerms: ['sugar', 'caster sugar'],
    ),
    NormalizedIngredient(
      key: 'acucar_mascavo',
      name: 'Açúcar mascavo',
      searchTerms: ['brown sugar', 'dark brown sugar'],
    ),
    NormalizedIngredient(
      key: 'chocolate',
      name: 'Chocolate',
      searchTerms: ['chocolate', 'plain chocolate'],
    ),
    NormalizedIngredient(
      key: 'cacau',
      name: 'Cacau em pó',
      searchTerms: ['cocoa powder', 'cocoa'],
    ),
    NormalizedIngredient(
      key: 'fermento_quimico',
      name: 'Fermento químico',
      searchTerms: ['baking powder'],
    ),
    NormalizedIngredient(
      key: 'fermento_biologico',
      name: 'Fermento biológico',
      searchTerms: ['yeast', 'dry yeast'],
    ),
    NormalizedIngredient(
      key: 'fermento_generico',
      name: 'Fermento (tipo não informado)',
      searchTerms: ['baking powder', 'yeast'],
    ),
    NormalizedIngredient(
      key: 'bicarbonato',
      name: 'Bicarbonato de sódio',
      searchTerms: ['bicarbonate of soda', 'baking soda'],
    ),
    NormalizedIngredient(
      key: 'baunilha',
      name: 'Baunilha',
      searchTerms: ['vanilla', 'vanilla extract', 'vanilla essence'],
    ),
    NormalizedIngredient(key: 'mel', name: 'Mel', searchTerms: ['honey']),
    NormalizedIngredient(
      key: 'geleia',
      name: 'Geleia',
      searchTerms: ['jam', 'strawberry jam', 'raspberry jam'],
    ),
    NormalizedIngredient(
      key: 'doce_leite',
      name: 'Doce de leite',
      searchTerms: ['dulce de leche'],
    ),
    NormalizedIngredient(
      key: 'coco_ralado',
      name: 'Coco ralado',
      searchTerms: ['desiccated coconut', 'shredded coconut', 'coconut'],
    ),
    NormalizedIngredient(key: 'coco', name: 'Coco', searchTerms: ['coconut']),
    NormalizedIngredient(
      key: 'morango',
      name: 'Morango',
      searchTerms: ['strawberries', 'strawberry'],
    ),
    NormalizedIngredient(
      key: 'banana',
      name: 'Banana',
      searchTerms: ['banana', 'bananas'],
    ),
    NormalizedIngredient(
      key: 'maca',
      name: 'Maçã',
      searchTerms: ['apple', 'apples'],
    ),
    NormalizedIngredient(
      key: 'pera',
      name: 'Pera',
      searchTerms: ['pear', 'pears'],
    ),
    NormalizedIngredient(
      key: 'laranja',
      name: 'Laranja',
      searchTerms: ['orange', 'oranges'],
    ),
    NormalizedIngredient(
      key: 'limao',
      name: 'Limão',
      searchTerms: ['lemon', 'lime', 'lemons'],
    ),
    NormalizedIngredient(
      key: 'abacaxi',
      name: 'Abacaxi',
      searchTerms: ['pineapple'],
    ),
    NormalizedIngredient(key: 'manga', name: 'Manga', searchTerms: ['mango']),
    NormalizedIngredient(
      key: 'uva',
      name: 'Uva',
      searchTerms: ['grapes', 'grape'],
    ),
    NormalizedIngredient(
      key: 'maracuja',
      name: 'Maracujá',
      searchTerms: ['passion fruit'],
    ),
    NormalizedIngredient(
      key: 'abacate',
      name: 'Abacate',
      searchTerms: ['avocado'],
    ),
    NormalizedIngredient(
      key: 'pessego',
      name: 'Pêssego',
      searchTerms: ['peach', 'peaches'],
    ),
    NormalizedIngredient(
      key: 'ameixa',
      name: 'Ameixa',
      searchTerms: ['plum', 'plums'],
    ),
    NormalizedIngredient(
      key: 'melancia',
      name: 'Melancia',
      searchTerms: ['watermelon'],
    ),
    NormalizedIngredient(
      key: 'melao',
      name: 'Melão',
      searchTerms: ['melon', 'cantaloupe'],
    ),
    NormalizedIngredient(key: 'goiaba', name: 'Goiaba', searchTerms: ['guava']),
    NormalizedIngredient(key: 'mamão', name: 'Mamão', searchTerms: ['papaya']),
    NormalizedIngredient(
      key: 'framboesa',
      name: 'Framboesa',
      searchTerms: ['raspberries', 'raspberry'],
    ),
    NormalizedIngredient(
      key: 'mirtilo',
      name: 'Mirtilo',
      searchTerms: ['blueberries', 'blueberry'],
    ),
    NormalizedIngredient(
      key: 'amendoim',
      name: 'Amendoim',
      searchTerms: ['peanuts', 'peanut'],
    ),
    NormalizedIngredient(
      key: 'pasta_amendoim',
      name: 'Pasta de amendoim',
      searchTerms: ['peanut butter'],
    ),
    NormalizedIngredient(
      key: 'castanha_caju',
      name: 'Castanha de caju',
      searchTerms: ['cashew nuts', 'cashews'],
    ),
    NormalizedIngredient(
      key: 'castanha_para',
      name: 'Castanha-do-pará',
      searchTerms: ['brazil nuts'],
    ),
    NormalizedIngredient(
      key: 'nozes',
      name: 'Nozes',
      searchTerms: ['walnuts', 'walnut'],
    ),
    NormalizedIngredient(
      key: 'amendoas',
      name: 'Amêndoas',
      searchTerms: ['almonds', 'almond'],
    ),
    NormalizedIngredient(
      key: 'uva_passa',
      name: 'Uva-passa',
      searchTerms: ['raisins', 'sultanas'],
    ),
    NormalizedIngredient(
      key: 'canela',
      name: 'Canela',
      searchTerms: ['cinnamon', 'ground cinnamon'],
    ),
    NormalizedIngredient(
      key: 'cravo',
      name: 'Cravo-da-índia',
      searchTerms: ['cloves', 'clove'],
    ),
    NormalizedIngredient(
      key: 'noz_moscada',
      name: 'Noz-moscada',
      searchTerms: ['nutmeg'],
    ),
    NormalizedIngredient(
      key: 'gengibre',
      name: 'Gengibre',
      searchTerms: ['ginger', 'ground ginger'],
    ),
    NormalizedIngredient(
      key: 'pimenta',
      name: 'Pimenta',
      searchTerms: ['black pepper', 'pepper', 'chilli powder', 'chili'],
    ),
    NormalizedIngredient(
      key: 'sal',
      name: 'Sal',
      searchTerms: ['salt', 'sea salt'],
    ),
    NormalizedIngredient(
      key: 'oleo',
      name: 'Óleo vegetal',
      searchTerms: ['vegetable oil', 'sunflower oil', 'canola oil'],
    ),
    NormalizedIngredient(
      key: 'azeite',
      name: 'Azeite de oliva',
      searchTerms: ['olive oil', 'extra virgin olive oil'],
    ),
    NormalizedIngredient(
      key: 'vinagre',
      name: 'Vinagre',
      searchTerms: ['vinegar', 'white wine vinegar', 'apple cider vinegar'],
    ),
    NormalizedIngredient(
      key: 'mostarda',
      name: 'Mostarda',
      searchTerms: ['mustard', 'dijon mustard'],
    ),
    NormalizedIngredient(
      key: 'maionese',
      name: 'Maionese',
      searchTerms: ['mayonnaise'],
    ),
    NormalizedIngredient(
      key: 'molho_soja',
      name: 'Molho de soja',
      searchTerms: ['soy sauce'],
    ),
    NormalizedIngredient(
      key: 'molho_tomate',
      name: 'Molho de tomate',
      searchTerms: ['tomato sauce'],
    ),
    NormalizedIngredient(
      key: 'pure_tomate',
      name: 'Purê de tomate',
      searchTerms: ['tomato puree'],
    ),
    NormalizedIngredient(
      key: 'passata',
      name: 'Passata',
      searchTerms: ['passata'],
    ),
    NormalizedIngredient(
      key: 'polpa_tomate',
      name: 'Polpa de tomate',
      searchTerms: ['tomato pulp'],
    ),
    NormalizedIngredient(
      key: 'extrato_tomate',
      name: 'Extrato de tomate',
      searchTerms: ['tomato paste'],
    ),
    NormalizedIngredient(
      key: 'ketchup',
      name: 'Ketchup',
      searchTerms: ['ketchup', 'tomato ketchup'],
    ),
    NormalizedIngredient(
      key: 'caldo',
      name: 'Caldo',
      searchTerms: ['stock', 'vegetable stock', 'chicken stock'],
    ),
    NormalizedIngredient(
      key: 'brocolis',
      name: 'Brócolis',
      searchTerms: ['broccoli'],
    ),
    NormalizedIngredient(
      key: 'couve_flor',
      name: 'Couve-flor',
      searchTerms: ['cauliflower'],
    ),
    NormalizedIngredient(
      key: 'abobrinha',
      name: 'Abobrinha',
      searchTerms: ['courgette', 'zucchini'],
    ),
    NormalizedIngredient(
      key: 'berinjela',
      name: 'Berinjela',
      searchTerms: ['aubergine', 'eggplant'],
    ),
    NormalizedIngredient(
      key: 'abobora',
      name: 'Abóbora',
      searchTerms: ['pumpkin', 'butternut squash'],
    ),
    NormalizedIngredient(
      key: 'pepino',
      name: 'Pepino',
      searchTerms: ['cucumber'],
    ),
    NormalizedIngredient(
      key: 'pimentao',
      name: 'Pimentão',
      searchTerms: ['bell pepper', 'red pepper', 'green pepper'],
    ),
    NormalizedIngredient(
      key: 'alface',
      name: 'Alface',
      searchTerms: ['lettuce', 'iceberg lettuce'],
    ),
    NormalizedIngredient(
      key: 'couve',
      name: 'Couve',
      searchTerms: ['kale', 'collard greens'],
    ),
    NormalizedIngredient(
      key: 'espinafre',
      name: 'Espinafre',
      searchTerms: ['spinach'],
    ),
    NormalizedIngredient(
      key: 'repolho',
      name: 'Repolho',
      searchTerms: ['cabbage', 'red cabbage'],
    ),
    NormalizedIngredient(
      key: 'beterraba',
      name: 'Beterraba',
      searchTerms: ['beetroot', 'beets'],
    ),
    NormalizedIngredient(
      key: 'cogumelo',
      name: 'Cogumelo',
      searchTerms: ['mushrooms', 'mushroom', 'champignon'],
    ),
    NormalizedIngredient(
      key: 'palmito',
      name: 'Palmito',
      searchTerms: ['heart of palm', 'hearts of palm'],
    ),
    NormalizedIngredient(
      key: 'azeitona',
      name: 'Azeitona',
      searchTerms: ['olives', 'black olives', 'green olives'],
    ),
    NormalizedIngredient(
      key: 'salsinha',
      name: 'Salsinha',
      searchTerms: ['parsley', 'fresh parsley'],
    ),
    NormalizedIngredient(
      key: 'cebolinha',
      name: 'Cebolinha',
      searchTerms: ['spring onions', 'scallions', 'chives'],
    ),
    NormalizedIngredient(
      key: 'coentro',
      name: 'Coentro',
      searchTerms: ['coriander', 'cilantro'],
    ),
    NormalizedIngredient(
      key: 'manjericao',
      name: 'Manjericão',
      searchTerms: ['basil', 'fresh basil'],
    ),
    NormalizedIngredient(
      key: 'oregano',
      name: 'Orégano',
      searchTerms: ['oregano', 'oregano dried'],
    ),
    NormalizedIngredient(
      key: 'tomilho',
      name: 'Tomilho',
      searchTerms: ['thyme'],
    ),
    NormalizedIngredient(
      key: 'alecrim',
      name: 'Alecrim',
      searchTerms: ['rosemary'],
    ),
    NormalizedIngredient(
      key: 'louro',
      name: 'Louro',
      searchTerms: ['bay leaf', 'bay leaves'],
    ),
    NormalizedIngredient(
      key: 'hortela',
      name: 'Hortelã',
      searchTerms: ['mint', 'fresh mint'],
    ),
    NormalizedIngredient(
      key: 'pao',
      name: 'Pão',
      searchTerms: ['bread', 'white bread', 'bread slices'],
    ),
    NormalizedIngredient(
      key: 'farinha_rosca',
      name: 'Farinha de rosca',
      searchTerms: ['breadcrumbs', 'bread crumbs'],
    ),
    NormalizedIngredient(
      key: 'tapioca',
      name: 'Tapioca',
      searchTerms: ['tapioca', 'tapioca starch'],
    ),
    NormalizedIngredient(
      key: 'mandioca',
      name: 'Mandioca',
      searchTerms: ['cassava', 'manioc'],
    ),
    NormalizedIngredient(
      key: 'quinoa',
      name: 'Quinoa',
      searchTerms: ['quinoa'],
    ),
    NormalizedIngredient(
      key: 'macarrao_arroz',
      name: 'Macarrão de arroz',
      searchTerms: ['rice noodles'],
    ),
    NormalizedIngredient(
      key: 'tofu',
      name: 'Tofu',
      searchTerms: ['tofu', 'firm tofu'],
    ),
    NormalizedIngredient(key: 'agua', name: 'Água', searchTerms: ['water']),
  ];

  // Grafias em português e inglês, com busca por palavras completas.
  static const Map<String, List<String>> _aliases = {
    'tomate': [
      'tomate',
      'tomates',
      'tomato',
      'tomatoes',
      'tomate italiano',
      'cherry tomatoes',
      'tomate cereja',
    ],
    'farinha': ['farinha'],
    'carne': ['carne'],
    'creme_de_leite': [
      'creme de leite',
      'nata',
      'heavy cream',
      'double cream',
      'single cream',
      'whipping cream',
      'fresh cream',
    ],
    'macarrao': [
      'macarrao',
      'massa alimenticia',
      'espaguete',
      'spaghetti',
      'fettuccine',
      'fettucine',
      'macaroni',
      'penne',
      'fusilli',
      'linguine',
      'tagliatelle',
      'rigatoni',
      'farfalle',
      'pasta',
      'parafuso',
    ],
    'frango': [
      'frango',
      'peito de frango',
      'coxa de frango',
      'sobrecoxa',
      'chicken',
      'chicken breast',
      'chicken thighs',
      'chicken legs',
    ],
    'arroz': [
      'arroz',
      'rice',
      'white rice',
      'basmati rice',
      'long grain rice',
      'brown rice',
      'arroz arboreo',
    ],
    'batata': ['batata', 'batatas', 'potato', 'potatoes', 'batata inglesa'],
    'batata_doce': [
      'batata doce',
      'batata doce roxa',
      'sweet potato',
      'sweet potatoes',
    ],
    'cebola': ['cebola', 'cebolas', 'onion', 'onions', 'red onion'],
    'alho': ['alho', 'garlic', 'garlic cloves', 'dentes de alho'],
    'leite': [
      'leite',
      'milk',
      'whole milk',
      'skimmed milk',
      'leite integral',
      'leite desnatado',
    ],
    'leite_condensado': [
      'leite condensado',
      'condensed milk',
      'sweetened condensed milk',
    ],
    'leite_coco': ['leite de coco', 'coconut milk'],
    'leite_po': ['leite em po', 'leite em pó', 'milk powder', 'powdered milk'],
    'queijo': [
      'queijo',
      'queijos',
      'mussarela',
      'mucarela',
      'mozzarella',
      'parmesao',
      'parmesan',
      'cheddar',
      'cheese',
      'pecorino',
      'ricota',
      'ricotta',
      'feta',
    ],
    'cream_cheese': ['cream cheese', 'queijo cremoso'],
    'requeijao': ['requeijao', 'requeijão', 'requeijao cremoso'],
    'iogurte': [
      'iogurte',
      'iogurte natural',
      'yogurt',
      'yoghurt',
      'greek yogurt',
    ],
    'ovo': [
      'ovo',
      'ovos',
      'egg',
      'eggs',
      'gemas',
      'gema de ovo',
      'clara de ovo',
      'egg yolk',
      'egg white',
    ],
    'carne_bovina': [
      'carne bovina',
      'carne moida',
      'carne moída',
      'acem',
      'acém',
      'beef',
      'minced beef',
      'ground beef',
      'bife',
      'beef steak',
      'contrafile',
    ],
    'carne_suina': [
      'carne suina',
      'carne suína',
      'porco',
      'lombo suino',
      'lombo suíno',
      'pork',
      'pork chops',
      'pork shoulder',
    ],
    'bacon': ['bacon', 'bacon em cubos', 'pancetta', 'guanciale'],
    'linguica': [
      'linguica',
      'linguiça',
      'linguica calabresa',
      'calabresa',
      'sausage',
      'sausages',
      'chorizo',
    ],
    'presunto': ['presunto', 'ham', 'cooked ham'],
    'peixe': [
      'peixe',
      'file de peixe',
      'filé de peixe',
      'fish',
      'white fish',
      'cod',
      'salmon',
      'salmao',
      'salmão',
      'tilapia',
      'tilápia',
      'atum',
      'tuna',
      'bacalhau',
    ],
    'camarao': [
      'camarao',
      'camarão',
      'camaroes',
      'camarões',
      'shrimp',
      'prawns',
      'king prawns',
    ],
    'lula': ['lula', 'lulas', 'squid'],
    'cenoura': ['cenoura', 'cenouras', 'carrot', 'carrots'],
    'feijao': [
      'feijao',
      'feijões',
      'feijoes',
      'beans',
      'black beans',
      'kidney beans',
      'feijao carioca',
      'feijao preto',
    ],
    'grao_bico': ['grao de bico', 'grão de bico', 'chickpea', 'chickpeas'],
    'lentilha': ['lentilha', 'lentilhas', 'lentil', 'lentils'],
    'ervilha': ['ervilha', 'ervilhas', 'peas', 'garden peas', 'frozen peas'],
    'milho': ['milho', 'milho verde', 'sweetcorn', 'corn', 'corn kernels'],
    'manteiga': ['manteiga', 'butter', 'unsalted butter', 'manteiga sem sal'],
    'margarina': ['margarina', 'margarine'],
    'farinha_trigo': [
      'farinha de trigo',
      'wheat flour',
      'plain flour',
      'all purpose flour',
      'flour',
      'self raising flour',
    ],
    'farinha_milho': [
      'farinha de milho',
      'fuba',
      'fubá',
      'cornmeal',
      'polenta',
      'corn flour',
    ],
    'farinha_mandioca': [
      'farinha de mandioca',
      'farinha de biju',
      'cassava flour',
      'manioc flour',
    ],
    'farinha_arroz': ['farinha de arroz', 'rice flour'],
    'farinha_aveia': ['farinha de aveia', 'oat flour'],
    'farinha_amendoa': [
      'farinha de amendoa',
      'farinha de amendoas',
      'almond flour',
      'ground almonds',
    ],
    'amido_milho': [
      'amido de milho',
      'maizena',
      'maisena',
      'cornstarch',
      'corn starch',
    ],
    'aveia': [
      'aveia',
      'flocos de aveia',
      'farelo de aveia',
      'oats',
      'rolled oats',
      'oatmeal',
    ],
    'acucar': [
      'acucar',
      'açúcar',
      'acucar cristal',
      'acucar refinado',
      'acucar demerara',
      'sugar',
      'caster sugar',
    ],
    'acucar_mascavo': [
      'acucar mascavo',
      'açúcar mascavo',
      'brown sugar',
      'dark brown sugar',
    ],
    'chocolate': [
      'chocolate',
      'chocolate ao leite',
      'chocolate meio amargo',
      'chocolate amargo',
      'chocolate branco',
      'chocolate em barra',
      'plain chocolate',
      'chocolate granulado',
      'chocolate chips',
      'dark chocolate',
      'milk chocolate',
      'white chocolate',
      'meio amargo',
      'chocolate em po',
      'chocolate em pó',
    ],
    'cacau': ['cacau', 'cacau em po', 'cacau em pó', 'cocoa', 'cocoa powder'],
    'fermento_quimico': [
      'fermento quimico',
      'fermento químico',
      'fermento em po',
      'fermento em pó',
      'fermento para bolo',
      'baking powder',
    ],
    'fermento_biologico': [
      'fermento biologico',
      'fermento biológico',
      'fermento biologico seco',
      'fermento biológico seco',
      'fermento fresco',
      'dry yeast',
      'fresh yeast',
      'yeast',
    ],
    'fermento_generico': ['fermento'],
    'bicarbonato': [
      'bicarbonato de sodio',
      'bicarbonato de sódio',
      'baking soda',
      'bicarbonate of soda',
    ],
    'baunilha': [
      'baunilha',
      'essencia de baunilha',
      'extrato de baunilha',
      'vanilla',
      'vanilla extract',
      'vanilla essence',
    ],
    'mel': ['mel', 'honey'],
    'geleia': ['geleia', 'geléia', 'jam', 'strawberry jam', 'raspberry jam'],
    'doce_leite': ['doce de leite', 'dulce de leche'],
    'coco_ralado': [
      'coco ralado',
      'coco em flocos',
      'desiccated coconut',
      'shredded coconut',
    ],
    'coco': ['coco', 'coconut', 'coco fresco'],
    'morango': ['morango', 'morangos', 'strawberry', 'strawberries'],
    'banana': ['banana', 'bananas'],
    'maca': ['maca', 'maçã', 'macas', 'maçãs', 'apple', 'apples'],
    'pera': ['pera', 'peras', 'pear', 'pears'],
    'laranja': ['laranja', 'laranjas', 'orange', 'oranges'],
    'limao': ['limao', 'limão', 'limao siciliano', 'lemon', 'lemons', 'lime'],
    'abacaxi': ['abacaxi', 'pineapple'],
    'manga': ['manga', 'mango'],
    'uva': ['uva', 'uvas', 'grape', 'grapes'],
    'maracuja': ['maracuja', 'maracujá', 'passion fruit'],
    'abacate': ['abacate', 'avocado'],
    'pessego': ['pessego', 'pêssego', 'peach', 'peaches'],
    'ameixa': ['ameixa', 'plum', 'plums'],
    'melancia': ['melancia', 'watermelon'],
    'melao': ['melao', 'melão', 'melon', 'cantaloupe'],
    'goiaba': ['goiaba', 'guava'],
    'mamão': ['mamao', 'mamão', 'papaya'],
    'framboesa': ['framboesa', 'framboesas', 'raspberries', 'raspberry'],
    'mirtilo': ['mirtilo', 'mirtilos', 'blueberry', 'blueberries'],
    'amendoim': ['amendoim', 'amendoins', 'peanut', 'peanuts'],
    'pasta_amendoim': [
      'pasta de amendoim',
      'manteiga de amendoim',
      'peanut butter',
    ],
    'castanha_caju': [
      'castanha de caju',
      'castanhas de caju',
      'cashew nuts',
      'cashews',
    ],
    'castanha_para': [
      'castanha do para',
      'castanha do pará',
      'castanha do brasil',
      'brazil nuts',
    ],
    'nozes': ['nozes', 'noz', 'walnut', 'walnuts'],
    'amendoas': [
      'amendoa',
      'amêndoa',
      'amendoas',
      'amêndoas',
      'almonds',
      'almond',
    ],
    'uva_passa': [
      'uva passa',
      'uva-passa',
      'passas',
      'raisin',
      'raisins',
      'sultanas',
    ],
    'canela': [
      'canela',
      'canela em po',
      'canela em pó',
      'cinnamon',
      'ground cinnamon',
    ],
    'cravo': ['cravo da india', 'cravo da índia', 'cloves', 'clove'],
    'noz_moscada': ['noz moscada', 'noz-moscada', 'nutmeg'],
    'gengibre': ['gengibre', 'ginger', 'ground ginger'],
    'pimenta': [
      'pimenta',
      'pimenta do reino',
      'pimenta-do-reino',
      'black pepper',
      'pepper',
      'chilli',
      'chili',
    ],
    'sal': ['sal', 'sal marinho', 'salt', 'sea salt'],
    'oleo': [
      'oleo',
      'óleo',
      'oleo vegetal',
      'óleo vegetal',
      'oleo de soja',
      'óleo de soja',
      'vegetable oil',
      'sunflower oil',
      'canola oil',
    ],
    'azeite': [
      'azeite',
      'azeite de oliva',
      'olive oil',
      'extra virgin olive oil',
    ],
    'vinagre': [
      'vinagre',
      'vinagre de maca',
      'vinagre de maçã',
      'vinegar',
      'apple cider vinegar',
      'white wine vinegar',
    ],
    'mostarda': ['mostarda', 'mustard', 'dijon mustard'],
    'maionese': ['maionese', 'mayonnaise'],
    'molho_soja': ['molho de soja', 'shoyu', 'soy sauce'],
    'molho_tomate': [
      'molho de tomate',
      'molho ao sugo',
      'sugo de tomate',
      'sugo',
      'tomato sauce',
    ],
    'pure_tomate': ['pure de tomate', 'tomato puree'],
    'passata': ['passata', 'passata de tomate', 'tomato passata'],
    'polpa_tomate': ['polpa de tomate', 'tomato pulp'],
    'extrato_tomate': ['extrato de tomate', 'tomato paste'],
    'ketchup': ['ketchup', 'catchup', 'tomato ketchup'],
    'caldo': [
      'caldo de legumes',
      'caldo de carne',
      'caldo de frango',
      'stock',
      'vegetable stock',
      'chicken stock',
      'beef stock',
    ],
    'brocolis': ['brocolis', 'brócolis', 'broccoli'],
    'couve_flor': ['couve flor', 'couve-flor', 'cauliflower'],
    'abobrinha': ['abobrinha', 'zucchini', 'courgette'],
    'berinjela': ['berinjela', 'beringela', 'aubergine', 'eggplant'],
    'abobora': [
      'abobora',
      'abóbora',
      'moranga',
      'cabotiá',
      'cabotia',
      'pumpkin',
      'butternut squash',
    ],
    'pepino': ['pepino', 'cucumber'],
    'pimentao': [
      'pimentao',
      'pimentão',
      'pimentao vermelho',
      'pimentão vermelho',
      'bell pepper',
      'red pepper',
      'green pepper',
    ],
    'alface': ['alface', 'lettuce', 'iceberg lettuce'],
    'couve': ['couve', 'couve manteiga', 'kale', 'collard greens'],
    'espinafre': ['espinafre', 'spinach'],
    'repolho': ['repolho', 'cabbage', 'red cabbage'],
    'beterraba': ['beterraba', 'beetroot', 'beets'],
    'cogumelo': [
      'cogumelo',
      'cogumelos',
      'champignon',
      'shimeji',
      'shiitake',
      'shitake',
      'mushroom',
      'mushrooms',
    ],
    'palmito': ['palmito', 'heart of palm', 'hearts of palm'],
    'azeitona': [
      'azeitona',
      'azeitonas',
      'olives',
      'black olives',
      'green olives',
    ],
    'salsinha': ['salsinha', 'salsa fresca', 'parsley', 'fresh parsley'],
    'cebolinha': [
      'cebolinha',
      'cebolinha verde',
      'chives',
      'spring onion',
      'spring onions',
      'scallions',
    ],
    'coentro': ['coentro', 'coriander', 'cilantro'],
    'manjericao': ['manjericao', 'manjericão', 'basil', 'fresh basil'],
    'oregano': ['oregano', 'orégano'],
    'tomilho': ['tomilho', 'thyme'],
    'alecrim': ['alecrim', 'rosemary'],
    'louro': ['louro', 'folha de louro', 'bay leaf', 'bay leaves'],
    'hortela': ['hortela', 'hortelã', 'mint', 'fresh mint'],
    'pao': [
      'pao',
      'pão',
      'pao de forma',
      'pão de forma',
      'bread',
      'white bread',
      'bread slices',
    ],
    'farinha_rosca': ['farinha de rosca', 'breadcrumbs', 'bread crumbs'],
    'tapioca': ['tapioca', 'goma de tapioca', 'tapioca starch'],
    'mandioca': ['mandioca', 'aipim', 'macaxeira', 'cassava', 'manioc'],
    'quinoa': ['quinoa'],
    'macarrao_arroz': [
      'macarrao de arroz',
      'macarrão de arroz',
      'rice noodles',
    ],
    'tofu': ['tofu', 'firm tofu'],
    'agua': ['agua', 'água', 'water'],
  };

  // Evita classificar produtos compostos como o ingrediente errado.
  static const Map<String, List<String>> _exclusions = {
    'tomate': [
      'molho de tomate',
      'extrato de tomate',
      'polpa de tomate',
      'tomato sauce',
      'tomato paste',
      'ketchup',
    ],
    'creme_de_leite': [
      'cream cheese',
      'ice cream',
      'sour cream',
      'creme de leite condensado',
    ],
    'macarrao': [
      'pasta de dente',
      'pasta de amendoim',
      'pasta de tomate',
      'pasta de alho',
      'macarrao de arroz',
      'rice noodles',
    ],
    'frango': ['caldo de frango', 'chicken stock', 'chicken broth'],
    'leite': [
      'leite condensado',
      'leite de coco',
      'leite em po',
      'milk powder',
      'condensed milk',
      'coconut milk',
      'chocolate ao leite',
      'chocolate com leite',
      'doce de leite',
      'bebida lactea',
    ],
    'queijo': ['cream cheese', 'molho de queijo', 'cheese sauce', 'requeijao'],
    'carne': ['caldo de carne'],
    'carne_bovina': ['caldo de carne', 'beef stock', 'beef broth'],
    'manteiga': ['manteiga de amendoim', 'peanut butter', 'manteiga de cacau'],
    'farinha_trigo': [
      'farinha de mandioca',
      'farinha de milho',
      'farinha de rosca',
      'farinha de arroz',
      'corn flour',
      'rice flour',
      'cassava flour',
    ],
    'acucar': ['acucar mascavo', 'açúcar mascavo', 'brown sugar'],
    'chocolate': ['chocolate com leite em po'],
    'coco': ['coco ralado', 'coco em flocos', 'leite de coco'],
    'fermento_generico': [
      'fermento quimico',
      'fermento químico',
      'fermento em po',
      'fermento em pó',
      'fermento para bolo',
      'fermento biologico',
      'fermento biológico',
      'fermento fresco',
    ],
    'pimenta': [
      'pimentao',
      'pimentão',
      'bell pepper',
      'red pepper',
      'green pepper',
      'pimenta biquinho',
    ],
    'oleo': ['azeite', 'olive oil', 'oleo de coco', 'óleo de coco'],
    'pao': ['farinha de rosca', 'pao de queijo', 'pão de queijo'],
    'farinha_milho': ['amido de milho', 'cornstarch', 'corn starch'],
    'uva': ['uva passa', 'uva-passa', 'passas', 'raisins'],
    'batata': ['batata doce', 'batata-doce', 'sweet potato'],
    'mandioca': ['farinha de mandioca'],
    'sal': ['sal grosso para limpeza'],
  };

  static const Map<String, List<IngredientVariety>> _varieties = {
    'macarrao': [
      IngredientVariety(
        key: 'tagliatelle',
        name: 'Tagliatelle',
        aliases: ['tagliatelle', 'talharim'],
        searchTerms: ['tagliatelle'],
      ),
      IngredientVariety(
        key: 'rigatoni',
        name: 'Rigatoni',
        aliases: ['rigatoni'],
        searchTerms: ['rigatoni'],
      ),
      IngredientVariety(
        key: 'farfalle',
        name: 'Farfalle',
        aliases: ['farfalle', 'macarrao gravatinha'],
        searchTerms: ['farfalle'],
      ),
      IngredientVariety(
        key: 'espaguete',
        name: 'Espaguete',
        aliases: ['espaguete', 'spaghetti'],
        searchTerms: ['spaghetti'],
      ),
      IngredientVariety(
        key: 'penne',
        name: 'Penne',
        aliases: ['penne'],
        searchTerms: ['penne'],
      ),
      IngredientVariety(
        key: 'fettuccine',
        name: 'Fettuccine',
        aliases: ['fettuccine', 'fettucine'],
        searchTerms: ['fettuccine', 'fettucine'],
      ),
      IngredientVariety(
        key: 'fusilli',
        name: 'Fusilli',
        aliases: ['fusilli', 'parafuso'],
        searchTerms: ['fusilli'],
      ),
      IngredientVariety(
        key: 'macaroni',
        name: 'Macarrão cotovelo',
        aliases: ['macaroni', 'cotovelo'],
        searchTerms: ['macaroni'],
      ),
      IngredientVariety(
        key: 'linguine',
        name: 'Linguine',
        aliases: ['linguine'],
        searchTerms: ['linguine'],
      ),
    ],
    'frango': [
      IngredientVariety(
        key: 'asa',
        name: 'Asa de frango',
        aliases: [
          'asa de frango',
          'asas de frango',
          'chicken wing',
          'chicken wings',
        ],
        searchTerms: ['chicken wings'],
      ),
      IngredientVariety(
        key: 'coxinha_asa',
        name: 'Coxinha da asa de frango',
        aliases: [
          'coxinha da asa de frango',
          'coxinhas da asa de frango',
          'chicken wing drumette',
        ],
        searchTerms: ['chicken wings'],
      ),
      IngredientVariety(
        key: 'peito',
        name: 'Peito de frango',
        aliases: ['peito de frango', 'chicken breast'],
        searchTerms: ['chicken breast', 'chicken breasts'],
      ),
      IngredientVariety(
        key: 'sobrecoxa',
        name: 'Sobrecoxa',
        aliases: ['sobrecoxa', 'chicken thighs', 'chicken thigh'],
        searchTerms: ['chicken thighs', 'chicken thigh'],
      ),
      IngredientVariety(
        key: 'coxa',
        name: 'Coxa de frango',
        aliases: ['coxa de frango', 'chicken legs', 'chicken drumsticks'],
        searchTerms: ['chicken legs', 'chicken drumsticks'],
      ),
    ],
    'arroz': [
      IngredientVariety(
        key: 'branco',
        name: 'Arroz branco',
        aliases: ['arroz branco', 'white rice'],
        searchTerms: ['white rice', 'rice'],
      ),
      IngredientVariety(
        key: 'integral',
        name: 'Arroz integral',
        aliases: ['arroz integral', 'brown rice'],
        searchTerms: ['brown rice'],
      ),
      IngredientVariety(
        key: 'basmati',
        name: 'Arroz basmati',
        aliases: ['basmati'],
        searchTerms: ['basmati rice'],
      ),
      IngredientVariety(
        key: 'arboreo',
        name: 'Arroz arbóreo',
        aliases: ['arboreo', 'arborio'],
        searchTerms: ['arborio rice'],
      ),
    ],
    'queijo': [
      IngredientVariety(
        key: 'feta',
        name: 'Queijo feta',
        aliases: ['feta'],
        searchTerms: ['feta', 'feta cheese'],
      ),
      IngredientVariety(
        key: 'mussarela',
        name: 'Mussarela',
        aliases: ['mussarela', 'mucarela', 'mozzarella'],
        searchTerms: ['mozzarella'],
      ),
      IngredientVariety(
        key: 'parmesao',
        name: 'Parmesão',
        aliases: ['parmesao', 'parmesan', 'parmesan cheese'],
        searchTerms: ['parmesan', 'parmesan cheese'],
      ),
      IngredientVariety(
        key: 'cheddar',
        name: 'Cheddar',
        aliases: ['cheddar', 'cheddar cheese'],
        searchTerms: ['cheddar cheese', 'cheddar'],
      ),
      IngredientVariety(
        key: 'pecorino',
        name: 'Pecorino',
        aliases: ['pecorino'],
        searchTerms: ['pecorino'],
      ),
      IngredientVariety(
        key: 'ricota',
        name: 'Ricota',
        aliases: ['ricota', 'ricotta'],
        searchTerms: ['ricotta'],
      ),
    ],
    'carne_bovina': [
      IngredientVariety(
        key: 'lombo',
        name: 'Lombo bovino',
        aliases: ['lombo bovino', 'lombo de boi', 'beef loin'],
        searchTerms: ['beef loin'],
      ),
      IngredientVariety(
        key: 'costela',
        name: 'Costela bovina',
        aliases: ['costela bovina', 'costela de boi', 'beef ribs'],
        searchTerms: ['beef ribs', 'short ribs'],
      ),
      IngredientVariety(
        key: 'patinho',
        name: 'Patinho',
        aliases: ['patinho', 'patinho bovino', 'beef knuckle'],
        searchTerms: ['beef knuckle'],
      ),
      IngredientVariety(
        key: 'alcatra',
        name: 'Alcatra',
        aliases: ['alcatra', 'alcatra bovina', 'rump steak'],
        searchTerms: ['rump steak'],
      ),
      IngredientVariety(
        key: 'picanha',
        name: 'Picanha',
        aliases: ['picanha', 'picanha bovina', 'rump cap'],
        searchTerms: ['picanha', 'rump cap'],
      ),
      IngredientVariety(
        key: 'maminha',
        name: 'Maminha',
        aliases: ['maminha', 'maminha bovina', 'tri tip'],
        searchTerms: ['tri tip'],
      ),
      IngredientVariety(
        key: 'fraldinha',
        name: 'Fraldinha',
        aliases: ['fraldinha', 'fraldinha bovina', 'flank steak'],
        searchTerms: ['flank steak'],
      ),
      IngredientVariety(
        key: 'file_mignon',
        name: 'Filé-mignon',
        aliases: ['file mignon', 'file mignon bovino', 'beef tenderloin'],
        searchTerms: ['beef tenderloin', 'filet mignon'],
      ),
      IngredientVariety(
        key: 'cupim',
        name: 'Cupim',
        aliases: ['cupim', 'cupim bovino', 'beef hump'],
        searchTerms: ['beef hump'],
      ),
      IngredientVariety(
        key: 'musculo',
        name: 'Músculo',
        aliases: ['musculo', 'musculo bovino', 'beef shank'],
        searchTerms: ['beef shank'],
      ),
      IngredientVariety(
        key: 'moida',
        name: 'Carne moída',
        aliases: ['carne moida', 'minced beef', 'ground beef'],
        searchTerms: ['minced beef', 'ground beef'],
      ),
      IngredientVariety(
        key: 'contrafile',
        name: 'Contrafilé',
        aliases: ['contrafile', 'sirloin', 'sirloin steak'],
        searchTerms: ['sirloin steak', 'sirloin'],
      ),
      IngredientVariety(
        key: 'acem',
        name: 'Acém',
        aliases: ['acem', 'beef chuck', 'chuck roast'],
        searchTerms: ['beef chuck', 'chuck roast'],
      ),
    ],
    'carne_suina': [
      IngredientVariety(
        key: 'costela',
        name: 'Costela suína',
        aliases: [
          'costela suina',
          'costela de porco',
          'costelinha suina',
          'costelinha de porco',
          'pork ribs',
        ],
        searchTerms: ['pork ribs'],
      ),
      IngredientVariety(
        key: 'pernil',
        name: 'Pernil suíno',
        aliases: ['pernil suino', 'pernil de porco', 'pork leg'],
        searchTerms: ['pork leg'],
      ),
      IngredientVariety(
        key: 'file_mignon',
        name: 'Filé-mignon suíno',
        aliases: [
          'file mignon suino',
          'file mignon de porco',
          'pork tenderloin',
        ],
        searchTerms: ['pork tenderloin'],
      ),
      IngredientVariety(
        key: 'lombo',
        name: 'Lombo suíno',
        aliases: ['lombo suino', 'lombo de porco', 'pork loin'],
        searchTerms: ['pork loin'],
      ),
      IngredientVariety(
        key: 'costeleta',
        name: 'Costeleta suína',
        aliases: [
          'costeleta suina',
          'bisteca suina',
          'bisteca de porco',
          'bistecas de porco',
          'pork chops',
        ],
        searchTerms: ['pork chops'],
      ),
      IngredientVariety(
        key: 'paleta',
        name: 'Paleta suína',
        aliases: ['paleta suina', 'pork shoulder'],
        searchTerms: ['pork shoulder'],
      ),
    ],
    'fermento_biologico': [
      IngredientVariety(
        key: 'seco',
        name: 'Fermento biológico seco',
        aliases: [
          'fermento biologico seco',
          'fermento seco',
          'dry yeast',
          'instant yeast',
          'active dry yeast',
        ],
        searchTerms: ['dry yeast', 'instant yeast', 'active dry yeast'],
      ),
      IngredientVariety(
        key: 'fresco',
        name: 'Fermento biológico fresco',
        aliases: [
          'fermento biologico fresco',
          'fermento fresco',
          'fresh yeast',
        ],
        searchTerms: ['fresh yeast'],
      ),
    ],
    'farinha_trigo': [
      IngredientVariety(
        key: 'com_fermento',
        name: 'Farinha de trigo com fermento',
        aliases: [
          'farinha de trigo com fermento',
          'farinha com fermento',
          'self raising flour',
          'self rising flour',
        ],
        searchTerms: ['self raising flour', 'self rising flour'],
      ),
      IngredientVariety(
        key: 'integral',
        name: 'Farinha de trigo integral',
        aliases: [
          'farinha integral',
          'farinha de trigo integral',
          'whole wheat flour',
        ],
        searchTerms: ['whole wheat flour'],
      ),
      IngredientVariety(
        key: 'sem_fermento',
        name: 'Farinha de trigo sem fermento',
        aliases: [
          'farinha de trigo sem fermento',
          'farinha sem fermento',
          'plain flour',
          'all purpose flour',
        ],
        searchTerms: ['plain flour', 'all purpose flour', 'flour'],
      ),
    ],
    'tomate': [
      IngredientVariety(
        key: 'italiano',
        name: 'Tomate italiano',
        aliases: ['tomate italiano', 'plum tomatoes'],
        searchTerms: ['plum tomatoes'],
      ),
      IngredientVariety(
        key: 'cereja',
        name: 'Tomate-cereja',
        aliases: ['tomate cereja', 'cherry tomatoes'],
        searchTerms: ['cherry tomatoes'],
      ),
    ],
    'leite': [
      IngredientVariety(
        key: 'integral',
        name: 'Leite integral',
        aliases: ['leite integral', 'whole milk', 'full fat milk'],
        searchTerms: ['whole milk'],
      ),
      IngredientVariety(
        key: 'desnatado',
        name: 'Leite desnatado',
        aliases: ['leite desnatado', 'skimmed milk', 'skim milk'],
        searchTerms: ['skimmed milk', 'skim milk'],
      ),
      IngredientVariety(
        key: 'semidesnatado',
        name: 'Leite semidesnatado',
        aliases: ['leite semidesnatado', 'semi skimmed milk'],
        searchTerms: ['semi skimmed milk'],
      ),
    ],
    'chocolate': [
      IngredientVariety(
        key: 'barra',
        name: 'Chocolate em barra',
        aliases: ['chocolate em barra', 'chocolate bar'],
        searchTerms: ['chocolate bar', 'chocolate'],
      ),
      IngredientVariety(
        key: 'gotas',
        name: 'Gotas de chocolate',
        aliases: [
          'gotas de chocolate',
          'chocolate em gotas',
          'chocolate chips',
        ],
        searchTerms: ['chocolate chips'],
      ),
      IngredientVariety(
        key: 'granulado',
        name: 'Chocolate granulado',
        aliases: ['chocolate granulado', 'chocolate sprinkles'],
        searchTerms: ['chocolate sprinkles'],
      ),
      IngredientVariety(
        key: 'ao_leite',
        name: 'Chocolate ao leite',
        aliases: ['chocolate ao leite', 'milk chocolate'],
        searchTerms: ['milk chocolate'],
      ),
      IngredientVariety(
        key: 'amargo',
        name: 'Chocolate amargo',
        aliases: ['chocolate amargo', 'dark chocolate', 'plain chocolate'],
        searchTerms: ['dark chocolate', 'plain chocolate'],
      ),
      IngredientVariety(
        key: 'meio_amargo',
        name: 'Chocolate meio amargo',
        aliases: [
          'chocolate meio amargo',
          'meio amargo',
          'semisweet chocolate',
        ],
        searchTerms: [
          'semisweet chocolate',
          'dark chocolate',
          'plain chocolate',
        ],
      ),
      IngredientVariety(
        key: 'branco',
        name: 'Chocolate branco',
        aliases: ['chocolate branco', 'white chocolate'],
        searchTerms: ['white chocolate'],
      ),
      IngredientVariety(
        key: 'em_po',
        name: 'Chocolate em pó',
        aliases: [
          'chocolate em po',
          'chocolate powder',
          'chocolate amargo em po',
          'chocolate meio amargo em po',
          'chocolate branco em po',
        ],
        searchTerms: ['chocolate powder'],
      ),
    ],
    'peixe': [
      IngredientVariety(
        key: 'salmao',
        name: 'Salmão',
        aliases: ['salmao', 'salmão', 'salmon'],
        searchTerms: ['salmon'],
      ),
      IngredientVariety(
        key: 'tilapia',
        name: 'Tilápia',
        aliases: ['tilapia', 'tilápia'],
        searchTerms: ['tilapia'],
      ),
      IngredientVariety(
        key: 'atum',
        name: 'Atum',
        aliases: ['atum', 'tuna'],
        searchTerms: ['tuna'],
      ),
      IngredientVariety(
        key: 'bacalhau',
        name: 'Bacalhau',
        aliases: ['bacalhau', 'cod'],
        searchTerms: ['cod'],
      ),
    ],
  };

  // Uma família só amplia a busca quando o produto é genérico.
  static const _searchFamilies = <String, Set<String>>{
    'chocolate': {'cacau'},
    'fermento_generico': {'fermento_quimico', 'fermento_biologico'},
    'farinha': {
      'farinha_trigo',
      'farinha_milho',
      'farinha_mandioca',
      'farinha_arroz',
      'farinha_rosca',
      'farinha_aveia',
      'farinha_amendoa',
    },
    'queijo': {'cream_cheese', 'requeijao'},
    'carne': {'carne_bovina', 'carne_suina', 'frango'},
    'acucar': {'acucar_mascavo'},
  };

  NormalizedIngredient? identify(String productName) {
    final text = _identificationText(productName);
    if (text.isEmpty) return null;
    NormalizedIngredient? bestMatch;
    var longestMatch = 0;
    for (final ingredient in _ingredients) {
      if (ingredient.key == 'arroz' &&
          RegExp(
            r'\b(?:macarrao|massa|panquecas?|vinagre|farinha|papel|folhas?|oleo|leite|bebida|biscoitos?|bolachas?|creme|flocos|farelo|amido) de arroz\b|\brice (?:flour|noodles?|pancakes?|vinegar|paper|milk|oil|cakes?)\b',
          ).hasMatch(text)) {
        continue;
      }
      final excluded = _exclusions[ingredient.key] ?? [];
      if (excluded.any(
        (value) => _containsPhrase(text, normalizeText(value)),
      )) {
        continue;
      }
      final aliases = [
        ...?_aliases[ingredient.key],
        for (final variety
            in _varieties[ingredient.key] ?? <IngredientVariety>[])
          ...variety.aliases,
      ];
      for (final alias in aliases) {
        final normalizedAlias = normalizeText(alias);
        if (_containsPhrase(text, normalizedAlias) &&
            normalizedAlias.length > longestMatch) {
          longestMatch = normalizedAlias.length;
          bestMatch = ingredient;
        }
      }
    }
    return bestMatch;
  }

  IdentifiedIngredient? identifyDetailed(String productName) {
    final category = identify(productName);
    if (category == null) return null;
    final normalizedName = _identificationText(productName);
    final varieties = _varieties[category.key] ?? [];
    IngredientVariety? bestVariety;
    var longestMatch = 0;
    for (final variety in varieties) {
      for (final alias in variety.aliases) {
        final normalizedAlias = normalizeText(alias);
        if (_containsPhrase(normalizedName, normalizedAlias) &&
            normalizedAlias.length > longestMatch) {
          bestVariety = variety;
          longestMatch = normalizedAlias.length;
        }
      }
    }
    return IdentifiedIngredient(
      originalName: productName,
      category: category,
      varietyKey: bestVariety?.key,
      varietyName: bestVariety?.name,
    );
  }

  // Os nomes abreviados só valem para o rótulo inteiro, após limpar
  // marca e embalagem. Um rótulo com espécie explícita mantém a espécie.
  static const _shortMeatCuts = {
    'lombo': 'lombo suino',
    'lombos': 'lombo suino',
    'costela': 'costela bovina',
    'costelas': 'costela bovina',
    'costelinha': 'costelinha suina',
    'costelinhas': 'costelinha suina',
    'pernil': 'pernil suino',
    'pernis': 'pernil suino',
    'coxa': 'coxa de frango',
    'coxas': 'coxa de frango',
    'sobrecoxas': 'sobrecoxa',
    'asa': 'asa de frango',
    'asas': 'asa de frango',
    'coxinha da asa': 'coxinha da asa de frango',
    'coxinhas da asa': 'coxinha da asa de frango',
  };

  String _identificationText(String name) =>
      _shortMeatCuts[_cleanStockName(name)] ?? normalizeText(name);

  // Equivalências do nome completo para conferência física de estoque.
  // Termos de busca podem incluir substituições e não servem como identidade.
  static const _stockNames = {
    'arroz tipo 1': 'arroz',
    'arroz branco tipo 1': 'arroz branco',
    'arroz parboilizado tipo 1': 'arroz parboilizado',
    'batatas inglesas': 'batata',
    'batata inglesa': 'batata',
    'carne bovina moida': 'carne moida',
    'carne bovina moida de patinho': 'patinho moido',
    'carne moida de patinho': 'patinho moido',
    'carne moida patinho': 'patinho moido',
    'cebolas brancas': 'cebola branca',
    'cebolas roxas': 'cebola roxa',
    'boneless skinless chicken breast': 'peito de frango sem pele e sem osso',
    'cherry tomato': 'tomate cereja',
    'coxas de frango': 'coxa de frango',
    'feijao carioca tipo 1': 'feijao carioca',
    'feijao preto tipo 1': 'feijao preto',
    'farinha de trigo tipo 1': 'farinha de trigo',
    'file de peito de frango congelado': 'peito de frango congelado',
    'file de peito de frango': 'peito de frango',
    'files de peito de frango': 'peito de frango',
    'leite uht': 'leite',
    'leite uht integral': 'leite integral',
    'leite integral uht': 'leite integral',
    'leite uht desnatado': 'leite desnatado',
    'leite desnatado uht': 'leite desnatado',
    'leite uht semidesnatado': 'leite semidesnatado',
    'leite semidesnatado uht': 'leite semidesnatado',
    'massa alimenticia espaguete': 'espaguete',
    'massa alimenticia parafuso': 'macarrao parafuso',
    'massa alimenticia penne': 'macarrao penne',
    'oleo de soja refinado': 'oleo de soja',
    'oleo de girassol refinado': 'oleo de girassol',
    'sal refinado iodado': 'sal refinado',
    'tomates cereja': 'tomate cereja',
    'tomates italianos': 'tomate italiano',
    'all purpose flour': 'farinha de trigo',
    'aubergine': 'berinjela',
    'azeite de oliva': 'azeite',
    'baking powder': 'fermento quimico',
    'baking soda': 'bicarbonato de sodio',
    'barbecue sauce': 'molho barbecue',
    'barbeque sauce': 'molho barbecue',
    'basil': 'manjericao',
    'batatas': 'batata',
    'bay leaf': 'folha de louro',
    'bay leaves': 'folha de louro',
    'bbq sauce': 'molho barbecue',
    'beans': 'feijao',
    'beef': 'carne bovina',
    'beef broth': 'caldo de carne',
    'beef stock': 'caldo de carne',
    'beetroot': 'beterraba',
    'bell pepper': 'pimentao',
    'black beans': 'feijao preto',
    'black pepper': 'pimenta do reino',
    'bread': 'pao',
    'bread rolls': 'paes',
    'broccoli': 'brocolis',
    'broth': 'caldo',
    'brown rice': 'arroz integral',
    'brown sugar': 'acucar mascavo',
    'buns': 'paes',
    'burger buns': 'paes de hamburguer',
    'butter': 'manteiga',
    'cabbage': 'repolho',
    'canned tomatoes': 'tomates enlatados',
    'carrot': 'cenoura',
    'carrots': 'cenoura',
    'cauliflower': 'couve flor',
    'cebolas': 'cebola',
    'celery': 'aipo',
    'cenouras': 'cenoura',
    'cheese': 'queijo',
    'cherry tomatoes': 'tomates cereja',
    'chicken': 'frango',
    'chicken breast': 'peito de frango',
    'chicken breasts': 'peito de frango',
    'chicken broth': 'caldo de frango',
    'chicken stock': 'caldo de frango',
    'chickpeas': 'grao de bico',
    'chives': 'cebolinha',
    'chocolate powder': 'chocolate em po',
    'chopped tomatoes': 'tomates picados',
    'cilantro': 'coentro',
    'cinnamon': 'canela',
    'cocoa powder': 'cacau em po',
    'coconut milk': 'leite de coco',
    'condensed milk': 'leite condensado',
    'dulce de leche': 'doce de leite',
    'coriander': 'coentro',
    'courgette': 'abobrinha',
    'cream': 'creme de leite',
    'cucumber': 'pepino',
    'cumin': 'cominho',
    'dark chocolate': 'chocolate amargo',
    'dill': 'endro',
    'double cream': 'creme de leite com alto teor de gordura',
    'egg': 'ovo',
    'egg whites': 'claras de ovo',
    'egg yolk': 'gema de ovo',
    'eggplant': 'berinjela',
    'eggs': 'ovo',
    'fish': 'peixe',
    'flour': 'farinha',
    'garlic': 'alho',
    'garlic clove': 'dente de alho',
    'garlic cloves': 'dente de alho',
    'ginger': 'gengibre',
    'green bell pepper': 'pimentao verde',
    'green pepper': 'pimenta verde',
    'ground beef': 'carne moida',
    'ground black pepper': 'pimenta do reino moida',
    'ground pork': 'carne suina moida',
    'hamburger buns': 'paes de hamburguer',
    'heavy cream': 'creme de leite fresco',
    'honey': 'mel',
    'icing sugar': 'acucar de confeiteiro',
    'leek': 'alho poro',
    'leeks': 'alhos poros',
    'lemon': 'limao',
    'lemon juice': 'suco de limao',
    'lemon zest': 'raspas de limao',
    'lentils': 'lentilhas',
    'manteiga de amendoim': 'pasta de amendoim',
    'margarine': 'margarina',
    'massa alimenticia': 'macarrao',
    'milk': 'leite',
    'milk powder': 'leite em po',
    'minced beef': 'carne moida',
    'minced pork': 'carne suina moida',
    'molho ao sugo': 'molho de tomate',
    'mozzarella': 'mucarela',
    'mushroom': 'cogumelo',
    'mushrooms': 'cogumelo',
    'nutmeg': 'noz moscada',
    'oil': 'oleo',
    'olive oil': 'azeite',
    'onion': 'cebola',
    'onions': 'cebola',
    'ovos': 'ovo',
    'folhas de louro': 'folha de louro',
    'cogumelos': 'cogumelo',
    'peitos de frango': 'peito de frango',
    'dentes de alho': 'dente de alho',
    'batatas doces': 'batata doce',
    'parmesan': 'parmesao',
    'parmesan cheese': 'queijo parmesao',
    'parsley': 'salsinha',
    'passata de tomate': 'passata',
    'pasta': 'macarrao',
    'peanut butter': 'pasta de amendoim',
    'peas': 'ervilhas',
    'pepper': 'pimenta',
    'plain flour': 'farinha de trigo',
    'pork': 'carne suina',
    'pork chops': 'bistecas de porco',
    'pork loin': 'lombo suino',
    'pork mince': 'carne suina moida',
    'pork shoulder': 'paleta suina',
    'potato': 'batata',
    'potatoes': 'batata',
    'powdered milk': 'leite em po',
    'prawns': 'camaroes',
    'pulled pork': 'carne suina desfiada',
    'pumpkin': 'abobora',
    'red bell pepper': 'pimentao vermelho',
    'red cabbage': 'repolho roxo',
    'red onion': 'cebola roxa',
    'red pepper': 'pimenta vermelha',
    'rice': 'arroz',
    'rice flour': 'farinha de arroz',
    'rice noodles': 'macarrao de arroz',
    'rice pancakes': 'panqueca de arroz',
    'rice paper': 'papel de arroz',
    'rice vinegar': 'vinagre de arroz',
    'rosemary': 'alecrim',
    'salmon': 'salmao',
    'salt': 'sal',
    'sea salt': 'sal marinho',
    'self raising flour': 'farinha de trigo com fermento',
    'shrimp': 'camarao',
    'sour cream': 'creme azedo',
    'soy sauce': 'molho de soja',
    'spaghetti': 'espaguete',
    'spring onions': 'cebolinhas',
    'stock': 'caldo',
    'sugar': 'acucar',
    'sugo': 'molho de tomate',
    'sugo de tomate': 'molho de tomate',
    'sunflower oil': 'oleo de girassol',
    'sweet potato': 'batata doce',
    'sweet potatoes': 'batata doce',
    'thyme': 'tomilho',
    'tomates': 'tomate',
    'tomato': 'tomate',
    'tomato passata': 'passata',
    'tomato paste': 'extrato de tomate',
    'tomato pulp': 'polpa de tomate',
    'tomato puree': 'pure de tomate',
    'tomato sauce': 'molho de tomate',
    'tomatoes': 'tomate',
    'tuna': 'atum',
    'turmeric': 'curcuma',
    'unsalted butter': 'manteiga sem sal',
    'vanilla extract': 'extrato de baunilha',
    'vegetable broth': 'caldo de legumes',
    'vegetable oil': 'oleo vegetal',
    'vegetable stock': 'caldo de legumes',
    'vegetable stock cube': 'cubo de caldo de legumes',
    'vinegar': 'vinagre',
    'water': 'agua',
    'white cabbage': 'repolho branco',
    'white rice': 'arroz branco',
    'white sugar': 'acucar branco',
    'whole milk': 'leite integral',
    'worcestershire sauce': 'molho ingles',
    'yeast': 'fermento biologico',
    'yoghurt': 'iogurte',
    'yogurt': 'iogurte',
    'zucchini': 'abobrinha',
  };

  static final _stockPackageSuffix = RegExp(
    r'(?:\s+|\s*\(\s*)'
    r'(?:(?:pacote|embalagem|lata|caixa|frasco|garrafa|sach[eê])\s+(?:de\s+)?)?'
    r'\d+(?:[.,]\d+)?\s*(?:kg|g|ml|l|un(?:id(?:ades?)?)?)'
    r'\.?\s*\)?\s*$',
    caseSensitive: false,
  );

  String stockLabel(String name) =>
      normalizeText(name.trim().replaceFirst(_stockPackageSuffix, ''));

  String stockName(String name, {String? brand}) {
    final text = _cleanStockName(name, brand: brand);
    return _shortMeatCuts[text] ?? _stockNames[text] ?? text;
  }

  String _cleanStockName(String name, {String? brand}) {
    final withoutPackage = name.replaceFirst(_stockPackageSuffix, '');
    var text = normalizeText(
      withoutPackage.replaceAll(
        RegExp(
          r'\b\d+(?:[.,]\d+)?\s*(?:kg|g|ml|l|unidades?)\b',
          caseSensitive: false,
        ),
        ' ',
      ),
    );
    final label = normalizeText(brand ?? '');
    if (label.isNotEmpty && text != label) {
      text = ' $text '.replaceAll(' $label ', ' ').trim();
    }
    text = text
        .replaceAll(
          RegExp(r'\b(?:camil|barilla|italac|itambe|sadia|renata|tio joao)\b'),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    text = text.replaceFirst(
      RegExp(
        r' (?:bem )?(?:picad[oa]s?|fatiad[oa]s?|descascad[oa]s?|'
        r'em cubos|em rodelas|em fatias|em tiras)$',
      ),
      '',
    );
    return text;
  }

  // Só aceita a variedade quando o nome inteiro a identifica. Por exemplo,
  // "biscoito de arroz integral" não identifica um lote de arroz integral.
  IdentifiedIngredient? stockVariety(String name) {
    final item = identifyDetailed(name);
    if (item == null) return null;
    final base = normalizeText(item.categoryName);
    if (name == base) return item;
    for (final variety
        in _varieties[item.categoryKey] ?? const <IngredientVariety>[]) {
      if (variety.key != item.varietyKey) continue;
      for (final alias in [variety.name, ...variety.aliases]) {
        final word = normalizeText(alias);
        if (name == word || name == '$base $word') return item;
      }
    }
    return null;
  }

  IngredientMatch compareIngredients({
    required String pantryProductName,
    required String recipeIngredientName,
  }) {
    final pantry = identifyDetailed(pantryProductName);
    final recipe = identifyDetailed(recipeIngredientName);
    final type = pantry == null || recipe == null
        ? IngredientMatchType.unknown
        : matchType(pantry, recipe);
    return IngredientMatch(
      type: type,
      pantryIngredient: pantry,
      recipeIngredient: recipe,
    );
  }

  IngredientMatchType matchType(
    IdentifiedIngredient pantry,
    IdentifiedIngredient recipe,
  ) {
    final pantryKey = pantry.categoryKey;
    final recipeKey = recipe.categoryKey;
    final pantryVariety = pantry.varietyKey;
    final recipeVariety = recipe.varietyKey;

    if (pantryKey != recipeKey) {
      if (!pantry.hasVariety &&
          (_searchFamilies[pantryKey]?.contains(recipeKey) ?? false)) {
        return IngredientMatchType.sameCategory;
      }
      if (pantryKey == 'chocolate' &&
          pantryVariety == 'em_po' &&
          recipeKey == 'cacau') {
        return IngredientMatchType.differentVariety;
      }
      return IngredientMatchType.incompatible;
    }

    if (pantryVariety == recipeVariety) {
      return pantryVariety == null
          ? IngredientMatchType.sameCategory
          : IngredientMatchType.exact;
    }
    if (pantryVariety == null) {
      return IngredientMatchType.sameCategory;
    }

    // Uma referência genérica pode aceitar a variedade informada.
    // Chocolate em pó e granulado precisam de uma referência compatível.
    if (recipeVariety == null &&
        !(pantryKey == 'chocolate' &&
            (pantryVariety == 'em_po' || pantryVariety == 'granulado')) &&
        !(pantryKey == 'farinha_trigo' &&
            (pantryVariety == 'com_fermento' || pantryVariety == 'integral'))) {
      return IngredientMatchType.differentVariety;
    }

    const darkChocolate = {'amargo', 'meio_amargo'};
    if (pantryKey == 'chocolate' &&
        darkChocolate.contains(pantryVariety) &&
        darkChocolate.contains(recipeVariety)) {
      return IngredientMatchType.sameCategory;
    }

    const solidChocolate = {
      'barra',
      'amargo',
      'meio_amargo',
      'ao_leite',
      'branco',
    };
    if (pantryKey == 'chocolate' &&
        solidChocolate.contains(pantryVariety) &&
        solidChocolate.contains(recipeVariety)) {
      return IngredientMatchType.differentVariety;
    }
    if ((pantryKey == 'macarrao' || pantryKey == 'fermento_biologico') &&
        recipeVariety != null) {
      return IngredientMatchType.differentVariety;
    }
    return IngredientMatchType.incompatible;
  }

  List<NormalizedIngredient> identifyAll(List<String> productNames) {
    final found = <String, NormalizedIngredient>{};
    for (final name in productNames) {
      final ingredient = identify(name);
      if (ingredient != null) {
        found.putIfAbsent(ingredient.key, () => ingredient);
      }
    }
    return found.values.toList(growable: false);
  }

  List<String> searchTermsFor(List<String> productNames) {
    return {
      for (final name in productNames)
        if (identifyDetailed(name) case final ingredient?)
          ...searchTermsForIngredient(ingredient),
    }.toList(growable: false);
  }

  Set<String> searchTermsForIngredient(
    IdentifiedIngredient ingredient, {
    bool includeAdaptations = false,
  }) {
    final category = ingredient.category;
    final varieties = _varieties[category.key] ?? <IngredientVariety>[];
    if (!ingredient.hasVariety) {
      return {
        ...category.searchTerms,
        for (final variety in varieties) ...variety.searchTerms,
        for (final member in _ingredients)
          if (_searchFamilies[category.key]?.contains(member.key) ?? false) ...{
            ...member.searchTerms,
            for (final variety
                in _varieties[member.key] ?? <IngredientVariety>[])
              ...variety.searchTerms,
          },
      };
    }

    final variety = varieties.firstWhere(
      (entry) => entry.key == ingredient.varietyKey,
    );
    return {
      ...variety.searchTerms,
      if (category.key == 'chocolate' && variety.key == 'em_po') 'cocoa powder',
      if (includeAdaptations)
        for (final term in category.searchTerms.followedBy(
          varieties.expand((entry) => entry.searchTerms),
        ))
          if (identifyDetailed(term) case final reference?)
            if (matchType(ingredient, reference) ==
                IngredientMatchType.differentVariety)
              term,
    };
  }

  String normalizeText(String value) {
    var text = value.toLowerCase().trim();
    const accents = {
      'á': 'a',
      'à': 'a',
      'â': 'a',
      'ã': 'a',
      'ä': 'a',
      'é': 'e',
      'ê': 'e',
      'è': 'e',
      'í': 'i',
      'ì': 'i',
      'ó': 'o',
      'ô': 'o',
      'õ': 'o',
      'ú': 'u',
      'ü': 'u',
      'ç': 'c',
      'ñ': 'n',
    };
    for (final entry in accents.entries) {
      text = text.replaceAll(entry.key, entry.value);
    }
    return text
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  bool _containsPhrase(String text, String phrase) {
    if (phrase.isEmpty) return false;
    return ' $text '.contains(' $phrase ');
  }
}
