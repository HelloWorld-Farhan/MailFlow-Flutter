import 'dart:math' show min;
import 'package:flutter/material.dart';
import '../models/scheduled_email.dart';
import '../services/backend_service.dart';
import '../theme/app_theme.dart';
import '../utils/date_helpers.dart';
import 'glass_widgets.dart';

/// Shows the multi-day PDF schedule breakdown popup with expandable per-day dropdowns
/// displaying every recipient and exact send time. When [isConfirmation] is true,
/// returns `true` when the user taps `Done & Schedule` (creating the schedule).
Future<bool?> showMultiDayPlanDialog(
  BuildContext context, {
  required ScheduledEmail email,
  Map<String, int> reservedByDate = const {},
  bool isConfirmation = false,
  int? initialExpandedDay,
}) {
  final days = BackendService.buildMultiDayPlan(
    email,
    reservedByDate: reservedByDate,
  );
  final dailyCap = email.dailyLimit > 0 ? email.dailyLimit : 40;
  final titleName = (email.scheduleName?.trim().isNotEmpty ?? false)
      ? email.scheduleName!.trim()
      : 'Multi-Day PDF Plan';

  return showBlurredDialog<bool>(
    context: context,
    builder: (ctx) {
      final initialIdx = initialExpandedDay != null
          ? days.indexWhere((d) => d.dayNumber == initialExpandedDay)
          : -1;
      final expandedDays = <int>{if (initialIdx >= 0) initialIdx};
      final dayKeys = List.generate(days.length, (_) => GlobalKey());
      bool didAutoScroll = false;
      final accent = AppTheme.isDark(ctx) ? AppTheme.lightBlue : AppTheme.primaryBlue;
      final maxW = min(MediaQuery.of(ctx).size.width * 0.92, 470.0);
      final maxH = MediaQuery.of(ctx).size.height * 0.80;

      return StatefulBuilder(
        builder: (ctx, setDialogState) {
          if (!didAutoScroll && initialIdx >= 0) {
            didAutoScroll = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              final targetCtx = dayKeys[initialIdx].currentContext;
              if (targetCtx != null) {
                Scrollable.ensureVisible(
                  targetCtx,
                  alignment: 0.12,
                  duration: const Duration(milliseconds: 340),
                  curve: Curves.easeOutCubic,
                );
              }
            });
          }
          return Center(
            child: Container(
              width: maxW,
              constraints: BoxConstraints(maxHeight: maxH),
              margin: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: AppTheme.cardBg(ctx),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: AppTheme.border(ctx)),
                boxShadow: [
                  BoxShadow(
                    color: AppTheme.primaryBlue.withValues(alpha: 0.16),
                    blurRadius: 28,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: Material(
                color: Colors.transparent,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 16, 10, 12),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(
                              color: AppTheme.primaryBlue.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(Icons.calendar_view_day_rounded, color: accent, size: 20),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  titleName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'Outfit',
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.textPrimary(ctx),
                                  ),
                                ),
                                Text(
                                  '${days.length} Days • ${email.recipients.length} Emails • $dailyCap/day',
                                  style: TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 11.5,
                                    color: AppTheme.textSecondary(ctx),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: Icon(Icons.close_rounded, color: AppTheme.textSecondary(ctx)),
                            onPressed: () => Navigator.pop(ctx, false),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceBg(ctx),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppTheme.border(ctx)),
                        ),
                        child: Wrap(
                          spacing: 12,
                          runSpacing: 6,
                          children: [
                            _metaChip(ctx, Icons.alternate_email_rounded, email.senderEmail),
                            _metaChip(ctx, Icons.timer_outlined, '${email.delayMinutes}m gap'),
                            if (email.pdfName != null && email.pdfName!.isNotEmpty)
                              Builder(builder: (_) {
                                final files = parseAttachedFileNames(email.pdfName!);
                                if (files.length > 1) {
                                  return InkWell(
                                    borderRadius: BorderRadius.circular(8),
                                    onTap: () => showAttachedFilesDialog(ctx, email.pdfName!),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: accent.withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(color: accent.withValues(alpha: 0.28)),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.folder_copy_rounded, size: 13, color: accent),
                                          const SizedBox(width: 5),
                                          Text(
                                            '${files.length} Files • View All',
                                            style: TextStyle(
                                              fontFamily: 'Inter',
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                              color: accent,
                                            ),
                                          ),
                                          const SizedBox(width: 2),
                                          Icon(Icons.chevron_right_rounded, size: 14, color: accent),
                                        ],
                                      ),
                                    ),
                                  );
                                }
                                final singleName = files.isNotEmpty ? files.first : email.pdfName!;
                                return ConstrainedBox(
                                  constraints: const BoxConstraints(maxWidth: 220),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.insert_drive_file_rounded, size: 13, color: AppTheme.textSecondary(ctx)),
                                      const SizedBox(width: 5),
                                      Flexible(
                                        child: Text(
                                          singleName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: 'Inter',
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w500,
                                            color: AppTheme.textSecondary(ctx),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }),
                          ],
                        ),
                      ),
                    ),
                    Divider(height: 1, color: AppTheme.border(ctx)),
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        physics: const BouncingScrollPhysics(),
                        padding: const EdgeInsets.all(14),
                        itemCount: days.length,
                        separatorBuilder: (_, idx) {
                          final prevDt = DateHelpers.parseDmy(days[idx].dateDmy);
                          final nextDt = DateHelpers.parseDmy(days[idx + 1].dateDmy);
                          if (prevDt != null && nextDt != null) {
                            final diff = nextDt.difference(prevDt).inDays;
                            if (diff > 1) {
                              final skippedLabels = <String>[];
                              for (int step = 1; step < diff; step++) {
                                final d = prevDt.add(Duration(days: step));
                                if (d.weekday == DateTime.saturday || d.weekday == DateTime.sunday) {
                                  final dayTag = d.weekday == DateTime.saturday ? 'Sat' : 'Sun';
                                  skippedLabels.add('$dayTag ${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}');
                                }
                              }
                              if (skippedLabels.isNotEmpty) {
                                return Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 6),
                                  child: Row(
                                    children: [
                                      Expanded(child: Divider(color: AppTheme.border(ctx), height: 1)),
                                      Container(
                                        margin: const EdgeInsets.symmetric(horizontal: 8),
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: AppTheme.warningAmber.withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(999),
                                          border: Border.all(color: AppTheme.warningAmber.withValues(alpha: 0.32)),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(Icons.weekend_rounded, size: 13, color: AppTheme.warningAmber),
                                            const SizedBox(width: 5),
                                            Text(
                                              'Weekend skipped (${skippedLabels.join(' • ')})',
                                              style: const TextStyle(
                                                fontFamily: 'Inter',
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w700,
                                                color: AppTheme.warningAmber,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Expanded(child: Divider(color: AppTheme.border(ctx), height: 1)),
                                    ],
                                  ),
                                );
                              }
                            }
                          }
                          return const SizedBox(height: 8);
                        },
                        itemBuilder: (_, idx) {
                          final day = days[idx];
                          final isExpanded = expandedDays.contains(idx);
                          final sentTimes = day.items
                              .where((i) => i.status == 'sent' && i.sendAt != null)
                              .map((i) => i.sendAt!)
                              .toList()
                            ..sort();
                          final sentCount = day.sentCount;
                          final allSent = day.items.isNotEmpty && sentCount == day.items.length;
                          final dayColor = allSent
                              ? AppTheme.successGreen
                              : (sentCount > 0 ? AppTheme.primaryBlue : accent);
                          final wd = DateHelpers.weekdayName(day.dateDmy);

                          String? dayTimingLabel;
                          if (allSent && sentTimes.isNotEmpty) {
                            final startStr = DateHelpers.formatTime(sentTimes.first);
                            final endStr = DateHelpers.formatTime(sentTimes.last);
                            final dur = sentTimes.last.difference(sentTimes.first);
                            final durLabel = dur.inHours > 0
                                ? '${dur.inHours}h ${dur.inMinutes % 60}m'
                                : (dur.inMinutes > 0 ? '${dur.inMinutes}m ${dur.inSeconds % 60}s' : '${dur.inSeconds}s');
                            dayTimingLabel = 'Start: $startStr • End: $endStr • Total: $durLabel';
                          } else if (sentTimes.isNotEmpty) {
                            dayTimingLabel = 'Started: ${DateHelpers.formatTime(sentTimes.first)} • In progress';
                          }

                          return Container(
                            key: dayKeys[idx],
                            decoration: BoxDecoration(
                              color: AppTheme.surfaceBg(ctx),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isExpanded
                                    ? dayColor.withValues(alpha: 0.45)
                                    : AppTheme.border(ctx),
                              ),
                            ),
                            child: Column(
                              children: [
                                InkWell(
                                  borderRadius: BorderRadius.circular(14),
                                  onTap: () {
                                    setDialogState(() {
                                      if (isExpanded) {
                                        expandedDays.remove(idx);
                                      } else {
                                        expandedDays.add(idx);
                                      }
                                    });
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                                    child: Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                          decoration: BoxDecoration(
                                            color: dayColor.withValues(alpha: 0.12),
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            'Day ${day.dayNumber}',
                                            style: TextStyle(
                                              fontFamily: 'Outfit',
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: dayColor,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                '${day.dateDmy}${wd.isNotEmpty ? ' ($wd)' : ''}',
                                                style: TextStyle(
                                                  fontFamily: 'Inter',
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w700,
                                                  color: AppTheme.textPrimary(ctx),
                                                ),
                                              ),
                                              if (dayTimingLabel != null)
                                                Text(
                                                  dayTimingLabel,
                                                  style: TextStyle(
                                                    fontFamily: 'Inter',
                                                    fontSize: 11,
                                                    color: allSent ? AppTheme.successGreen : AppTheme.textSecondary(ctx),
                                                    fontWeight: allSent ? FontWeight.w600 : FontWeight.normal,
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: dayColor.withValues(alpha: 0.10),
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            isConfirmation
                                                ? '${day.items.length} / $dailyCap'
                                                : '$sentCount / ${day.items.length}',
                                            style: TextStyle(
                                              fontFamily: 'Outfit',
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                              color: dayColor,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Icon(
                                          isExpanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                                          color: AppTheme.textSecondary(ctx),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                ClipRect(
                                  child: AnimatedSize(
                                    duration: const Duration(milliseconds: 220),
                                    curve: Curves.easeOutCubic,
                                    child: AnimatedSwitcher(
                                      duration: const Duration(milliseconds: 180),
                                      switchInCurve: Curves.easeOutCubic,
                                      switchOutCurve: Curves.easeInCubic,
                                      transitionBuilder: (child, anim) => FadeTransition(
                                        opacity: anim,
                                        child: child,
                                      ),
                                      child: isExpanded
                                          ? Column(
                                              key: ValueKey('day_open_${day.dayNumber}'),
                                              children: [
                                                Divider(height: 1, color: AppTheme.border(ctx)),
                                                Padding(
                                                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                                                  child: Column(
                                                    children: day.items.map((item) {
                                                      final isSent = item.status == 'sent';
                                                      final isFailed = item.status.startsWith('failed');
                                                      final itemColor = isSent
                                                          ? AppTheme.successGreen
                                                          : (isFailed ? AppTheme.errorRed : AppTheme.textSecondary(ctx));
                                                      return Padding(
                                                        padding: const EdgeInsets.symmetric(vertical: 4),
                                                        child: Row(
                                                          children: [
                                                            Icon(
                                                              isSent
                                                                  ? Icons.check_circle_rounded
                                                                  : (isFailed ? Icons.cancel_rounded : Icons.schedule_rounded),
                                                              size: 14,
                                                              color: itemColor,
                                                            ),
                                                            const SizedBox(width: 8),
                                                            Expanded(
                                                              child: Text(
                                                                item.email,
                                                                maxLines: 1,
                                                                overflow: TextOverflow.ellipsis,
                                                                style: TextStyle(
                                                                  fontFamily: 'Inter',
                                                                  fontSize: 12,
                                                                  color: AppTheme.textPrimary(ctx),
                                                                ),
                                                              ),
                                                            ),
                                                            const SizedBox(width: 8),
                                                            if (isSent && item.sendAt != null)
                                                              Text(
                                                                DateHelpers.formatTime(item.sendAt!, withSeconds: true),
                                                                style: TextStyle(
                                                                  fontFamily: 'Inter',
                                                                  fontSize: 11,
                                                                  fontWeight: FontWeight.w600,
                                                                  color: itemColor,
                                                                ),
                                                              ),
                                                          ],
                                                        ),
                                                      );
                                                    }).toList(),
                                                  ),
                                                ),
                                              ],
                                            )
                                          : SizedBox.shrink(key: ValueKey('day_closed_${day.dayNumber}')),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                    if (isConfirmation)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                        child: Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(vertical: 13),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                                child: const Text('Cancel'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 2,
                              child: ElevatedButton.icon(
                                onPressed: () => Navigator.pop(ctx, true),
                                icon: const Icon(Icons.check_rounded, size: 18),
                                label: const Text('Done & Schedule'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppTheme.primaryBlue,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 13),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

Widget _metaChip(BuildContext context, IconData icon, String label) {
  return Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 13, color: AppTheme.primaryBlue),
      const SizedBox(width: 4),
      Text(
        label,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: AppTheme.textPrimary(context),
        ),
      ),
    ],
  );
}
