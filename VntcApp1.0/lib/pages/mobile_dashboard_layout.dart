part of 'dashboard_page.dart';

enum _MobileMetric { quality, traffic, speed }

extension _MobileDashboardLayout on _DashboardPageState {
  Color get _mobileAccent => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFFD7D7D7)
      : const Color(0xFF087A70);

  Widget _buildMobileDashboard(bool isDark) {
    return LayoutBuilder(builder: (context, bounds) {
      final professional = widget.isProfessionalMode;
      final landscape = !professional &&
          bounds.maxWidth >= 520 &&
          bounds.maxWidth > bounds.maxHeight;
      final compact = !professional && bounds.maxHeight < 510;
      final showHeader = !landscape && (!compact || bounds.maxHeight >= 435);
      final connection =
          _mobileConnection(options: showHeader ? null : widget.mobileOptions);
      final metrics = Row(children: [
        Expanded(
            child: _mobileMetric(
                '网络质量',
                Icons.signal_cellular_alt,
                _minimumDelay == null ? '—' : '$_minimumDelay ms',
                compact ? null : '延迟 · 丢包 ${_lossLabel()}',
                () => _openMetric(_MobileMetric.quality))),
        const SizedBox(width: 8),
        Expanded(
            child: _mobileMetric(
                '会话流量',
                Icons.donut_large_outlined,
                _formatTraffic(_mobileSessionDown + _mobileSessionUp),
                compact
                    ? null
                    : '↓ ${_formatTraffic(_mobileSessionDown)}   ↑ ${_formatTraffic(_mobileSessionUp)}',
                () => _openMetric(_MobileMetric.traffic))),
      ]);
      final groups =
          _mobileGroups(bounds.maxHeight < (landscape ? 270 : 350) ? 1 : 2);
      final scalable = MediaQuery.textScalerOf(context).scale(14) <= 18;
      final fill = !professional &&
          scalable &&
          bounds.maxHeight >= (landscape ? 235 : 360);
      final speed = _mobileSpeed(fill ? null : 112, isDark, compact: compact);
      const gap = SizedBox(height: 9);
      final children = <Widget>[
        if (showHeader && !professional) ...[
          MobileAHeader(
              title: '组网',
              icon: Icons.hub_outlined,
              options: widget.mobileOptions),
          gap,
        ],
        if (landscape) ...[
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: connection),
            const SizedBox(width: 8),
            Expanded(child: metrics),
          ]),
          gap,
          if (fill)
            Expanded(
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                  Expanded(child: speed),
                  const SizedBox(width: 8),
                  Expanded(child: groups),
                ]))
          else
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: speed),
              const SizedBox(width: 8),
              Expanded(child: groups),
            ]),
        ] else ...[
          connection,
          gap,
          if (professional) ...[
            speed,
            gap,
            metrics,
            gap,
            ..._mobileProfessionalInfo(),
            gap,
            _mobileGroups(_configs.length, professional: true),
          ] else ...[
            metrics,
            gap,
            if (fill) Expanded(child: speed) else speed,
            gap,
            groups,
          ],
        ],
      ];
      const padding = EdgeInsets.fromLTRB(12, 4, 12, 8);
      const key = ValueKey('mobile-a-dashboard');
      final content = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
      if (professional) {
        return Column(
            key: key,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                  child: MobileAHeader(
                      title: '专业模式',
                      icon: Icons.hub_outlined,
                      options: widget.mobileOptions)),
              Expanded(
                  child:
                      SingleChildScrollView(padding: padding, child: content)),
            ]);
      }
      return fill
          ? Padding(key: key, padding: padding, child: content)
          : SingleChildScrollView(key: key, padding: padding, child: content);
    });
  }

  int? get _minimumDelay => _mobileDelays.values.isEmpty
      ? null
      : _mobileDelays.values.reduce((a, b) => a < b ? a : b);

  String _lossLabel() =>
      _hasPacketLossSamples ? '${_packetLoss.toStringAsFixed(1)}%' : '—';

  List<Widget> _mobileProfessionalInfo() {
    final connected = _visibleConnectionCount > 0;
    final current = _connectedConfigs.firstOrNull;
    final connection = current == null ? null : vntManager.map[current.itemKey];
    final address =
        connection?.currentDevice()['virtualIp'] as String? ?? _virtualIp;
    final localName = current?.deviceName ?? _deviceName;
    final server = current?.primaryServerAddress ?? _relayServer;
    final online = _deviceCount - _offlineDeviceCount;
    final tokens = context.themeTokens;

    Widget info(IconData icon, String label, String value, String? note,
            VoidCallback? action) =>
        _mobileCard(
          onTap: action,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(icon, size: 17, color: _mobileAccent),
              const SizedBox(width: 6),
              Expanded(
                  child: Text(label,
                      style: const TextStyle(fontWeight: FontWeight.w700)))
            ]),
            const SizedBox(height: 8),
            Text(value,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            if (note != null)
              Text(note,
                  style: TextStyle(fontSize: 12, color: tokens.textSecondary)),
          ]),
        );

    return [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
            child: info(
                Icons.smartphone,
                '当前设备',
                '本机',
                connected ? '组网已连接' : '组网未连接',
                () => _openMobileInfo('当前设备', [
                      if (localName.isNotEmpty)
                        ListTile(
                            title: const Text('设备名称'),
                            subtitle: Text(localName)),
                      ListTile(
                          title: const Text('组网状态'),
                          subtitle: Text(connected ? '已连接' : '未连接')),
                      if (address.isNotEmpty)
                        ListTile(
                            title: const Text('虚拟 IP'),
                            subtitle: Text(address),
                            onTap: () => _copyToClipboard(address, '已复制虚拟 IP')),
                    ]))),
        const SizedBox(width: 8),
        Expanded(
            child: info(
                Icons.hub_outlined,
                '当前配置',
                current?.configName ?? '未连接',
                '$_visibleConnectionCount 个活动组网',
                _showConfigPanel)),
      ]),
      const SizedBox(height: 8),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
            child: info(Icons.devices_outlined, '连接设备', '$online 台', '查看在线设备',
                _openMobileDevices)),
        const SizedBox(width: 8),
        Expanded(
            child: info(
                Icons.lan_outlined,
                '虚拟 IP',
                address.isEmpty ? '—' : address,
                address.isEmpty ? '暂无地址' : '点击复制',
                address.isEmpty
                    ? null
                    : () => _copyToClipboard(address, '已复制虚拟 IP'))),
      ]),
      const SizedBox(height: 8),
      info(Icons.dns_outlined, '组网服务器', server.isEmpty ? '—' : server, null,
          _showConfigPanel),
    ];
  }

  void _openMobileInfo(String title, List<Widget> children) {
    showMobileASheet<void>(context,
        builder: (_) => MobileASheet(
            title: title,
            child: ListView(shrinkWrap: true, children: children)));
  }

  void _openMobileDevices() {
    final devices = <Widget>[];
    for (final config in _connectedConfigs) {
      final connection = vntManager.map[config.itemKey];
      if (connection == null) continue;
      for (final peer in connection
          .peerDeviceList()
          .where((peer) => _isDeviceOnline(peer.status))) {
        final route = connection.route(peer.virtualIp);
        devices.add(ListTile(
          title: Text(peer.name),
          subtitle: Text('${config.configName} · ${peer.virtualIp}'),
          trailing: Text(mobileRouteLatency(route)),
          onTap: () => _copyToClipboard(peer.virtualIp, '已复制虚拟 IP'),
        ));
      }
    }
    _openMobileInfo('连接设备',
        devices.isEmpty ? [const ListTile(title: Text('暂无在线设备'))] : devices);
  }

  Widget _mobileCard(
      {Key? key,
      required Widget child,
      VoidCallback? onTap,
      VoidCallback? onDoubleTap,
      Color? color}) {
    final tokens = context.themeTokens;
    return Material(
      key: key,
      color: color ?? tokens.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(15),
          side: BorderSide(color: tokens.outline)),
      child: InkWell(
          onTap: onTap,
          onDoubleTap: onDoubleTap,
          child: Padding(padding: const EdgeInsets.all(12), child: child)),
    );
  }

  Widget _mobileConnection({Widget? options}) {
    final tokens = context.themeTokens;
    final connected = _visibleConnectionCount > 0;
    final empty = _configs.isEmpty;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final lightActive = connected && !dark;
    final textColor = lightActive ? Colors.white : tokens.textPrimary;
    return _mobileCard(
      key: _mobileConnectionKey,
      onTap: _showConfigPanel,
      color: connected
          ? (dark ? const Color(0xFF292929) : const Color(0xFF087A70))
          : null,
      child: Row(children: [
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.circle,
                size: 10, color: connected ? textColor : tokens.textSecondary),
            const SizedBox(width: 6),
            Flexible(
                child: Text(
                    connected && _visibleConfigName.isNotEmpty
                        ? _visibleConfigName
                        : empty
                            ? '未配置'
                            : '未连接',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: textColor))),
          ]),
          const SizedBox(height: 4),
          Text(
              connected
                  ? '已连接 · ${_deviceCount - _offlineDeviceCount} 个在线对端'
                  : empty
                      ? '添加服务器后即可组网'
                      : '选择一个组网或连接全部',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 12,
                  color: lightActive
                      ? const Color(0xFFD7F2ED)
                      : tokens.textSecondary)),
        ])),
        const SizedBox(width: 8),
        FilledButton.icon(
          icon: Icon(empty ? Icons.add : Icons.power_settings_new, size: 17),
          onPressed: _isBatchConnecting
              ? null
              : empty
                  ? _createConfigFromEmptyState
                  : connected
                      ? _confirmMobileDisconnect
                      : _handleConnectAll,
          style: FilledButton.styleFrom(
            backgroundColor: dark
                ? connected
                    ? tokens.surfaceMuted
                    : const Color(0xFFE8E8E8)
                : lightActive
                    ? Colors.white
                    : const Color(0xFF087A70),
            side: dark && connected
                ? const BorderSide(color: Color(0xFF505050))
                : null,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            foregroundColor: dark
                ? connected
                    ? tokens.textPrimary
                    : const Color(0xFF181818)
                : lightActive
                    ? const Color(0xFF087A70)
                    : Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 12),
          ),
          label: Text(empty
              ? '添加服务器'
              : connected
                  ? '断开全部'
                  : '连接全部'),
        ),
        if (options != null) options,
      ]),
    );
  }

  Widget _mobileMetric(String title, IconData icon, String value,
      String? detail, VoidCallback open) {
    return _mobileCard(
        onDoubleTap: open,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, size: 16, color: _mobileAccent),
            const SizedBox(width: 6),
            Flexible(
                child: Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w700))),
          ]),
          const SizedBox(height: 4),
          Text(value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          if (detail != null)
            Text(detail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 11, color: context.themeTokens.textSecondary)),
        ]));
  }

  Widget _mobileChart(int seconds, bool isDark) {
    final tokens = context.themeTokens;
    final download = isDark ? const Color(0xFFDEDEDE) : const Color(0xFF087A70);
    final upload = isDark ? const Color(0xFF969696) : const Color(0xFF678395);
    final samples =
        _mobileSpeedSamples.reversed.take(seconds).toList().reversed;
    final down = [for (final sample in samples) sample.down];
    final up = [for (final sample in samples) sample.up];
    final peak = [...down, ...up]
        .fold<double>(1, (max, value) => value > max ? value : max);
    LineChartBarData series(List<double> values, Color color,
            {bool dashed = false}) =>
        LineChartBarData(
          spots: values.length < 2
              ? [
                  const FlSpot(0, 0),
                  FlSpot((seconds - 1).toDouble(), values.firstOrNull ?? 0)
                ]
              : [
                  for (var index = 0; index < values.length; index++)
                    FlSpot((seconds - values.length + index).toDouble(),
                        values[index]),
                ],
          color: color,
          barWidth: 2,
          dashArray: dashed ? [4, 4] : null,
          dotData: const FlDotData(show: false),
          belowBarData:
              BarAreaData(show: !dashed, color: color.withValues(alpha: .10)),
        );
    return LineChart(
        LineChartData(
          minX: 0,
          maxX: (seconds - 1).toDouble(),
          minY: 0,
          maxY: peak * 1.1,
          titlesData: const FlTitlesData(show: false),
          borderData: FlBorderData(show: false),
          gridData: FlGridData(
              drawVerticalLine: false,
              horizontalInterval: peak / 3,
              getDrawingHorizontalLine: (_) => FlLine(
                  color: tokens.outline, strokeWidth: 1, dashArray: [3, 4])),
          lineTouchData: const LineTouchData(enabled: false),
          lineBarsData: [
            series(down, download),
            series(up, upload, dashed: true)
          ],
        ),
        duration: Duration.zero);
  }

  Widget _mobileSpeed(double? height, bool isDark, {required bool compact}) {
    final tokens = context.themeTokens;
    final chart = _mobileChart(60, isDark);
    final download = isDark ? const Color(0xFFDEDEDE) : const Color(0xFF087A70);
    final upload = isDark ? const Color(0xFF969696) : const Color(0xFF678395);
    return _mobileCard(
        onDoubleTap: () => _openMetric(_MobileMetric.speed),
        child: Column(children: [
          Row(children: [
            Icon(Icons.speed_outlined, size: 18, color: _mobileAccent),
            const SizedBox(width: 7),
            const Expanded(
                child: Text('网络速度',
                    style:
                        TextStyle(fontSize: 14, fontWeight: FontWeight.w800))),
            InkWell(
              onTap: () => _openMetric(_MobileMetric.speed),
              child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                  child: Text('明细 ›',
                      style: TextStyle(
                          fontSize: 12, color: tokens.textSecondary))),
            ),
          ]),
          const SizedBox(height: 7),
          Row(children: [
            Expanded(child: _mobileRate('下载', _currentDownSpeed, download)),
            Expanded(child: _mobileRate('上传', _currentUpSpeed, upload)),
          ]),
          const SizedBox(height: 6),
          if (height == null)
            Expanded(child: chart)
          else
            SizedBox(height: height, child: chart),
          if (!compact)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('60 秒前',
                        style: TextStyle(
                            fontSize: 10, color: tokens.textSecondary)),
                    Text('现在',
                        style: TextStyle(
                            fontSize: 10, color: tokens.textSecondary)),
                  ]),
            ),
        ]));
  }

  Widget _mobileRate(String label, String value, Color color) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.circle, size: 7, color: color),
            const SizedBox(width: 4),
            Text(label,
                style: TextStyle(
                    fontSize: 12, color: context.themeTokens.textSecondary))
          ]),
          Text(value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  color: color, fontSize: 19, fontWeight: FontWeight.w800)),
        ],
      );

  void _openMetric(_MobileMetric metric) {
    final title = switch (metric) {
      _MobileMetric.quality => '网络质量',
      _MobileMetric.traffic => '会话流量',
      _MobileMetric.speed => '网络速度',
    };
    var seconds = 60;
    final clock = Stream<void>.periodic(const Duration(seconds: 1));
    showMobileASheet<void>(context,
        builder: (sheetContext) => MobileASheet(
              title: title,
              child: StatefulBuilder(
                  builder: (context, change) => StreamBuilder<void>(
                        stream: clock,
                        builder: (context, _) {
                          final tokens = context.themeTokens;
                          final down = _mobileSessionDown;
                          final up = _mobileSessionUp;
                          final total = down + up;
                          return ListView(shrinkWrap: true, children: [
                            if (metric == _MobileMetric.quality) ...[
                              Row(children: [
                                Expanded(
                                    child: _mobileMetricValue(
                                        '最低连接延迟',
                                        _minimumDelay == null
                                            ? '—'
                                            : '$_minimumDelay ms')),
                                const SizedBox(width: 8),
                                Expanded(
                                    child: _mobileMetricValue(
                                        '丢包率', _lossLabel())),
                              ]),
                              const SizedBox(height: 12),
                              const Text('组网延迟',
                                  style:
                                      TextStyle(fontWeight: FontWeight.w700)),
                              if (_connectedConfigs.isEmpty)
                                Padding(
                                    padding:
                                        const EdgeInsets.symmetric(vertical: 6),
                                    child: Text('暂无已连接组网',
                                        style: TextStyle(
                                            color: tokens.textSecondary))),
                              for (final config in _connectedConfigs)
                                ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(config.configName),
                                    trailing: Text(_groupDelay(config))),
                            ],
                            if (metric == _MobileMetric.traffic) ...[
                              _mobileMetricValue(
                                  '本次会话总计', _formatTraffic(total),
                                  large: true,
                                  progress: total > 0 ? down / total : null),
                              const SizedBox(height: 8),
                              Row(children: [
                                Expanded(
                                    child: _mobileMetricValue(
                                        '下载流量', _formatTraffic(down))),
                                const SizedBox(width: 8),
                                Expanded(
                                    child: _mobileMetricValue(
                                        '上传流量', _formatTraffic(up))),
                              ]),
                            ],
                            if (metric == _MobileMetric.speed) ...[
                              Align(
                                  alignment: Alignment.centerLeft,
                                  child: SegmentedButton<int>(
                                    segments: const [
                                      ButtonSegment(
                                          value: 60, label: Text('近 1 分钟')),
                                      ButtonSegment(
                                          value: 300, label: Text('近 5 分钟'))
                                    ],
                                    selected: {seconds},
                                    onSelectionChanged: (values) =>
                                        change(() => seconds = values.single),
                                  )),
                              const SizedBox(height: 8),
                              Row(children: [
                                Expanded(
                                    child: _mobileRate('下载', _currentDownSpeed,
                                        tokens.textPrimary)),
                                Expanded(
                                    child: _mobileRate('上传', _currentUpSpeed,
                                        tokens.textSecondary))
                              ]),
                              const SizedBox(height: 8),
                              SizedBox(
                                  height: 116,
                                  child: _mobileChart(
                                      seconds,
                                      Theme.of(context).brightness ==
                                          Brightness.dark)),
                            ],
                          ]);
                        },
                      )),
            ));
  }

  Widget _mobileMetricValue(String label, String value,
      {bool large = false, double? progress}) {
    final tokens = context.themeTokens;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
          color: tokens.canvas,
          border: Border.all(color: tokens.outline),
          borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label,
            style: TextStyle(color: tokens.textSecondary, fontSize: 12)),
        const SizedBox(height: 4),
        Text(value,
            style: TextStyle(
                fontSize: large ? 28 : 21, fontWeight: FontWeight.w800)),
        if (progress != null) ...[
          const SizedBox(height: 8),
          LinearProgressIndicator(
              value: progress,
              minHeight: 8,
              color: tokens.textPrimary,
              backgroundColor: tokens.textSecondary,
              borderRadius: BorderRadius.circular(6)),
        ],
      ]),
    );
  }

  String _groupDelay(NetworkConfig config) {
    final delay = _mobileDelays[config.itemKey];
    return delay == null ? '—' : '$delay ms';
  }

  Widget _mobileGroups(int limit, {bool professional = false}) {
    final tokens = context.themeTokens;
    final connected = _connectedConfigs;
    final single = !professional && connected.length == 1;
    final connection = single ? vntManager.map[connected.first.itemKey] : null;
    final peers = connection
            ?.peerDeviceList()
            .where((peer) => _isDeviceOnline(peer.status))
            .take(limit)
            .toList() ??
        [];
    return _mobileCard(
      key: _mobileGroupsKey,
      onTap: _showConfigPanel,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.hub_outlined, size: 18, color: _mobileAccent),
          const SizedBox(width: 7),
          Expanded(
              child: Text(professional ? '组网配置' : '我的组网',
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w800))),
          Text(professional ? '管理 ›' : '管理 ${_configs.length} 个 ›',
              style: TextStyle(fontSize: 12, color: tokens.textSecondary)),
          if (professional)
            TextButton(
                onPressed: _createConfigFromEmptyState,
                child: const Text('添加')),
        ]),
        const SizedBox(height: 4),
        if (_configs.isEmpty || (single && peers.isEmpty))
          Text(single ? '暂无在线设备' : '暂无组网',
              style: TextStyle(fontSize: 12, color: tokens.textSecondary))
        else if (single)
          for (final peer in peers)
            InkWell(
              onTap: () => _copyToClipboard(peer.virtualIp, '已复制虚拟 IP'),
              child: _mobileGroupRow(
                  Icons.desktop_windows_outlined,
                  peer.name,
                  peer.virtualIp,
                  mobileRouteLatency(connection?.route(peer.virtualIp))),
            )
        else
          for (final config in _configs.take(limit))
            _mobileGroupRow(
                Icons.dns_outlined,
                config.configName,
                _isConfigConnected(config) ? '已连接' : '未连接',
                _groupDelay(config)),
      ]),
    );
  }

  Widget _mobileGroupRow(
          IconData icon, String name, String detail, String latency) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Icon(icon, size: 18),
          const SizedBox(width: 8),
          Expanded(
              child: Text(name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700))),
          const SizedBox(width: 4),
          Text(detail,
              style: TextStyle(
                  fontSize: 11, color: context.themeTokens.textSecondary)),
          const SizedBox(width: 7),
          Text(latency, style: const TextStyle(fontSize: 11)),
        ]),
      );

  Future<void> _confirmMobileDisconnect() async {
    final confirmed = await showMobileASheet<bool>(
      context,
      builder: (sheetContext) => MobileASheet(
        title: '断开全部',
        footer: FilledButton(
            onPressed: () => Navigator.pop(sheetContext, true),
            child: const Text('确认断开')),
        child: const Text('断开当前所有活动组网？'),
      ),
    );
    if (mounted && confirmed == true) widget.onDisconnect?.call();
  }

  Future<DashboardConfigPanelAction?> _openMobileGroups(
      DashboardConfigPanel panel) {
    if (widget.isProfessionalMode) {
      return showMobileASheet<DashboardConfigPanelAction>(context,
          maxWidth: 460, builder: (_) => panel);
    }
    final media = MediaQuery.of(context);
    final heroBox =
        _mobileConnectionKey.currentContext!.findRenderObject()! as RenderBox;
    final sourceBox =
        _mobileGroupsKey.currentContext!.findRenderObject()! as RenderBox;
    final heroBottom =
        heroBox.localToGlobal(heroBox.size.bottomLeft(Offset.zero)).dy;
    final source = sourceBox.localToGlobal(Offset.zero) & sourceBox.size;
    final availableBottom = media.size.height - media.viewPadding.bottom - 60;
    final top = (heroBottom + 8).clamp(
        media.viewPadding.top + 8,
        (availableBottom - 145)
            .clamp(media.viewPadding.top + 8, double.infinity));
    final bottom = (source.bottom > top + 240 ? source.bottom : top + 240)
        .clamp(top, availableBottom);
    return showMobileASheet<DashboardConfigPanelAction>(
      context,
      maxWidth: double.infinity,
      top: top,
      bottom: media.size.height - media.viewPadding.bottom - bottom,
      revealFrom: source,
      builder: (_) => panel,
    );
  }
}
