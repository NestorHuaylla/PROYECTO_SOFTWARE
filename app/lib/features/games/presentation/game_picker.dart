import 'dart:async';

import 'package:flutter/material.dart';

import '../../home/presentation/screens/home_screen.dart';
import '../data/game_search.dart';
import '../domain/game.dart';
import 'rawg_credit.dart';

Future<GameChoice?> showGamePicker(
  BuildContext context,
  KadirPalette palette, {
  String initialQuery = '',
  GameSearch? search,
}) => showModalBottomSheet<GameChoice>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  backgroundColor: palette.surface,
  builder: (_) =>
      _GamePicker(palette, initialQuery, search ?? configuredGameSearch()),
);

class _GamePicker extends StatefulWidget {
  final KadirPalette palette;
  final String initialQuery;
  final GameSearch? search;
  const _GamePicker(this.palette, this.initialQuery, this.search);

  @override
  State<_GamePicker> createState() => _GamePickerState();
}

class _GamePickerState extends State<_GamePicker> {
  KadirPalette get p => widget.palette;
  late final _input = TextEditingController(text: widget.initialQuery);
  Timer? _timer;
  int _generation = 0;
  bool _loading = false;
  bool _offline = false;
  List<GameChoice> _games = [];
  GameChoice? _selected;

  @override
  void initState() {
    super.initState();
    _update(_input.text);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _input.dispose();
    super.dispose();
  }

  void _update(String input) {
    _timer?.cancel();
    final generation = ++_generation;
    final search = widget.search;
    final text = cleanTitle(input);
    _games = gameSuggestions(text, const []);
    _offline = false;
    _loading =
        search != null &&
        text.length >= 2 &&
        normalizeGameTitle(text).isNotEmpty;
    if (!_loading) return;
    _timer = Timer(const Duration(milliseconds: 400), () async {
      try {
        final results = await search!(gameQuery(text));
        if (!mounted || generation != _generation) return;
        setState(() {
          _games = gameSuggestions(text, results);
          _loading = false;
        });
      } catch (_) {
        if (!mounted || generation != _generation) return;
        setState(() {
          _offline = true;
          _loading = false;
        });
      }
    });
  }

  Widget _row(GameChoice game, {bool manual = false}) {
    final id = game.rawgId;
    final details = [
      if (manual)
        'Usar el texto que escribí'
      else if (id == null)
        'Catálogo local'
      else ...[
        ...game.platforms,
        if (_games.where((g) => g.label == game.label).length > 1) 'RAWG #$id',
      ],
    ];
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        manual ? Icons.edit_outlined : Icons.sports_esports_outlined,
        color: p.primary,
      ),
      title: Text(
        game.label,
        style: TextStyle(color: p.textMain, fontWeight: FontWeight.w600),
      ),
      subtitle: details.isEmpty
          ? null
          : Text(details.join(' · '), style: TextStyle(color: p.textMuted)),
      trailing: _selected == null
          ? Icon(Icons.chevron_right, color: p.textMuted)
          : null,
      onTap: _selected != null
          ? null
          : () {
              FocusScope.of(context).unfocus();
              setState(() => _selected = game);
            },
    );
  }

  @override
  Widget build(BuildContext context) {
    final query = cleanTitle(_input.text);
    final selected = _selected;
    final hasRawg = _games.any((game) => game.rawgId != null);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final compact = MediaQuery.sizeOf(context).height - keyboard < 280;
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: FractionallySizedBox(
        heightFactor: selected == null || compact ? .9 : .58,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              children: [
                if (!compact)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          selected == null
                              ? 'Buscar videojuego'
                              : '¿Es este tu juego?',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: p.textMain,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Cerrar',
                        icon: Icon(Icons.close, color: p.textMuted),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                if (selected == null)
                  TextField(
                    key: const ValueKey('game-query'),
                    controller: _input,
                    autocorrect: false,
                    maxLength: 80,
                    textInputAction: TextInputAction.search,
                    style: TextStyle(color: p.textMain),
                    decoration: InputDecoration(
                      hintText: 'Nombre o abreviatura',
                      hintStyle: TextStyle(color: p.textMuted),
                      counterText: '',
                      prefixIcon: Icon(Icons.search, color: p.primary),
                      suffixIcon: _input.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Borrar búsqueda',
                              icon: Icon(Icons.clear, color: p.textMuted),
                              onPressed: () => setState(() {
                                _input.clear();
                                _update('');
                              }),
                            ),
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (text) => setState(() => _update(text)),
                  ),
                Expanded(
                  child: ListView(
                    key: ValueKey((query, selected)),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    children: [
                      if (selected != null) ...[
                        _row(selected, manual: !_games.contains(selected)),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: p.primary,
                            foregroundColor: p.isDark ? p.bgMain : Colors.white,
                          ),
                          onPressed: () => Navigator.pop(context, selected),
                          child: const Text('Usar este juego'),
                        ),
                        TextButton(
                          onPressed: () => setState(() => _selected = null),
                          child: Text(
                            'Volver a buscar',
                            style: TextStyle(color: p.primary),
                          ),
                        ),
                      ] else if (_loading)
                        LinearProgressIndicator(color: p.primary)
                      else ...[
                        if (_offline)
                          Text(
                            'No se pudo consultar RAWG. Puedes usar el catálogo local o escribir el título.',
                            style: TextStyle(color: p.textMuted),
                          ),
                        if (_games.isEmpty)
                          Text(
                            'No encontramos coincidencias.',
                            style: TextStyle(color: p.textMuted),
                          ),
                        for (final game in _games) _row(game),
                        if (normalizeGameTitle(query).isNotEmpty &&
                            !_games.any((g) => g.label == query))
                          _row(GameChoice(query), manual: true),
                      ],
                      if (compact && hasRawg) RawgCredit(p.primary),
                    ],
                  ),
                ),
                if (!compact && hasRawg) RawgCredit(p.primary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
