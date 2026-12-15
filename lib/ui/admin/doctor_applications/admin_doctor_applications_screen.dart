import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';

import '../../../route/route_module.dart';
import '../../../utils/common_appbar.dart';
import '../../../utils/theme/app_colors.dart';
import '../../../utils/theme/app_spacing.dart';
import '../../doctor_application/doctor_application_api.dart';
import '../../doctor_application/doctor_application_model.dart';
import '../admin_widgets.dart';

/// Admin: doctor applications by stage. Tap one to review it.
class AdminDoctorApplicationsScreen extends StatelessWidget {
  const AdminDoctorApplicationsScreen({super.key});

  static const List<(String, List<ApplicationStatus>)> _tabs = [
    (
      'Waiting',
      [ApplicationStatus.submitted, ApplicationStatus.resubmitted],
    ),
    ('Sent back', [ApplicationStatus.changesRequested]),
    ('Approved', [ApplicationStatus.approved]),
    ('Rejected', [ApplicationStatus.rejected]),
    ('Drafts', [ApplicationStatus.draft]),
  ];

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: _tabs.length,
      child: Scaffold(
        appBar: commonAppBar('Doctor Applications', isBackButtonVisible: true),
        body: SafeArea(
          child: Column(
            children: [
              TabBar(
                isScrollable: true,
                labelColor: AppColors.medicalBlueDark,
                tabs: _tabs.map((t) => Tab(text: t.$1)).toList(),
              ),
              Expanded(
                child: TabBarView(
                  children: _tabs
                      .map((t) => _ApplicationList(statuses: t.$2))
                      .toList(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ApplicationList extends StatefulWidget {
  const _ApplicationList({required this.statuses});

  final List<ApplicationStatus> statuses;

  @override
  State<_ApplicationList> createState() => _ApplicationListState();
}

class _ApplicationListState extends State<_ApplicationList>
    with AutomaticKeepAliveClientMixin {
  final DoctorApplicationApi _api = DoctorApplicationApi();
  late Future<List<DoctorApplication>> _future;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _future = _api.adminList(widget.statuses);
  }

  Future<void> _refresh() async {
    setState(() => _future = _api.adminList(widget.statuses));
    await _future.catchError((_) => <DoctorApplication>[]);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return FutureBuilder<List<DoctorApplication>>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('${snapshot.error}', textAlign: TextAlign.center),
                  const SizedBox(height: AppSpacing.md),
                  ElevatedButton(
                    onPressed: _refresh,
                    child: const Text('Try again'),
                  ),
                ],
              ),
            ),
          );
        }
        final apps = snapshot.data ?? [];
        return RefreshIndicator(
          onRefresh: _refresh,
          child: apps.isEmpty
              ? ListView(
                  children: [
                    const SizedBox(height: 80),
                    adminEmptyMessage('No applications here.'),
                  ],
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  itemCount: apps.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, i) => _tile(apps[i]),
                ),
        );
      },
    );
  }

  Widget _tile(DoctorApplication app) {
    final when = app.submittedAt ?? app.updatedAt;
    return Container(
      decoration: adminCardDecoration(),
      child: ListTile(
        title: Text(app.name.isEmpty ? app.mobileNumber : app.name),
        subtitle: Text(
          [
            if (app.cityName.isNotEmpty) app.cityName,
            app.mobileNumber,
            if (when != null) DateFormat('d MMM, h:mm a').format(when),
            if (app.round > 1) 'round ${app.round}',
          ].join(' · '),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            adminBadge(
              app.status.label,
              switch (app.status) {
                ApplicationStatus.approved => AppColors.successDark,
                ApplicationStatus.rejected => AppColors.errorDark,
                ApplicationStatus.changesRequested => AppColors.warningDark,
                ApplicationStatus.draft => AppColors.textMuted,
                _ => AppColors.medicalBlueDark,
              },
            ),
            const Icon(Icons.chevron_right),
          ],
        ),
        onTap: () async {
          await Get.toNamed(
            AppPage.adminDoctorApplicationReview,
            arguments: app.id,
          );
          _refresh();
        },
      ),
    );
  }
}
