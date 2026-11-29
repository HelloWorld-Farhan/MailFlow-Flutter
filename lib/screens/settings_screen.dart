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

  void _showTemplateModal({TemplateItem? editItem, required String type}) {
    final nameController = TextEditingController(text: editItem?.name);
    final contentController = TextEditingController(text: editItem?.content);

    bool containsHtml(String text) {
      return RegExp(r'<[a-zA-Z][^>]*>').hasMatch(text);
    }

    showBlurredDialog(
      context: context,
      builder: (dialogContext) {
        String? nameError;
        String? contentError;
        bool showPreview = editItem != null && type == 'Body';
        int lastLen = contentController.text.length;
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Dialog(
              backgroundColor: AppTheme.cardBg(context),
              insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
                side: BorderSide(color: AppTheme.border(context)),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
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
                            onPressed: () => Navigator.pop(dialogContext),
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
                            CodePreviewToggle(
                              showPreview: showPreview,
                              onChanged: (v) => setModalState(() => showPreview = v),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                      ],
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        switchInCurve: Curves.easeOutCubic,
                        child: (type == 'Body' && showPreview)
                            ? HtmlPreviewBox(
                                key: const ValueKey('tpl_preview'),
                                htmlContent: contentController.text,
                                minHeight: 205,
                              )
                            : TextField(
                                key: const ValueKey('tpl_code'),
                                controller: contentController,
                                minLines: type == 'Body' ? 8 : 4,
                                maxLines: type == 'Body' ? 14 : 8,
                                onChanged: (val) {
                                  final pastedHtml = type == 'Body' &&
                                      !showPreview &&
                                      (val.length - lastLen > 20) &&
                                      containsHtml(val);
                                  lastLen = val.length;
                                  if (contentError != null || pastedHtml) {
                                    setModalState(() {
                                      contentError = null;
                                      if (pastedHtml) showPreview = true;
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
                      const SizedBox(height: 24),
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

                            if (!dialogContext.mounted) return;
                            Navigator.pop(dialogContext);
                            _loadTemplates();
                            if (mounted) {
                              ScaffoldMessenger.of(this.context).showSnackBar(
                                SnackBar(
                                  content: Text('$type template saved on device', style: const TextStyle(fontFamily: 'Inter')),
                                  backgroundColor: AppTheme.successGreen,
                                  behavior: SnackBarBehavior.floating,
                                  duration: const Duration(seconds: 2),
                                ),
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
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Content copied to clipboard', style: TextStyle(fontFamily: 'Inter')),
                          ),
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
        title: Text('Settings & Templates', style: TextStyle(color: AppTheme.textPrimary(context), fontFamily: 'Outfit', fontWeight: FontWeight.w700)),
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
