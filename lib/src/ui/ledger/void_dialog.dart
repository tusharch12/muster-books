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
}) {
  return showDialog<String>(
    context: context,
    builder: (context) => _VoidReasonDialog(
      title: title,
      body: body,
      confirmLabel: confirmLabel,
    ),
  );
}

/// The void-reason dialog's content, as its own [StatefulWidget] so its
/// [TextEditingController] is disposed by the framework itself - only once
/// this subtree is actually removed from the tree, which is after the
/// dialog's exit transition finishes.
///
/// Disposing the controller manually right after `showDialog` resolves - the
/// shape this dialog used before - races that same transition: `showDialog`'s
/// future completes as soon as the route is popped, not once its
/// still-playing exit animation finishes, so a still-visible
/// `AnimatedBuilder` frame could rebuild this dialog's `TextField` against a
/// controller that was just disposed out from under it - a
/// "TextEditingController was used after being disposed" assertion severe
/// enough to crash the whole app, not just this dialog. See the identical
/// fix (and fuller explanation) on `_AddPartyDialog` in
/// `ledger_accounts_screen.dart`.
class _VoidReasonDialog extends StatefulWidget {
  const _VoidReasonDialog({
    required this.title,
    required this.body,
    required this.confirmLabel,
  });

  final String title;
  final String body;
  final String confirmLabel;

  @override
  State<_VoidReasonDialog> createState() => _VoidReasonDialogState();
}

class _VoidReasonDialogState extends State<_VoidReasonDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reason = _controller.text.trim();
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.body),
          const SizedBox(height: 14),
          TextField(
            controller: _controller,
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
          child: Text(widget.confirmLabel),
        ),
      ],
    );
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
