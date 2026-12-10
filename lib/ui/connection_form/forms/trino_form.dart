import 'package:astryx_ui/astryx_ui.dart';
import 'package:flutter/widgets.dart';

import 'connection_form_shell.dart';

class TrinoFormResult {
  const TrinoFormResult({
    required this.name,
    required this.url,
    required this.username,
    required this.password,
    required this.catalog,
    required this.schema,
  });
  final String name, url, username, password, catalog, schema;
}

class TrinoForm extends StatefulWidget {
  const TrinoForm({
    super.key,
    required this.onSubmit,
    required this.onCancel,
    this.onTest,
    this.initial,
  });
  final ValueChanged<TrinoFormResult> onSubmit;
  final VoidCallback onCancel;
  final Future<void> Function(TrinoFormResult)? onTest;
  final TrinoFormResult? initial;
  @override
  State<TrinoForm> createState() => _TrinoFormState();
}

class _TrinoFormState extends State<TrinoForm>
    with ConnectionFormValidation<TrinoForm> {
  late final TextEditingController _name,
      _url,
      _user,
      _password,
      _catalog,
      _schema;
  @override
  void initState() {
    super.initState();
    final i = widget.initial;
    _name = TextEditingController(text: i?.name ?? 'My Trino');
    _url = TextEditingController(text: i?.url ?? 'http://localhost:8080');
    _user = TextEditingController(text: i?.username ?? '');
    _password = TextEditingController(text: i?.password ?? '');
    _catalog = TextEditingController(text: i?.catalog ?? 'system');
    _schema = TextEditingController(text: i?.schema ?? 'runtime');
  }

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    _user.dispose();
    _password.dispose();
    _catalog.dispose();
    _schema.dispose();
    super.dispose();
  }

  TrinoFormResult? _validate() {
    if (_name.text.trim().isEmpty) {
      return fail('name', 'Give this connection a name.');
    }
    final uri = Uri.tryParse(_url.text.trim());
    if (uri == null ||
        !uri.hasAuthority ||
        !const {'http', 'https'}.contains(uri.scheme)) {
      return fail('url', 'Enter a full http:// or https:// server URL.');
    }
    if (_catalog.text.trim().isEmpty || _schema.text.trim().isEmpty) {
      return fail('catalog', 'Catalog and schema are required.');
    }
    clearValidation();
    return TrinoFormResult(
      name: _name.text.trim(),
      url: _url.text.trim(),
      username: _user.text.trim(),
      password: _password.text,
      catalog: _catalog.text.trim(),
      schema: _schema.text.trim(),
    );
  }

  void _submit() {
    final r = _validate();
    if (r != null) widget.onSubmit(r);
  }

  Future<void>? _test() {
    final r = _validate();
    return r == null ? null : widget.onTest!(r);
  }

  @override
  Widget build(BuildContext context) => ConnectionFormShell(
    nameController: _name,
    nameStatus: statusFor('name'),
    formError: formError,
    onSave: _submit,
    onCancel: widget.onCancel,
    onTest: widget.onTest == null ? null : _test,
    children: <Widget>[
      AstryxTextInput(
        label: 'Server URL',
        description: 'Trino coordinator URL, including http:// or https://.',
        controller: _url,
        status: statusFor('url'),
        required: true,
        placeholder: 'https://trino.example.com',
      ),
      AstryxFormLayout(
        direction: AstryxFormLayoutDirection.horizontal,
        children: <Widget>[
          AstryxTextInput(
            label: 'Username',
            controller: _user,
            placeholder: 'analyst',
          ),
          AstryxTextInput(
            label: 'Password',
            controller: _password,
            obscureText: true,
          ),
        ],
      ),
      AstryxFormLayout(
        direction: AstryxFormLayoutDirection.horizontal,
        children: <Widget>[
          AstryxTextInput(
            label: 'Catalog',
            controller: _catalog,
            required: true,
            placeholder: 'hive',
          ),
          AstryxTextInput(
            label: 'Schema',
            controller: _schema,
            required: true,
            placeholder: 'default',
          ),
        ],
      ),
    ],
  );
}
