import 'package:material_ui/material_ui.dart';

import 'account_profile.dart';

Future<AccountProfile?> editProfile(
  BuildContext context, {
  AccountProfile? existing,
}) {
  return showDialog<AccountProfile>(
    context: context,
    builder: (_) => _ProfileDialog(existing: existing),
  );
}

class _ProfileDialog extends StatefulWidget {
  const _ProfileDialog({this.existing});

  final AccountProfile? existing;

  @override
  State<_ProfileDialog> createState() => _ProfileDialogState();
}

class _ProfileDialogState extends State<_ProfileDialog> {
  final _formKey = GlobalKey<FormState>();

  String _username = '';
  int _server = 0;
  String _character = '';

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
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.existing;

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
              TextFormField(
                initialValue: existing?.character ?? '',
                decoration: const InputDecoration(
                  labelText: 'Tên nhân vật (không bắt buộc)',
                ),
                onSaved: (value) => _character = (value ?? '').trim(),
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