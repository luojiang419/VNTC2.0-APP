part of '../network_config_input_page.dart';

const _serverProtocols = {
  'quic://': 'QUIC',
  'tcp://': 'TCP',
  'wss://': 'WSS',
  'ws://': 'WS',
  'udp://': 'UDP',
  'dynamic://': 'Dynamic',
  'txt:': 'DNS TXT',
};
final _protocolPrefix =
    RegExp(r'^(?:[a-z][a-z0-9+.-]*://|txt:)', caseSensitive: false);

extension _MobileServerForm on _NetworkConfigInputPageState {
  void _loadMobileForm() {
    if (widget.config != null) {
      final address = _serverAddressController.text.trim();
      final prefix = _protocolPrefix.stringMatch(address);
      _mobileProtocol =
          prefix?.toLowerCase() ?? '${_communicationMethod.toLowerCase()}://';
      if (prefix != null && _serverProtocols.containsKey(_mobileProtocol)) {
        _serverAddressController.text = address.substring(prefix.length);
      }
      _groupNumberController.clear();
    }
    final cert = _certificateController.text.split(':');
    _mobileCertificate = cert.first;
    _mobileFingerprint = cert.skip(1).join(':');
  }

  String _mobileServerAddress(String value) {
    final address = value.trim();
    if (address.isEmpty || _protocolPrefix.hasMatch(address)) return address;
    return '$_mobileProtocol$address';
  }

  String? _validateMobileAddress(String value) {
    final address = _mobileServerAddress(value);
    if (address.isEmpty ||
        address.replaceFirst(_protocolPrefix, '').trim().isEmpty) {
      return '请输入服务器地址';
    }
    final scheme = unsupportedServerAddressScheme(address);
    if (scheme != null) return '不支持 $scheme:// 协议';
    if (address.toLowerCase().startsWith('txt:') &&
        !RegExp(r'^txt:([a-z0-9-]+\.)+[a-z]{2,}$', caseSensitive: false)
            .hasMatch(address)) {
      return '请输入有效的 DNS TXT 域名';
    }
    return null;
  }

