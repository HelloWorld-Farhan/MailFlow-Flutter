import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' as import_services;
import 'package:url_launcher/url_launcher.dart';
import '../data/template_hub_presets.dart';
import '../models/template_item.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/glass_widgets.dart';
import '../widgets/html_preview_widget.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> with SingleTickerProviderStateMixin {
  static const import_services.MethodChannel _settingsChannel =
      import_services.MethodChannel('com.helloworld.mailflow/settings');
  late TabController _tabController;
  List<TemplateItem> _subjects = [];
  List<TemplateItem> _bodies = [];
  late final Future<Uint8List?> _defaultBrowserIconFuture;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _defaultBrowserIconFuture = _loadDefaultBrowserIcon();
    _loadTemplates();
  }

  Future<Uint8List?> _loadDefaultBrowserIcon() async {
    if (kIsWeb || !Platform.isAndroid) return null;
    try {
      return await _settingsChannel.invokeMethod<Uint8List>('getDefaultBrowserIcon');
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadTemplates() async {
    final templates = await StorageService.getTemplates();
    if (!mounted) return;
    setState(() {
      _subjects = templates.where((t) => t.type == 'Subject').toList();
      _bodies = templates.where((t) => t.type == 'Body').toList();
    });
  }

  static List<({String url, int count})> _extractTemplateLinks(String html) {
    final counts = <String, int>{};
    final order = <String>[];

    void addUrl(String raw) {
      final u = raw.trim();
      if (u.isEmpty || u.startsWith('#') || u.startsWith('javascript:')) return;
      if (!counts.containsKey(u)) order.add(u);
      counts[u] = (counts[u] ?? 0) + 1;
    }

    final hrefRegex = RegExp(r'''href\s*=\s*["']([^"']+)["']''', caseSensitive: false);
    final consumedRanges = <(int, int)>[];
    for (final m in hrefRegex.allMatches(html)) {
      consumedRanges.add((m.start, m.end));
      addUrl(m.group(1) ?? '');
    }

    final plainUrlRegex = RegExp(r'''https?://[^\s"'<>()]+''', caseSensitive: false);
    for (final m in plainUrlRegex.allMatches(html)) {
      final insideHref = consumedRanges.any((r) => m.start >= r.$1 && m.end <= r.$2);
      if (!insideHref) {
        addUrl(m.group(0) ?? '');
      }
    }

    return [for (final u in order) (url: u, count: counts[u]!)];
  }

  static ({IconData icon, String label, Color color, String? faviconDomain}) _linkMeta(String url) {
    final low = url.toLowerCase();
    final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    final cleanHost = host.startsWith('www.') ? host.substring(4) : host;

    if (low.startsWith('mailto:')) {
      return (icon: Icons.email_outlined, label: 'Email Link', color: AppTheme.accentBlue, faviconDomain: null);
    }
    if (cleanHost.contains('drive.google.com') || cleanHost.contains('docs.google.com')) {
      return (icon: Icons.add_to_drive_rounded, label: 'Google Drive', color: AppTheme.successGreen, faviconDomain: 'drive.google.com');
    }
    if (cleanHost.contains('naukri.com')) {
      return (icon: Icons.work_outline_rounded, label: 'Naukri', color: AppTheme.primaryBlue, faviconDomain: 'naukri.com');
    }
    if (cleanHost.contains('indeed.com')) {
      return (icon: Icons.work_outline_rounded, label: 'Indeed', color: AppTheme.primaryBlue, faviconDomain: 'indeed.com');
    }
    if (cleanHost.contains('internshala.com')) {
      return (icon: Icons.school_outlined, label: 'Internshala', color: AppTheme.primaryBlue, faviconDomain: 'internshala.com');
    }
    if (cleanHost.contains('glassdoor.')) {
      return (icon: Icons.business_center_outlined, label: 'Glassdoor', color: AppTheme.successGreen, faviconDomain: 'glassdoor.com');
    }
    if (cleanHost.contains('linkedin.com')) {
      return (icon: Icons.work_rounded, label: 'LinkedIn', color: AppTheme.primaryBlue, faviconDomain: 'linkedin.com');
    }
    if (cleanHost.contains('github.com')) {
      return (icon: Icons.code_rounded, label: 'GitHub', color: AppTheme.textMid, faviconDomain: 'github.com');
    }
    if (cleanHost.contains('leetcode.com')) {
      return (icon: Icons.terminal_rounded, label: 'LeetCode', color: AppTheme.warningAmber, faviconDomain: 'leetcode.com');
    }
    if (cleanHost.contains('hackerrank.com')) {
      return (icon: Icons.terminal_rounded, label: 'HackerRank', color: AppTheme.successGreen, faviconDomain: 'hackerrank.com');
    }
    if (cleanHost.contains('dropbox.com')) {
      return (icon: Icons.cloud_outlined, label: 'Dropbox', color: AppTheme.primaryBlue, faviconDomain: 'dropbox.com');
    }
    if (cleanHost.contains('medium.com')) {
      return (icon: Icons.article_outlined, label: 'Medium', color: AppTheme.textMid, faviconDomain: 'medium.com');
    }
    if (cleanHost.contains('youtube.com') || cleanHost.contains('youtu.be')) {
      return (icon: Icons.play_circle_outline_rounded, label: 'YouTube', color: AppTheme.errorRed, faviconDomain: 'youtube.com');
    }
    if (cleanHost.contains('instagram.com')) {
      return (icon: Icons.camera_alt_outlined, label: 'Instagram', color: AppTheme.primaryBlue, faviconDomain: 'instagram.com');
    }
    if (cleanHost == 'x.com' || cleanHost.contains('twitter.com')) {
      return (icon: Icons.alternate_email_rounded, label: 'X (Twitter)', color: AppTheme.textMid, faviconDomain: 'x.com');
    }
    if (cleanHost.contains('behance.net')) {
      return (icon: Icons.palette_outlined, label: 'Behance', color: AppTheme.primaryBlue, faviconDomain: 'behance.net');
    }
    if (cleanHost.contains('dribbble.com')) {
      return (icon: Icons.sports_basketball_outlined, label: 'Dribbble', color: AppTheme.primaryBlue, faviconDomain: 'dribbble.com');
    }
    if (cleanHost.contains('notion.so') || cleanHost.contains('notion.site')) {
      return (icon: Icons.note_alt_outlined, label: 'Notion', color: AppTheme.textMid, faviconDomain: 'notion.so');
    }
    if (cleanHost.contains('canva.com')) {
      return (icon: Icons.brush_outlined, label: 'Canva', color: AppTheme.accentBlue, faviconDomain: 'canva.com');
    }
    if (cleanHost.contains('figma.com')) {
      return (icon: Icons.design_services_outlined, label: 'Figma', color: AppTheme.primaryBlue, faviconDomain: 'figma.com');
    }
    if (low.contains('resume') || low.contains('.pdf')) {
      return (icon: Icons.description_rounded, label: cleanHost.isNotEmpty ? cleanHost : 'Resume / PDF', color: AppTheme.successGreen, faviconDomain: cleanHost.isNotEmpty ? cleanHost : null);
    }
    return (icon: Icons.public_rounded, label: cleanHost.isNotEmpty ? cleanHost : 'Browser Link', color: AppTheme.primaryBlue, faviconDomain: cleanHost.isNotEmpty ? cleanHost : null);
  }

  Future<void> _openTemplateUrl(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) {
        AppTheme.showThemedSnackBar(context, 'Unable to open link', accentColor: AppTheme.errorRed);
      }
    }
  }

  Widget _defaultBrowserFallback(IconData fallbackIcon, Color color) {
    return FutureBuilder<Uint8List?>(
      future: _defaultBrowserIconFuture,
      builder: (context, snap) {
        final bytes = snap.data;
        if (bytes != null && bytes.isNotEmpty) {
          return ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: Image.memory(bytes, width: 22, height: 22, fit: BoxFit.contain),
          );
        }
        return Icon(fallbackIcon, size: 18, color: color);
      },
    );
  }

  Widget _linkLogoBadge(String url) {
    final meta = _linkMeta(url);
    return Container(
      width: 34,
      height: 34,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: meta.color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(9),
      ),
      child: meta.faviconDomain != null
          ? ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Image.network(
                'https://www.google.com/s2/favicons?domain=${Uri.encodeComponent(meta.faviconDomain!)}&sz=64',
                width: 22,
                height: 22,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => _defaultBrowserFallback(meta.icon, meta.color),
              ),
            )
          : _defaultBrowserFallback(meta.icon, meta.color),
    );
  }

  Future<TemplateItem?> _showTemplateModal({TemplateItem? editItem, required String type, int? initialTab}) {
    final nameController = TextEditingController(text: editItem?.name);
    final contentController = TextEditingController(text: editItem?.content);
    final editLinkController = TextEditingController();

    bool containsHtml(String text) {
      return RegExp(r'<[a-zA-Z][^>]*>').hasMatch(text);
    }

    return showBlurredDialog<TemplateItem?>(
      context: context,
      builder: (dialogContext) {
        String? nameError;
        String? contentError;
        // 0 = Code, 1 = Preview, 2 = Links (Template modal only)
        int activeTab = initialTab ?? ((editItem != null && type == 'Body') ? 1 : 0);
        int tabSlideDir = 1;
        int lastLen = contentController.text.length;
        String? copiedUrl;
        Timer? copiedTimer;
        String? editingUrl;
        bool isUpdatingLink = false;
        String cachedLinksSource = '';
        List<({String url, int count})> cachedLinks = const [];

        return StatefulBuilder(
          builder: (context, setModalState) {
            if (type == 'Body' && contentController.text != cachedLinksSource) {
              cachedLinksSource = contentController.text;
              cachedLinks = _extractTemplateLinks(cachedLinksSource);
            }
            final links = type == 'Body' ? cachedLinks : const <({String url, int count})>[];
            final maxH = MediaQuery.of(context).size.height * 0.88;

            Widget tabPill(int idx, IconData icon, String label) {
              final selected = activeTab == idx;
              return GestureDetector(
                onTap: () {
                  if (idx == activeTab) return;
                  setModalState(() {
                    tabSlideDir = idx > activeTab ? 1 : -1;
                    activeTab = idx;
                  });
                },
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
                      Icon(icon, size: 13, color: selected ? Colors.white : AppTheme.textSecondary(context)),
                      const SizedBox(width: 4),
                      Text(
                        label,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: selected ? Colors.white : AppTheme.textSecondary(context),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }

            Future<void> applyLinkEdit(String oldUrl, String rawNewUrl) async {
              final newUrl = rawNewUrl.trim();
              if (newUrl.isEmpty || newUrl == oldUrl) {
                setModalState(() => editingUrl = null);
                return;
              }
              setModalState(() => isUpdatingLink = true);
              await Future.delayed(const Duration(milliseconds: 220));
              final updatedHtml = contentController.text.replaceAll(oldUrl, newUrl);
              contentController.text = updatedHtml;
              contentController.selection = TextSelection.collapsed(offset: updatedHtml.length);
              lastLen = updatedHtml.length;
              if (!dialogContext.mounted) return;
              setModalState(() {
                isUpdatingLink = false;
                editingUrl = null;
                contentError = null;
              });
              if (mounted) {
                AppTheme.showThemedSnackBar(
                  this.context,
                  'Link updated in HTML template',
                  icon: Icons.check_circle_rounded,
                  accentColor: AppTheme.successGreen,
                );
              }
            }

            return Dialog(
              backgroundColor: AppTheme.cardBg(context),
              insetPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
                side: BorderSide(color: AppTheme.border(context)),
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: 680, maxHeight: maxH),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: AppTheme.primaryBlue.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                type == 'Subject' ? Icons.subject_rounded : Icons.code_rounded,
                                color: AppTheme.primaryBlue,
                                size: 18,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                editItem == null ? 'New $type Template' : 'Edit $type Template',
                                style: TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 19,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.textPrimary(context),
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed: () {
                                copiedTimer?.cancel();
                                Navigator.pop(dialogContext);
                              },
                              icon: Icon(Icons.close_rounded, color: AppTheme.textSecondary(context)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: nameController,
                          onChanged: (_) {
                            if (nameError != null) setModalState(() => nameError = null);
                          },
                          decoration: InputDecoration(
                            labelText: 'Template Name',
                            hintText: type == 'Subject'
                                ? 'e.g. Follow-up Subject'
                                : 'e.g. Welcome Onboarding Email',
                            labelStyle: TextStyle(fontFamily: 'Inter', fontSize: 14, color: AppTheme.textSecondary(context)),
                            floatingLabelBehavior: FloatingLabelBehavior.always,
                            filled: true,
                            fillColor: AppTheme.inputBg(context),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: AppTheme.primaryBlue.withValues(alpha: 0.25))),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(color: nameError != null ? AppTheme.errorRed : AppTheme.primaryBlue.withValues(alpha: 0.25)),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(color: nameError != null ? AppTheme.errorRed : AppTheme.primaryBlue, width: 2),
                            ),
                          ),
                        ),
                        if (nameError != null) ...[
                          const SizedBox(height: 6),
                          Text(nameError!, style: const TextStyle(color: AppTheme.errorRed, fontFamily: 'Inter', fontSize: 12, fontWeight: FontWeight.w600)),
                        ],
                        const SizedBox(height: 16),
                        if (type == 'Body') ...[
                          Text(
                            'Email Body (HTML)',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.textSecondary(context),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              color: AppTheme.surfaceBg(context),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: AppTheme.border(context)),
                            ),
                            child: Row(
                              children: [
                                Expanded(child: Center(child: tabPill(0, Icons.code_rounded, 'Code'))),
                                Expanded(child: Center(child: tabPill(1, Icons.visibility_rounded, 'Preview'))),
                                Expanded(child: Center(child: tabPill(2, Icons.link_rounded, 'Links${links.isNotEmpty ? ' (${links.length})' : ''}'))),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                        ],
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 220),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          transitionBuilder: (child, anim) {
                            final beginOffset = Offset(tabSlideDir * 0.08, 0);
                            return FadeTransition(
                              opacity: anim,
                              child: SlideTransition(
                                position: Tween<Offset>(begin: beginOffset, end: Offset.zero).animate(anim),
                                child: child,
                              ),
                            );
                          },
                          child: (type == 'Body' && activeTab == 1)
                              ? RepaintBoundary(
                                  key: ValueKey('tpl_preview_${contentController.text.hashCode}'),
                                  child: HtmlPreviewBox(
                                    htmlContent: contentController.text,
                                    minHeight: 280,
                                  ),
                                )
                              : (type == 'Body' && activeTab == 2)
                                  ? Container(
                                      key: const ValueKey('tpl_links'),
                                      width: double.infinity,
                                      constraints: const BoxConstraints(minHeight: 160, maxHeight: 340),
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                      decoration: BoxDecoration(
                                        color: AppTheme.inputBg(context),
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(color: AppTheme.border(context)),
                                      ),
                                      child: isUpdatingLink
                                          ? Center(
                                              child: Column(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2.6)),
                                                  const SizedBox(height: 12),
                                                  Text(
                                                    'Updating HTML link...',
                                                    style: TextStyle(
                                                      fontFamily: 'Inter',
                                                      fontSize: 13,
                                                      fontWeight: FontWeight.w600,
                                                      color: AppTheme.textPrimary(context),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            )
                                          : links.isEmpty
                                              ? Center(
                                                  child: Column(
                                                    mainAxisSize: MainAxisSize.min,
                                                    children: [
                                                      Icon(Icons.link_off_rounded, size: 32, color: AppTheme.textLight),
                                                      const SizedBox(height: 8),
                                                      Text(
                                                        'No links found in HTML yet.\nPaste HTML in the Code tab to extract links.',
                                                        textAlign: TextAlign.center,
                                                        style: TextStyle(fontFamily: 'Inter', fontSize: 12.5, color: AppTheme.textSecondary(context)),
                                                      ),
                                                    ],
                                                  ),
                                                )
                                              : ListView.separated(
                                                  shrinkWrap: true,
                                                  padding: EdgeInsets.zero,
                                                  physics: const BouncingScrollPhysics(),
                                                  itemCount: links.length,
                                                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                                                  itemBuilder: (_, idx) {
                                                    final entry = links[idx];
                                                    final meta = _linkMeta(entry.url);
                                                    final isEditingThis = editingUrl == entry.url;
                                                    final isCopied = copiedUrl == entry.url;

                                                    return Container(
                                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                                                      decoration: BoxDecoration(
                                                        color: AppTheme.cardBg(context),
                                                        borderRadius: BorderRadius.circular(12),
                                                        border: Border.all(
                                                          color: isEditingThis
                                                              ? AppTheme.primaryBlue
                                                              : AppTheme.border(context),
                                                        ),
                                                      ),
                                                      child: Column(
                                                        crossAxisAlignment: CrossAxisAlignment.start,
                                                        children: [
                                                          Row(
                                                            children: [
                                                              _linkLogoBadge(entry.url),
                                                              const SizedBox(width: 10),
                                                              Expanded(
                                                                child: GestureDetector(
                                                                  behavior: HitTestBehavior.opaque,
                                                                  onTap: () => _openTemplateUrl(entry.url),
                                                                  child: Column(
                                                                    crossAxisAlignment: CrossAxisAlignment.start,
                                                                    children: [
                                                                    Row(
                                                                      children: [
                                                                        Flexible(
                                                                          child: Text(
                                                                            meta.label,
                                                                            maxLines: 1,
                                                                            overflow: TextOverflow.ellipsis,
                                                                            style: TextStyle(
                                                                              fontFamily: 'Outfit',
                                                                              fontSize: 12,
                                                                              fontWeight: FontWeight.w700,
                                                                              color: meta.color,
                                                                            ),
                                                                          ),
                                                                        ),
                                                                        if (entry.count > 1) ...[
                                                                          const SizedBox(width: 6),
                                                                          Text(
                                                                            '• ${entry.count}x',
                                                                            style: TextStyle(fontFamily: 'Inter', fontSize: 11, color: AppTheme.textSecondary(context)),
                                                                          ),
                                                                        ],
                                                                      ],
                                                                    ),
                                                                      Text(
                                                                        entry.url,
                                                                        maxLines: 2,
                                                                        overflow: TextOverflow.ellipsis,
                                                                        style: TextStyle(
                                                                          fontFamily: 'Inter',
                                                                          fontSize: 11.5,
                                                                          color: AppTheme.textPrimary(context),
                                                                        ),
                                                                      ),
                                                                    ],
                                                                  ),
                                                                ),
                                                              ),
                                                              IconButton(
                                                                tooltip: 'Open link',
                                                                padding: EdgeInsets.zero,
                                                                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                                                icon: Icon(
                                                                  Icons.open_in_new_rounded,
                                                                  size: 16,
                                                                  color: AppTheme.primaryBlue,
                                                                ),
                                                                onPressed: () => _openTemplateUrl(entry.url),
                                                              ),
                                                              IconButton(
                                                                tooltip: isCopied ? 'Copied' : 'Copy link',
                                                                padding: EdgeInsets.zero,
                                                                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                                                icon: Icon(
                                                                  isCopied ? Icons.check_rounded : Icons.copy_rounded,
                                                                  size: 16,
                                                                  color: isCopied ? AppTheme.successGreen : AppTheme.textSecondary(context),
                                                                ),
                                                                onPressed: () {
                                                                  import_services.Clipboard.setData(
                                                                    import_services.ClipboardData(text: entry.url),
                                                                  );
                                                                  copiedTimer?.cancel();
                                                                  setModalState(() => copiedUrl = entry.url);
                                                                  copiedTimer = Timer(const Duration(seconds: 2), () {
                                                                    if (dialogContext.mounted) {
                                                                      setModalState(() {
                                                                        if (copiedUrl == entry.url) copiedUrl = null;
                                                                      });
                                                                    }
                                                                  });
                                                                },
                                                              ),
                                                              IconButton(
                                                                tooltip: 'Edit link',
                                                                padding: EdgeInsets.zero,
                                                                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                                                icon: Icon(
                                                                  isEditingThis ? Icons.close_rounded : Icons.edit_rounded,
                                                                  size: 16,
                                                                  color: AppTheme.primaryBlue,
                                                                ),
                                                                onPressed: () {
                                                                  setModalState(() {
                                                                    if (isEditingThis) {
                                                                      editingUrl = null;
                                                                    } else {
                                                                      editingUrl = entry.url;
                                                                      editLinkController.text = entry.url;
                                                                    }
                                                                  });
                                                                },
                                                              ),
                                                            ],
                                                          ),
                                                          if (isEditingThis) ...[
                                                            const SizedBox(height: 8),
                                                            Row(
                                                              children: [
                                                                Expanded(
                                                                  child: TextField(
                                                                    controller: editLinkController,
                                                                    autofocus: true,
                                                                    style: TextStyle(fontFamily: 'Inter', fontSize: 12.5, color: AppTheme.textPrimary(context)),
                                                                    decoration: InputDecoration(
                                                                      isDense: true,
                                                                      hintText: 'Enter new link URL...',
                                                                      filled: true,
                                                                      fillColor: AppTheme.inputBg(context),
                                                                      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                                                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                                                    ),
                                                                  ),
                                                                ),
                                                                const SizedBox(width: 8),
                                                                ElevatedButton(
                                                                  onPressed: () => applyLinkEdit(entry.url, editLinkController.text),
                                                                  style: ElevatedButton.styleFrom(
                                                                    backgroundColor: AppTheme.primaryBlue,
                                                                    foregroundColor: Colors.white,
                                                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                                                  ),
                                                                  child: const Text('Update', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                                                                ),
                                                              ],
                                                            ),
                                                          ],
                                                        ],
                                                      ),
                                                    );
                                                  },
                                                ),
                                    )
                                  : TextField(
                                      key: const ValueKey('tpl_code'),
                                      controller: contentController,
                                      minLines: type == 'Body' ? 11 : 6,
                                      maxLines: type == 'Body' ? 18 : 10,
                                      onChanged: (val) {
                                        final pastedHtml = type == 'Body' &&
                                            activeTab == 0 &&
                                            (val.length - lastLen > 20) &&
                                            containsHtml(val);
                                        lastLen = val.length;
                                        if (contentError != null || pastedHtml) {
                                          setModalState(() {
                                            contentError = null;
                                            if (pastedHtml) activeTab = 1;
                                          });
                                        }
                                      },
                                      decoration: InputDecoration(
                                        labelText: type == 'Subject' ? 'Subject Line' : null,
                                        hintText: type == 'Subject'
                                            ? 'e.g. Quick question about {{company}}'
                                            : 'Paste or write HTML body...\nExample:\n<p>Hi there,</p>\n<p>Check out <a href="https://example.com">our link</a>.</p>',
                                        labelStyle: TextStyle(fontFamily: 'Inter', fontSize: 14, color: AppTheme.textSecondary(context)),
                                        floatingLabelBehavior: FloatingLabelBehavior.always,
                                        alignLabelWithHint: true,
                                        filled: true,
                                        fillColor: AppTheme.inputBg(context),
                                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: AppTheme.primaryBlue.withValues(alpha: 0.2))),
                                        enabledBorder: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(12),
                                          borderSide: BorderSide(color: contentError != null ? AppTheme.errorRed : AppTheme.primaryBlue.withValues(alpha: 0.2)),
                                        ),
                                        focusedBorder: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(12),
                                          borderSide: BorderSide(color: contentError != null ? AppTheme.errorRed : AppTheme.primaryBlue, width: 2),
                                        ),
                                      ),
                                    ),
                        ),
                        if (contentError != null) ...[
                          const SizedBox(height: 8),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: AppTheme.errorRed.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: AppTheme.errorRed.withValues(alpha: 0.3)),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.error_outline_rounded, color: AppTheme.errorRed, size: 16),
                                const SizedBox(width: 8),
                                Expanded(child: Text(contentError!, style: const TextStyle(color: AppTheme.errorRed, fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w600))),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 20),
                        SizedBox(
                          width: double.infinity,
                          height: 52,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.primaryBlue,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              elevation: 0,
                            ),
                            onPressed: () async {
                              final name = nameController.text.trim();
                              final content = contentController.text;
                              if (name.isEmpty) {
                                setModalState(() => nameError = 'Please enter a template name.');
                                return;
                              }
                              if (content.trim().isEmpty) {
                                setModalState(() => contentError = type == 'Subject'
                                    ? 'Please enter a subject line.'
                                    : 'Please enter an HTML email body.');
                                return;
                              }
                              if (type == 'Body' && !containsHtml(content)) {
                                setModalState(() => contentError = 'Body must contain valid HTML tags (e.g. <p>, <b>, <br>).');
                                return;
                              }

                              final template = TemplateItem(
                                id: editItem?.id ?? DateTime.now().millisecondsSinceEpoch.toString(),
                                name: name,
                                content: content,
                                type: type,
                              );

                              if (editItem != null) {
                                await StorageService.updateTemplate(template);
                              } else {
                                await StorageService.saveTemplate(template);
                              }

                              copiedTimer?.cancel();
                              if (!dialogContext.mounted) return;
                              Navigator.pop(dialogContext, template);
                              _loadTemplates();
                              if (mounted) {
                                AppTheme.showThemedSnackBar(
                                  this.context,
                                  '$type template saved on device',
                                  accentColor: AppTheme.successGreen,
                                );
                              }
                            },
                            child: Text('Save $type', style: const TextStyle(fontFamily: 'Inter', fontSize: 16, fontWeight: FontWeight.w600)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _deleteTemplate(String id) async {
    final bool? confirm = await showBlurredDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm Deletion', style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w600)),
        content: const Text('Are you sure you want to delete this? This information will be permanently deleted and cannot be recovered.', style: TextStyle(fontFamily: 'Inter')),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel', style: TextStyle(fontFamily: 'Inter', color: AppTheme.textMid)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.errorRed, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(fontFamily: 'Inter', color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    await StorageService.deleteTemplate(id);
    _loadTemplates();
  }

  void _showTemplateDetailDialog(TemplateItem item, {required bool isBody}) {
    var currentItem = item;
    showBlurredDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDetailState) {
          final links = isBody ? _extractTemplateLinks(currentItem.content) : const <({String url, int count})>[];
          return Dialog(
            backgroundColor: AppTheme.cardBg(ctx),
            insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: BorderSide(color: AppTheme.border(ctx)),
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 640,
                maxHeight: MediaQuery.of(ctx).size.height * 0.86,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppTheme.primaryBlue.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            isBody ? Icons.code_rounded : Icons.subject_rounded,
                            color: AppTheme.primaryBlue,
                            size: 18,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            currentItem.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.textPrimary(ctx),
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(ctx),
                          icon: Icon(Icons.close_rounded, color: AppTheme.textSecondary(ctx)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Flexible(
                      child: SingleChildScrollView(
                        physics: const BouncingScrollPhysics(),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (isBody)
                              RepaintBoundary(
                                child: HtmlPreviewBox(htmlContent: currentItem.content, minHeight: 220),
                              )
                            else
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: AppTheme.inputBg(ctx),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: AppTheme.border(ctx)),
                                ),
                                child: Text(
                                  currentItem.content,
                                  style: TextStyle(fontFamily: 'Inter', fontSize: 14, color: AppTheme.textPrimary(ctx)),
                                ),
                              ),
                            if (links.isNotEmpty) ...[
                              const SizedBox(height: 14),
                              Text(
                                'Links (${links.length})',
                                style: TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.textSecondary(ctx),
                                ),
                              ),
                              const SizedBox(height: 8),
                              for (final entry in links)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(12),
                                    onTap: () => _openTemplateUrl(entry.url),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                      decoration: BoxDecoration(
                                        color: AppTheme.surfaceBg(ctx),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(color: AppTheme.border(ctx)),
                                      ),
                                      child: Row(
                                        children: [
                                          _linkLogoBadge(entry.url),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  _linkMeta(entry.url).label,
                                                  style: TextStyle(
                                                    fontFamily: 'Outfit',
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w700,
                                                    color: _linkMeta(entry.url).color,
                                                  ),
                                                ),
                                                Text(
                                                  entry.url,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: TextStyle(fontFamily: 'Inter', fontSize: 11.5, color: AppTheme.textPrimary(ctx)),
                                                ),
                                              ],
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: 'Open link',
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                            icon: Icon(Icons.open_in_new_rounded, size: 16, color: AppTheme.primaryBlue),
                                            onPressed: () => _openTemplateUrl(entry.url),
                                          ),
                                          IconButton(
                                            tooltip: 'Copy link',
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                            icon: Icon(Icons.copy_rounded, size: 16, color: AppTheme.textSecondary(ctx)),
                                            onPressed: () {
                                              import_services.Clipboard.setData(import_services.ClipboardData(text: entry.url));
                                              AppTheme.showThemedSnackBar(ctx, 'Link copied to clipboard', icon: Icons.check_rounded, accentColor: AppTheme.successGreen);
                                            },
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        if (isBody && links.isNotEmpty) ...[
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                                minimumSize: const Size(0, 40),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                              ),
                              onPressed: () async {
                                final updated = await _showTemplateModal(editItem: currentItem, type: 'Body', initialTab: 2);
                                if (updated != null && ctx.mounted) {
                                  setDetailState(() => currentItem = updated);
                                }
                              },
                              icon: const Icon(Icons.link_rounded, size: 15),
                              label: const Text('Edit Links', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.primaryBlue,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                              minimumSize: const Size(0, 40),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                            ),
                            onPressed: () async {
                              final updated = await _showTemplateModal(editItem: currentItem, type: currentItem.type);
                              if (updated != null && ctx.mounted) {
                                setDetailState(() => currentItem = updated);
                              }
                            },
                            icon: const Icon(Icons.edit_rounded, size: 15),
                            label: const Text('Edit Template', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildList(List<TemplateItem> items, String type) {
    if (items.isEmpty) {
      return Center(
        child: Text(
          'No saved ${type.toLowerCase()} templates yet.',
          style: TextStyle(fontFamily: 'Inter', color: AppTheme.textSecondary(context)),
        ),
      );
    }
    final isBody = type == 'Body';
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      physics: const BouncingScrollPhysics(),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        final linkCount = isBody ? _extractTemplateLinks(item.content).length : 0;
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => _showTemplateDetailDialog(item, isBody: isBody),
            child: GlassContainer(
              borderRadius: 18,
              blurSigma: 0,
              color: AppTheme.surfaceBg(context).withValues(alpha: 0.92),
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          item.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textPrimary(context),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: AppTheme.primaryBlue.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          isBody ? 'HTML' : 'Subject',
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.primaryBlue,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    item.content,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 13,
                      height: 1.35,
                      color: AppTheme.textSecondary(context),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Divider(height: 1, color: AppTheme.border(context)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      _TemplateActionPill(
                        icon: Icons.visibility_rounded,
                        label: 'Preview',
                        color: AppTheme.primaryBlue,
                        onTap: () => showHtmlPreviewDialog(
                          context,
                          title: item.name,
                          htmlContent: item.content,
                          isSubject: !isBody,
                        ),
                      ),
                      if (isBody) ...[
                        const SizedBox(width: 6),
                        _TemplateActionPill(
                          icon: Icons.link_rounded,
                          label: linkCount > 0 ? 'Links ($linkCount)' : 'Links',
                          color: AppTheme.successGreen,
                          onTap: () => _showTemplateModal(editItem: item, type: type, initialTab: 2),
                        ),
                      ],
                      const SizedBox(width: 6),
                      _TemplateActionPill(
                        icon: Icons.copy_rounded,
                        label: 'Copy',
                        color: AppTheme.textSecondary(context),
                        onTap: () {
                          import_services.Clipboard.setData(
                            import_services.ClipboardData(text: item.content),
                          );
                          AppTheme.showThemedSnackBar(
                            context,
                            'Content copied to clipboard',
                            icon: Icons.copy_rounded,
                          );
                        },
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: 'Edit',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.edit_rounded, color: AppTheme.primaryBlue, size: 20),
                        onPressed: () => _showTemplateModal(editItem: item, type: type),
                      ),
                      IconButton(
                        tooltip: 'Delete',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.delete_rounded, color: AppTheme.errorRed, size: 20),
                        onPressed: () => _deleteTemplate(item.id),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _openTemplateHub() {
    showBlurredDialog(
      context: context,
      builder: (ctx) {
        final maxH = MediaQuery.of(ctx).size.height * 0.88;
        final accent = AppTheme.isDark(ctx) ? AppTheme.lightBlue : AppTheme.primaryBlue;
        return Dialog(
          backgroundColor: AppTheme.cardBg(ctx),
          insetPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(color: AppTheme.border(ctx)),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 680, maxHeight: maxH),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(Icons.auto_awesome_mosaic_rounded, color: accent, size: 19),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Template Hub (20)',
                              style: TextStyle(fontFamily: 'Outfit', fontSize: 18, fontWeight: FontWeight.w700, color: AppTheme.textPrimary(ctx)),
                            ),
                            Text(
                              'Pick any design, edit links & content, and save with a unique name',
                              style: TextStyle(fontFamily: 'Inter', fontSize: 11.5, color: AppTheme.textSecondary(ctx)),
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
                  const SizedBox(height: 12),
                  Flexible(
                    child: ListView.separated(
                      physics: const BouncingScrollPhysics(),
                      itemCount: kTemplateHubPresets.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (_, idx) {
                        final preset = kTemplateHubPresets[idx];
                        return InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () => _openHubPresetEditor(ctx, preset),
                          child: Container(
                            padding: const EdgeInsets.all(13),
                            decoration: BoxDecoration(
                              color: AppTheme.surfaceBg(ctx),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: preset.accentColor.withValues(alpha: 0.28)),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 42,
                                  height: 42,
                                  decoration: BoxDecoration(
                                    color: preset.accentColor.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    '${idx + 1}',
                                    style: TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      color: preset.accentColor,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        preset.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontFamily: 'Outfit',
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w700,
                                          color: AppTheme.textPrimary(ctx),
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        preset.subject,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(fontFamily: 'Inter', fontSize: 11.5, color: AppTheme.textSecondary(ctx)),
                                      ),
                                      const SizedBox(height: 6),
                                      Wrap(
                                        spacing: 6,
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: preset.accentColor.withValues(alpha: 0.12),
                                              borderRadius: BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              preset.category,
                                              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: preset.accentColor),
                                            ),
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: AppTheme.cardBg(ctx),
                                              borderRadius: BorderRadius.circular(6),
                                              border: Border.all(color: AppTheme.border(ctx)),
                                            ),
                                            child: Text(
                                              preset.buttonStyleLabel,
                                              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: AppTheme.textSecondary(ctx)),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Icon(Icons.arrow_forward_ios_rounded, size: 15, color: preset.accentColor),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _openHubPresetEditor(BuildContext hubContext, TemplateHubPreset preset) {
    final nameCtrl = TextEditingController(text: preset.title);
    final subjectCtrl = TextEditingController(text: preset.subject);
    final bodyCtrl = TextEditingController(text: preset.htmlBody);
    final editLinkCtrl = TextEditingController();
    int activeTab = 1; // 0 = Code, 1 = Preview, 2 = Links
    int tabSlideDir = 1;
    String? nameError;
    String? bodyError;
    String? editingUrl;

    showBlurredDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final links = _extractTemplateLinks(bodyCtrl.text);
          final maxH = MediaQuery.of(ctx).size.height * 0.88;

          Widget tabPill(int idx, IconData icon, String label) {
            final selected = activeTab == idx;
            return GestureDetector(
              onTap: () {
                if (idx == activeTab) return;
                setModalState(() {
                  tabSlideDir = idx > activeTab ? 1 : -1;
                  activeTab = idx;
                });
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: selected ? preset.accentColor : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 13, color: selected ? Colors.white : AppTheme.textSecondary(ctx)),
                    const SizedBox(width: 4),
                    Text(
                      label,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: selected ? Colors.white : AppTheme.textSecondary(ctx),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }

          return Dialog(
            backgroundColor: AppTheme.cardBg(ctx),
            insetPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: BorderSide(color: AppTheme.border(ctx)),
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 680, maxHeight: maxH),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: preset.accentColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(Icons.edit_note_rounded, color: preset.accentColor, size: 18),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Customize & Save Preset',
                              style: TextStyle(fontFamily: 'Outfit', fontSize: 18, fontWeight: FontWeight.w700, color: AppTheme.textPrimary(ctx)),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(ctx),
                            icon: Icon(Icons.close_rounded, color: AppTheme.textSecondary(ctx)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: nameCtrl,
                        onChanged: (_) {
                          if (nameError != null) setModalState(() => nameError = null);
                        },
                        decoration: InputDecoration(
                          labelText: 'Unique Template Name',
                          filled: true,
                          fillColor: AppTheme.inputBg(ctx),
                          errorText: nameError,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: subjectCtrl,
                        decoration: InputDecoration(
                          labelText: 'Email Subject',
                          filled: true,
                          fillColor: AppTheme.inputBg(ctx),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceBg(ctx),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppTheme.border(ctx)),
                        ),
                        child: Row(
                          children: [
                            Expanded(child: Center(child: tabPill(0, Icons.code_rounded, 'Code'))),
                            Expanded(child: Center(child: tabPill(1, Icons.visibility_rounded, 'Preview'))),
                            Expanded(child: Center(child: tabPill(2, Icons.link_rounded, 'Links (${links.length})'))),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        transitionBuilder: (child, anim) {
                          final beginOffset = Offset(tabSlideDir * 0.08, 0);
                          return FadeTransition(
                            opacity: anim,
                            child: SlideTransition(
                              position: Tween<Offset>(begin: beginOffset, end: Offset.zero).animate(anim),
                              child: child,
                            ),
                          );
                        },
                        child: activeTab == 1
                            ? RepaintBoundary(
                                key: ValueKey('hub_prev_${bodyCtrl.text.hashCode}'),
                                child: HtmlPreviewBox(htmlContent: bodyCtrl.text, minHeight: 240),
                              )
                            : activeTab == 2
                                ? Container(
                                    key: const ValueKey('hub_links'),
                                    constraints: const BoxConstraints(minHeight: 140, maxHeight: 300),
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                    decoration: BoxDecoration(
                                      color: AppTheme.inputBg(ctx),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: AppTheme.border(ctx)),
                                    ),
                                    child: ListView.separated(
                                      shrinkWrap: true,
                                      padding: EdgeInsets.zero,
                                      itemCount: links.length,
                                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                                      itemBuilder: (_, idx) {
                                        final entry = links[idx];
                                        final isEditingThis = editingUrl == entry.url;
                                        return Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                          decoration: BoxDecoration(
                                            color: AppTheme.cardBg(ctx),
                                            borderRadius: BorderRadius.circular(12),
                                            border: Border.all(color: AppTheme.border(ctx)),
                                          ),
                                          child: Column(
                                            children: [
                                              Row(
                                                children: [
                                                  _linkLogoBadge(entry.url),
                                                  const SizedBox(width: 10),
                                                  Expanded(
                                                    child: Column(
                                                      crossAxisAlignment: CrossAxisAlignment.start,
                                                      children: [
                                                        Text(
                                                          _linkMeta(entry.url).label,
                                                          style: TextStyle(fontFamily: 'Outfit', fontSize: 12, fontWeight: FontWeight.w700, color: _linkMeta(entry.url).color),
                                                        ),
                                                        Text(
                                                          entry.url,
                                                          maxLines: 1,
                                                          overflow: TextOverflow.ellipsis,
                                                          style: TextStyle(fontFamily: 'Inter', fontSize: 11.5, color: AppTheme.textPrimary(ctx)),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                  IconButton(
                                                    padding: EdgeInsets.zero,
                                                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                                    icon: Icon(isEditingThis ? Icons.close_rounded : Icons.edit_rounded, size: 16, color: preset.accentColor),
                                                    onPressed: () {
                                                      setModalState(() {
                                                        if (isEditingThis) {
                                                          editingUrl = null;
                                                        } else {
                                                          editingUrl = entry.url;
                                                          editLinkCtrl.text = entry.url;
                                                        }
                                                      });
                                                    },
                                                  ),
                                                ],
                                              ),
                                              if (isEditingThis) ...[
                                                const SizedBox(height: 8),
                                                Row(
                                                  children: [
                                                    Expanded(
                                                      child: TextField(
                                                        controller: editLinkCtrl,
                                                        autofocus: true,
                                                        style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppTheme.textPrimary(ctx)),
                                                        decoration: InputDecoration(
                                                          isDense: true,
                                                          filled: true,
                                                          fillColor: AppTheme.inputBg(ctx),
                                                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                                                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                                        ),
                                                      ),
                                                    ),
                                                    const SizedBox(width: 8),
                                                    ElevatedButton(
                                                      onPressed: () {
                                                        final newUrl = editLinkCtrl.text.trim();
                                                        if (newUrl.isNotEmpty && newUrl != entry.url) {
                                                          bodyCtrl.text = bodyCtrl.text.replaceAll(entry.url, newUrl);
                                                        }
                                                        setModalState(() => editingUrl = null);
                                                      },
                                                      style: ElevatedButton.styleFrom(backgroundColor: preset.accentColor, foregroundColor: Colors.white),
                                                      child: const Text('Update', style: TextStyle(fontSize: 12)),
                                                    ),
                                                  ],
                                                ),
                                              ],
                                            ],
                                          ),
                                        );
                                      },
                                    ),
                                  )
                                : TextField(
                                    key: const ValueKey('hub_code'),
                                    controller: bodyCtrl,
                                    minLines: 8,
                                    maxLines: 14,
                                    decoration: InputDecoration(
                                      filled: true,
                                      fillColor: AppTheme.inputBg(ctx),
                                      errorText: bodyError,
                                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                    ),
                                  ),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: preset.accentColor,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: () async {
                            final name = nameCtrl.text.trim();
                            final subj = subjectCtrl.text.trim();
                            final body = bodyCtrl.text;
                            if (name.isEmpty) {
                              setModalState(() => nameError = 'Please enter a unique template name.');
                              return;
                            }
                            final existingNames = <String>{
                              for (final t in _subjects) t.name.trim().toLowerCase(),
                              for (final t in _bodies) t.name.trim().toLowerCase(),
                            };
                            if (existingNames.contains(name.toLowerCase())) {
                              setModalState(() => nameError = 'Name "$name" already exists. Enter a unique name.');
                              return;
                            }
                            if (body.trim().isEmpty || !RegExp(r'<[a-zA-Z][^>]*>').hasMatch(body)) {
                              setModalState(() => bodyError = 'Body must contain valid HTML.');
                              return;
                            }

                            final nowMs = DateTime.now().millisecondsSinceEpoch;
                            if (subj.isNotEmpty) {
                              await StorageService.saveTemplate(TemplateItem(
                                id: '${nowMs}_sub',
                                name: name,
                                content: subj,
                                type: 'Subject',
                              ));
                            }
                            await StorageService.saveTemplate(TemplateItem(
                              id: '${nowMs}_body',
                              name: name,
                              content: body,
                              type: 'Body',
                            ));
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (hubContext.mounted) Navigator.pop(hubContext);
                            await _loadTemplates();
                            if (mounted) {
                              AppTheme.showThemedSnackBar(
                                context,
                                'Saved "$name" to Subjects & Bodies',
                                icon: Icons.check_circle_rounded,
                                accentColor: AppTheme.successGreen,
                              );
                            }
                          },
                          icon: const Icon(Icons.save_rounded, size: 18),
                          label: const Text('Save Subject & Body', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.isDark(context) ? AppTheme.lightBlue : AppTheme.primaryBlue;
    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg(context),
      appBar: AppBar(
        title: Text('Templates', style: TextStyle(color: AppTheme.textPrimary(context), fontFamily: 'Outfit', fontWeight: FontWeight.w700)),
        backgroundColor: Colors.transparent,
        flexibleSpace: buildGlassAppBarBackground(),
        elevation: 0,
        iconTheme: IconThemeData(color: AppTheme.textPrimary(context)),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: TextButton.icon(
              onPressed: _openTemplateHub,
              style: TextButton.styleFrom(
                backgroundColor: accent.withValues(alpha: 0.12),
                foregroundColor: accent,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              icon: const Icon(Icons.auto_awesome_mosaic_rounded, size: 17),
              label: const Text('20 Hub', style: TextStyle(fontFamily: 'Outfit', fontSize: 12.5, fontWeight: FontWeight.w700)),
            ),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          labelColor: accent,
          unselectedLabelColor: AppTheme.textSecondary(context),
          indicatorColor: accent,
          tabs: const [
            Tab(text: 'Subjects'),
            Tab(text: 'Bodies'),
          ],
        ),
      ),
      body: ResponsiveCenter(
        child: TabBarView(
          controller: _tabController,
          children: [
            _buildList(_subjects, 'Subject'),
            _buildList(_bodies, 'Body'),
          ],
        ),
      ),
      floatingActionButton: AnimatedBuilder(
        animation: _tabController,
        builder: (context, _) {
          final isSubject = _tabController.index == 0;
          return FloatingActionButton.extended(
            onPressed: () => _showTemplateModal(type: isSubject ? 'Subject' : 'Body'),
            label: Text(
              isSubject ? 'New Subject' : 'New Body',
              style: const TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w600),
            ),
            icon: const Icon(Icons.add_rounded),
            backgroundColor: AppTheme.primaryBlue,
            foregroundColor: Colors.white,
          );
        },
      ),
    );
  }
}

class _TemplateActionPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _TemplateActionPill({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
