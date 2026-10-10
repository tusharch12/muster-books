import 'package:flutter/material.dart';

/// The one admin-only "void this" confirmation used by both a bill and a
/// plain ledger entry (a payment or a credit note) - see
/// `docs/billing-requirements.md` §2.7: voiding always requires a reason,
/// never a silent undo.
///
/// Shaped on the same house pattern as every other destructive confirmation
/// in this app (`WorkerDetailScreen._confirmExit`, the "Delete this entry?"
/// dialog in `ledger_screen.dart`) - an [AlertDialog] with a cancel and a
/// destructive [FilledButton] - with one addition: the confirm button stays
/// disabled until a reason is typed, because unlike those two actions, this
/// one is not optional to explain.
///
/// Returns the trimmed, non-empty reason, or `null` if the dialog was
/// cancelled with nothing to act on.
Future<String?> promptVoidReason(
  BuildContext context, {
  required String title,
  required String body,
  String confirmLabel = 'Void',
}) async {
  final controller = TextEditingController();
  try {
    return await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) {
          final reason = controller.text.trim();
          return AlertDialog(
            title: Text(title),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(body),
                const SizedBox(height: 14),
                TextField(
                  controller: controller,
                  autofocus: true,
                  textCapitalization: TextCapitalization.sentences,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'Reason (required)',
                    hintText: 'Why is this being voided?',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: reason.isEmpty
                    ? null
                    : () => Navigator.of(context).pop(reason),
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error,
                  foregroundColor: Theme.of(context).colorScheme.onError,
                ),
                child: Text(confirmLabel),
              ),
            ],
          );
        },
      ),
    );
  } finally {
    controller.dispose();
  }
}

/// A small, consistent "this was voided" marker - reused on a bill row, a
/// bill detail screen, and a statement tile, so a voided record reads the
/// same wherever it turns up. Reason text is shown underneath by the caller,
/// since its length varies too much for a fixed-size badge.
class VoidedBadge extends StatelessWidget {
  const VoidedBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        'VOIDED',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
          color: scheme.onErrorContainer,
        ),
      ),
    );
  }
}
