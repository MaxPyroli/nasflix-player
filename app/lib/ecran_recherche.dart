import 'package:flutter/material.dart';

import 'donnees.dart';
import 'theme_appli.dart';
import 'voyage.dart';
import 'widgets.dart';

class EcranRecherche extends StatefulWidget {
  final Config config;
  final ThemeAppli theme;
  final Catalogue catalogue;
  final void Function(Film) onOuvrir;
  final Offset? origine; // centre de la loupe cliquée : elle glisse de là jusqu'en haut
  const EcranRecherche({super.key, required this.config, required this.theme, required this.catalogue, required this.onOuvrir, this.origine});

  @override
  State<EcranRecherche> createState() => _EtatRecherche();
}

class _EtatRecherche extends State<EcranRecherche> {
  final _saisie = TextEditingController();

  @override
  void dispose() {
    _saisie.dispose();
    super.dispose();
  }

  Widget _champ() {
    final t = widget.theme;
    OutlineInputBorder bord(Color c) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(40),
      borderSide: BorderSide(color: c, width: 1.5),
    );
    return TextField(
      controller: _saisie,
      autofocus: true,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        hintText: 'Un film, une série…',
        hintStyle: TextStyle(color: t.texteSecondaire),
        filled: true,
        fillColor: t.surface,
        contentPadding: const EdgeInsets.symmetric(vertical: 14),
        prefixIcon: Padding(
          padding: const EdgeInsets.only(left: 16, right: 10),
          child: Icon(Icons.search_rounded, color: t.texteSecondaire),
        ),
        suffixIcon: _saisie.text.isEmpty
            ? null
            : Padding(
                padding: const EdgeInsets.only(right: 8),
                child: IconButton(tooltip: 'Effacer', icon: const Icon(Icons.close_rounded, size: 20), onPressed: () => setState(_saisie.clear)),
              ),
        border: bord(Colors.transparent),
        enabledBorder: bord(Colors.transparent),
        focusedBorder: bord(t.accent.withValues(alpha: 0.7)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    final vide = _saisie.text.trim().isEmpty;
    // Champ vide : on propose les nouveautés plutôt qu'une page blanche.
    final res = vide ? widget.catalogue.recents() : widget.catalogue.chercher(_saisie.text);
    final titre = vide ? 'Ajoutés récemment' : '${res.length} résultat${res.length > 1 ? 's' : ''}';
    return EcranVoyage(
      theme: t,
      origine: widget.origine,
      icone: Icons.search_rounded,
      largeurEnTete: 720,
      enTete: _champ(),
      corps: res.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.movie_filter_rounded, size: 48, color: t.texteSecondaire.withValues(alpha: 0.5)),
                                const SizedBox(height: 12),
                                Text('Aucun résultat', style: TextStyle(color: t.texteSecondaire)),
                              ],
                            ),
                          )
                        : SingleChildScrollView(
                            key: ValueKey(titre),
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                                  child: Text(titre, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.3)),
                                ),
                                Wrap(
                                  children: [
                                    for (final f in res)
                                      CarteFilm(
                                        key: ValueKey(f.chemin),
                                        film: f,
                                        config: widget.config,
                                        theme: t,
                                        onTap: () {
                                          Navigator.pop(context);
                                          widget.onOuvrir(f);
                                        },
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
    );
  }
}
