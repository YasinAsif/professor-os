import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/theme_provider.dart';
import '../../core/theme/professor_tokens.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../../features/courses/providers/course_providers.dart';

bool _showsDashboard(WidgetRef ref, String role) =>
    role == 'student' ||
    (role == 'ta' && ref.watch(myCourseRolesProvider).contains('student'));

bool _showsGrading(WidgetRef ref, String role) =>
    role == 'ta' ||
    (role != 'admin' && ref.watch(myCourseRolesProvider).contains('ta'));

class _ToggleSidebarIntent extends Intent {
  const _ToggleSidebarIntent();
}

/// Routes whose screens render their own AppBar (breadcrumbs/actions/tabs),
/// so mobile [JournalScaffold] avoids stacking a duplicate outer AppBar above them.
bool routeProvidesOwnAppBar(String path) {
  return path == '/profile' ||
      path == '/ta-dashboard' ||
      path == '/courses/new' ||
      RegExp(r'^/courses/\d+').hasMatch(path);
}

class JournalScaffold extends ConsumerWidget {
  final String currentPath;
  final Widget workspace;
  final Widget? annotationColumn;
  final bool showAnnotation;

  const JournalScaffold({
    super.key,
    required this.currentPath,
    required this.workspace,
    this.annotationColumn,
    this.showAnnotation = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final canvasBg = context.t.canvas;
    final ruleColor = context.t.border;

    return LayoutBuilder(
      builder: (context, constraints) {
        final bool isMobile = constraints.maxWidth < 768;
        final bool showAnnotationPanel = showAnnotation &&
            constraints.maxWidth >= 1024 &&
            annotationColumn != null;

        if (isMobile) {
          final hideOuterAppBar = routeProvidesOwnAppBar(currentPath);
          return Scaffold(
            backgroundColor: canvasBg,
            appBar: hideOuterAppBar
                ? null
                : AppBar(
                    backgroundColor: context.t.surface,
                    elevation: 0,
                    title: Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: context.t.accent,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Icon(Icons.school_rounded,
                              color: Colors.white, size: 16),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'ProfessorOS',
                          style: GoogleFonts.ibmPlexSans(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: context.t.ink,
                          ),
                        ),
                      ],
                    ),
                    bottom: PreferredSize(
                      preferredSize: const Size.fromHeight(1),
                      child: Divider(height: 1, color: ruleColor),
                    ),
                  ),
            drawer: _buildMobileDrawer(context, ref, isDark),
            body: workspace,
            bottomNavigationBar: _buildMobileBottomNav(context, ref, isDark),
          );
        }

        final isCollapsed = ref.watch(sidebarCollapsedProvider);

        return Shortcuts(
          shortcuts: <ShortcutActivator, Intent>{
            LogicalKeySet(LogicalKeyboardKey.control, LogicalKeyboardKey.keyB):
                const _ToggleSidebarIntent(),
            LogicalKeySet(LogicalKeyboardKey.meta, LogicalKeyboardKey.keyB):
                const _ToggleSidebarIntent(),
          },
          child: Actions(
            actions: <Type, Action<Intent>>{
              _ToggleSidebarIntent: CallbackAction<_ToggleSidebarIntent>(
                onInvoke: (intent) => ref
                    .read(sidebarCollapsedProvider.notifier)
                    .update((val) => !val),
              ),
            },
            child: Scaffold(
              backgroundColor: context.t.canvas,
              body: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // ── Navigation Sidebar ─────
                  Builder(
                    builder: (ctx) {
                      // ProfessorOS uses a compact icon rail on desktop.
                      const double navWidth = 228;
                      final double targetWidth = isCollapsed ? 76 : navWidth;
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeInOut,
                        width: targetWidth,
                        child: ClipRect(
                          child: OverflowBox(
                            alignment: Alignment.topLeft,
                            minWidth: isCollapsed ? 76 : navWidth,
                            maxWidth: isCollapsed ? 76 : navWidth,
                            child: SizedBox(
                              width: isCollapsed ? 76 : navWidth,
                              child: _JournalNavColumn(
                                currentPath: currentPath,
                                isCollapsed: isCollapsed,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),

                  // 1px Vertical Divider
                  Container(width: 1, color: ruleColor),

                  // ── Primary Workspace ────────────────────────────
                  Expanded(
                    child: workspace,
                  ),

                  // ── Annotation / Right Detail Column ─
                  if (showAnnotationPanel) ...[
                    Container(
                      width: 1.0,
                      color: context.t.border2,
                    ),
                    SizedBox(
                      width: 240,
                      child: Container(
                        color: context.t.surface,
                        child: annotationColumn!,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildMobileDrawer(BuildContext context, WidgetRef ref, bool isDark) {
    final user = ref.watch(authProvider).valueOrNull;
    final role = user?['role'] as String? ?? 'student';
    final name = user?['full_name'] as String? ?? 'User';
    final ruleColor = context.t.border;

    return Drawer(
      backgroundColor: context.t.surface,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.all(20),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: context.t.accent,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.school_rounded,
                        color: Colors.white, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'ProfessorOS',
                        style: GoogleFonts.ibmPlexSans(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: isDark
                              ? AppColorsDark.inkPrimary
                              : AppColorsLight.inkTitle,
                        ),
                      ),
                      Text(
                        name,
                        style: GoogleFonts.ibmPlexSans(
                          fontSize: 12,
                          color: isDark
                              ? AppColorsDark.inkSecondary
                              : AppColorsLight.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Divider(color: ruleColor, height: 1),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: [
                  if (_showsDashboard(ref, role))
                    _MobileDrawerItem(
                      label: 'Dashboard',
                      icon: Icons.dashboard_outlined,
                      path: '/dashboard',
                      currentPath: currentPath,
                    ),
                  if (_showsGrading(ref, role))
                    _MobileDrawerItem(
                      label: 'Grading Queue',
                      icon: Icons.fact_check_outlined,
                      path: '/ta-dashboard',
                      currentPath: currentPath,
                    ),
                  _MobileDrawerItem(
                    label: 'Courses',
                    icon: Icons.menu_book_outlined,
                    path: '/courses',
                    currentPath: currentPath,
                  ),
                  if (role == 'admin')
                    _MobileDrawerItem(
                      label: 'Admin Panel',
                      icon: Icons.admin_panel_settings_outlined,
                      path: '/admin',
                      currentPath: currentPath,
                    ),
                  _MobileDrawerItem(
                    label: 'Profile & Settings',
                    icon: Icons.account_circle_outlined,
                    path: '/profile',
                    currentPath: currentPath,
                  ),
                ],
              ),
            ),
            Divider(color: ruleColor, height: 1),
            ListTile(
              leading: const Icon(Icons.logout_rounded,
                  size: 20, color: AppColors.feedbackRed),
              title: Text(
                'Sign out',
                style: GoogleFonts.ibmPlexSans(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: AppColors.feedbackRed,
                ),
              ),
              onTap: () => ref.read(authProvider.notifier).logout(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileBottomNav(
      BuildContext context, WidgetRef ref, bool isDark) {
    final user = ref.watch(authProvider).valueOrNull;
    final role = user?['role'] as String? ?? 'student';

    final items = <_BottomNavItem>[
      if (_showsDashboard(ref, role))
        const _BottomNavItem(
          path: '/dashboard',
          label: 'Dashboard',
          icon: Icons.dashboard_outlined,
          activeIcon: Icons.dashboard_rounded,
        ),
      if (_showsGrading(ref, role))
        const _BottomNavItem(
          path: '/ta-dashboard',
          label: 'Grading',
          icon: Icons.fact_check_outlined,
          activeIcon: Icons.fact_check_rounded,
        ),
      if (role == 'admin')
        const _BottomNavItem(
          path: '/admin',
          label: 'Admin',
          icon: Icons.admin_panel_settings_outlined,
          activeIcon: Icons.admin_panel_settings_rounded,
        ),
      const _BottomNavItem(
        path: '/courses',
        label: 'Courses',
        icon: Icons.menu_book_outlined,
        activeIcon: Icons.menu_book_rounded,
      ),
      const _BottomNavItem(
        path: '/profile',
        label: 'Profile',
        icon: Icons.person_outline_rounded,
        activeIcon: Icons.person_rounded,
      ),
    ];

    int selectedIndex =
        items.indexWhere((it) => currentPath.startsWith(it.path));
    if (selectedIndex < 0) selectedIndex = 0;

    final bg = isDark ? AppColorsDark.surface : AppColorsLight.surface;
    final border = isDark ? AppColorsDark.rule : AppColorsLight.rule;

    return Container(
      decoration: BoxDecoration(
        color: bg,
        border: Border(top: BorderSide(color: border, width: 1)),
      ),
      child: SafeArea(
        child: SizedBox(
          height: 60,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: items.asMap().entries.map((entry) {
              final idx = entry.key;
              final item = entry.value;
              final isSelected = selectedIndex == idx;
              final color = isSelected
                  ? context.t.accentInk
                  : context.t.ink2;

              return Expanded(
                child: InkWell(
                  onTap: () {
                    if (!isSelected) {
                      context.go(item.path);
                    }
                  },
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(isSelected ? item.activeIcon : item.icon,
                          size: 22, color: color),
                      const SizedBox(height: 3),
                      Text(
                        item.label,
                        style: GoogleFonts.ibmPlexSans(
                          fontSize: 11,
                          fontWeight:
                              isSelected ? FontWeight.w600 : FontWeight.w500,
                          color: color,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ),
    );
  }
}

class _BottomNavItem {
  final String path;
  final String label;
  final IconData icon;
  final IconData activeIcon;

  const _BottomNavItem({
    required this.path,
    required this.label,
    required this.icon,
    required this.activeIcon,
  });
}

class _MobileDrawerItem extends StatelessWidget {
  final String label;
  final IconData icon;
  final String path;
  final String currentPath;

  const _MobileDrawerItem({
    required this.label,
    required this.icon,
    required this.path,
    required this.currentPath,
  });

  @override
  Widget build(BuildContext context) {
    final isSelected = currentPath.startsWith(path);
    return ListTile(
      leading: Icon(icon,
          size: 20, color: isSelected ? context.t.accentInk : context.t.ink2),
      title: Text(
        label,
        style: GoogleFonts.ibmPlexSans(
          fontSize: 14,
          fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
          color: isSelected ? context.t.accentInk : context.t.ink,
        ),
      ),
      onTap: () {
        Navigator.pop(context);
        context.go(path);
      },
    );
  }
}

// ── NAVIGATION SIDEBAR (Desktop) ────────────────────────
class _JournalNavColumn extends ConsumerWidget {
  final String currentPath;
  final bool isCollapsed;

  const _JournalNavColumn({
    required this.currentPath,
    this.isCollapsed = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final user = ref.watch(authProvider).valueOrNull;
    final role = user?['role'] as String? ?? 'student';
    final name = user?['full_name'] as String? ?? 'User';
    final initials = name.trim().isNotEmpty
        ? name
            .trim()
            .split(' ')
            .map((s) => s.isNotEmpty ? s[0] : '')
            .take(2)
            .join()
            .toUpperCase()
        : 'OS';

    final bg = context.t.surface;
    final inkPrimary = context.t.ink;
    final inkSecondary = context.t.ink2;
    final ruleColor = context.t.border;

    return Container(
      color: bg,
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Column(
        crossAxisAlignment:
            isCollapsed ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        children: [
          // Platform Brand Header
          if (isCollapsed) ...[
            Tooltip(
              message: 'ProfessorOS',
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: context.t.accent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.school_rounded,
                    color: Colors.white, size: 20),
              ),
            ),
            const SizedBox(height: 16),
            IconButton(
              tooltip: 'Expand Sidebar (Ctrl+B)',
              icon: const Icon(Icons.chevron_right_rounded, size: 20),
              color: inkSecondary,
              onPressed: () =>
                  ref.read(sidebarCollapsedProvider.notifier).update((v) => !v),
            ),
          ] else ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: context.t.accent,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.school_rounded,
                        color: Colors.white, size: 18),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'ProfessorOS',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.ibmPlexSans(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: inkPrimary,
                            letterSpacing: -0.3,
                          ),
                        ),
                        Text(
                          'Academic Workspace',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.ibmPlexSans(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w500,
                            color: inkSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    padding: EdgeInsets.zero,
                    constraints:
                        const BoxConstraints(minWidth: 32, minHeight: 32),
                    tooltip: 'Collapse Sidebar (Ctrl+B)',
                    icon: const Icon(Icons.menu_rounded, size: 20),
                    color: inkSecondary,
                    onPressed: () => ref
                        .read(sidebarCollapsedProvider.notifier)
                        .update((v) => !v),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 20),

          // Navigation Section
          if (!isCollapsed)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Text(
                'ACADEMIC WORKSPACE',
                style: GoogleFonts.ibmPlexSans(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                  color: inkSecondary,
                ),
              ),
            ),
          if (!isCollapsed) const SizedBox(height: 8),

          if (_showsDashboard(ref, role))
            _JournalNavItem(
              label: 'Dashboard',
              icon: Icons.dashboard_outlined,
              activeIcon: Icons.dashboard_rounded,
              path: '/dashboard',
              currentPath: currentPath,
              isDark: isDark,
              isCollapsed: isCollapsed,
            ),
          if (_showsGrading(ref, role))
            _JournalNavItem(
              label: 'Grading Queue',
              icon: Icons.fact_check_outlined,
              activeIcon: Icons.fact_check_rounded,
              path: '/ta-dashboard',
              currentPath: currentPath,
              isDark: isDark,
              isCollapsed: isCollapsed,
            ),
          _JournalNavItem(
            label: 'Courses',
            icon: Icons.menu_book_outlined,
            activeIcon: Icons.menu_book_rounded,
            path: '/courses',
            currentPath: currentPath,
            isDark: isDark,
            isCollapsed: isCollapsed,
          ),
          if (role == 'admin')
            _JournalNavItem(
              label: 'Admin Console',
              icon: Icons.admin_panel_settings_outlined,
              activeIcon: Icons.admin_panel_settings_rounded,
              path: '/admin',
              currentPath: currentPath,
              isDark: isDark,
              isCollapsed: isCollapsed,
            ),
          _JournalNavItem(
            label: 'Profile & Security',
            icon: Icons.shield_outlined,
            activeIcon: Icons.shield_rounded,
            path: '/profile',
            currentPath: currentPath,
            isDark: isDark,
            isCollapsed: isCollapsed,
          ),

          const Spacer(),

          // User Profile Card & Sign Out
          Padding(
            padding: EdgeInsets.symmetric(horizontal: isCollapsed ? 12 : 18),
            child: Divider(color: ruleColor, height: 1),
          ),
          const SizedBox(height: 14),

          if (isCollapsed) ...[
            Tooltip(
              message: '$name (${role.toUpperCase()})',
              child: CircleAvatar(
                radius: 16,
                backgroundColor: context.t.accent,
                child: Text(
                  initials,
                  style: GoogleFonts.ibmPlexSans(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            IconButton(
              tooltip: 'Sign Out',
              icon: Icon(Icons.logout_rounded, size: 18, color: inkSecondary),
              onPressed: () => ref.read(authProvider.notifier).logout(),
            ),
          ] else ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 16,
                    backgroundColor: context.t.accent,
                    child: Text(
                      initials,
                      style: GoogleFonts.ibmPlexSans(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          name,
                          style: GoogleFonts.ibmPlexSans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: inkPrimary,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 1),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(
                            color: _roleBadgeColor(role).withOpacity(0.12),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            role.toUpperCase(),
                            style: GoogleFonts.ibmPlexSans(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: _roleBadgeColor(role),
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    padding: EdgeInsets.zero,
                    constraints:
                        const BoxConstraints(minWidth: 32, minHeight: 32),
                    tooltip: 'Sign Out',
                    icon: Icon(Icons.logout_rounded,
                        size: 18, color: inkSecondary),
                    onPressed: () => ref.read(authProvider.notifier).logout(),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Color _roleBadgeColor(String role) => AppColors.badgeColor(role);
}

class _JournalNavItem extends StatelessWidget {
  final String label;
  final IconData icon;
  final IconData activeIcon;
  final String path;
  final String currentPath;
  final bool isDark;
  final bool isCollapsed;

  const _JournalNavItem({
    required this.label,
    required this.icon,
    required this.activeIcon,
    required this.path,
    required this.currentPath,
    required this.isDark,
    this.isCollapsed = false,
  });

  @override
  Widget build(BuildContext context) {
    final bool isSelected = currentPath.startsWith(path);
    final tokens = context.t;
    final activeBg = tokens.accentSoft;
    final activeColor = tokens.accentInk;
    final inactiveColor = tokens.ink2;

    final itemIcon = Icon(
      isSelected ? activeIcon : icon,
      size: 19,
      color: isSelected ? activeColor : inactiveColor,
    );

    if (isCollapsed) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        child: Tooltip(
          message: label,
          preferBelow: false,
          child: InkWell(
            onTap: () => context.go(path),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isSelected ? tokens.accentSoft : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                isSelected ? activeIcon : icon,
                size: 20,
                color: isSelected ? activeColor : inactiveColor,
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: InkWell(
        onTap: () => context.go(path),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: isSelected ? activeBg : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              itemIcon,
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: GoogleFonts.ibmPlexSans(
                    fontSize: 13,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                    color: isSelected ? activeColor : tokens.ink,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