  Widget _buildMobileServerForm() => MobileASheet(
        key: const ValueKey('mobile-a-server-form'),
        title: widget.config == null ? '添加服务器' : '编辑组网',
        footer: FilledButton(onPressed: _submitForm, child: const Text('保存配置')),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _mobileField('组网名称', _nameController,
                      hint: '例如：实验室',
                      limit: 20,
                      validate: (value) => value.isEmpty ? '请输入组网名称' : null),
                  const Text('服务器地址',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SizedBox(
                        width: 111,
                        child: _mobileSelect(
                          '服务器协议',
                          _mobileProtocol,
                          {
                            ..._serverProtocols,
                            if (!_serverProtocols.containsKey(_mobileProtocol))
                              _mobileProtocol: _mobileProtocol
                          },
                          (value) => _updateMobileForm(() {
                            _mobileProtocol = value;
                            _serverAddressController.text =
                                _serverAddressController.text
                                    .replaceFirst(_protocolPrefix, '');
                          }),
                        )),
                    const SizedBox(width: 8),
                    Expanded(
                        child: TextFormField(
                      controller: _serverAddressController,
                      keyboardType: TextInputType.url,
                      inputFormatters: [LengthLimitingTextInputFormatter(160)],
                      decoration: const InputDecoration(
                          hintText: 'IP:端口或域名', isDense: true),
                      validator: (value) => _validateMobileAddress(value ?? ''),
                      onChanged: (value) {
                        final prefix =
                            _protocolPrefix.stringMatch(value.trim());
                        if (prefix == null ||
                            !_serverProtocols
                                .containsKey(prefix.toLowerCase())) {
                          return;
                        }
                        _updateMobileForm(() {
                          _mobileProtocol = prefix.toLowerCase();
                          final host = value.trim().substring(prefix.length);
                          _serverAddressController.value = TextEditingValue(
                              text: host,
                              selection:
                                  TextSelection.collapsed(offset: host.length));
                        });
                      },
                    )),
                  ]),
                  const SizedBox(height: 10),
                  _mobileField(
                    '组网令牌',
                    _groupNumberController,
                    hint: widget.config == null ? '输入组网令牌' : '留空保留原配置',
                    secret: true,
                    limit: 64,
                    validate: (value) => widget.config == null && value.isEmpty
                        ? '请输入组网令牌'
                        : null,
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('更多参数',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                    trailing: Icon(_isMoreParametersVisible
                        ? Icons.expand_less
                        : Icons.expand_more),
                    onTap: () => _updateMobileForm(() =>
                        _isMoreParametersVisible = !_isMoreParametersVisible),
                  ),
                  Offstage(
                      offstage: !_isMoreParametersVisible,
                      child: ExcludeFocus(
                        excluding: !_isMoreParametersVisible,
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _mobileOptionGroup('设备与地址', [
                                _mobileField('设备名称', _deviceNameController,
                                    limit: 64),
                                _mobileField('虚拟 IPv4', _virtualIPv4Controller,
                                    hint: '留空由服务器分配',
                                    validate: (value) => value.isEmpty ||
                                            Ipv4Addr.tryParse(value) != null
                                        ? null
                                        : '请输入有效的 IPv4 地址'),
                                _mobileField('设备 ID', _deviceIDController),
                                _mobileField('虚拟网卡名称',
                                    _virtualNetworkCardNameController),
                                _mobileNumber('MTU', _mtuController, 1500),
                                _mobileSwitch('无虚拟网卡模式', _noTun,
                                    (value) => _noTun = value),
                              ]),
                              _mobileOptionGroup('子网代理与端口映射', [
                                _mobileList('访问远端子网（input）', _inIps,
                                    '192.168.50.0/24,10.26.0.3'),
                                _mobileList('发布本机子网（output）', _outIps,
                                    '192.168.10.0/24'),
                                _mobileSwitch(
                                    '关闭内置子网 NAT',
                                    _builtInIpProxy == 'CLOSE',
                                    (value) => _builtInIpProxy =
                                        value ? 'CLOSE' : 'OPEN'),
                                _mobileList('本地端口映射', _portMappings,
                                    '每行一条 TCP 或 UDP 映射', validate: (value) {
                                  try {
                                    validateVntPortMapping(value);
                                    return null;
                                  } on FormatException {
                                    return '端口映射地址或端口格式错误';
                                  }
                                }),
                                _mobileSwitch('允许对端使用本机端口映射', _allowMapping,
                                    (value) => _allowMapping = value),
                              ]),
                              _mobileOptionGroup('连接与组网服务器', [
                                _mobileList(
                                    '备用服务器', _backupServers, '每行一个地址，可填写完整协议',
                                    validate: _validateMobileAddress),
                                _mobileList('UDP STUN', _stunServers, '每行一个地址'),
                                _mobileList(
                                    'TCP STUN', _tcpStunServers, '每行一个地址'),
                                _mobileNumber(
                                    '隧道监听端口', _tunnelPortController, 65535),
                                _mobileSwitch('仅中继（关闭打洞）',
                                    _relaySelected && !_p2pSelected, (value) {
                                  _relaySelected = true;
                                  _p2pSelected = !value;
                                }),
                                _mobileSwitch(
                                    '允许 WireGuard 节点互通',
                                    allowWgFromRadioValue(_allowWg),
                                    (value) =>
                                        _allowWg = allowWgToRadioValue(value)),
                              ]),
                              _mobileOptionGroup('传输与安全', [
                                _mobileField('组网密码', _groupPasswordController,
                                    secret: true),
                                _mobileSelect(
                                    '服务器证书校验',
                                    _mobileCertificate,
                                    {
                                      'skip': '跳过校验',
                                      'standard': '系统证书链',
                                      'finger': 'SHA-256 指纹',
                                      if (!{'skip', 'standard', 'finger'}
                                          .contains(_mobileCertificate))
                                        _mobileCertificate: _mobileCertificate,
                                    },
                                    (value) => _updateMobileForm(
                                        () => _mobileCertificate = value)),
                                if (_mobileCertificate == 'finger')
                                  Padding(
                                    padding: const EdgeInsets.only(top: 10),
                                    child: TextFormField(
                                      initialValue: _mobileFingerprint,
                                      onChanged: (value) =>
                                          _mobileFingerprint = value.trim(),
                                      decoration: const InputDecoration(
                                          labelText: '证书 SHA-256 指纹'),
                                      validator: (_) =>
                                          RegExp(r'^[a-fA-F0-9]{64}$')
                                                  .hasMatch(_mobileFingerprint)
                                              ? null
                                              : '请输入 64 位十六进制指纹',
                                    ),
                                  ),
                                _mobileSwitch(
                                    '启用 LZ4 压缩',
                                    _compressionMethod == 'lz4',
                                    (value) => _compressionMethod =
                                        value ? 'lz4' : 'none'),
                                _mobileSwitch(
                                    '启用重传（RTX）', _rtx, (value) => _rtx = value),
                                _mobileSwitch('启用前向纠错（FEC）', _fec,
                                    (value) => _fec = value),
                              ]),
                            ]),
                      )),
                ]),
          ),
        ),
      );

  Widget _mobileField(String label, TextEditingController controller,
          {String? hint,
          bool secret = false,
          int? limit,
          String? Function(String)? validate,
          TextInputType? keyboardType}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 5),
          Semantics(
              label: label,
              child: TextFormField(
                controller: controller,
                obscureText: secret,
                keyboardType: keyboardType,
                inputFormatters: [
                  if (limit != null) LengthLimitingTextInputFormatter(limit)
                ],
                decoration: InputDecoration(hintText: hint, isDense: true),
                validator: (value) => validate?.call(value?.trim() ?? ''),
              )),
        ]),
      );

  Widget _mobileNumber(
          String label, TextEditingController controller, int max) =>
      _mobileField(label, controller, keyboardType: TextInputType.number,
          validate: (value) {
        final number = int.tryParse(value);
        return value.isEmpty || (number != null && number >= 0 && number <= max)
            ? null
            : '请输入 0 到 $max 之间的值';
      });

  Widget _mobileList(
      String label, List<TextEditingController> controllers, String hint,
      {String? Function(String)? validate}) {
    List<String> lines(String? text) => (text ?? '')
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextFormField(
        initialValue: controllers
            .map((controller) => controller.text)
            .where((text) => text.isNotEmpty)
            .join('\n'),
        decoration: InputDecoration(
            labelText: label, hintText: hint, alignLabelWithHint: true),
        minLines: 2,
        maxLines: 4,
        validator: validate == null
            ? null
            : (value) {
                for (final line in lines(value)) {
                  final error = validate(line);
                  if (error != null) return error;
                }
                return null;
              },
        onSaved: (value) {
          for (final controller in controllers) {
            controller.dispose();
          }
          controllers
            ..clear()
            ..addAll(
                lines(value).map((line) => TextEditingController(text: line)));
        },
      ),
    );
  }

  Widget _mobileSelect(String label, String value, Map<String, String> options,
          ValueChanged<String> change) =>
      DropdownButtonFormField<String>(
        key: ValueKey('$label-$value'),
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: label, isDense: true),
        items: [
          for (final entry in options.entries)
            DropdownMenuItem(
                value: entry.key,
                child: Text(entry.value, overflow: TextOverflow.ellipsis))
        ],
        onChanged: (value) => change(value!),
      );

  Widget _mobileSwitch(String label, bool value, ValueChanged<bool> change) =>
      SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text(label),
          value: value,
          onChanged: (value) => _updateMobileForm(() => change(value)));

  Widget _mobileOptionGroup(String label, List<Widget> children) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: context.themeTokens.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: context.themeTokens.outline),
        ),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(label,
                  style: const TextStyle(fontWeight: FontWeight.w700))),
          ...children,
        ]),
      );
}
