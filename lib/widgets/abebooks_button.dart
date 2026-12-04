import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/abebooks_url_builder.dart';

typedef ExternalUriLauncher = Future<bool> Function(Uri uri);

class AbeBooksButton extends StatelessWidget {
  const AbeBooksButton({
    super.key,
    required this.isbn,
    this.launcher,
    this.urlBuilder = const AbeBooksUrlBuilder(),
  });

  final String isbn;
  final ExternalUriLauncher? launcher;
  final AbeBooksUrlBuilder urlBuilder;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Compare this ISBN on AbeBooks',
      hint: 'Opens an external search. Asking prices are not valuations.',
      excludeSemantics: true,
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 56),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        ),
        icon: const Icon(Icons.open_in_new),
        label: const Text('Compare on AbeBooks'),
        onPressed: () => _openSearch(context),
      ),
    );
  }

  Future<void> _openSearch(BuildContext context) async {
    final uri = urlBuilder.searchByIsbn(isbn);
    var launched = false;
    try {
      launched = await (launcher ?? _launchExternal)(uri);
    } on Exception {
      launched = false;
    }
    if (!launched && context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text(
            'Could not open AbeBooks. Check your connection and try again.',
          ),
        ),
      );
    }
  }

  static Future<bool> _launchExternal(Uri uri) => launchUrl(
    uri,
    mode: LaunchMode.externalApplication,
    webOnlyWindowName: '_blank',
  );
}
