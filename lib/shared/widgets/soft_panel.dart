/**
 * WHAT:
 * SoftPanel is the shared rounded glass-like surface wrapper used across the
 * app.
 * WHY:
 * A reusable surface component keeps the UI consistent and prevents each
 * screen from reimplementing premium card styling.
 * HOW:
 * Render a decorated container with gradient fill, rounded corners, and soft
 * shadow around the child widget, or an opt-in solid bordered surface for
 * compact dashboards. An optional scoped content decorator paints inside the
 * existing surface, preserving its width, fill and normal content padding.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments

import 'package:flutter/material.dart';

import '../../core/constants/app_palette.dart';
import '../../core/constants/app_spacing.dart';
import '../../core/theme/app_theme.dart';

/// Optional presentation within a panel; nested panels keep their own layout.
class SoftPanelContentDecoration extends InheritedWidget {
  const SoftPanelContentDecoration({
    super.key,
    required super.child,
    required this.builder,
  });

  final Widget Function(Widget child)? builder;

  static Widget wrap(BuildContext context, Widget child) {
    final decoration = context
        .dependOnInheritedWidgetOfExactType<SoftPanelContentDecoration>();
    if (decoration?.builder == null) return child;
    // WHY: Decorate the actual surface once, not each nested reading panel.
    return decoration!.builder!(
      SoftPanelContentDecoration(builder: null, child: child),
    );
  }

  @override
  bool updateShouldNotify(SoftPanelContentDecoration oldWidget) =>
      builder != oldWidget.builder;
}

class SoftPanel extends StatelessWidget {
  const SoftPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.section),
    this.colors,
    this.margin,
    this.solid = false,
  });

  final bool solid;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final List<Color>? colors;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final learning =
        Theme.of(context).extension<LearningWorkspaceStyle>() != null;
    final dark = learning && LearningColors.isDark(context);
    // WHY: Keep reading cards light against the navy canvas; tinted blue and
    // golden guidance cards provide hierarchy without making every panel dark.
    final requested = colors?.first;
    final cream =
        requested == LearningColors.cream(context) ||
        requested != null &&
            requested.r > 0.9 &&
            requested.g > 0.85 &&
            requested.b < 0.96;
    final fill = dark
        ? (cream
              ? LearningColors.cream(context)
              : colors != null && requested != LearningColors.surface(context)
              ? const Color(0xFFEAF1FA)
              : LearningColors.surface(context))
        : colors?.length == 1
        ? colors!.first
        : learning && colors == null
        ? Colors.white
        : null;
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        color: fill ?? (solid ? (colors?.first ?? AppPalette.surface) : null),
        gradient: solid || fill != null
            ? null
            : LinearGradient(
                colors:
                    colors ??
                    [
                      Colors.white.withValues(alpha: 0.90),
                      Colors.white.withValues(alpha: 0.74),
                    ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
        borderRadius: BorderRadius.circular(
          learning
              ? 22
              : solid
              ? AppSpacing.radiusMd
              : AppSpacing.radiusXl,
        ),
        border: Border.all(
          color: learning
              ? LearningColors.border(context)
              : solid
              ? AppPalette.navy.withValues(alpha: 0.18)
              : Colors.white.withValues(alpha: 0.65),
        ),
        boxShadow: learning
            ? const [
                BoxShadow(
                  color: Color(0x143B639C),
                  blurRadius: 24,
                  offset: Offset(0, 10),
                ),
              ]
            : solid
            ? const []
            : const [
                BoxShadow(
                  color: AppPalette.shadow,
                  blurRadius: 30,
                  offset: Offset(0, 16),
                ),
              ],
      ),
      child: SoftPanelContentDecoration.wrap(
        context,
        Padding(padding: padding, child: child),
      ),
    );
  }
}
