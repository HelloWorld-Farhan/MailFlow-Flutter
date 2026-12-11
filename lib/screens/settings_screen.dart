import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' as import_services;
import 'package:url_launcher/url_launcher.dart';
import '../models/scheduled_email.dart';
import '../models/template_item.dart';
import '../services/backend_service.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/glass_widgets.dart';
import '../widgets/html_preview_widget.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const import_services.MethodChannel _settingsChannel =
      import_services.MethodChannel('com.helloworld.mailflow/settings');
  late TabController _tabController;
  List<TemplateItem> _subjects = [];
  List<TemplateItem> _bodies = [];
  String? _deletingTemplateId;
  late final Future<Uint8List?> _defaultBrowserIconFuture;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tabController = TabController(length: 2, vsync: this);
    _defaultBrowserIconFuture = _loadDefaultBrowserIcon();
    _loadTemplates();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      FocusManager.instance.primaryFocus?.unfocus();
      import_services.SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
    } else if (state == AppLifecycleState.resumed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        FocusManager.instance.primaryFocus?.unfocus();
        import_services.SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
      });
    }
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
    WidgetsBinding.instance.removeObserver(this);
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
        final pageCtrl = PageController(initialPage: activeTab);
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
                  setModalState(() => activeTab = idx);
                  if (pageCtrl.hasClients) {
                    pageCtrl.animateToPage(
                      idx,
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                    );
                  }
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
              var updatedHtml = contentController.text.replaceAll(oldUrl, newUrl);
              final escapedOld = oldUrl.replaceAll('&', '&amp;');
              if (escapedOld != oldUrl) {
                updatedHtml = updatedHtml.replaceAll(escapedOld, newUrl);
              }
              contentController.text = updatedHtml;
              contentController.selection = TextSelection.collapsed(offset: updatedHtml.length);
              if (editItem != null) {
                final savedName = nameController.text.trim().isNotEmpty ? nameController.text.trim() : editItem.name;
                await StorageService.updateTemplate(TemplateItem(
                  id: editItem.id,
                  name: savedName,
                  content: updatedHtml,
                  type: type,
                ));
                _loadTemplates();
              }
              if (!dialogContext.mounted) return;
              setModalState(() {
                isUpdatingLink = false;
                editingUrl = null;
                contentError = null;
              });
              if (mounted) {
                AppTheme.showThemedSnackBar(
                  this.context,
                  'Old link removed & new link saved',
                  icon: Icons.check_circle_rounded,
                  accentColor: AppTheme.successGreen,
                );
              }
            }

            Future<void> openEditLinkPopup(String oldUrl) async {
              editLinkController.text = oldUrl;
              final meta = _linkMeta(oldUrl);
              String? linkError;
              final result = await showBlurredDialog<String>(
                context: dialogContext,
                builder: (linkCtx) => StatefulBuilder(
                  builder: (linkCtx, setLinkState) {
                    return Dialog(
                      backgroundColor: AppTheme.cardBg(linkCtx),
                      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(22),
                        side: BorderSide(color: AppTheme.border(linkCtx)),
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 520),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  _linkLogoBadge(oldUrl),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Edit ${meta.label}',
                                          style: TextStyle(
                                            fontFamily: 'Outfit',
                                            fontSize: 17,
                                            fontWeight: FontWeight.w700,
                                            color: AppTheme.textPrimary(linkCtx),
                                          ),
                                        ),
                                        Text(
                                          'Replaces the old link everywhere in this HTML',
                                          style: TextStyle(fontFamily: 'Inter', fontSize: 11.5, color: AppTheme.textSecondary(linkCtx)),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    onPressed: () => Navigator.pop(linkCtx),
                                    icon: Icon(Icons.close_rounded, color: AppTheme.textSecondary(linkCtx)),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              TextField(
                                controller: editLinkController,
                                autofocus: true,
                                minLines: 2,
                                maxLines: 5,
                                keyboardType: TextInputType.url,
                                onChanged: (_) {
                                  if (linkError != null) setLinkState(() => linkError = null);
                                },
                                style: TextStyle(fontFamily: 'Inter', fontSize: 13, color: AppTheme.textPrimary(linkCtx)),
                                decoration: InputDecoration(
                                  labelText: 'Full Link URL',
                                  hintText: 'Paste new link URL...',
                                  filled: true,
                                  fillColor: AppTheme.inputBg(linkCtx),
                                  errorText: linkError,
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                  suffixIcon: IconButton(
                                    tooltip: 'Clear link',
                                    icon: const Icon(Icons.clear_rounded, size: 19),
                                    onPressed: () {
                                      editLinkController.clear();
                                      setLinkState(() => linkError = null);
                                    },
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton.icon(
                                  onPressed: () {
                                    editLinkController.clear();
                                    setLinkState(() => linkError = null);
                                  },
                                  icon: const Icon(Icons.backspace_outlined, size: 15),
                                  label: const Text('Clear', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: () => Navigator.pop(linkCtx),
                                      style: OutlinedButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(vertical: 11),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                                      ),
                                      child: const Text('Cancel', style: TextStyle(fontSize: 13)),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: ElevatedButton.icon(
                                      onPressed: () {
                                        final v = editLinkController.text.trim();
                                        if (v.isEmpty) {
                                          setLinkState(() => linkError = 'Please enter a valid link URL.');
                                          return;
                                        }
                                        Navigator.pop(linkCtx, v);
                                      },
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: AppTheme.primaryBlue,
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(vertical: 11),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                                      ),
                                      icon: const Icon(Icons.check_rounded, size: 17),
                                      label: const Text('Save Link', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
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
              if (result != null && dialogContext.mounted) {
                await applyLinkEdit(oldUrl, result);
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
                                pageCtrl.dispose();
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
                          SizedBox(
                            height: 32,
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Email Body (HTML)',
                                    style: TextStyle(
                                      fontFamily: 'Inter',
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: AppTheme.textSecondary(context),
                                    ),
                                  ),
                                ),
                                if (activeTab == 0 && contentController.text.trim().isNotEmpty)
                                  IconButton(
                                    tooltip: 'Delete Code',
                                    padding: EdgeInsets.zero,
                                    visualDensity: VisualDensity.compact,
                                    constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                                    icon: const Icon(Icons.delete_outline_rounded, size: 19, color: AppTheme.errorRed),
                                    onPressed: () async {
                                      final confirmClear = await showBlurredDialog<bool>(
                                        context: dialogContext,
                                        builder: (cCtx) => AlertDialog(
                                          backgroundColor: AppTheme.cardBg(cCtx),
                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                                          title: const Text(
                                            'Delete HTML Code?',
                                            style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w700),
                                          ),
                                          content: const Text(
                                            'This will clear the entire body code. You will need to write new HTML code before saving.',
                                            style: TextStyle(fontFamily: 'Inter', fontSize: 13.5),
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () => Navigator.pop(cCtx, false),
                                              child: const Text('Cancel', style: TextStyle(fontFamily: 'Inter', color: AppTheme.textMid)),
                                            ),
                                            ElevatedButton(
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor: AppTheme.errorRed,
                                                foregroundColor: Colors.white,
                                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                              ),
                                              onPressed: () => Navigator.pop(cCtx, true),
                                              child: const Text('Delete Code', style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600)),
                                            ),
                                          ],
                                        ),
                                      );
                                      if (confirmClear == true && dialogContext.mounted) {
                                        setModalState(() {
                                          contentController.clear();
                                          contentError = null;
                                          cachedLinksSource = '';
                                          cachedLinks = const [];
                                        });
                                      }
                                    },
                                  ),
                              ],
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
                        if (type == 'Body')
                          RepaintBoundary(
                            child: SizedBox(
                              height: 310,
                              child: PageView(
                              controller: pageCtrl,
                              physics: const BouncingScrollPhysics(),
                              onPageChanged: (idx) => setModalState(() => activeTab = idx),
                              children: [
                                TextField(
                                  key: const ValueKey('tpl_code'),
                                  controller: contentController,
                                  expands: true,
                                  minLines: null,
                                  maxLines: null,
                                  textAlignVertical: TextAlignVertical.top,
                                  onChanged: (_) => setModalState(() => contentError = null),
                                  decoration: InputDecoration(
                                    hintText: 'Paste or write HTML body...\nExample:\n<p>Hi there,</p>\n<p>Check out <a href="https://example.com">our link</a>.</p>',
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
                                RepaintBoundary(
                                  key: const ValueKey('tpl_preview'),
                                  child: PrimaryScrollController.none(
                                    child: SingleChildScrollView(
                                      physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                                      child: HtmlPreviewBox(
                                        htmlContent: contentController.text,
                                        minHeight: 300,
                                      ),
                                    ),
                                  ),
                                ),
                                Container(
                                  key: const ValueKey('tpl_links'),
                                  width: double.infinity,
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
                                              : PrimaryScrollController.none(
                                                  child: ListView.separated(
                                                    padding: EdgeInsets.zero,
                                                    physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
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
                                                                icon: const Icon(
                                                                  Icons.edit_rounded,
                                                                  size: 16,
                                                                  color: AppTheme.primaryBlue,
                                                                ),
                                                                onPressed: () => openEditLinkPopup(entry.url),
                                                              ),
                                                            ],
                                                          ),
                                                        ],
                                                      ),
                                                    );
                                                  },
                                                ),
                                              ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        else
                          TextField(
                            key: const ValueKey('tpl_subject'),
                            controller: contentController,
                            minLines: 6,
                            maxLines: 10,
                            onChanged: (_) {
                              if (contentError != null) setModalState(() => contentError = null);
                            },
                            decoration: InputDecoration(
                              labelText: 'Subject Line',
                              hintText: 'e.g. Quick question about {{company}}',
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
                              final existingPool = type == 'Subject' ? _subjects : _bodies;
                              final hasDuplicateName = existingPool.any(
                                (t) => t.id != editItem?.id && t.name.trim().toLowerCase() == name.toLowerCase(),
                              );
                              if (hasDuplicateName) {
                                setModalState(() => nameError = 'A $type template named "$name" already exists. Use a unique name.');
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

                              int syncedCount = 0;
                              if (editItem != null) {
                                await StorageService.updateTemplate(template);
                                syncedCount = await _syncUpdatedTemplateToSchedules(
                                  previous: editItem,
                                  updated: template,
                                );
                              } else {
                                await StorageService.saveTemplate(template);
                              }

                              copiedTimer?.cancel();
                              pageCtrl.dispose();
                              if (!dialogContext.mounted) return;
                              Navigator.pop(dialogContext, template);
                              _loadTemplates();
                              if (mounted) {
                                AppTheme.showThemedSnackBar(
                                  this.context,
                                  syncedCount > 0
                                      ? '$type template saved & synced to $syncedCount schedule(s)'
                                      : '$type template saved on device',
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

  bool _scheduleUsesTemplate(ScheduledEmail c, String type, String name, String content) {
    final normName = name.trim().toLowerCase();
    if (type == 'Subject') {
      final bound = c.subjectTemplateName?.trim().toLowerCase();
      if (bound != null && bound.isNotEmpty) return bound == normName;
      return c.subject.trim() == content.trim();
    } else {
      final bound = c.bodyTemplateName?.trim().toLowerCase();
      if (bound != null && bound.isNotEmpty) return bound == normName;
      return c.body.trim() == content.trim();
    }
  }

  Future<int> _syncUpdatedTemplateToSchedules({
    required TemplateItem previous,
    required TemplateItem updated,
  }) async {
    int synced = 0;
    try {
      final drafts = await StorageService.getDrafts();
      for (final d in drafts) {
        if (!_scheduleUsesTemplate(d, updated.type, previous.name, previous.content)) continue;
        final next = updated.type == 'Subject'
            ? d.copyWith(subject: updated.content, subjectTemplateName: updated.name)
            : d.copyWith(body: updated.content, bodyTemplateName: updated.name);
        await StorageService.saveDraft(next);
        synced++;
      }
    } catch (_) {}

    try {
      final campaigns = await BackendService.fetchCampaigns().timeout(const Duration(seconds: 10));
      for (final c in campaigns) {
        if (c.status == 'Success' || c.status.startsWith('Failed')) continue;
        if (!_scheduleUsesTemplate(c, updated.type, previous.name, previous.content)) continue;
        await BackendService.updateCampaignContent(
          id: c.id,
          subject: updated.type == 'Subject' ? updated.content : null,
          body: updated.type == 'Body' ? updated.content : null,
        );
        synced++;
      }
    } catch (_) {}
    return synced;
  }

  Future<void> _deleteTemplate(TemplateItem item) async {
    if (_deletingTemplateId != null) return;
    setState(() => _deletingTemplateId = item.id);
    try {
      final campaigns = await BackendService.fetchCampaigns().timeout(const Duration(seconds: 8));
      final blocking = campaigns.where((c) {
        if (c.status == 'Success' || c.status.startsWith('Failed')) return false;
        return _scheduleUsesTemplate(c, item.type, item.name, item.content);
      }).toList();
      if (blocking.isNotEmpty) {
        final names = blocking
            .map((c) => (c.scheduleName != null && c.scheduleName!.trim().isNotEmpty) ? c.scheduleName!.trim() : c.senderEmail)
            .take(3)
            .join(', ');
        if (!mounted) return;
        setState(() => _deletingTemplateId = null);
        await showBlurredDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: AppTheme.cardBg(ctx),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            title: const Row(
              children: [
                Icon(Icons.lock_outline_rounded, color: AppTheme.warningAmber, size: 22),
                SizedBox(width: 8),
                Text('Template In Use', style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w700)),
              ],
            ),
            content: Text(
              'Cannot delete "${item.name}" while pending or ongoing schedule(s) ($names) are using it.\n\nDelete those schedules first, or edit this template to update them.',
              style: const TextStyle(fontFamily: 'Inter', fontSize: 13.5, height: 1.45),
            ),
            actions: [
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryBlue,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: const Text('Got It', style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        );
        return;
      }
    } catch (_) {}

    if (mounted) setState(() => _deletingTemplateId = null);
    if (!mounted) return;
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

    await StorageService.deleteTemplate(item.id);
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
                        icon: _deletingTemplateId == item.id
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.errorRed),
                              )
                            : const Icon(Icons.delete_rounded, color: AppTheme.errorRed, size: 20),
                        onPressed: _deletingTemplateId == item.id ? null : () => _deleteTemplate(item),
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
        animation: _tabController.animation ?? _tabController,
        builder: (context, _) {
          final animVal = _tabController.animation?.value ?? _tabController.index.toDouble();
          final isSubject = animVal.round() == 0;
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
