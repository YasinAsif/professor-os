import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/professor_tokens.dart';
import '../../../shared/widgets/prof_breadcrumbs.dart';
import 'pending_approvals_tab.dart';
import 'user_management_screen.dart';

class AdminDashboardScreen extends ConsumerStatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  ConsumerState<AdminDashboardScreen> createState() =>
      _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends ConsumerState<AdminDashboardScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bgPage = context.t.canvas;
    final surfaceColor = context.t.surface;
    final inkSecondary = context.t.ink2;

    return Scaffold(
      backgroundColor: bgPage,
      appBar: AppBar(
        backgroundColor: surfaceColor,
        elevation: 0,
        title: const ProfBreadcrumbs(
          items: [
            BreadcrumbItem(label: 'Home', path: '/admin'),
            BreadcrumbItem(label: 'Administrator Console'),
          ],
        ),
        bottom: TabBar(
          controller: _tabController,
          isScrollable: MediaQuery.sizeOf(context).width < 680,
          tabAlignment: MediaQuery.sizeOf(context).width < 680
              ? TabAlignment.start
              : TabAlignment.fill,
          indicatorColor: context.t.accent,
          labelColor: context.t.accentInk,
          unselectedLabelColor: inkSecondary,
          indicatorSize: TabBarIndicatorSize.label,
          labelStyle: GoogleFonts.ibmPlexSans(fontWeight: FontWeight.w600, fontSize: 13.5),
          tabs: const [
            Tab(text: 'User Management'),
            Tab(text: 'Pending Approvals'),
            Tab(text: 'Semesters'),
            Tab(text: 'HEC Guidelines'),
          ],
        ),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('SYSTEM / CONTROL ROOM', style: GoogleFonts.ibmPlexMono(fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 1, color: context.t.accentInk)),
                  const SizedBox(height: 4),
                  Text('Keep the campus in rhythm.', style: GoogleFonts.ibmPlexSans(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.5, color: context.t.ink)),
                ])),
                Icon(Icons.tune_rounded, color: context.t.accentInk, size: 20),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: const [
                UserManagementTab(),
                PendingApprovalsTab(),
                AdminSemestersTab(),
                AdminHECTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class AdminSemestersTab extends StatefulWidget {
  const AdminSemestersTab({super.key});
  @override
  State<AdminSemestersTab> createState() => _AdminSemestersTabState();
}

class _AdminSemestersTabState extends State<AdminSemestersTab> {
  final List<Map<String, dynamic>> _semesters = [
    {
      'name': 'Fall 2026',
      'start': 'Sep 2026',
      'end': 'Jan 2027',
      'active': true
    },
    {
      'name': 'Spring 2027',
      'start': 'Feb 2027',
      'end': 'Jun 2027',
      'active': false
    },
  ];

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFFFEF3C7),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFFCD34D), width: 1),
          ),
          child: Row(
            children: [
              const Icon(Icons.info_outline_rounded,
                  size: 18, color: Color(0xFFB45309)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'System Preview: Static configuration mockup. Dynamic persistence scheduled for upcoming semester lifecycle integration.',
                  style: GoogleFonts.ibmPlexSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFFB45309),
                  ),
                ),
              ),
            ],
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Academic Semesters',
                style: GoogleFonts.ibmPlexSans(
                    fontSize: 22, fontWeight: FontWeight.w600)),
            ElevatedButton.icon(
              onPressed: () {
                showDialog(
                  context: context,
                  builder: (context) => _AddSemesterDialog(
                    onSave: (name, start, end) {
                      setState(() {
                        _semesters.insert(0, {
                          'name': name,
                          'start': start,
                          'end': end,
                          'active': false,
                        });
                      });
                    },
                  ),
                );
              },
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add Semester'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryIndigo,
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        ..._semesters
            .map((s) => Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.bgSurface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s['name'],
                                style: GoogleFonts.ibmPlexSans(
                                    fontSize: 16, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 4),
                            Text('${s['start']} - ${s['end']}',
                                style: GoogleFonts.ibmPlexSans(
                                    fontSize: 13,
                                    color: AppColors.inkSecondary)),
                          ],
                        ),
                      ),
                      Switch(
                        value: s['active'],
                        onChanged: (val) => setState(() => s['active'] = val),
                        activeColor: AppColors.primaryIndigo,
                      ),
                    ],
                  ),
                ))
            .toList(),
      ],
    );
  }
}

class AdminHECTab extends StatefulWidget {
  const AdminHECTab({super.key});
  @override
  State<AdminHECTab> createState() => _AdminHECTabState();
}

