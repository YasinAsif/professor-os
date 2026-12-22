/// ProfessorOS – Admin User Management Screen.

import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/avatar_helper.dart';
import '../../../core/utils/error_parser.dart';
import '../../courses/utils/web_window_listener.dart';
import '../../../shared/widgets/prof_badge.dart';
import '../../../shared/widgets/prof_card.dart';
import '../../../shared/widgets/prof_confirm_sheet.dart';
import '../../../shared/widgets/prof_search_bar.dart';
import '../../../shared/widgets/prof_shimmer.dart';
import '../data/admin_repository.dart';
import '../providers/admin_providers.dart';
import 'widgets/add_user_dialog.dart';
import 'widgets/change_role_dialog.dart';
import 'widgets/reset_password_dialog.dart';
import 'widgets/user_detail_dialog.dart';

class UserManagementTab extends ConsumerStatefulWidget {
  const UserManagementTab({super.key});

  @override
  ConsumerState<UserManagementTab> createState() => _UserManagementTabState();
}

class _UserManagementTabState extends ConsumerState<UserManagementTab> {
  String _filter = 'all';
  String _search = '';
  int _page = 1;
  int _pageSize = 20;

  final _filters = ['all', 'professor', 'student', 'ta', 'admin'];

  void _refresh() {
    ref.invalidate(adminUsersProvider);
    ref.invalidate(adminUserStatsProvider);
  }

