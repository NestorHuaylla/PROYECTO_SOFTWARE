class GameChoice {
  final String name;
  final int? year;
  final int? rawgId;
  final List<String> platforms;

  const GameChoice(
    this.name, {
    this.year,
    this.rawgId,
    this.platforms = const [],
  });

  String get label => year == null ? name : '$name ($year)';
}

// Los alias sirven para buscar. Nunca sustituyen el título que el alumno confirma.
const _aliases = {
  'gta': 'Grand Theft Auto',
  'gta4': 'Grand Theft Auto IV',
  'gtaiv': 'Grand Theft Auto IV',
  'gta5': 'Grand Theft Auto V',
  'gtav': 'Grand Theft Auto V',
  'gta6': 'Grand Theft Auto VI',
  'gtavi': 'Grand Theft Auto VI',
  'gtasa': 'Grand Theft Auto: San Andreas',
  'l4d': 'Left 4 Dead',
  'l4d2': 'Left 4 Dead 2',
  'lol': 'League of Legends',
  'rdr2': 'Red Dead Redemption 2',
  'cod': 'Call of Duty',
  'cs2': 'Counter-Strike 2',
};

const _catalog = [
  'Minecraft',
  'Brawl Stars',
  'Left 4 Dead',
  'Left 4 Dead 2',
  'Grand Theft Auto IV',
  'Grand Theft Auto V',
  'Grand Theft Auto VI',
  'Grand Theft Auto: San Andreas',
  'League of Legends',
  'Red Dead Redemption 2',
  'Counter-Strike 2',
  'Call of Duty',
  'Call of Duty: Mobile',
  'Free Fire',
  'Fortnite',
  'Roblox',
  'Clash Royale',
  'Dota 2',
  'Valorant',
  'Pokémon GO',
  'Rocket League',
];

String cleanTitle(String text) => text.trim().replaceAll(RegExp(r'\s+'), ' ');

String _words(String text) {
  var value = text.toLowerCase().replaceAll(RegExp(r'[\u0300-\u036f]'), '');
  for (final group in const [
    'aáàäâã',
    'eéèëê',
    'iíìïî',
    'oóòöôõ',
    'uúùüû',
    'nñ',
    'cç',
  ]) {
    value = value.replaceAll(RegExp('[$group]'), group[0]);
  }
  return value.replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ').trim();
}

String normalizeGameTitle(String text) {
  final words = _words(text);
  final alias = _aliases[words.replaceAll(' ', '')];
  final tokens = (alias == null ? words : _words(alias)).split(' ');
  const roman = {
    'ii': '2',
    'iii': '3',
    'iv': '4',
    'v': '5',
    'vi': '6',
    'vii': '7',
    'viii': '8',
    'ix': '9',
    'x': '10',
  };
  return tokens.map((word) => roman[word] ?? word).join();
}

final _titles = {
  for (final title in _catalog) normalizeGameTitle(title): title,
};

/// RAWG también puede buscar juegos que no aparecen en el catálogo local.
String gameQuery(String input) {
  final key = normalizeGameTitle(input);
  return _titles[key] ??
      _aliases[_words(input).replaceAll(' ', '')] ??
      cleanTitle(input);
}

bool knownGame(String input) => _titles.containsKey(normalizeGameTitle(input));

// Un error de escritura solo sugiere resultados. No corrige números de entrega.
bool _oneTypo(String a, String b) {
  if (a.length < 5 ||
      (a.length - b.length).abs() > 1 ||
      a.replaceAll(RegExp(r'\D'), '') != b.replaceAll(RegExp(r'\D'), '')) {
    return false;
  }
  var i = 0;
  while (i < a.length && i < b.length && a[i] == b[i]) {
    i++;
  }
  if (i == a.length || i == b.length) return true;
  if (a.length != b.length) {
    return a.substring(i + (a.length > b.length ? 1 : 0)) ==
        b.substring(i + (b.length > a.length ? 1 : 0));
  }
  return a.substring(i + 1) == b.substring(i + 1) ||
      (i + 1 < a.length &&
          a[i] == b[i + 1] &&
          a[i + 1] == b[i] &&
          a.substring(i + 2) == b.substring(i + 2));
}

List<GameChoice> gameSuggestions(String input, List<GameChoice> remote) {
  final key = normalizeGameTitle(input);
  final groups = List.generate(5, (_) => <GameChoice>[]);
  final ids = <int>{};
  final onlineTitles = <String>{};
  void add(GameChoice game) {
    final title = normalizeGameTitle(game.name);
    final id = game.rawgId;
    if (id != null) {
      if (!ids.add(id)) return;
      onlineTitles.add(title);
    } else if (onlineTitles.contains(title)) {
      return;
    }
    if (title == key || normalizeGameTitle(game.label) == key) {
      groups[0].add(game);
    } else if (title.startsWith(key)) {
      groups[1].add(game);
    } else if (title.contains(key)) {
      groups[2].add(game);
    } else if (_oneTypo(key, title)) {
      groups[3].add(game);
    } else if (id != null) {
      groups[4].add(game);
    }
  }

  remote.forEach(add);
  for (final title in _catalog) {
    add(GameChoice(title));
  }
  return groups.expand((group) => group).toList();
}
