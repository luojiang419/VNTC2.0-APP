part of 'dashboard_config_panel.dart';

extension _MobileGroupManagement on _DashboardConfigPanelState {
  Widget _buildMobileGroups() {
    final tokens = context.themeTokens;
    return MobileASheet(
      key: const ValueKey('mobile-group-management'),
      title: '组网管理',
      radius: 16,
      expand: widget.mobileGroupsAnchored,
      footer: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        OutlinedButton.icon(
          key: const ValueKey('mobile-import-config'),
          onPressed: () =>
              Navigator.pop(context, DashboardConfigPanelAction.import),
          icon: const Icon(Icons.download_outlined, size: 18),
          label: const Text('导入配置'),
        ),
        FilledButton.icon(
          key: const ValueKey('mobile-add-server'),
          onPressed: () =>
              Navigator.pop(context, DashboardConfigPanelAction.create),
          icon: const Icon(Icons.add, size: 19),
          label: const Text('添加服务器'),
        ),
      ]),
      child: _configs.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child:
                  Text('暂无组网', style: TextStyle(color: tokens.textSecondary)))
          : ReorderableListView.builder(
              shrinkWrap: !widget.mobileGroupsAnchored,
              buildDefaultDragHandles: false,
              itemCount: _configs.length,
              // ignore: deprecated_member_use
              onReorder: _reorder,
              itemBuilder: (_, index) => _mobileConfig(_configs[index], index),
            ),
    );
  }

  Widget _mobileConfig(NetworkConfig config, int index) {
    final tokens = context.themeTokens;
    final key = config.itemKey;
    final connection = _manager.map[key];
    final connected =
        widget.isConnected?.call(config) ?? _manager.hasConnectionItem(key);
    final connecting = _manager.isConnectingItem(key);
    final busy = connecting || _busyKeys.contains(key);
    final peers = connection
        ?.peerDeviceList()
        .where((peer) => peer.status.trim().toLowerCase() == 'online')
        .toList();
    final routes = [
      for (final peer in peers ?? []) connection?.route(peer.virtualIp)
    ];
    final delays = routes
        .map((route) => route?.rt ?? 0)
        .where((delay) => delay > 0 && delay < 9999)
        .toList()
      ..sort();
    final ip = connection?.currentDevice()['virtualIp'] as String? ??
        config.virtualIPv4;
    final result = _actionResults[key];
    return ReorderableDelayedDragStartListener(
      key: ValueKey(key),
      index: index,
      child: ExpansionTile(
        key: PageStorageKey('mobile-group-$key'),
        visualDensity: VisualDensity.compact,
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(left: 8),
        leading: Icon(Icons.dns_outlined,
            size: 20, color: Theme.of(context).colorScheme.primary),
        title: Row(children: [
          Expanded(
              child: Text(config.configName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w700))),
          const SizedBox(width: 5),
          Text(ip.isEmpty ? '—' : ip,
              style: TextStyle(fontSize: 11, color: tokens.textSecondary)),
          const SizedBox(width: 8),
          Text(delays.isEmpty ? '—' : '${delays.first} ms',
              style: TextStyle(fontSize: 11, color: tokens.textSecondary)),
        ]),
        subtitle: Text(
            connected
                ? '已连接'
                : connecting
                    ? '连接中'
                    : '未连接',
            style: TextStyle(
                fontSize: 11,
                color: connected
                    ? Theme.of(context).colorScheme.primary
                    : tokens.textSecondary)),
        children: [
          const Divider(height: 1),
          if (peers != null && peers.isNotEmpty)
            for (var i = 0; i < peers.length; i++) ...[
              InkWell(
                onTap: () async {
                  await Clipboard.setData(
                      ClipboardData(text: peers[i].virtualIp));
                  if (mounted) {
                    showTopToast(context, '已复制虚拟 IP', isSuccess: true);
                  }
                },
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 3, vertical: 10),
                  child: Row(children: [
                    const Icon(Icons.desktop_windows_outlined, size: 15),
                    const SizedBox(width: 5),
                    Expanded(
                        child: Text(peers[i].name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13))),
                    Text(peers[i].virtualIp,
                        style: const TextStyle(fontSize: 11)),
                    SizedBox(
                        width: 47,
                        child: Text(mobileRouteLatency(routes[i]),
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 11))),
                    SizedBox(
                        width: 42,
                        child: Align(
                            alignment: Alignment.centerRight,
                            child: MobileRouteBadge(routes[i]))),
                  ]),
                ),
              ),
              const Divider(height: 1),
            ]
          else
            Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      connected ? '暂无在线设备' : '连接组网后可查看设备',
                      style:
                          TextStyle(fontSize: 12, color: tokens.textSecondary),
                    ))),
          Align(
              alignment: Alignment.centerLeft,
              child: Wrap(children: [
                TextButton(
                    onPressed: busy
                        ? null
                        : () => _runAction(config,
                            connected ? widget.onDisconnect : widget.onConnect),
                    child: Text(connected ? '断开此组网' : '连接此组网')),
                TextButton(
                    onPressed: busy ? null : () => _edit(config),
                    child: const Text('编辑配置')),
                if (widget.onExport != null)
                  TextButton(
                      onPressed: () => widget.onExport!(config),
                      child: const Text('导出配置')),
              ])),
          if (result != null)
            Text(result.message,
                style: TextStyle(
                    color: result.isSuccess
                        ? Theme.of(context).colorScheme.primary
                        : Theme.of(context).colorScheme.error)),
        ],
      ),
    );
  }
}
