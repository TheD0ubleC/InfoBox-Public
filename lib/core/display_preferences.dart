enum HomeCategory { all, card, email, phone }

enum CardGrouping { none, network, packs }

enum CardStackStyle { none, wallet, compact, offset, fan }

class DisplayPreferences {
  const DisplayPreferences({
    this.startPage = HomeCategory.all,
    this.cardGrouping = CardGrouping.network,
    this.cardStack = CardStackStyle.none,
  });

  final HomeCategory startPage;
  final CardGrouping cardGrouping;
  final CardStackStyle cardStack;

  DisplayPreferences copy({
    HomeCategory? startPage,
    CardGrouping? cardGrouping,
    CardStackStyle? cardStack,
  }) => DisplayPreferences(
    startPage: startPage ?? this.startPage,
    cardGrouping: cardGrouping ?? this.cardGrouping,
    cardStack: cardStack ?? this.cardStack,
  );

  Map<String, dynamic> toJson() => {
    'startPage': startPage.name,
    'cardGrouping': cardGrouping.name,
    'cardStack': cardStack.name,
  };

  factory DisplayPreferences.fromJson(Map<String, dynamic> value) =>
      DisplayPreferences(
        startPage: HomeCategory.values.byName(
          value['startPage'] as String? ?? 'all',
        ),
        cardGrouping: CardGrouping.values.byName(
          value['cardGrouping'] as String? ?? 'network',
        ),
        cardStack: CardStackStyle.values.byName(
          value['cardStack'] as String? ?? 'none',
        ),
      );
}

class CardPack {
  CardPack({
    required this.id,
    required this.name,
    required Iterable<String> cards,
  }) : cards = List.unmodifiable(cards);
  final String id, name;
  final List<String> cards;

  CardPack withCards(Iterable<String> values) =>
      CardPack(id: id, name: name, cards: values);

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'cards': cards};

  factory CardPack.fromJson(Map<String, dynamic> value) => CardPack(
    id: value['id'] as String,
    name: value['name'] as String,
    cards: List<String>.from(value['cards'] as List),
  );
}