class _AdminHECTabState extends State<AdminHECTab> {
  double _creditLimit = 18;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFFFEF3C7),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFFCD34D), width: 1),
          ),
          child: Row(
            children: [
              const Icon(Icons.info_outline_rounded,
                  size: 18, color: Color(0xFFB45309)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'System Preview: Static configuration mockup. Dynamic persistence scheduled for upcoming semester lifecycle integration.',
                  style: GoogleFonts.ibmPlexSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFFB45309),
                  ),
                ),
              ),
            ],
          ),
        ),
        Text('HEC Guidelines & Policies',
            style:
                GoogleFonts.ibmPlexSans(fontSize: 22, fontWeight: FontWeight.w600)),
        const SizedBox(height: 24),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: AppColors.bgSurface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Maximum Credit Hours',
                  style: GoogleFonts.ibmPlexSans(
                      fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Text(
                  'Limit the number of credits a student can take per semester.',
                  style: GoogleFonts.ibmPlexSans(
                      fontSize: 13, color: AppColors.inkSecondary)),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Slider(
                      value: _creditLimit,
                      min: 12,
                      max: 24,
                      divisions: 12,
                      label: '${_creditLimit.toInt()} Credits',
                      onChanged: (val) => setState(() => _creditLimit = val),
                    ),
                  ),
                  Text('${_creditLimit.toInt()} Credits',
                      style: GoogleFonts.ibmPlexMono(
                          fontWeight: FontWeight.w600)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: AppColors.bgSurface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Standard Grading Curve',
                  style: GoogleFonts.ibmPlexSans(
                      fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Text('Enforce university-wide grading thresholds.',
                  style: GoogleFonts.ibmPlexSans(
                      fontSize: 13, color: AppColors.inkSecondary)),
              const SizedBox(height: 16),
              ListTile(
                title: const Text('Absolute Grading'),
                trailing: const Icon(Icons.check_circle,
                    color: AppColors.successGreen),
                tileColor: AppColors.successGreen.withOpacity(0.05),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8)),
              ),
              const SizedBox(height: 8),
              ListTile(
                title: const Text('Relative Grading (Bell Curve)'),
                trailing: const Icon(Icons.radio_button_unchecked),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AddSemesterDialog extends StatefulWidget {
  final void Function(String name, String start, String end) onSave;
  const _AddSemesterDialog({required this.onSave});

  @override
  State<_AddSemesterDialog> createState() => _AddSemesterDialogState();
}

class _AddSemesterDialogState extends State<_AddSemesterDialog> {
  final _nameCtrl = TextEditingController();
  DateTime? _startDate;
  DateTime? _endDate;

  String _formatDate(DateTime d) {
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
      'Dec'
    ];
    return '${months[d.month - 1]} ${d.year}';
  }

  Future<void> _pickDate(bool isStart) async {
    final initialDate = isStart
        ? (_startDate ?? DateTime.now())
        : (_endDate ?? _startDate ?? DateTime.now());

    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: AppColors.primaryIndigo,
              onPrimary: Colors.white,
              onSurface: AppColors.inkPrimary,
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null) {
      setState(() {
        if (isStart)
          _startDate = picked;
        else
          _endDate = picked;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Add Semester',
          style: GoogleFonts.ibmPlexSans(fontWeight: FontWeight.w600)),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Semester Name',
                hintText: 'e.g., Fall 2026',
              ),
            ),
            const SizedBox(height: 16),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('Start Date',
                  style: GoogleFonts.ibmPlexSans(
                      fontSize: 14, color: AppColors.inkSecondary)),
              subtitle: Text(
                _startDate == null ? 'Select Date' : _formatDate(_startDate!),
                style: GoogleFonts.ibmPlexSans(
                    fontWeight: FontWeight.w500,
                    color: AppColors.inkPrimary,
                    fontSize: 16),
              ),
              trailing: const Icon(Icons.calendar_today_rounded,
                  color: AppColors.primaryIndigo),
              onTap: () => _pickDate(true),
            ),
            const Divider(height: 1),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('End Date',
                  style: GoogleFonts.ibmPlexSans(
                      fontSize: 14, color: AppColors.inkSecondary)),
              subtitle: Text(
                _endDate == null ? 'Select Date' : _formatDate(_endDate!),
                style: GoogleFonts.ibmPlexSans(
                    fontWeight: FontWeight.w500,
                    color: AppColors.inkPrimary,
                    fontSize: 16),
              ),
              trailing: const Icon(Icons.calendar_today_rounded,
                  color: AppColors.primaryIndigo),
              onTap: () => _pickDate(false),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Cancel',
              style: GoogleFonts.ibmPlexSans(color: AppColors.inkSecondary)),
        ),
        ElevatedButton(
          onPressed:
              (_nameCtrl.text.isEmpty || _startDate == null || _endDate == null)
                  ? null
                  : () {
                      widget.onSave(_nameCtrl.text.trim(),
                          _formatDate(_startDate!), _formatDate(_endDate!));
                      Navigator.pop(context);
                    },
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primaryIndigo,
            foregroundColor: Colors.white,
          ),
          child: const Text('Save Semester'),
        ),
      ],
    );
  }
}

