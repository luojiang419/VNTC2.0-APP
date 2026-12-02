import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:vnt_app/data_persistence.dart';
import 'package:vnt_app/file_saver.dart';
import 'package:vnt_app/network_config.dart';
import 'package:vnt_app/vnt/vnt_manager.dart';
import 'package:vnt_app/utils/toast_utils.dart';
import 'package:vnt_app/widgets/mobile_a_surface.dart';

enum _ConfigImportSource { clipboard, file }

Future<bool> importMobileConfig(BuildContext context) async {
  final persistence = DataPersistence();
  final source = await showMobileASheet<_ConfigImportSource>(
    context,
    builder: (sheetContext) => MobileASheet(
      title: '导入配置',
      child: ListView(shrinkWrap: true, children: [
        ListTile(
          leading: const Icon(Icons.content_paste),
          title: const Text('从粘贴板导入'),
          subtitle: const Text('读取配置 JSON，也可手动粘贴'),
          onTap: () =>
              Navigator.pop(sheetContext, _ConfigImportSource.clipboard),
        ),
        ListTile(
          leading: const Icon(Icons.description_outlined),
          title: const Text('从文件导入'),
          subtitle: const Text('选择 VNT 单配置 JSON 文件'),
          onTap: () => Navigator.pop(sheetContext, _ConfigImportSource.file),
        ),
      ]),
    ),
  );
  if (source == null || !context.mounted) return false;
  try {
    final NetworkConfig? config;
    if (source == _ConfigImportSource.file) {
      final file = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
        withData: true,
      );
      if (file == null || !context.mounted) return false;
      final selected = file.files.single;
      final content = selected.bytes != null
          ? utf8.decode(selected.bytes!)
          : await File(selected.path!).readAsString();
      config = persistence.parseSingleConfigText(content);
    } else {
      config = await _readConfigFromClipboard(context, persistence);
    }
    final candidate = config;
    if (candidate == null || !context.mounted) return false;
    final confirmed = await showMobileASheet<bool>(
      context,
      builder: (sheetContext) => MobileASheet(
        title: '确认导入',
        footer: FilledButton(
          onPressed: () => Navigator.pop(sheetContext, true),
          child: const Text('确认导入'),
        ),
        child: ListView(shrinkWrap: true, children: [
          Text(candidate.configName,
              style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(candidate.primaryServerAddress),
          Text('备用服务器 ${candidate.effectiveServerList.skip(1).length} 个'),
        ]),
      ),
    );
    if (confirmed != true || !context.mounted) return false;
    final saved = await persistence.addImportedConfig(candidate);
    VntAppCall.updateWidgetAndTile(false);
    if (context.mounted) {
      showTopToast(context, '已导入「${saved.configName}」', isSuccess: true);
    }
    return true;
  } catch (error) {
    if (context.mounted) showTopToast(context, '导入失败：$error', isSuccess: false);
    return false;
  }
}

Future<NetworkConfig?> _readConfigFromClipboard(
  BuildContext context,
  DataPersistence persistence,
) async {
  var text = '';
  var message = '请粘贴 VNT 配置 JSON';
  try {
    text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    if (text.trim().isNotEmpty) return persistence.parseSingleConfigText(text);
  } catch (_) {
    message = '请检查或手动粘贴配置 JSON';
  }
  if (!context.mounted) return null;
  return showMobileASheet<NetworkConfig>(
    context,
    builder: (sheetContext) => StatefulBuilder(
      builder: (context, update) => MobileASheet(
        title: '粘贴配置',
        footer: FilledButton(
          onPressed: () {
            try {
              Navigator.pop(
                  sheetContext, persistence.parseSingleConfigText(text));
            } on FormatException {
              update(() => message = '无法读取配置，请检查 JSON 格式、组网名称和服务器地址。');
            }
          },
          child: const Text('检查配置'),
        ),
        child: SingleChildScrollView(
          child: TextFormField(
            initialValue: text,
            maxLines: 5,
            onChanged: (value) => text = value,
            decoration: InputDecoration(
                labelText: '配置 JSON', helperText: message, helperMaxLines: 2),
          ),
        ),
      ),
    ),
  );
}

Future<void> exportMobileConfig(
    BuildContext context, NetworkConfig config) async {
  try {
    final directory = await getTemporaryDirectory();
    final name =
        '${config.configName}_${DateTime.now().millisecondsSinceEpoch}.json';
    final file = File('${directory.path}/$name');
    await DataPersistence().exportSingleConfig(file.path, config);
    try {
      if (!context.mounted) return;
      final bool saved;
      if (Platform.isAndroid) {
        saved = await FileSaver.copyFile(
          sourceFilePath: file.path,
          fileName: name,
          mimeType: 'application/json',
        );
      } else {
        final box = context.findRenderObject() as RenderBox?;
        final result = await Share.shareXFiles(
          [XFile(file.path)],
          sharePositionOrigin:
              box == null ? null : box.localToGlobal(Offset.zero) & box.size,
        );
        if (result.status == ShareResultStatus.unavailable) return;
        saved = result.status == ShareResultStatus.success;
      }
      if (context.mounted) {
        showTopToast(context, saved ? '配置已导出' : '导出已取消', isSuccess: saved);
      }
    } finally {
      if (Platform.isIOS) {
        Future<void>.delayed(const Duration(seconds: 5), file.delete);
      } else {
        await file.delete();
      }
    }
  } catch (error) {
    if (context.mounted) showTopToast(context, '导出失败：$error', isSuccess: false);
  }
}
