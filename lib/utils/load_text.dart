// Match legacy payment labels without rewriting free-form messages or URLs.
final _loadLabel = RegExp(
  r'^(?:wallet\s+)?top[\s_-]*up(?=$|\s+via\s+|\s*[:(]|\s+[-–—]\s+)',
  caseSensitive: false,
);
final _loadPrompt = RegExp(
  r'\bplease top[ -]?up(?: your (?:toda load|wallet|balance))?(?=$|[.!?,]| or )',
  caseSensitive: false,
);

String formatLoadText(String text) => text
    .replaceFirst(_loadLabel, 'Buy Load')
    .replaceAll(_loadPrompt, 'Please buy load');
