enum CardNetwork { visa, mastercard, jcb, amex, unionpay, discover }

extension CardNetworkInfo on CardNetwork {
  String get label => switch (this) {
    CardNetwork.visa => 'Visa',
    CardNetwork.mastercard => 'Mastercard',
    CardNetwork.jcb => 'JCB',
    CardNetwork.amex => 'Amex',
    CardNetwork.unionpay => '银联',
    CardNetwork.discover => 'Discover',
  };
  String get asset =>
      'assets/card_networks/${switch (this) {
        CardNetwork.mastercard => 'mc',
        CardNetwork.unionpay => 'cup',
        _ => name,
      }}.svg';
  String get transparentAsset => asset.replaceFirst('.svg', '-transparent.svg');
  double get transparentAspectRatio => switch (this) {
    CardNetwork.visa => 40 / 26,
    CardNetwork.mastercard => 40 / 26,
    CardNetwork.jcb => 171 / 131.7,
    CardNetwork.amex => 100 / 28,
    CardNetwork.unionpay => 369.58399 / 228.776,
    CardNetwork.discover => 189.52 / 36.76,
  };
}

CardNetwork? cardNetwork(String name) =>
    switch (name.trim().toLowerCase().replaceAll(RegExp(r'[\s_-]'), '')) {
      'visa' => CardNetwork.visa,
      'mastercard' || '万事达' || '萬事達' => CardNetwork.mastercard,
      'jcb' => CardNetwork.jcb,
      'amex' || 'americanexpress' || '美国运通' || '美國運通' => CardNetwork.amex,
      'unionpay' || 'chinaunionpay' || '银联' || '銀聯' => CardNetwork.unionpay,
      'discover' => CardNetwork.discover,
      _ => null,
    };
