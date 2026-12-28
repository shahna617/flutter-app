import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/session/session_provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/widgets/outline_button.dart';
import '../../services/face_identification_service.dart';

/// Task 44: shows who is in the report photo, by comparing the face with the
/// registered students. The check runs only when the admin taps the button.
class FaceMatchPanel extends StatefulWidget {
  const FaceMatchPanel({
    super.key,
    required this.imageUrl,
    this.service,
  });

  final String imageUrl;

  /// Can be replaced in tests. Normally the shared instance is used.
  final FaceIdentificationService? service;

  @override
  State<FaceMatchPanel> createState() => _FaceMatchPanelState();
}

class _FaceMatchPanelState extends State<FaceMatchPanel> {
  bool _loading = false;
  FaceIdentification? _result;
  String? _error;

  Future<void> _identify() async {
    final token = context.read<SessionProvider>().token;
    if (token == null) {
      setState(() {
        _error = 'Your session has expired. Please log in again.';
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _result = null;
    });

    try {
      final service = widget.service ?? FaceIdentificationService.shared;
      final result = await service.identify(
        imageUrl: widget.imageUrl,
        token: token,
      );
      if (!mounted) return;
      setState(() {
        _result = result;
        _loading = false;
      });
    } on FaceIdentificationException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not identify the person. Try again.';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.s16),
      decoration: BoxDecoration(
        color: AppColors.primarySoft,
        borderRadius: BorderRadius.circular(AppRadius.inner),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Face match', style: AppTextStyles.meta),
          const SizedBox(height: AppSpacing.s8),
          _buildBody(),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return Row(
        children: [
          const SizedBox(
            width: AppSpacing.s20,
            height: AppSpacing.s20,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(width: AppSpacing.s12),
          Expanded(
            child: Text('Analysing photo...', style: AppTextStyles.bodyMuted),
          ),
        ],
      );
    }

    if (_error != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _error!,
            style: AppTextStyles.body.copyWith(color: AppColors.danger),
          ),
          const SizedBox(height: AppSpacing.s12),
          OutlineButton(label: 'Try again', onPressed: _identify),
        ],
      );
    }

    final result = _result;
    if (result == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Check who is in this photo against the registered students.',
            style: AppTextStyles.bodyMuted,
          ),
          const SizedBox(height: AppSpacing.s12),
          OutlineButton(
            label: 'Identify person',
            icon: Icons.person_search_outlined,
            onPressed: _identify,
          ),
        ],
      );
    }

    switch (result.status) {
      case IdentificationStatus.matched:
        final student = result.student!;
        final percent = ((result.confidence ?? 0) * 100).round();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _MatchRow(label: 'Name', value: student.name),
            const SizedBox(height: AppSpacing.s8),
            _MatchRow(
              label: 'Department',
              value: student.department.isEmpty ? '-' : student.department,
            ),
            const SizedBox(height: AppSpacing.s8),
            _MatchRow(label: 'Register number', value: student.registerNumber),
            const SizedBox(height: AppSpacing.s8),
            _MatchRow(label: 'Confidence', value: '$percent%'),
            const SizedBox(height: AppSpacing.s8),
            Text(
              'Confidence is a rough indicator, not a probability. '
              'Always check the photo yourself.',
              style: AppTextStyles.meta,
            ),
          ],
        );
      case IdentificationStatus.noMatch:
        return Text(
          'No registered student matches this face.',
          style: AppTextStyles.bodyMuted,
        );
      case IdentificationStatus.noFace:
        return Text(
          'No face was found in this photo.',
          style: AppTextStyles.bodyMuted,
        );
      case IdentificationStatus.noRegisteredFaces:
        return Text(
          'No student faces are registered yet.',
          style: AppTextStyles.bodyMuted,
        );
    }
  }
}

class _MatchRow extends StatelessWidget {
  const _MatchRow({required this.label, required this.value});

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