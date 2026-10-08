import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/admin_guard.dart';
import '../../core/roles.dart';
import '../../models/app_user.dart';
import '../../providers/repository_providers.dart';
import '../../providers/user_providers.dart';
import '../common/state_views.dart';
import 'add_user_screen.dart';

/// Who may sign in, and what they may do. Admin-only - reached from Settings.
class UsersScreen extends ConsumerWidget {
  const UsersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usersAsync = ref.watch(usersStreamProvider);
    final session = ref.watch(sessionProvider).valueOrNull;

    return Scaffold(
      appBar: AppBar(title: const Text('Users')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'fab-add-user',
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const AddUserScreen()),
        ),
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Add user'),
      ),
      body: switch (usersAsync) {
        AsyncError(:final error) => ErrorState(
            message: 'Could not load users.\n$error',
            onRetry: () => ref.invalidate(usersStreamProvider),
          ),
        AsyncLoading() when !usersAsync.hasValue => const LoadingState(),
        AsyncValue(:final value) when (value ?? const []).isEmpty => const EmptyState(
            icon: Icons.group_outlined,
            title: 'No users yet',
            message: 'Add the first person who should sign in to this '
                'business.',
          ),
        AsyncValue(:final value) => ListView.builder(
            padding: const EdgeInsets.only(bottom: 96),
            itemCount: value!.length,
            itemBuilder: (context, i) => _UserTile(
              key: ValueKey(value[i].id),
              user: value[i],
              allUsers: value,
              isSelf: value[i].id == session?.uid,
            ),
          ),
      },
    );
  }
}

class _UserTile extends ConsumerWidget {
  const _UserTile({
    required this.user,
    required this.allUsers,
    required this.isSelf,
    super.key,
  });

  final AppUser user;
  final List<AppUser> allUsers;
  final bool isSelf;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final controller = ref.read(userControllerProvider);

    Future<void> changeRole(Role role) async {
      try {
        await controller.changeRole(user.id, role);
      } on LastAdminException catch (e) {
        if (!context.mounted) return;
        _showMessage(context, e.message);
      }
    }

    Future<void> remove() async {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Remove ${user.name}?'),
          content: Text(
            '${user.name} will no longer be able to sign in to this '
            'business. Nothing they marked or recorded is deleted.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: FilledButton.styleFrom(backgroundColor: scheme.error),
              child: const Text('Remove'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
      try {
        await controller.removeUser(user.id);
      } on LastAdminException catch (e) {
        if (!context.mounted) return;
        _showMessage(context, e.message);
      }
    }

    return ListTile(
      leading: CircleAvatar(
        backgroundColor: scheme.secondaryContainer,
        foregroundColor: scheme.onSecondaryContainer,
        child: Text(user.name.isEmpty ? '?' : user.name[0].toUpperCase()),
      ),
      title: Row(
        children: [
          Flexible(
            child: Text(
              user.name,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          if (isSelf) ...[
            const SizedBox(width: 6),
            Text('(you)', style: TextStyle(color: scheme.onSurfaceVariant)),
          ],
        ],
      ),
      subtitle: Text(user.email),
      trailing: PopupMenuButton<Object>(
        onSelected: (value) => switch (value) {
          final Role role => changeRole(role),
          'remove' => remove(),
          _ => null,
        },
        itemBuilder: (context) => [
          for (final role in Role.values)
            CheckedPopupMenuItem(
              value: role,
              checked: role == user.role,
              child: Text(role.label),
            ),
          const PopupMenuDivider(),
          const PopupMenuItem(value: 'remove', child: Text('Remove')),
        ],
        child: Chip(
          label: Text(user.role.label),
          avatar: Icon(
            user.isAdmin ? Icons.shield_outlined : Icons.person_outline,
            size: 18,
          ),
        ),
      ),
    );
  }

  void _showMessage(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}
