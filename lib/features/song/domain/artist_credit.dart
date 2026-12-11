/// Separa un credito como «Daft Punk, Pharrell Williams y Nile Rodgers» en
/// sus artistas.
///
/// YouTube Music une los nombres con comas y, al final, «y», «&» o «and»;
/// tambien aparecen «feat.» y «ft.». Un nombre sin separadores se devuelve
/// tal cual. Quita el sufijo «- Topic» de los canales automaticos.
List<String> splitArtistNames(String credit) {
  final clean = credit
      .replaceFirst(RegExp(r'\s*[-–—]\s*topic\s*$', caseSensitive: false), '')
      .trim();
  if (clean.isEmpty) return const [];
  final names = clean
      .split(_separators)
      .map((name) => name.trim())
      .where((name) => name.isNotEmpty)
      .toList();
  return names.isEmpty ? [clean] : names;
}

final _separators = RegExp(
  r'\s*,\s*|\s+(?:y|&|and|feat\.?|ft\.?|featuring)\s+',
  caseSensitive: false,
);

/// Elige el credito mas completo entre el autor del video (un solo canal,
/// p. ej. «Daft Punk») y el del catalogo («Daft Punk, Pharrell Williams y
/// Nile Rodgers»). El del catalogo gana si incluye al del video y nombra a
/// mas artistas.
String? richerArtistCredit(String? videoAuthor, String? catalogCredit) {
  final video = videoAuthor?.trim() ?? '';
  final catalog = catalogCredit?.trim() ?? '';
  if (catalog.isEmpty) return video.isEmpty ? videoAuthor : video;
  if (video.isEmpty) return catalog;
  final videoNames = splitArtistNames(video).map((n) => n.toLowerCase());
  final catalogNames = splitArtistNames(catalog);
  final lowerCatalog = catalogNames.map((n) => n.toLowerCase()).toSet();
  final covers = videoNames.every(lowerCatalog.contains);
  return covers && catalogNames.length > 1 ? catalog : video;
}
