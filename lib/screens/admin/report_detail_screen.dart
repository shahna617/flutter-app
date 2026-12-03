import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/widgets/app_scaffold.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/status_chip.dart';
import '../../services/reports_service.dart';

/// Read-only detail view for a single [AdminIncident].
class ReportDetailScreen extends StatelessWidget {
  const ReportDetailScreen({
    super.key,
    required this.incident,
  });

  final AdminIncident incident;

  /// Formats date as "14 Nov" in local time without external packages.
  String _formatDate(DateTime? dateTime) {
    if (dateTime == null) return 'Unknown date';
    final local = dateTime.toLocal();
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${local.day} ${months[local.month - 1]}';
  }

  bool _isVideoUrl(String url) {
    final path = (Uri.tryParse(url)?.path ?? url).toLowerCase();
    return path.endsWith('.mp4') || path.endsWith('.mov');
  }

  @override
  Widget build(BuildContext context) {
    final mediaUrl = incident.imageUrl?.trim();
    final rejectionReason = incident.rejectionReason?.trim();

    return AppScaffold(
      header: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.s12),
        child: Row(
          children: [
            SizedBox(
              width: AppSpacing.minTapTarget,
              height: AppSpacing.minTapTarget,
              child: IconButton(
                onPressed: () => Navigator.of(context).pop(),
                tooltip: 'Back',
                padding: EdgeInsets.zero,
                icon: const Icon(
                  Icons.arrow_back_rounded,
                  color: AppColors.primary,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.s8),
            Expanded(
              child: Text(
                'Report details',
                style: AppTextStyles.screenTitle,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GlassCard(
            padding: const EdgeInsets.all(AppSpacing.cardPadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Text(
                        incident.category ?? 'Uncategorized',
                        style: AppTextStyles.sectionTitle,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.s8),
                    StatusChip.fromStatus(incident.status),
                  ],
                ),
                const SizedBox(height: AppSpacing.s8),
                Text(
                  '#${incident.id} · ${_formatDate(incident.createdAt)}',
                  style: AppTextStyles.meta,
                ),
                const SizedBox(height: AppSpacing.cardInnerGap),
                _DetailField(
                  label: 'Location',
                  value: incident.locationText ?? 'No location provided',
                ),
                const SizedBox(height: AppSpacing.cardInnerGap),
                _DetailField(
                  label: 'Reporter',
                  value: incident.reporterUsername ?? 'Unknown',
                ),
                const SizedBox(height: AppSpacing.cardInnerGap),
                _DetailField(
                  label: 'Description',
                  value: incident.description ?? 'No description provided',
                ),
                if (rejectionReason != null && rejectionReason.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.cardInnerGap),
                  _DetailField(
                    label: 'Rejection reason',
                    value: rejectionReason,
                  ),
                ],
                // TODO(task-41): Add "Rejection needs two admins · X of 2 so far" counter here.
                if (mediaUrl != null && mediaUrl.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.cardInnerGap),
                  _MediaPreview(
                    url: mediaUrl,
                    isVideo: _isVideoUrl(mediaUrl),
                  ),
                ],
                // TODO(task-44): Add face-match panel here.
                // TODO(task-40): Add Approve, Reject, and Request more info buttons here.
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailField extends StatelessWidget {
  const _DetailField({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppTextStyles.meta),
        const SizedBox(height: AppSpacing.s4),
        Text(value, style: AppTextStyles.body),
      ],
    );
  }
}

class _MediaPreview extends StatelessWidget {
  const _MediaPreview({
    required this.url,
    required this.isVideo,
  });

  final String url;
  final bool isVideo;

  @override
  Widget build(BuildContext context) {
    if (isVideo) {
      return Container(
        padding: const EdgeInsets.all(AppSpacing.s16),
        decoration: BoxDecoration(
          color: AppColors.primarySoft,
          borderRadius: BorderRadius.circular(AppRadius.inner),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.videocam_outlined,
              size: 22,
              color: AppColors.textMuted,
            ),
            const SizedBox(width: AppSpacing.s12),
            Expanded(
              child: Text(
                'Video attached',
                style: AppTextStyles.bodyMuted,
              ),
            ),
          ],
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.inner),
      child: Image.network(
        url,
        width: double.infinity,
        fit: BoxFit.cover,
        loadingBuilder: (context, child, loadingProgress) {
          if (loadingProgress == null) {
            return child;
          }
          return Container(
            padding: const EdgeInsets.all(AppSpacing.s24),
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(AppRadius.inner),
              border: Border.all(color: AppColors.border),
            ),
            child: const Center(
              child: SizedBox(
                width: AppSpacing.s20,
                height: AppSpacing.s20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.primary,
                ),
              ),
            ),
          );
        },
        errorBuilder: (context, error, stackTrace) {
          return Container(
            padding: const EdgeInsets.all(AppSpacing.s16),
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(AppRadius.inner),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.broken_image_outlined,
                  size: 22,
                  color: AppColors.textMuted,
                ),
                const SizedBox(width: AppSpacing.s12),
                Expanded(
                  child: Text(
                    'Photo could not be loaded',
                    style: AppTextStyles.bodyMuted,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
