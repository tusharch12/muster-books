import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Shown next to a "Send via WhatsApp" action whenever `toWhatsAppNumber`
/// (`lib/src/core/phone.dart`) returns `null` - for a number that is missing
/// outright and for one that is present but not exactly 10 digits alike.
/// `toWhatsAppNumber` collapses both cases into the same `null`, so the
/// caller has no way to tell them apart either; `docs/messaging-requirements.md`
/// §4 offers two example wordings ("No phone number on file" / "Phone number
/// looks incomplete") and explicitly leaves picking one to the builder. This
/// is the one string, reused at every call site in worker and bill
/// messaging, so a person who sees it once recognises it everywhere.
const String missingPhoneReason = 'No phone number on file';

/// Opens the recipient's own WhatsApp chat with [text] pre-filled, via the
/// `wa.me` deep link (`docs/messaging-requirements.md` §1).
///
/// [phoneDigits] must already be the full international form
/// `toWhatsAppNumber` produces (e.g. `"919811012345"`) - this function does
/// no validation of its own and trusts the caller to have blocked the
/// action already for a number that function rejected.
///
/// This only hands off to WhatsApp; it never writes to Firestore and never
/// knows whether the admin actually tapped send inside the chat it opened -
/// see §1 and §10's "should a sent message be logged" row, both of which
/// leave this as a fire-and-forget handoff by design.
Future<void> sendWhatsAppMessage(
  BuildContext context, {
  required String phoneDigits,
  required String text,
}) async {
  final uri = Uri.parse(
    'https://wa.me/$phoneDigits?text=${Uri.encodeComponent(text)}',
  );
  var opened = false;
  try {
    opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    opened = false;
  }
  // A failed or missing WhatsApp install must say so, not do nothing - the
  // one UX requirement §1 places on this app's side of the handoff.
  if (!opened && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Could not open WhatsApp.')),
    );
  }
}

/// A "Send via WhatsApp" action that disables itself with a plain-text
/// reason rather than hiding, per `docs/messaging-requirements.md` §4 (Fork
/// 6) - a missing or malformed number blocks the tap, it never silently does
/// nothing and it is never the surrounding role gate's job to explain. The
/// role gate itself (whether this button exists at all) stays the caller's
/// decision, made before this widget is ever built - see each call site.
///
/// Shared by every send action in this feature (worker attendance, salary
/// slip, bill) so the disabled-reason rendering is written once.
class WhatsAppSendButton extends StatelessWidget {
  const WhatsAppSendButton({
    required this.label,
    required this.icon,
    required this.disabledReason,
    required this.onSend,
    super.key,
  });

  final String label;
  final IconData icon;

  /// Null means the number is usable and the button is enabled; any other
  /// value is shown underneath the (disabled) button verbatim.
  final String? disabledReason;

  /// Only ever invoked while [disabledReason] is null - the caller is
  /// expected to have the already-validated phone digits closed over here,
  /// not re-passed through this widget.
  final Future<void> Function(BuildContext context) onSend;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OutlinedButton.icon(
          onPressed: disabledReason == null ? () => onSend(context) : null,
          icon: Icon(icon),
          label: Text(label),
        ),
        if (disabledReason case final String reason)
          Padding(
            padding: const EdgeInsets.only(top: 4, left: 4),
            child: Text(
              reason,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: scheme.error),
            ),
          ),
      ],
    );
  }
}
