enum HomeCategory { all, card, email, phone }

enum CardGrouping { none, issuer, network, cardType, packs }

enum CardStackStyle { none, wallet, compact, offset, fan }

enum CardStackOpening { page, inline }

enum CardStackScope { all, grouped }

class DisplayPreferences {
  const DisplayPreferences({
    this.startPage = HomeCategory.all,
    this.cardGrouping = CardGrouping.issuer,
    this.cardStack = CardStackStyle.wallet,
    this.stackOpening = CardStackOpening.page,
    this.stackScope = CardStackScope.all,
  });

  final HomeCategory startPage;
  final CardGrouping cardGrouping;
  final CardStackStyle cardStack;
  final CardStackOpening stackOpening;
  final CardStackScope stackScope;

  DisplayPreferences copy({
    HomeCategory? startPage,
    CardGrouping? cardGrouping,
    CardStackStyle? cardStack,
    CardStackOpening? stackOpening,
    CardStackScope? stackScope,
  }) => DisplayPreferences(
    startPage: startPage ?? this.startPage,
    cardGrouping: cardGrouping ?? this.cardGrouping,
    cardStack: cardStack ?? this.cardStack,
    stackOpening: stackOpening ?? this.stackOpening,
    stackScope: stackScope ?? this.stackScope,
  );

  Map<String, dynamic> toJson() => {
    'startPage': startPage.name,
    'cardGrouping': cardGrouping.name,
    'cardStack': cardStack.name,
    'stackOpening': stackOpening.name,
    'stackScope': stackScope.name,
  };

  factory DisplayPreferences.fromJson(Map<String, dynamic> value) =>
      DisplayPreferences(
        startPage: HomeCategory.values.byName(
          value['startPage'] as String? ?? 'all',
        ),
        cardGrouping: CardGrouping.values.byName(
          value['cardGrouping'] as String? ?? 'issuer',
        ),
        cardStack: CardStackStyle.values.byName(
          value['cardStack'] as String? ?? 'wallet',
        ),
        stackOpening: CardStackOpening.values.byName(
          value['stackOpening'] as String? ?? 'page',
        ),
        stackScope: CardStackScope.values.byName(
          value['stackScope'] as String? ?? 'all',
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
