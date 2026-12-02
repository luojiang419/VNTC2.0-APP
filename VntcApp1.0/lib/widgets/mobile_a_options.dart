import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:vnt_app/widgets/android_controlled_settings.dart';
import 'package:vnt_app/remote_assist/remote_assist_manager.dart';
import 'package:vnt_app/theme/app_theme_tokens.dart';
import 'package:vnt_app/theme/theme_provider.dart';
import 'package:vnt_app/utils/toast_utils.dart';
import 'package:vnt_app/widgets/mobile_a_surface.dart';

class MobileAOptions extends StatelessWidget {
  const MobileAOptions(
      {super.key, required this.professional, required this.onModeChanged});

  final bool professional;
  final ValueChanged<bool> onModeChanged;

  Future<void> _open(BuildContext context, BuildContext anchorContext) async {
    final anchor = anchorContext.findRenderObject()! as RenderBox;
    final lowerRight =
        anchor.localToGlobal(anchor.size.bottomRight(Offset.zero));
    final view = MediaQuery.of(context);
    final manager = RemoteAssistManager.instance;
    final theme = ThemeProvider.of(context);
    final top = lowerRight.dy + 8;
    final right = view.size.width - lowerRight.dx;
    final showCode = manager.health.supportsControlledRole;
    final action = await showMobileASheet<String>(
      context,
      maxWidth: 260,
      top: top,
      right: right,
      builder: (sheetContext) => MobileASheet(
        title: '选项',
        radius: 14,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('外观'),
              trailing: SegmentedButton<ThemeMode>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: ThemeMode.light, label: Text('浅色')),
                  ButtonSegment(value: ThemeMode.dark, label: Text('深色')),
                ],
                selected: {
                  Theme.of(sheetContext).brightness == Brightness.dark
                      ? ThemeMode.dark
                      : ThemeMode.light
                },
                onSelectionChanged: (modes) =>
                    theme?.setThemeMode(modes.single),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('专业模式'),
              value: professional,
              onChanged: (_) => Navigator.pop(sheetContext, 'mode'),
            ),
            if (showCode)
              FutureBuilder<String>(
                future: manager.loadAccessPassword(),
                builder: (context, snapshot) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('我的远程码'),
                  trailing: Text(
                      snapshot.data?.isNotEmpty == true ? '已设置 ›' : '未设置 ›'),
                  onTap: () => Navigator.pop(sheetContext, 'code'),
                ),
              ),
            if (defaultTargetPlatform == TargetPlatform.android)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('远控配置'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pop(sheetContext, 'controlled'),
              ),
          ]),
        ),
      ),
    );
    if (!context.mounted) return;
    switch (action) {
      case 'mode':
        onModeChanged(!professional);
      case 'code':
        await _editCode(context, manager, top, right);
        if (context.mounted && anchorContext.mounted) {
          await _open(context, anchorContext);
        }
      case 'controlled':
        await showAndroidControlledSettings(context);
    }
  }

  Future<void> _editCode(BuildContext context, RemoteAssistManager manager,
      double top, double right) async {
    try {
      final current = await manager.loadAccessPassword();
      if (!context.mounted) return;
      final form = GlobalKey<FormState>();
      var password = '';
      final update = await showMobileASheet<String>(
        context,
        maxWidth: 260,
        top: top,
        right: right,
        builder: (sheetContext) => MobileASheet(
          title: '我的远程码',
          radius: 14,
          child: SingleChildScrollView(
            child: Form(
              key: form,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      obscureText: true,
                      onChanged: (value) => password = value.trim(),
                      validator: (_) => password.isEmpty ? '请输入远程码' : null,
                      decoration: InputDecoration(
                        labelText: current.isEmpty ? '远程码' : '新远程码',
                        hintText: '输入远程码',
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text('设置后，对方输入正确的远程码可直接协助。清除后需由你手动接受。',
                        style: TextStyle(
                            color: sheetContext.themeTokens.textSecondary)),
                    const SizedBox(height: 8),
                    FilledButton(
                        onPressed: () {
                          if (form.currentState!.validate()) {
                            Navigator.pop(sheetContext, password);
                          }
                        },
                        child: const Text('保存')),
                    if (current.isNotEmpty)
                      TextButton(
                          onPressed: () => Navigator.pop(sheetContext, ''),
                          child: const Text('清除远程码')),
                  ]),
            ),
          ),
        ),
      );
      if (update == null || !context.mounted) return;
      await manager.configureAccessPassword(update);
      if (context.mounted) {
        showTopToast(context, update.isEmpty ? '远程码已清除' : '远程码已保存',
            isSuccess: true);
      }
    } catch (error) {
      if (context.mounted) {
        showTopToast(context, '更新远程码失败：$error', isSuccess: false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Builder(
        builder: (anchor) => IconButton.outlined(
          style: IconButton.styleFrom(
            backgroundColor: context.themeTokens.surface,
            foregroundColor: context.themeTokens.textPrimary,
            side: BorderSide(color: context.themeTokens.outline),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
          ),
          tooltip: '选项',
          onPressed: () => _open(context, anchor),
          icon: const Icon(Icons.tune_rounded),
        ),
      );
}
