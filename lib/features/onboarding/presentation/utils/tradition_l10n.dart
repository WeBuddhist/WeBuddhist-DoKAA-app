import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/core/l10n/tolgee/tolgee_bridge.dart';

/// Tradition names come from the server, which is not translated into every
/// UI language (Vietnamese got English). Their translations live in Tolgee
/// only, under a key derived from the tradition's code, like prayer
/// intentions (`prayer_intention_l10n.dart`): a new tradition needs only its
/// key created in Tolgee, never an app change.
const String traditionKeyPrefix = 'tradition_';

/// Codes are lowercase ASCII words (`pali`, `chinese`, `tibetan`); anything
/// else gets no key.
final RegExp _codePattern = RegExp(r'^[a-z0-9_-]+$');

/// Tolgee key of a tradition's name, `tradition_{code}_name`, or null for an
/// unusable code.
String? traditionNameKey(String code) =>
    _codePattern.hasMatch(code) ? '$traditionKeyPrefix${code}_name' : null;

/// Display name of the tradition with [code] in the UI language: its Tolgee
/// translation, else the server's [serverName], else the code itself (no
/// payload loaded yet, an empty translation, or a key not created yet).
String traditionLabel(
  AppLocalizations l10n,
  String code, {
  String serverName = '',
}) {
  final fallback = serverName.isEmpty ? code : serverName;
  final key = traditionNameKey(code);
  if (key == null) return fallback;
  return TolgeeBridge.get(l10n.localeName, key, () => fallback);
}