  Future<void> _importCsv() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv'],
      withData: true,
    );

    if (result != null && result.files.single.bytes != null) {
      final file = result.files.single;
      final ext = file.name.contains('.') ? file.name.split('.').last.toLowerCase() : '';
      if (ext != 'csv') {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Invalid file format. Only .csv files are supported.'),
            backgroundColor: AppColors.dangerRose,
          ));
        }
        return;
      }
      const maxBytes = 10 * 1024 * 1024; // 10MB
      if (file.size > maxBytes) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('File too large. Maximum CSV size is 10 MB.'),
            backgroundColor: AppColors.dangerRose,
          ));
        }
        return;
      }
      try {
        final bytes = file.bytes!;
        final name = result.files.single.name;
        final res = await AdminRepository().importUsersCsv(bytes, name);
        _refresh();
        if (mounted) {
          final created = res['created'] ?? 0;
          final errors = (res['errors'] as List? ?? []);
          final msg = errors.isEmpty
              ? '$created users imported successfully.'
              : '$created imported, ${errors.length} errors (check CSV format).';
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(msg),
            backgroundColor:
                errors.isEmpty ? AppColors.successGreen : AppColors.accentAmber,
          ));
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(ErrorParser.parse(e)),
            backgroundColor: AppColors.dangerRose,
          ));
        }
      }
    }
  }

  Future<void> _exportCsv() async {
    try {
      final bytes = await AdminRepository()
          .exportUsersCsv(role: _filter, search: _search);
      final csvText = utf8.decode(bytes);
      if (kIsWeb) {
        triggerBrowserDownload(csvText, 'users_export.csv');
      } else {
        await Clipboard.setData(ClipboardData(text: csvText));
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(kIsWeb
              ? 'Downloaded users_export.csv (${bytes.length} bytes).'
              : 'Exported ${bytes.length} bytes CSV (copied to clipboard).'),
          backgroundColor: AppColors.successGreen,
        ));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Export failed. ${ErrorParser.parse(e)}'),
          backgroundColor: AppColors.dangerRose,
        ));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = AdminUserQuery(
      role: _filter,
      search: _search,
      page: _page,
      pageSize: _pageSize,
    );
    final usersAsync = ref.watch(adminUsersProvider(query));
    final statsAsync = ref.watch(adminUserStatsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const primaryIndigo = Color(0xFF2648C8);
    final rule = isDark ? AppColors.rule : AppColorsLight.rule;
    final textPrimary = isDark ? AppColors.inkPrimary : AppColorsLight.inkPrimary;
    final textSecondary = isDark ? AppColors.inkSecondary : AppColorsLight.inkSecondary;

    final isCompact = MediaQuery.sizeOf(context).width < 600;

    return Padding(
      padding: EdgeInsets.all(isCompact ? 16 : 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Metrics Header ──────────────────────────────────
          statsAsync.when(
            loading: () => const SizedBox.shrink(),
            error: (_, __) => const SizedBox.shrink(),
            data: (stats) => _buildMetricsHeader(stats, isCompact),
          ),
          const SizedBox(height: 16),

          // ── Top Bar ──────────────────────────────────────────
          LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 640;
              return Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: ProfSearchBar(
                          onChanged: (v) => setState(() {
                            _search = v;
                            _page = 1;
                          }),
                          hintText: 'Search users by name or email...',
                        ),
                      ),
                      if (!narrow) ...[
                        const SizedBox(width: 12),
                        ElevatedButton.icon(
                          icon: const Icon(Icons.person_add, size: 18),
                          label: const Text('Add User'),
                          onPressed: () async {
                            final res = await AddUserDialog.show(context);
                            if (res == true) _refresh();
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primaryIndigo,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 14),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          icon: Icon(Icons.upload_file,
                              color: textPrimary, size: 18),
                          label: Text('Import CSV',
                              style: GoogleFonts.ibmPlexSans(
                                  color: textPrimary, fontWeight: FontWeight.w500)),
                          onPressed: _importCsv,
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(color: rule),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 14),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          icon: Icon(Icons.download,
                              color: textPrimary, size: 18),
                          label: Text('Export',
                              style: GoogleFonts.ibmPlexSans(
                                  color: textPrimary, fontWeight: FontWeight.w500)),
                          onPressed: _exportCsv,
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(color: rule),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 14),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (narrow) ...[
                    const SizedBox(height: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ElevatedButton.icon(
                          icon: const Icon(Icons.person_add, size: 18),
                          label: const Text('Add User'),
                          onPressed: () async {
                            final res = await AddUserDialog.show(context);
                            if (res == true) _refresh();
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primaryIndigo,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              icon: const Icon(Icons.upload_file, size: 18),
                              label: const Text('Import'),
                              onPressed: _importCsv,
                              style: OutlinedButton.styleFrom(
                                side: BorderSide(color: rule),
                              ),
                            ),
                            OutlinedButton.icon(
                              icon: const Icon(Icons.download, size: 18),
                              label: const Text('Export'),
                              onPressed: _exportCsv,
                              style: OutlinedButton.styleFrom(
                                side: BorderSide(color: rule),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ],
              );
            },
          ),
          const SizedBox(height: 16),

          // ── Filter Chips ──────────────────────────────────────
          Wrap(
            spacing: 8,
            children: _filters
                .map((f) => ChoiceChip(
                      label: Text(f == 'all'
                          ? 'All'
                          : f[0].toUpperCase() + f.substring(1)),
                      selected: _filter == f,
                      onSelected: (_) => setState(() {
                        _filter = f;
                        _page = 1;
                      }),
                      selectedColor: primaryIndigo,
                      labelStyle: GoogleFonts.ibmPlexSans(
                        color: _filter == f
                            ? Colors.white
                            : textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ))
                .toList(),
          ),
          const SizedBox(height: 16),

          // ── User List ──────────────────────────────────────────
          Expanded(
            child: usersAsync.when(
              loading: () => ListView.separated(
                itemCount: 4,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (_, __) => ProfShimmer.card(height: 72),
              ),
              error: (e, _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.admin_panel_settings_outlined,
                          size: 48, color: AppColors.textMuted),
                      const SizedBox(height: 12),
                      Text(
                        'Admin Access Required or Session Error',
                        style: GoogleFonts.ibmPlexSans(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        ErrorParser.parse(e),
                        textAlign: TextAlign.center,
                        style: GoogleFonts.ibmPlexSans(
                            color: AppColors.dangerRose, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ),
              data: (data) {
                final users = (data['users'] as List<dynamic>?) ?? [];
                final total = data['total'] as int? ?? users.length;
                final totalPages = (total / _pageSize).ceil();

                if (users.isEmpty) {
                  return Center(
                    child: Text('No users found.',
                        style:
                            GoogleFonts.ibmPlexSans(color: AppColors.textSecondary)),
                  );
                }

                return Column(
                  children: [
                    Expanded(
                      child: ListView.separated(
                        itemCount: users.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final u = users[index] as Map<String, dynamic>;
                          return _buildUserCard(
                            userMap: u,
                            query: query,
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 12),

                    // ── Pagination Controls ──────────────────────
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Showing ${users.length} of $total users',
                          style: GoogleFonts.ibmPlexSans(
                            fontSize: 13,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        Row(
                          children: [
                            IconButton(
                              icon: const Icon(Icons.chevron_left),
                              onPressed: _page > 1
                                  ? () => setState(() => _page--)
                                  : null,
                            ),
                            Text(
                              'Page $_page of ${totalPages < 1 ? 1 : totalPages}',
                              style: GoogleFonts.ibmPlexSans(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.chevron_right),
                              onPressed: (_page < totalPages)
                                  ? () => setState(() => _page++)
                                  : null,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricsHeader(Map<String, dynamic> stats, bool isCompact) {
    final total = stats['total_users'] ?? 0;
    final active = stats['active_users'] ?? 0;
    final inactive = stats['inactive_users'] ?? 0;
    final roles = (stats['role_counts'] as Map<String, dynamic>?) ?? {};

    final cards = [
      _buildStatCard('Total Users', '$total', Icons.people_alt_outlined,
          const Color(0xFF2648C8)),
      _buildStatCard('Active', '$active', Icons.check_circle_outline,
          AppColors.successGreen),
      _buildStatCard('Inactive', '$inactive', Icons.pause_circle_outline,
          AppColors.accentAmber),
      _buildStatCard('Pending', '${stats['pending_approvals'] ?? 0}',
          Icons.pending_actions_rounded, const Color(0xFFD97706)),
      _buildStatCard('Professors', '${roles['professor'] ?? 0}',
          Icons.school_outlined, AppColors.accentCyan),
    ];

    if (isCompact) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: cards
              .map((c) => Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: SizedBox(width: 140, child: c),
                  ))
              .toList(),
        ),
      );
    }

    return Row(
      children: cards
          .map((c) => Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: c,
                ),
              ))
          .toList(),
    );
  }

  Widget _buildStatCard(
      String label, String count, IconData icon, Color color) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary = isDark ? AppColors.inkPrimary : AppColorsLight.inkPrimary;
    final textSecondary = isDark ? AppColors.inkSecondary : AppColorsLight.inkSecondary;

    return ProfCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 120;
          final details = Column(
            crossAxisAlignment:
                compact ? CrossAxisAlignment.center : CrossAxisAlignment.start,
            children: [
              Text(
                count,
                style: GoogleFonts.ibmPlexSans(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: textPrimary,
                ),
              ),
              Text(
                label,
                overflow: TextOverflow.ellipsis,
                textAlign: compact ? TextAlign.center : TextAlign.start,
                style: GoogleFonts.ibmPlexSans(
                  fontSize: 11,
                  color: textSecondary,
                ),
              ),
            ],
          );

          final iconWidget = Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withAlpha(20),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, color: color, size: 20),
          );

          return compact
              ? Column(
                  children: [iconWidget, const SizedBox(height: 6), details])
              : Row(children: [
                  iconWidget,
                  const SizedBox(width: 10),
                  Expanded(child: details)
                ]);
        },
      ),
    );
  }

  Widget _buildUserCard({
    required Map<String, dynamic> userMap,
    required AdminUserQuery query,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary = isDark ? AppColors.inkPrimary : AppColorsLight.inkPrimary;
    final textSecondary = isDark ? AppColors.inkSecondary : AppColorsLight.inkSecondary;

    final id = userMap['id'] as int;
    final name = userMap['full_name'] as String? ?? 'User';
    final email = userMap['email'] as String? ?? '';
    final role = userMap['role'] as String? ?? 'student';
    final isActive = userMap['is_active'] as bool? ?? true;

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 560;
        final identity = Row(
          children: [
            CircleAvatar(
              radius: 22,
              backgroundColor: AvatarHelper.colorFor(name),
              child: Text(
                AvatarHelper.initialsFor(name),
                style: GoogleFonts.ibmPlexSans(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: AppColorsLight.inkTitle),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.ibmPlexSans(
                          fontSize: 15, fontWeight: FontWeight.w600, color: textPrimary)),
                  Text(email,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.ibmPlexSans(
                          fontSize: 13, color: textSecondary)),
                ],
              ),
            ),
          ],
        );

        final menu = PopupMenuButton<String>(
          icon: Icon(Icons.more_vert, color: textSecondary),
          onSelected: (v) async {
            if (v == 'view') {
              UserDetailDialog.show(context, userMap);
            } else if (v == 'change_role') {
              final updated = await ChangeRoleDialog.show(
                context,
                userId: id,
                userName: name,
                currentRole: role,
              );
              if (updated == true) _refresh();
            } else if (v == 'reset_password') {
              final reset = await ResetPasswordDialog.show(
                context,
                userId: id,
                userName: name,
              );
              if (reset == true && mounted) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text('Password reset for $name.'),
                  backgroundColor: AppColors.successGreen,
                ));
              }
            } else if (v == 'toggle_status') {
              final confirmed = await ProfConfirmSheet.show(
                context,
                title: isActive ? 'Deactivate User' : 'Activate User',
                body:
                    'Are you sure you want to ${isActive ? "deactivate" : "activate"} $name?',
                confirmLabel: isActive ? 'Deactivate' : 'Activate',
              );
              if (confirmed == true) {
                try {
                  await AdminRepository().updateUserStatus(id, !isActive);
                  _refresh();
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text('User status updated for $name.'),
                    ));
                  }
                } catch (e) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text(ErrorParser.parse(e)),
                      backgroundColor: AppColors.dangerRose,
                    ));
                  }
                }
              }
            } else if (v == 'delete') {
              final confirmed = await ProfConfirmSheet.show(
                context,
                title: 'Delete User Account',
                body:
                    'Are you sure you want to permanently delete $name? This action cannot be undone.',
                confirmLabel: 'Delete',
              );
              if (confirmed == true) {
                try {
                  await AdminRepository().deleteUser(id);
                  _refresh();
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text('User $name deleted.'),
                    ));
                  }
                } catch (e) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text(ErrorParser.parse(e)),
                      backgroundColor: AppColors.dangerRose,
                    ));
                  }
                }
              }
            }
          },
          itemBuilder: (_) => [
            const PopupMenuItem(
              value: 'view',
              child: Row(
                children: [
                  Icon(Icons.info_outline,
                      size: 18, color: AppColors.textSecondary),
                  SizedBox(width: 8),
                  Text('View Details'),
                ],
              ),
            ),
            const PopupMenuItem(
              value: 'change_role',
              child: Row(
                children: [
                  Icon(Icons.manage_accounts_outlined,
                      size: 18, color: AppColors.textSecondary),
                  SizedBox(width: 8),
                  Text('Change Role'),
                ],
              ),
            ),
            const PopupMenuItem(
              value: 'reset_password',
              child: Row(
                children: [
                  Icon(Icons.lock_reset_outlined,
                      size: 18, color: AppColors.textSecondary),
                  SizedBox(width: 8),
                  Text('Reset Password'),
                ],
              ),
            ),
            PopupMenuItem(
              value: 'toggle_status',
              child: Row(
                children: [
                  Icon(
                    isActive
                        ? Icons.pause_circle_outline
                        : Icons.play_circle_outline,
                    size: 18,
                    color: AppColors.textSecondary,
                  ),
                  const SizedBox(width: 8),
                  Text(isActive ? 'Deactivate Account' : 'Activate Account'),
                ],
              ),
            ),
            const PopupMenuDivider(),
            const PopupMenuItem(
              value: 'delete',
              child: Row(
                children: [
                  Icon(Icons.delete_outline,
                      size: 18, color: AppColors.dangerRose),
                  SizedBox(width: 8),
                  Text('Delete Account',
                      style: TextStyle(color: AppColors.dangerRose)),
                ],
              ),
            ),
          ],
        );

        final status = Wrap(
          spacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ProfBadge(
                label: role[0].toUpperCase() + role.substring(1),
                color: AppColors.badgeColor(role)),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isActive
                            ? AppColors.successGreen
                            : AppColors.textSecondary)),
                const SizedBox(width: 8),
                Text(isActive ? 'Active' : 'Inactive',
                    style: GoogleFonts.ibmPlexSans(
                        fontSize: 12, color: AppColors.textSecondary)),
              ],
            ),
          ],
        );

        return ProfCard(
          child: compact
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                      Row(children: [Expanded(child: identity), menu]),
                      const SizedBox(height: 12),
                      status
                    ])
              : Row(children: [
                  Expanded(child: identity),
                  status,
                  const SizedBox(width: 8),
                  menu
                ]),
        );
      },
    );
  }
}

