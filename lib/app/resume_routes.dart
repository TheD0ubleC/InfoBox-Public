import 'package:flutter/widgets.dart';

import 'controller.dart';
import 'route.dart';
import '../core/models.dart';
import '../features/cards/card_packs.dart';
import '../features/cards/card_presentation.dart';
import '../features/cards/gallery.dart';
import '../features/entries/detail.dart';
import '../features/entries/editor.dart';
import '../features/entries/order_page.dart';
import '../features/settings/settings.dart';
import '../features/security/security_page.dart';

InfoRoute<void>? resumeRoute(
  VaultController controller,
  Map<String, dynamic> snapshot,
) {
  final location = SessionLocation.fromJson(
    Map<String, dynamic>.from(snapshot['location']),
  );
  final state = Map<String, dynamic>.from(snapshot['state']);
  final args = location.arguments;
  Widget page;
  switch (location.page) {
    case 'detail':
      final id = args['id'] as String;
      if (!controller.vault!.active.any((e) => e.id == id)) return null;
      page = EntryDetail(controller: controller, id: id);
    case 'card_presentation':
      final id = args['id'] as String;
      if (!controller.vault!.active.any(
        (e) => e.id == id && e.kind == EntryKind.card,
      )) {
        return null;
      }
      page = CardPresentation(controller: controller, id: id);
    case 'editor':
      VaultEntry? entry;
      if (args['id'] != null) {
        for (final e in controller.vault!.active) {
          if (e.id == args['id']) entry = e;
        }
        if (entry == null) return null;
        final revision = state['baseRevision'];
        if (revision != null && revision != entry.revision) return null;
      } else if (controller.vault!.entries.any(
        (e) => e.id == state['draftId'],
      )) {
        // A save may have committed just before the process was reclaimed.
        return null;
      }
      page = EntryEditor(
        controller: controller,
        kind: EntryKind.values.byName(args['kind']),
        entry: entry,
      );
    case 'settings':
      page = SettingsPage(controller: controller);
    case 'order':
      page = EntryOrderPage(
        controller: controller,
        kind: EntryKind.values.byName(args['kind']),
      );
    case 'card_group':
      page = CardGroupPage(
        controller: controller,
        groupId: args['id'] as String,
      );
    case 'card_packs':
      page = CardPacksPage(controller: controller);
    case 'card_pack_editor':
      final id = args['id'];
      final pack = controller.vault!.cardPacks
          .where((p) => p.id == id)
          .firstOrNull;
      if (id != null && pack == null) return null;
      page = CardPackEditor(controller: controller, pack: pack);
    case 'security':
      page = SecurityPage(controller: controller);
    case 'import':
      page = ImportPreview(
        controller: controller,
        incoming: Vault.fromJson(Map<String, dynamic>.from(state['incoming'])),
      );
    case 'version':
      page = resumeVersionPage(args);
    default:
      return null;
  }
  return InfoRoute<void>(
    builder: (_) => page,
    location: location,
    restoredState: state,
  );
}
