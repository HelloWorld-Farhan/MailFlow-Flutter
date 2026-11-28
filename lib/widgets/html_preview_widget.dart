import 'dart:math' show min;
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:url_launcher/url_launcher.dart';
import '../theme/app_theme.dart';
import 'glass_widgets.dart';

/// Launches external HTTP/HTTPS/mailto links tapped inside an HTML preview.
Future<bool> launchPreviewUrl(String url) async {
  final uri = Uri.tryParse(url.trim());
  if (uri == null) return false;
  return launchUrl(uri, mode: LaunchMode.externalApplication);
}

/// Renders an email HTML snippet with clickable links inside a scrollable container.
class HtmlPreviewBox extends StatelessWidget {
  final String htmlContent;
  final double minHeight;

  const HtmlPreviewBox({
    super.key,
    required this.htmlContent,
    this.minHeight = 170,
  });

  @override
  Widget build(BuildContext context) {
    final trimmed = htmlContent.trim();
    return Container(
      width: double.infinity,
      constraints: BoxConstraints(minHeight: minHeight),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.inputBg(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.primaryBlue.withValues(alpha: 0.25)),
      ),
      child: trimmed.isEmpty
          ? Center(
              child: Text(
                'Paste or type HTML body to preview how it looks',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13,
                  color: AppTheme.textSecondary(context),
                ),
                textAlign: TextAlign.center,
              ),
            )
          : HtmlWidget(
              trimmed,
              textStyle: TextStyle(
                fontFamily: 'Inter',
                fontSize: 14,
                height: 1.45,
                color: AppTheme.textPrimary(context),
              ),
              customStylesBuilder: (element) {
                if (element.localName == 'a') {
                  return {'color': '#2563EB', 'text-decoration': 'underline'};
                }
                return null;
              },
              onTapUrl: launchPreviewUrl,
            ),
    );
  }
}

/// Compact two-icon toggle (Code vs Preview) for HTML body editors.
class CodePreviewToggle extends StatelessWidget {
  final bool showPreview;
  final ValueChanged<bool> onChanged;

  const CodePreviewToggle({
    super.key,
    required this.showPreview,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppTheme.surfaceBg(context),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.border(context)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ToggleChip(
            icon: Icons.code_rounded,
            label: 'Code',
            selected: !showPreview,
            onTap: () => onChanged(false),
          ),
          _ToggleChip(
            icon: Icons.visibility_rounded,
            label: 'Preview',
            selected: showPreview,
            onTap: () => onChanged(true),
          ),
        ],
      ),
    );
  }
}

class _ToggleChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ToggleChip({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? AppTheme.primaryBlue : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 15,
              color: selected ? Colors.white : AppTheme.textSecondary(context),
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: selected ? Colors.white : AppTheme.textSecondary(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens a blurred-backdrop, blur-animated popup rendering the HTML template with clickable links.
void showHtmlPreviewDialog(
  BuildContext context, {
  required String title,
  required String htmlContent,
  bool isSubject = false,
}) {
  showBlurredDialog(
    context: context,
    builder: (ctx) {
      final maxW = min(MediaQuery.of(ctx).size.width * 0.90, 440.0);
      final maxH = MediaQuery.of(ctx).size.height * 0.72;
      return Center(
        child: Container(
          width: maxW,
          constraints: BoxConstraints(maxHeight: maxH),
          margin: const EdgeInsets.symmetric(horizontal: 18),
          decoration: BoxDecoration(
            color: AppTheme.cardBg(ctx),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppTheme.border(ctx)),
            boxShadow: [
              BoxShadow(
                color: AppTheme.primaryBlue.withValues(alpha: 0.14),
                blurRadius: 30,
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
                  padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppTheme.primaryBlue.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.visibility_rounded,
                          color: AppTheme.primaryBlue,
                          size: 18,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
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
                              isSubject ? 'Subject Preview' : 'HTML Email Preview • Links Clickable',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 11,
                                color: AppTheme.textSecondary(ctx),
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        icon: Icon(Icons.close_rounded, color: AppTheme.textSecondary(ctx)),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: AppTheme.border(ctx)),
                Flexible(
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.all(18),
                    child: isSubject
                        ? SelectableText(
                            htmlContent,
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.textPrimary(ctx),
                            ),
                          )
                        : HtmlPreviewBox(htmlContent: htmlContent, minHeight: 120),
                  ),
                ),
              ],
            ),
          ),
        ).animate().blur(begin: const Offset(6, 6), end: Offset.zero, duration: 240.ms),
      );
    },
  );
}
