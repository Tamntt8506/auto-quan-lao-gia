import 'package:flutter/material.dart';

import 'account_profile.dart';

Future<AccountProfile?> editProfile(
  BuildContext context, {
  AccountProfile? existing,
  List<String> groups = const [],
}) {
  return showDialog<AccountProfile>(
    context: context,
    builder: (_) => _ProfileDialog(existing: existing, groups: groups),
  );
}

class _ProfileDialog extends StatefulWidget {
  const _ProfileDialog({this.existing, this.groups = const []});

  final AccountProfile? existing;
  final List<String> groups;

  @override
  State<_ProfileDialog> createState() => _ProfileDialogState();
}

class _ProfileDialogState extends State<_ProfileDialog> {
  final _formKey = GlobalKey<FormState>();

  String _username = '';
  int _server = 0;
  String _character = '';
  String _group = '';
  String _note = '';

  @override
  void initState() {
    super.initState();
    _group = widget.existing?.group ?? '';
    _note = widget.existing?.note ?? '';
  }

  void _save() {
    final form = _formKey.currentState;
    if (form == null || !form.validate()) return;

    form.save();
    Navigator.of(context).pop(
      AccountProfile(
        username: _username,
        server: _server,
        character: _character,
        selected: widget.existing?.selected ?? true,
        group: _group.trim(),
        pinned: widget.existing?.pinned ?? false,
        note: _note.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.existing;
    final availableGroups = {
      ...widget.groups.map((e) => e.trim()).where((e) => e.isNotEmpty),
      if (_group.trim().isNotEmpty) _group.trim(),
    }.toList();

    return AlertDialog(
      title: Text(existing == null ? 'Thêm hồ sơ' : 'Sửa hồ sơ'),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                initialValue: existing?.username ?? '',
                decoration: const InputDecoration(
                  labelText: 'Tên đăng nhập',
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Nhập tên đăng nhập';
                  }
                  return null;
                },
                onSaved: (value) => _username = (value ?? '').trim(),
              ),
              const SizedBox(height: 8),
              TextFormField(
                initialValue: existing?.server.toString() ?? '',
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Số server',
                  prefixText: 'VNM-S',
                ),
                validator: (value) {
                  final number = int.tryParse(value?.trim() ?? '');
                  if (number == null || number <= 0) {
                    return 'Server không hợp lệ';
                  }
                  return null;
                },
                onSaved: (value) => _server = int.parse(value!.trim()),
              ),
              const SizedBox(height: 8),
              TextFormField(
                initialValue: existing?.character ?? '',
                decoration: const InputDecoration(
                  labelText: 'Tên nhân vật (không bắt buộc)',
                ),
                onSaved: (value) => _character = (value ?? '').trim(),
              ),
              if (availableGroups.isNotEmpty) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _group,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Nhóm tài khoản',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('Chưa phân nhóm'),
                    ),
                    for (final g in availableGroups)
                      DropdownMenuItem(value: g, child: Text(g)),
                  ],
                  onChanged: (value) => setState(() => _group = value ?? ''),
                ),
              ],
              const SizedBox(height: 8),
              TextFormField(
                initialValue: existing?.note ?? '',
                decoration: const InputDecoration(
                  labelText: 'Ghi chú (không bắt buộc)',
                ),
                onSaved: (value) => _note = (value ?? '').trim(),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Hủy'),
        ),
        ElevatedButton(
          onPressed: _save,
          child: const Text('Lưu'),
        ),
      ],
    );
  }
}
