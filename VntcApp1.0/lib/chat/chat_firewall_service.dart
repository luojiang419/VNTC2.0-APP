import 'dart:io';

import 'package:vnt_app/chat/chat_constants.dart';

class ChatFirewallService {
  Future<bool> syncRules({
    required bool enabled,
    required List<String> remoteCidrs,
    required int? transportPort,
  }) async {
    if (!Platform.isWindows) {
      return false;
    }
    if (!await hasAdminPrivileges()) {
      return false;
    }

    final remoteAddresses = remoteCidrs.isEmpty ? 'Any' : remoteCidrs.join(',');
    final enabledText = enabled ? r'$true' : r'$false';
    final executablePath = Platform.resolvedExecutable;

    final script = '''
\$ErrorActionPreference = 'Stop'
function Sync-FirewallRule {
  param(
    [string]\$DisplayName,
    [string]\$Protocol,
    [int]\$LocalPort,
    [bool]\$Enabled
  )

  \$rules = Get-NetFirewallRule -DisplayName \$DisplayName -ErrorAction SilentlyContinue |
    Where-Object { (\$_ | Get-NetFirewallApplicationFilter).Program -eq \$program }
  if (\$Enabled) {
    if (\$rules) {
      \$rules | Get-NetFirewallAddressFilter | Set-NetFirewallAddressFilter -RemoteAddress \$remoteAddresses | Out-Null
      \$rules | Enable-NetFirewallRule | Out-Null
    } else {
      New-NetFirewallRule -DisplayName \$DisplayName -Direction Inbound -Action Allow -Profile Any -Protocol \$Protocol -LocalPort \$LocalPort -Program \$program -RemoteAddress \$remoteAddresses | Out-Null
    }
  } elseif (\$rules) {
    \$rules | Disable-NetFirewallRule | Out-Null
  }
}

\$program = '${_psString(executablePath)}'
\$remoteAddresses = '${_psString(remoteAddresses)}'.Split(',')
\$enabled = $enabledText
\$transportPort = ${transportPort ?? 0}
Sync-FirewallRule -DisplayName '${ChatConstants.chatRuleNameTcp}' -Protocol 'TCP' -LocalPort ${ChatConstants.transportPort} -Enabled (\$enabled -and \$transportPort -eq ${ChatConstants.transportPort})
Sync-FirewallRule -DisplayName 'VNTC Chat TCP ${ChatConstants.legacyTransportPort}' -Protocol 'TCP' -LocalPort ${ChatConstants.legacyTransportPort} -Enabled (\$enabled -and \$transportPort -eq ${ChatConstants.legacyTransportPort})
Sync-FirewallRule -DisplayName '${ChatConstants.chatRuleNameUdp}' -Protocol 'UDP' -LocalPort ${ChatConstants.presencePort} -Enabled \$enabled
''';

    final result = await _runPowerShell(script);
    if (result.exitCode != 0) {
      throw StateError('聊天室防火墙规则同步失败: ${result.stderr}');
    }
    return true;
  }

  Future<bool> hasAdminPrivileges() async {
    if (!Platform.isWindows) {
      return false;
    }
    final result = await _runPowerShell(
      '''
\$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (\$principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { 'true' } else { 'false' }
''',
    );
    return result.exitCode == 0 &&
        result.stdout.toString().trim().toLowerCase() == 'true';
  }

  Future<ProcessResult> _runPowerShell(String script) {
    final systemRoot = Platform.environment['SystemRoot'];
    final executable = systemRoot == null || systemRoot.trim().isEmpty
        ? 'powershell.exe'
        : '$systemRoot\\System32\\WindowsPowerShell\\v1.0\\powershell.exe';
    return Process.run(
      executable,
      ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', script],
    );
  }

  String _psString(String value) {
    return value.replaceAll("'", "''");
  }
}
