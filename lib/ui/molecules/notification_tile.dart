import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/utils/date_utils.dart';
import '../../data/models/app_notification.dart';
import '../atoms/app_text.dart';

class NotificationTile extends StatelessWidget {
  const NotificationTile({
    required this.notification,
    super.key,
    this.onTap,
  });

  final AppNotification notification;
  final VoidCallback? onTap;

  IconData get _icon {
    switch (notification.type) {
      case NotificationType.quarantineDeclared:
        return Icons.warning_amber_rounded;
      case NotificationType.quarantineLifted:
        return Icons.check_circle_outline_rounded;
      case NotificationType.permitsRevoked:
        return Icons.block_rounded;
      case NotificationType.accountCreated:
        return Icons.waving_hand_outlined;
      case NotificationType.general:
        return Icons.notifications_none_rounded;
    }
  }

  Color get _tone {
    switch (notification.type) {
      case NotificationType.quarantineDeclared:
      case NotificationType.permitsRevoked:
        return AppColors.danger;
      case NotificationType.quarantineLifted:
        return AppColors.success;
      case NotificationType.accountCreated:
      case NotificationType.general:
        return AppColors.info;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool unread = !notification.read;
    return MergeSemantics(
      child: Card(
        color: unread ? AppColors.surfaceAlt : AppColors.surface,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: _tone.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  ),
                  child: Icon(_icon, color: _tone, size: 20),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      AppText(
                        notification.title,
                        variant: AppTextVariant.title,
                        fontWeight: unread ? FontWeight.w700 : FontWeight.w500,
                      ),
                      const SizedBox(height: 3),
                      AppText(
                        notification.message,
                        variant: AppTextVariant.caption,
                      ),
                      const SizedBox(height: 4),
                      AppText(
                        formatDateTime(notification.createdAt),
                        variant: AppTextVariant.caption,
                        color: AppColors.inkMuted,
                      ),
                    ],
                  ),
                ),
                if (unread)
                  Semantics(
                    label: 'Unread',
                    child: Container(
                      width: 10,
                      height: 10,
                      margin: const EdgeInsets.only(top: 6),
                      decoration: const BoxDecoration(
                        color: AppColors.primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
