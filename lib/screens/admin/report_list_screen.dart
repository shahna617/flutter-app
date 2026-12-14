import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/session/session_provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/widgets/filter_chips.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/report_card.dart';
import '../../core/widgets/status_chip.dart';
import '../../services/incident_service.dart' show IncidentException;
import '../../services/reports_service.dart';
import 'report_detail_screen.dart';

/// Admin report queue screen adhering to DESIGN.md sections 7 and 11.
class ReportListScreen extends StatefulWidget {
  const ReportListScreen({
    super.key,
    this.reportsService,
    this.isActive = true,
  });

  /// Reports service instance (can be injected for testing).
  final ReportsService? reportsService;

  /// Whether this tab is currently visible/active in the admin shell.
  final bool isActive;

  @override
  State<ReportListScreen> createState() => _ReportListScreenState();
}

class _ReportListScreenState extends State<ReportListScreen>
    with WidgetsBindingObserver {
  late final ReportsService _reportsService;

  static const Duration _pollInterval = Duration(seconds: 5);
  static const List<String> _filters = [
    'All',
    'Pending',
    'Under Review',
    'Pending Rejection',
    'Resolved',
    'Rejected',
  ];

  String _selectedFilter = 'All';
  List<AdminIncident> _incidents = [];
  bool _isLoading = true;
  String? _errorMessage;
  Timer? _pollTimer;
  String? _lastServerTime;
  bool _isLoadInFlight = false;
  bool _isPollInFlight = false;
  int _loadEpoch = 0;
  bool _isDetailOpen = false;
  bool _isInForeground = true;
  bool _hasAuthError = false;

  bool get _isRequestInFlight => _isLoadInFlight || _isPollInFlight;

  bool get _shouldPoll =>
      widget.isActive &&
      _isInForeground &&
      mounted &&
      !_isDetailOpen &&
      !_hasAuthError;

  @override
  void initState() {
    super.initState();
    _reportsService = widget.reportsService ?? ReportsService();
    WidgetsBinding.instance.addObserver(this);
    _loadIncidents();
    if (_shouldPoll) {
      _pollTimer = Timer.periodic(_pollInterval, (_) => _pollTick());
    }
  }

  @override
  void didUpdateWidget(covariant ReportListScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive != widget.isActive) {
      _syncPolling(immediatePollOnStart: widget.isActive);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final inForeground = state == AppLifecycleState.resumed;
    if (inForeground == _isInForeground) return;
    _isInForeground = inForeground;
    _syncPolling(immediatePollOnStart: inForeground);
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _syncPolling({bool immediatePollOnStart = false}) {
    if (_shouldPoll) {
      final wasStopped = _pollTimer == null;
      _pollTimer ??= Timer.periodic(_pollInterval, (_) => _pollTick());
      if (wasStopped && immediatePollOnStart) {
        _pollTick();
      }
    } else {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  bool _isAuthErrorMessage(String message) {
    return message == 'Your session has expired. Please log in again.' ||
        message == "You don't have access to this screen.";
  }

  Future<void> _loadIncidents() async {
    if (_isLoadInFlight) return;

    final token = context.read<SessionProvider>().token;
    if (token == null) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Your session has expired. Please log in again.';
        _isLoading = false;
        _hasAuthError = true;
      });
      _syncPolling();
      return;
    }

    _isLoadInFlight = true;
    _loadEpoch++;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _hasAuthError = false;
    });

    try {
      final incidents = await _reportsService.fetchAdminIncidents(token: token);
      if (!mounted) return;
      setState(() {
        _incidents = incidents;
        _lastServerTime = null;
        _isLoading = false;
        _errorMessage = null;
        _hasAuthError = false;
      });
      _syncPolling();
    } on IncidentException catch (e) {
      if (!mounted) return;
      final isAuthFailure = _isAuthErrorMessage(e.message);
      setState(() {
        _errorMessage = e.message;
        _isLoading = false;
        _hasAuthError = isAuthFailure;
      });
      _syncPolling();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Cannot reach the server. Check your internet.';
        _isLoading = false;
      });
    } finally {
      _isLoadInFlight = false;
    }
  }

  Future<void> _pollTick() async {
    if (!_shouldPoll || _isRequestInFlight) return;

    final token = context.read<SessionProvider>().token;
    if (token == null) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Your session has expired. Please log in again.';
        _hasAuthError = true;
      });
      _syncPolling();
      return;
    }

    _isPollInFlight = true;
    final epoch = _loadEpoch;
    final usedIncremental = _lastServerTime != null;

    try {
      final result = await _reportsService.pollAdminIncidents(
        token: token,
        updatedAfter: _lastServerTime,
      );
      if (!mounted || epoch != _loadEpoch) return;
      setState(() {
        _incidents = usedIncremental
            ? mergeAdminIncidents(_incidents, result.incidents)
            : result.incidents;
        if (result.serverTime != null) {
          _lastServerTime = result.serverTime;
        }
      });
    } on IncidentException catch (e) {
      if (!mounted || epoch != _loadEpoch) return;
      if (_isAuthErrorMessage(e.message)) {
        setState(() {
          _hasAuthError = true;
          _errorMessage = 'Your session has expired. Please log in again.';
        });
        _syncPolling();
      }
      // Failed polls are otherwise silent and retry on the next tick.
    } catch (_) {
      // Failed polls are silent and retry on the next tick.
    } finally {
      _isPollInFlight = false;
    }
  }

  int _countPending(List<AdminIncident> incidents) {
    return incidents.where((incident) {
      final normalized = incident.status.trim().toLowerCase();
      return normalized != 'resolved' && normalized != 'rejected';
    }).length;
  }

  List<AdminIncident> _filterIncidents(List<AdminIncident> incidents) {
    if (_selectedFilter == 'All') {
      return incidents;
    }
    final target = _selectedFilter.trim().toLowerCase();
    return incidents
        .where((incident) => incident.status.trim().toLowerCase() == target)
        .toList();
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

  @override
  Widget build(BuildContext context) {
    final openCount = _countPending(_incidents);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                'Report queue',
                style: AppTextStyles.screenTitle,
              ),
            ),
            const SizedBox(width: AppSpacing.s8),
            StatusChip(
              label: '$openCount open',
              style: StatusChipStyle.pending,
            ),
            const SizedBox(width: AppSpacing.s4),
            _buildRefreshButton(),
          ],
        ),
        const SizedBox(height: AppSpacing.sectionGap),
        FilterChips(
          options: _filters,
          selected: _selectedFilter,
          onSelected: (filter) {
            setState(() {
              _selectedFilter = filter;
            });
          },
        ),
        const SizedBox(height: AppSpacing.sectionGap),
        _buildContent(),
      ],
    );
  }

  Widget _buildRefreshButton() {
    return SizedBox(
      width: AppSpacing.minTapTarget,
      height: AppSpacing.minTapTarget,
      child: _isLoading
          ? const Center(
              child: SizedBox(
                width: AppSpacing.s20,
                height: AppSpacing.s20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.primary,
                ),
              ),
            )
          : IconButton(
              onPressed: _loadIncidents,
              tooltip: 'Refresh reports',
              padding: EdgeInsets.zero,
              icon: const Icon(
                Icons.refresh_outlined,
                size: 22,
                color: AppColors.primary,
              ),
            ),
    );
  }

  Widget _buildContent() {
    if (_isLoading && _incidents.isEmpty) {
      return _buildLoadingSkeleton();
    }

    if (_errorMessage != null && _incidents.isEmpty) {
      return _buildErrorCard(_errorMessage!);
    }

    if (_incidents.isEmpty) {
      return _buildEmptyState('No incident reports yet.');
    }

    final filtered = _filterIncidents(_incidents);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_errorMessage != null) ...[
          _buildErrorCard(_errorMessage!),
          const SizedBox(height: AppSpacing.sectionGap),
        ],
        if (filtered.isEmpty)
          _buildEmptyState('No reports in this category.')
        else
          for (int i = 0; i < filtered.length; i++) ...[
            if (i > 0) const SizedBox(height: AppSpacing.sectionGap),
            _buildReportItem(filtered[i]),
          ],
      ],
    );
  }

  Widget _buildReportItem(AdminIncident incident) {
    final reporter = incident.displayReporter;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ReportCard(
          id: '#${incident.id}',
          date: _formatDate(incident.createdAt),
          category: incident.category ?? 'Uncategorized',
          location: incident.locationText ?? 'No location provided',
          status: incident.status,
          statusStyle: statusChipStyleFromString(incident.status),
          onTap: () async {
            _isDetailOpen = true;
            _syncPolling();
            await Navigator.of(context).push(
              MaterialPageRoute<bool>(
                builder: (_) => ReportDetailScreen(incident: incident),
              ),
            );
            _isDetailOpen = false;
            if (!mounted) return;
            await _loadIncidents();
            if (!mounted) return;
            _syncPolling();
          },
        ),
        const SizedBox(height: AppSpacing.s4),
        Text(
          'Reporter: $reporter',
          style: AppTextStyles.meta,
        ),
        if (incident.inRejectionFlow) ...[
          const SizedBox(height: AppSpacing.s4),
          Text(
            incident.rejectionCount == 1
                ? 'Rejection needs two admins · 1 of 2 so far'
                : 'Rejected by two admins',
            style: AppTextStyles.meta,
          ),
        ],
      ],
    );
  }

  Widget _buildLoadingSkeleton() {
    return Column(
      children: [
        for (int i = 0; i < 3; i++) ...[
          if (i > 0) const SizedBox(height: AppSpacing.sectionGap),
          GlassCard(
            padding: const EdgeInsets.all(AppSpacing.cardPadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      width: 72,
                      height: 12,
                      decoration: BoxDecoration(
                        color: AppColors.primarySoft,
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                      ),
                    ),
                    Container(
                      width: 64,
                      height: 20,
                      decoration: BoxDecoration(
                        color: AppColors.primarySoft,
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.cardInnerGap),
                Container(
                  width: 140,
                  height: 16,
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(AppRadius.inner),
                  ),
                ),
                const SizedBox(height: AppSpacing.s8),
                Container(
                  width: 96,
                  height: 12,
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(AppRadius.inner),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildErrorCard(String message) {
    return GlassCard(
      padding: const EdgeInsets.all(AppSpacing.cardPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            message,
            style: AppTextStyles.body.copyWith(
              color: AppColors.danger,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.s12),
          TextButton(
            onPressed: _isLoading ? null : _loadIncidents,
            style: TextButton.styleFrom(
              foregroundColor: AppColors.primary,
            ),
            child: Text(
              'Try again',
              style: AppTextStyles.body.copyWith(
                color: AppColors.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(String message) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.s24),
      child: Text(
        message,
        style: AppTextStyles.bodyMuted,
        textAlign: TextAlign.center,
      ),
    );
  }
}
