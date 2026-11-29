import 'dart:math' show min;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:url_launcher/url_launcher.dart';
import '../theme/app_theme.dart';
import 'glass_widgets.dart';

/// Opens HTTP/HTTPS links in an in-app browser tab (avoids Drive account-picker loops)
/// and falls back to external application for mailto/other schemes.
Future<bool> launchPreviewUrl(String url) async {
  final uri = Uri.tryParse(url.trim());
  if (uri == null) return false;
  if (uri.scheme == 'http' || uri.scheme == 'https') {
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.inAppBrowserView);
      if (ok) return true;
    } catch (_) {}
  }
  return launchUrl(uri, mode: LaunchMode.externalApplication);
}

Color? _parseHexColor(String? raw) {
  if (raw == null) return null;
  final hex = raw.trim().replaceFirst('#', '');
  if (hex.length == 6) {
    final val = int.tryParse('FF$hex', radix: 16);
    return val != null ? Color(val) : null;
  }
  if (hex.length == 8) {
    final val = int.tryParse(hex, radix: 16);
    return val != null ? Color(val) : null;
  }
  return null;
}

/// Renders an email HTML snippet on a clean white email canvas with clickable links
/// and preserved `bgcolor` / inline CTA button styling.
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
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.primaryBlue.withValues(alpha: 0.25)),
      ),
      child: trimmed.isEmpty
          ? const Center(
              child: Text(
                'Paste or type HTML body to preview how it looks',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13,
                  color: Color(0xFF64748B),
                ),
                textAlign: TextAlign.center,
              ),
            )
          : HtmlWidget(
              trimmed,
              textStyle: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 14,
                height: 1.48,
                color: Color(0xFF111827),
              ),
              customStylesBuilder: (element) {
                final tag = element.localName;
                final inlineStyle = (element.attributes['style'] ?? '').toLowerCase();
                final bgColor = element.attributes['bgcolor'];
                final styles = <String, String>{};
                if (bgColor != null && bgColor.trim().isNotEmpty) {
                  styles['background-color'] = bgColor.trim();
                }
                if (tag == 'a') {
                  final hasButtonStyle = inlineStyle.contains('background') ||
                      inlineStyle.contains('padding') ||
                      inlineStyle.contains('color');
                  if (!hasButtonStyle) {
                    styles['color'] = '#2563EB';
                    styles['text-decoration'] = 'underline';
                  } else if (!inlineStyle.contains('display')) {
                    styles['display'] = 'inline-block';
                  }
                }
                if (tag == 'button' && !inlineStyle.contains('background')) {
                  styles.addAll({
                    'display': 'inline-block',
                    'background-color': '#2563EB',
                    'color': '#FFFFFF',
                    'padding': '10px 18px',
                    'border-radius': '8px',
                    'font-weight': '600',
                    'text-decoration': 'none',
                  });
                }
                return styles.isEmpty ? null : styles;
              },
              customWidgetBuilder: (element) {
                // Render email CTA table cells (<td bgcolor="..."><a href="...">Label</a></td>)
                // as crisp native rounded buttons so they never render white-on-white.
                if (element.localName == 'td' && element.attributes.containsKey('bgcolor')) {
                  final anchor = element.children.where((c) => c.localName == 'a').firstOrNull;
                  final href = anchor?.attributes['href'];
                  final label = anchor?.text.trim() ?? '';
                  final btnBg = _parseHexColor(element.attributes['bgcolor']);
                  if (anchor != null && href != null && label.isNotEmpty && btnBg != null) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Material(
                        color: btnBg,
                        borderRadius: BorderRadius.circular(6),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: () => launchPreviewUrl(href),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                            child: Text(
                              label,
                              style: const TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }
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
        duration: const Duration(milliseconds: 160),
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

/// Opens a fast blurred-backdrop popup rendering the HTML template with clickable links
/// and a Code | Preview toggle to inspect either the live email or raw HTML source.
void showHtmlPreviewDialog(
  BuildContext context, {
  required String title,
  required String htmlContent,
  bool isSubject = false,
}) {
  showBlurredDialog(
    context: context,
    builder: (ctx) {
      bool showCode = false;
      final maxW = min(MediaQuery.of(ctx).size.width * 0.92, 460.0);
      final maxH = MediaQuery.of(ctx).size.height * 0.78;
      return StatefulBuilder(
        builder: (ctx, setDialogState) {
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
                      padding: const EdgeInsets.fromLTRB(18, 16, 10, 12),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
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
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'Outfit',
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.textPrimary(ctx),
                                  ),
                                ),
                                const SizedBox(height: 2),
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
                    if (!isSubject)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            CodePreviewToggle(
                              showPreview: !showCode,
                              onChanged: (preview) => setDialogState(() => showCode = !preview),
                            ),
                            TextButton.icon(
                              onPressed: () {
                                Clipboard.setData(ClipboardData(text: htmlContent));
                                AppTheme.showThemedSnackBar(
                                  context,
                                  'HTML copied to clipboard',
                                  icon: Icons.copy_rounded,
                                );
                              },
                              icon: const Icon(Icons.copy_rounded, size: 16),
                              label: const Text('Copy', style: TextStyle(fontFamily: 'Inter', fontSize: 12, fontWeight: FontWeight.w600)),
                            ),
                          ],
                        ),
                      ),
                    Divider(height: 1, color: AppTheme.border(ctx)),
                    Flexible(
                      child: SingleChildScrollView(
                        physics: const BouncingScrollPhysics(),
                        padding: const EdgeInsets.all(16),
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
                            : AnimatedSwitcher(
                                duration: const Duration(milliseconds: 180),
                                child: showCode
                                    ? Container(
                                        key: const ValueKey('code'),
                                        width: double.infinity,
                                        padding: const EdgeInsets.all(14),
                                        decoration: BoxDecoration(
                                          color: AppTheme.inputBg(ctx),
                                          borderRadius: BorderRadius.circular(12),
                                          border: Border.all(color: AppTheme.border(ctx)),
                                        ),
                                        child: SelectableText(
                                          htmlContent,
                                          style: TextStyle(
                                            fontFamily: 'monospace',
                                            fontSize: 12,
                                            height: 1.45,
                                            color: AppTheme.textPrimary(ctx),
                                          ),
                                        ),
                                      )
                                    : HtmlPreviewBox(
                                        key: const ValueKey('preview'),
                                        htmlContent: htmlContent,
                                        minHeight: 140,
                                      ),
                              ),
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
