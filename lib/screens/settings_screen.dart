import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' as import_services;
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
  late TabController _tabController;
  List<TemplateItem> _subjects = [];
  List<TemplateItem> _bodies = [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadTemplates();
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

  static ({IconData icon, String label, Color color}) _linkMeta(String url) {
    final low = url.toLowerCase();
    if (low.startsWith('mailto:')) {
      return (icon: Icons.email_outlined, label: 'Email Link', color: AppTheme.accentBlue);
    }
    if (low.contains('resume') || low.contains('.pdf') || low.contains('drive.google') || low.contains('dropbox')) {
      return (icon: Icons.description_rounded, label: 'Resume / Document', color: AppTheme.successGreen);
    }
    if (low.contains('linkedin.com')) {
      return (icon: Icons.work_rounded, label: 'LinkedIn', color: AppTheme.primaryBlue);
    }
    if (low.contains('github.com')) {
      return (icon: Icons.code_rounded, label: 'GitHub', color: AppTheme.textMid);
    }
    return (icon: Icons.language_rounded, label: 'Web Link', color: AppTheme.primaryBlue);
  }

  void _showTemplateModal({TemplateItem? editItem, required String type}) {
    final nameController = TextEditingController(text: editItem?.name);
    final contentController = TextEditingController(text: editItem?.content);
    final editLinkController = TextEditingController();

    bool containsHtml(String text) {
      return RegExp(r'<[a-zA-Z][^>]*>').hasMatch(text);
    }

    showBlurredDialog(
      context: context,
      builder: (dialogContext) {
        String? nameError;
        String? contentError;
        // 0 = Code, 1 = Preview, 2 = Links (Template modal only)
        int activeTab = (editItem != null && type == 'Body') ? 1 : 0;
        int lastLen = contentController.text.length;
        String? copiedUrl;
        Timer? copiedTimer;
        String? editingUrl;
        bool isUpdatingLink = false;

        return StatefulBuilder(
          builder: (context, setModalState) {
            final links = type == 'Body' ? _extractTemplateLinks(contentController.text) : const <({String url, int count})>[];
            final maxH = MediaQuery.of(context).size.height * 0.88;

            Widget tabPill(int idx, IconData icon, String label) {
              final selected = activeTab == idx;
              return GestureDetector(
                onTap: () => setModalState(() => activeTab = idx),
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
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Email Body (HTML)',
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.textSecondary(context),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  color: AppTheme.surfaceBg(context),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: AppTheme.border(context)),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    tabPill(0, Icons.code_rounded, 'Code'),
                                    tabPill(1, Icons.visibility_rounded, 'Preview'),
                                    tabPill(2, Icons.link_rounded, 'Links${links.isNotEmpty ? ' (${links.length})' : ''}'),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                        ],
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 200),
                          switchInCurve: Curves.easeOutCubic,
                          child: (type == 'Body' && activeTab == 1)
                              ? HtmlPreviewBox(
                                  key: ValueKey('tpl_preview_${contentController.text.hashCode}'),
                                  htmlContent: contentController.text,
                                  minHeight: 280,
                                )
                              : (type == 'Body' && activeTab == 2)
                                  ? Container(
                                      key: const ValueKey('tpl_links'),
                                      width: double.infinity,
                                      constraints: const BoxConstraints(minHeight: 260, maxHeight: 360),
                                      padding: const EdgeInsets.all(12),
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
                                                  physics: const BouncingScrollPhysics(),
                                                  itemCount: links.length,
                                                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                                                  itemBuilder: (_, idx) {
                                                    final entry = links[idx];
                                                    final meta = _linkMeta(entry.url);
                                                    final isEditingThis = editingUrl == entry.url;
                                                    final isCopied = copiedUrl == entry.url;

                                                    return Container(
                                                      padding: const EdgeInsets.all(10),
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
                                                              Container(
                                                                width: 34,
                                                                height: 34,
                                                                decoration: BoxDecoration(
                                                                  color: meta.color.withValues(alpha: 0.12),
                                                                  borderRadius: BorderRadius.circular(9),
                                                                ),
                                                                child: Icon(meta.icon, size: 17, color: meta.color),
                                                              ),
                                                              const SizedBox(width: 10),
                                                              Expanded(
                                                                child: Column(
                                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                                  children: [
                                                                    Row(
                                                                      children: [
                                                                        Text(
                                                                          meta.label,
                                                                          style: TextStyle(
                                                                            fontFamily: 'Outfit',
                                                                            fontSize: 12,
                                                                            fontWeight: FontWeight.w700,
                                                                            color: meta.color,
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
                                                                        fontSize: 12,
                                                                        color: AppTheme.textPrimary(context),
                                                                      ),
                                                                    ),
                                                                  ],
                                                                ),
                                                              ),
                                                              IconButton(
                                                                tooltip: isCopied ? 'Copied' : 'Copy link',
                                                                visualDensity: VisualDensity.compact,
                                                                icon: Icon(
                                                                  isCopied ? Icons.check_rounded : Icons.copy_rounded,
                                                                  size: 18,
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
                                                                visualDensity: VisualDensity.compact,
                                                                icon: Icon(
                                                                  isEditingThis ? Icons.close_rounded : Icons.edit_rounded,
                                                                  size: 18,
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
                              Navigator.pop(dialogContext);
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
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: GlassContainer(
            borderRadius: 18,
            blurSigma: 10,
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
                    const SizedBox(width: 8),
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
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showTemplateModal(type: _tabController.index == 0 ? 'Subject' : 'Body'),
        label: const Text('New Template', style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w600)),
        icon: const Icon(Icons.add_rounded),
        backgroundColor: AppTheme.primaryBlue,
        foregroundColor: Colors.white,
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
