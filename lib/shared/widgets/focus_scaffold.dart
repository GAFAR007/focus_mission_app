/**
 * WHAT:
 * FocusScaffold provides the shared gradient background and decorative layer
 * for the app.
 * WHY:
 * Student-facing screens should feel consistent and calm without each page
 * reimplementing the background treatment.
 * HOW:
 * Wrap the child in a scaffold, paint the shared background gradient, and add
 * soft bubble accents behind the content, with a compact release-history footer.
 * An optional canvas appearance changes only the background of existing dashboards.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments

import 'package:flutter/material.dart';

import '../../core/constants/app_palette.dart';
import '../../core/theme/app_theme.dart';
import 'release_history_button.dart';

class FocusScaffold extends StatelessWidget {
  const FocusScaffold({
    super.key,
    required this.child,
    this.onBack,
    this.canvasBrightness,
  });

  final Widget child;
  final VoidCallback? onBack;
  final Brightness? canvasBrightness;

  @override
  Widget build(BuildContext context) {
    final learning =
        Theme.of(context).extension<LearningWorkspaceStyle>() != null;
    // WHY: Home can share the assessment canvas without changing its theme,
    // card colours, type sizes, controls or decorative bubble positions.
    final dark = canvasBrightness != null
        ? canvasBrightness == Brightness.dark
        : learning && LearningColors.isDark(context);
    return Scaffold(
      appBar: learning
          ? PreferredSize(
              preferredSize: const Size.fromHeight(66),
              child: SafeArea(child: LearningBrandBar(onBack: onBack)),
            )
          : null,
      bottomNavigationBar: learning
          ? ColoredBox(
              color: LearningColors.surface(context),
              child: const ReleaseHistoryButton(),
            )
          : const ReleaseHistoryButton(),
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: dark
                ? const [Color(0xFF18283D), Color(0xFF22384F)]
                : learning
                ? const [Color(0xFFE9F6FF), Color(0xFFE1EEFF)]
                : AppPalette.backgroundGradient,
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: Stack(
          children: [
            Positioned(
              top: learning ? 50 : -100,
              left: learning ? -130 : -40,
              child: _GlowBubble(
                size: learning ? 270 : 220,
                color: AppPalette.sky.withValues(alpha: 0.32),
              ),
            ),
            Positioned(
              top: 140,
              right: -24,
              child: _GlowBubble(
                size: learning ? 210 : 180,
                color: AppPalette.aqua.withValues(alpha: 0.20),
              ),
            ),
            Positioned(
              bottom: -80,
              left: 32,
              child: _GlowBubble(
                size: 200,
                color: AppPalette.sun.withValues(alpha: 0.12),
              ),
            ),
            SafeArea(child: child),
          ],
        ),
      ),
    );
  }
}

class _GlowBubble extends StatelessWidget {
  const _GlowBubble({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, color: color),
    );
  }
}

/// Uses device appearance for the scoped student/teacher learning workspace.
/// WHY: Existing role dashboards must not inherit unrelated styling changes.
class LearningWorkspace extends StatefulWidget {
  const LearningWorkspace({super.key, required this.child});
  final Widget child;
  @override
  State<LearningWorkspace> createState() => _LearningWorkspaceState();
}

class _LearningWorkspaceState extends State<LearningWorkspace> {
  Brightness? _appearance;
  void toggle() => setState(
    () => _appearance =
        (_appearance ?? MediaQuery.platformBrightnessOf(context)) ==
            Brightness.dark
        ? Brightness.light
        : Brightness.dark,
  );
  @override
  Widget build(BuildContext context) {
    final theme = AppTheme.learningTheme(
      _appearance ?? MediaQuery.platformBrightnessOf(context),
    );
    // WHY: Modal routes inherit the dashboard text style; reset it inside the
    // scoped theme so every reference heading uses the bundled Inter family.
    return Theme(
      data: theme,
      child: DefaultTextStyle(
        style: theme.textTheme.bodyMedium!,
        child: widget.child,
      ),
    );
  }
}

/// The reference gallery's brand bar, with real navigation and appearance actions.
class LearningBrandBar extends StatelessWidget {
  const LearningBrandBar({super.key, this.onBack, this.detail = ''});
  final VoidCallback? onBack;
  final String detail;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: LearningColors.surface(context),
      border: Border(bottom: BorderSide(color: LearningColors.border(context))),
    ),
    padding: EdgeInsets.symmetric(
      horizontal: MediaQuery.sizeOf(context).width < 700 ? 12 : 60,
      vertical: 10,
    ),
    child: Row(
      children: [
        if (onBack != null)
          IconButton(
            tooltip: 'Back',
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back_rounded),
          ),
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFFA6D7FF), Color(0xFF60A7E5)],
            ),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(
            Icons.auto_awesome_rounded,
            color: Colors.white,
            size: 23,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            'Focus Mission',
            style: TextStyle(
              fontSize: MediaQuery.sizeOf(context).width < 700 ? 18 : 22,
              fontWeight: FontWeight.w800,
              letterSpacing: -.7,
              color: LearningColors.ink(context),
            ),
          ),
        ),
        if (detail.isNotEmpty && MediaQuery.sizeOf(context).width > 900) ...[
          Text(detail, style: Theme.of(context).textTheme.bodyMedium),
          const Spacer(),
        ],
        AppearanceToggleButton(
          tooltip: 'Switch theme',
          isDark: LearningColors.isDark(context),
          onPressed: () => context
              .findAncestorStateOfType<_LearningWorkspaceState>()
              ?.toggle(),
        ),
      ],
    ),
  );
}

/// Shared appearance control for learning screens and the teacher home canvas.
class AppearanceToggleButton extends StatelessWidget {
  const AppearanceToggleButton({
    super.key,
    required this.isDark,
    required this.onPressed,
    this.tooltip,
  });

  final String? tooltip;
  final bool isDark;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton.outlined(
    tooltip:
        tooltip ?? (isDark ? 'Switch to light mode' : 'Switch to dark mode'),
    onPressed: onPressed,
    style: IconButton.styleFrom(
      minimumSize: const Size(44, 44),
      backgroundColor: LearningColors.surface(context),
      foregroundColor: LearningColors.ink(context),
    ),
    icon: Icon(
      isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
      size: 19,
    ),
  );
}

/// Large heading and objective card share the gallery's responsive proportions.
class LearningPageHeading extends StatelessWidget {
  const LearningPageHeading({
    super.key,
    required this.title,
    required this.subtitle,
    required this.objective,
    this.objectiveLabel = 'Learning objective',
    this.teacher = false,
  });
  final String title, subtitle, objective, objectiveLabel;
  final bool teacher;
  @override
  Widget build(BuildContext context) {
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          teacher ? 'TEACHER WORKSPACE' : 'STUDENT WORKSPACE',
          style: TextStyle(
            color: LearningColors.isDark(context)
                ? const Color(0xFFA7D7FF)
                : const Color(0xFF2876C1),
            fontSize: 11,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.3,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          title,
          style: TextStyle(
            fontSize: MediaQuery.sizeOf(context).width < 700 ? 30 : 38,
            height: 1.15,
            fontWeight: FontWeight.w800,
            letterSpacing: -1.2,
            color: LearningColors.canvasInk(context),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          subtitle,
          style: TextStyle(
            fontSize: 14,
            height: 1.5,
            color: LearningColors.canvasMuted(context),
          ),
        ),
      ],
    );
    final goal = Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: LearningColors.surface(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: LearningColors.border(context)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.adjust_rounded, color: Color(0xFF3B8ED8), size: 23),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  // WHY: Tests and exams show paper details here without
                  // inventing a learning objective that was never authored.
                  objectiveLabel,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: LearningColors.ink(context),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  objective,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: LearningColors.muted(context),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: LayoutBuilder(
        builder: (context, constraints) => constraints.maxWidth < 800
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [heading, const SizedBox(height: 14), goal],
              )
            : Row(
                children: [
                  Expanded(child: heading),
                  const SizedBox(width: 30),
                  SizedBox(width: 345, child: goal),
                ],
              ),
      ),
    );
  }
}

/// Keeps actual activity metadata in the reference's compact white navigation bar.
class LearningActivityStrip extends StatelessWidget {
  const LearningActivityStrip({
    super.key,
    required this.label,
    this.details = const [],
    this.trailing,
  });
  final String label;
  final List<String> details;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(9),
    margin: const EdgeInsets.only(bottom: 18),
    decoration: BoxDecoration(
      color: LearningColors.surface(context),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: LearningColors.border(context)),
    ),
    child: Wrap(
      spacing: 18,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: const Color(0xFFE6F3FF),
            border: Border.all(color: const Color(0xFF6BB3FF)),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: LearningColors.ink(context),
            ),
          ),
        ),
        ...details
            .where((value) => value.isNotEmpty)
            .map(
              (value) => Text(
                value,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: LearningColors.muted(context),
                ),
              ),
            ),
        ?trailing,
      ],
    ),
  );
}

/// Read-only progress preserves sequential learning instead of unlocking questions.
class LearningProgressStrip extends StatelessWidget {
  const LearningProgressStrip({
    super.key,
    required this.label,
    required this.completed,
    required this.total,
    required this.current,
    this.noun = 'questions',
    this.questionStatuses,
  });
  final String label, noun;
  final List<({String label, Color color})>? questionStatuses;
  final int completed, total, current;
  @override
  Widget build(BuildContext context) {
    final value = total == 0 ? 0.0 : (completed / total).clamp(0.0, 1.0);
    final summary = SizedBox(
      width: 170,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$label progress',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: LearningColors.ink(context),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            '$completed of $total $noun completed',
            style: TextStyle(
              fontSize: 12,
              color: LearningColors.muted(context),
            ),
          ),
        ],
      ),
    );
    final meter = Row(
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: value,
              minHeight: 8,
              color: LearningColors.primary(context),
              backgroundColor: const Color(0xFFDAEBFF),
            ),
          ),
        ),
        const SizedBox(width: 14),
        Text(
          '${(value * 100).round()}%',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: LearningColors.primary(context),
          ),
        ),
      ],
    );
    final numberButtons = Wrap(
      spacing: 6,
      runSpacing: 6,
      children: List.generate(total, (i) {
        final statuses = questionStatuses;
        final status = statuses != null && i < statuses.length
            ? statuses[i]
            : null;
        final isCurrent = i == current;
        return Semantics(
          label: status == null ? null : 'Question ${i + 1}, ${status.label}',
          selected: status == null ? null : isCurrent,
          excludeSemantics: status != null,
          child: Container(
            key: status == null ? null : ValueKey('paper-progress-number-$i'),
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color:
                  status?.color ??
                  (isCurrent
                      ? LearningColors.primary(context)
                      : LearningColors.surface(context)),
              border: Border.all(
                color: status != null && isCurrent
                    ? LearningColors.primary(context)
                    : LearningColors.border(context),
                width: status != null && isCurrent ? 3 : 1,
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              '${i + 1}',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: status != null
                    ? const Color(0xFF182536)
                    : isCurrent
                    ? Colors.white
                    : LearningColors.muted(context),
              ),
            ),
          ),
        );
      }),
    );
    // WHY: Long papers keep a single calm number strip instead of a wall of
    // numbers; the full question navigator remains available on their screen.
    final numbers = total > 8
        ? SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: numberButtons,
          )
        : numberButtons;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: LearningColors.surface(context),
        borderRadius: BorderRadius.circular(20),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) => constraints.maxWidth < 1000
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (constraints.maxWidth >= 340 &&
                      MediaQuery.textScalerOf(context).scale(14) <= 18)
                    Row(
                      children: [
                        summary,
                        Expanded(child: meter),
                      ],
                    )
                  else
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [summary, const SizedBox(height: 12), meter],
                    ),
                  const SizedBox(height: 14),
                  numbers,
                ],
              )
            : Row(
                children: [
                  summary,
                  Expanded(child: meter),
                  const SizedBox(width: 18),
                  // WHY: Mixed Test/Exam papers can contain dozens of items;
                  // constrain the wrap so their progress strip cannot overflow.
                  Flexible(child: numbers),
                ],
              ),
      ),
    );
  }
}

/// Same 64/36 learning workspace as the gallery; mobile stacks without lost actions.
class LearningSplitView extends StatelessWidget {
  const LearningSplitView({super.key, required this.main, required this.aside});
  final Widget main, aside;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => constraints.maxWidth < 1000
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [main, const SizedBox(height: 18), aside],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 64, child: main),
              const SizedBox(width: 18),
              Expanded(flex: 36, child: aside),
            ],
          ),
  );
}
