import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/session/session_provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/widgets/app_scaffold.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/outline_button.dart';
import '../../core/widgets/outline_danger_button.dart';
import '../../core/widgets/primary_button.dart';
import '../../core/widgets/status_chip.dart';
import '../../services/incident_service.dart' show IncidentException;
import '../../services/reports_service.dart';
import 'face_match_panel.dart';

/// Detail and review action screen for a single [AdminIncident].
class ReportDetailScreen extends StatefulWidget {
  const ReportDetailScreen({
    super.key,
    required this.incident,
    this.reportsService,
  });

  final AdminIncident incident;
  final ReportsService? reportsService;

  @override
  State<ReportDetailScreen> createState() => _ReportDetailScreenState();
}

class _ReportDetailScreenState extends State<ReportDetailScreen> {
  late final ReportsService _reportsService;

  bool _isSubmitting = false;
  String? _activeAction;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _reportsService = widget.reportsService ?? ReportsService();
  }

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
    return path.endsWith('.mp4') ||
        path.endsWith('.mov') ||
        path.endsWith('.webm') ||
        path.endsWith('.3gp') ||
        path.endsWith('.mkv') ||
        path.endsWith('.avi');
  }

  void _showSessionExpiredError() {
    setState(() {
      _isSubmitting = false;
      _activeAction = null;
      _errorMessage = 'Your session has expired. Please log in again.';
    });
  }

  Future<void> _openApproveDialog() async {
    final token = context.read<SessionProvider>().token;
    if (token == null) {
      _showSessionExpiredError();
      return;
    }

    var dialogLoading = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            return PopScope(
              canPop: !dialogLoading,
              child: AlertDialog(
                backgroundColor: AppColors.background,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.card),
                ),
                title: Text(
                  'Approve report',
                  style: AppTextStyles.cardTitle,
                ),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Approve this report? It will be marked as resolved.',
                      style: AppTextStyles.body,
                    ),
                    const SizedBox(height: AppSpacing.s20),
                    PrimaryButton(
                      label: 'Approve',
                      loading: dialogLoading,
                      onPressed: dialogLoading
                          ? null
                          : () async {
                              setDialogState(() {
                                dialogLoading = true;
                              });
                              setState(() {
                                _isSubmitting = true;
                                _activeAction = 'approve';
                                _errorMessage = null;
                              });

                              try {
                                await _reportsService.submitReview(
                                  token: token,
                                  incidentId: widget.incident.id,
                                  action: 'approve',
                                );
                                if (dialogContext.mounted) {
                                  Navigator.of(dialogContext).pop();
                                }
                                if (!mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Report approved'),
                                  ),
                                );
                                Navigator.of(context).pop(true);
                              } on IncidentException catch (e) {
                                if (dialogContext.mounted) {
                                  Navigator.of(dialogContext).pop();
                                }
                                if (!mounted) return;
                                setState(() {
                                  _isSubmitting = false;
                                  _activeAction = null;
                                  _errorMessage = e.message;
                                });
                              } catch (_) {
                                if (dialogContext.mounted) {
                                  Navigator.of(dialogContext).pop();
                                }
                                if (!mounted) return;
                                setState(() {
                                  _isSubmitting = false;
                                  _activeAction = null;
                                  _errorMessage =
                                      'Cannot reach the server. Check your internet.';
                                });
                              }
                            },
                    ),
                    const SizedBox(height: AppSpacing.s8),
                    TextButton(
                      onPressed: dialogLoading
                          ? null
                          : () => Navigator.of(dialogContext).pop(),
                      child: Text(
                        'Cancel',
                        style: AppTextStyles.body.copyWith(
                          color: AppColors.textMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _openRejectSheet() async {
    final token = context.read<SessionProvider>().token;
    if (token == null) {
      _showSessionExpiredError();
      return;
    }

    final reasonController = TextEditingController();
    var sheetLoading = false;
    String? sheetError;

    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        isDismissible: false,
        enableDrag: false,
        backgroundColor: Colors.transparent,
        builder: (sheetContext) {
          return StatefulBuilder(
            builder: (sheetContext, setSheetState) {
              return PopScope(
                canPop: !sheetLoading,
                child: Padding(
                  padding: EdgeInsets.only(
                    bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
                  ),
                  child: ClipRRect(
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(AppRadius.card),
                    ),
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                      child: Container(
                        color: AppColors.onPrimary.withValues(alpha: 0.90),
                        padding: const EdgeInsets.symmetric(
                          vertical: AppSpacing.s20,
                          horizontal: AppSpacing.s20,
                        ),
                        child: SafeArea(
                          top: false,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'Reject report',
                                style: AppTextStyles.cardTitle,
                              ),
                              const SizedBox(height: AppSpacing.s16),
                              AppTextField(
                                label: 'Rejection reason',
                                controller: reasonController,
                                enabled: !sheetLoading,
                                keyboardType: TextInputType.multiline,
                              ),
                              const SizedBox(height: AppSpacing.s16),
                              if (sheetError != null) ...[
                                Text(
                                  sheetError!,
                                  style: AppTextStyles.body.copyWith(
                                    color: AppColors.danger,
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.s12),
                              ],
                              ValueListenableBuilder<TextEditingValue>(
                                valueListenable: reasonController,
                                builder: (context, value, _) {
                                  final hasReason = value.text.trim().isNotEmpty;
                                  return OutlineDangerButton(
                                    label: 'Reject',
                                    loading: sheetLoading,
                                    onPressed: (sheetLoading || !hasReason)
                                        ? null
                                        : () async {
                                            final trimmedReason =
                                                reasonController.text.trim();
                                            setSheetState(() {
                                              sheetLoading = true;
                                              sheetError = null;
                                            });
                                            setState(() {
                                              _isSubmitting = true;
                                              _activeAction = 'reject';
                                              _errorMessage = null;
                                            });

                                            try {
                                              final result =
                                                  await _reportsService
                                                      .submitReview(
                                                token: token,
                                                incidentId: widget.incident.id,
                                                action: 'reject',
                                                reason: trimmedReason,
                                              );
                                              if (sheetContext.mounted) {
                                                Navigator.of(sheetContext)
                                                    .pop();
                                              }
                                              if (!mounted) return;
                                              final snackbarText =
                                                  result.message
                                                          .trim()
                                                          .isNotEmpty
                                                      ? result.message
                                                      : 'Report rejected';
                                              ScaffoldMessenger.of(this.context)
                                                  .showSnackBar(
                                                SnackBar(
                                                  content: Text(snackbarText),
                                                ),
                                              );
                                              Navigator.of(this.context)
                                                  .pop(true);
                                            } on IncidentException catch (e) {
                                              if (!sheetContext.mounted) {
                                                return;
                                              }
                                              setSheetState(() {
                                                sheetLoading = false;
                                                sheetError = e.message;
                                              });
                                              if (!mounted) return;
                                              setState(() {
                                                _isSubmitting = false;
                                                _activeAction = null;
                                              });
                                            } catch (_) {
                                              if (!sheetContext.mounted) {
                                                return;
                                              }
                                              setSheetState(() {
                                                sheetLoading = false;
                                                sheetError =
                                                    'Cannot reach the server. Check your internet.';
                                              });
                                              if (!mounted) return;
                                              setState(() {
                                                _isSubmitting = false;
                                                _activeAction = null;
                                              });
                                            }
                                          },
                                  );
                                },
                              ),
                              const SizedBox(height: AppSpacing.s8),
                              TextButton(
                                onPressed: sheetLoading
                                    ? null
                                    : () => Navigator.of(sheetContext).pop(),
                                child: Text(
                                  'Cancel',
                                  style: AppTextStyles.body.copyWith(
                                    color: AppColors.textMuted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          );
        },
      );
    } finally {
      reasonController.dispose();
    }
  }

  Future<void> _handleRequestMoreInfo() async {
    final token = context.read<SessionProvider>().token;
    if (token == null) {
      _showSessionExpiredError();
      return;
    }

    setState(() {
      _isSubmitting = true;
      _activeAction = 'request_more_info';
      _errorMessage = null;
    });

    try {
      await _reportsService.submitReview(
        token: token,
        incidentId: widget.incident.id,
        action: 'request_more_info',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('More information requested'),
        ),
      );
      Navigator.of(context).pop(true);
    } on IncidentException catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _activeAction = null;
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _activeAction = null;
        _errorMessage = 'Cannot reach the server. Check your internet.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final incident = widget.incident;
    final mediaUrl = incident.imageUrl?.trim();
    final rejectionReason = incident.rejectionReason?.trim();
    final firstRejectedByUsername = incident.firstRejectedByUsername?.trim();
    final secondRejectedByUsername = incident.secondRejectedByUsername?.trim();
    final sessionUsername =
        context.watch<SessionProvider>().username?.trim().toLowerCase();
    final isFirstRejecter =
        incident.status.trim().toLowerCase() == 'pending rejection' &&
            sessionUsername != null &&
            sessionUsername.isNotEmpty &&
            firstRejectedByUsername != null &&
            firstRejectedByUsername.toLowerCase() == sessionUsername;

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
                  value: incident.displayReporter,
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
                if (incident.inRejectionFlow) ...[
                  const SizedBox(height: AppSpacing.cardInnerGap),
                  Text(
                    incident.rejectionCount == 1
                        ? 'Rejection needs two admins · 1 of 2 so far'
                        : 'Rejected by two admins',
                    style: incident.rejectionCount == 2
                        ? AppTextStyles.body.copyWith(color: AppColors.danger)
                        : AppTextStyles.bodyMuted,
                  ),
                  if (firstRejectedByUsername != null &&
                      firstRejectedByUsername.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.cardInnerGap),
                    _DetailField(
                      label: 'First rejected by',
                      value: firstRejectedByUsername,
                    ),
                  ],
                  if (incident.rejectionCount == 2 &&
                      secondRejectedByUsername != null &&
                      secondRejectedByUsername.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.cardInnerGap),
                    _DetailField(
                      label: 'Second rejected by',
                      value: secondRejectedByUsername,
                    ),
                  ],
                ],
                if (mediaUrl != null && mediaUrl.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.cardInnerGap),
                  _MediaPreview(
                    url: mediaUrl,
                    isVideo: _isVideoUrl(mediaUrl),
                  ),
                ],
                if (mediaUrl != null &&
                    mediaUrl.isNotEmpty &&
                    !_isVideoUrl(mediaUrl)) ...[
                  const SizedBox(height: AppSpacing.cardInnerGap),
                  FaceMatchPanel(imageUrl: mediaUrl),
                ],
                const SizedBox(height: AppSpacing.s16),
                _buildActionArea(incident.status, isFirstRejecter),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionArea(String status, bool isFirstRejecter) {
    final normalizedStatus = status.trim().toLowerCase();
    final isFinal =
        normalizedStatus == 'resolved' || normalizedStatus == 'rejected';
    final isPendingRejection = normalizedStatus == 'pending rejection';

    if (isFinal) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'This report is final.',
            style: AppTextStyles.bodyMuted,
          ),
          if (_errorMessage != null) ...[
            const SizedBox(height: AppSpacing.s12),
            Text(
              _errorMessage!,
              style: AppTextStyles.body.copyWith(color: AppColors.danger),
            ),
          ],
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isPendingRejection) ...[
          Text(
            isFirstRejecter
                ? 'You already rejected this report. A different admin must finish it.'
                : 'Waiting for a second admin to reject.',
            style: AppTextStyles.bodyMuted,
          ),
          const SizedBox(height: AppSpacing.s12),
        ],
        Row(
          children: [
            Expanded(
              child: OutlineDangerButton(
                label: 'Reject',
                onPressed: (_isSubmitting || isFirstRejecter)
                    ? null
                    : _openRejectSheet,
              ),
            ),
            const SizedBox(width: AppSpacing.s12),
            Expanded(
              child: PrimaryButton(
                label: 'Approve',
                onPressed: (_isSubmitting || isPendingRejection)
                    ? null
                    : _openApproveDialog,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.s12),
        OutlineButton(
          label: 'Request more info',
          onPressed: (_isSubmitting || isPendingRejection)
              ? null
              : _handleRequestMoreInfo,
        ),
        if (_activeAction == 'request_more_info') ...[
          const SizedBox(height: AppSpacing.s12),
          const Center(
            child: SizedBox(
              width: AppSpacing.s20,
              height: AppSpacing.s20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.primary,
              ),
            ),
          ),
        ],
        if (_errorMessage != null) ...[
          const SizedBox(height: AppSpacing.s12),
          Text(
            _errorMessage!,
            style: AppTextStyles.body.copyWith(color: AppColors.danger),
          ),
        ],
      ],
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

  Future<void> _openVideo(BuildContext context) async {
    var launched = false;
    try {
      launched = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      launched = false;
    }
    if (!launched && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open the video.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (isVideo) {
      return GestureDetector(
        onTap: () => _openVideo(context),
        behavior: HitTestBehavior.opaque,
        child: Container(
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
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Video attached',
                      style: AppTextStyles.bodyMuted,
                    ),
                    const SizedBox(height: AppSpacing.s4),
                    Text(
                      'Tap to play',
                      style: AppTextStyles.meta,
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.play_circle_outline,
                size: 22,
                color: AppColors.primary,
              ),
            ],
          ),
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
