import 'package:astryx_ui/astryx_ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';

import '../../../services/file_access.dart';
import 'connection_form_shell.dart';

class ParquetFormResult {
  const ParquetFormResult({
    required this.name,
    required this.filePath,
    this.bookmark,
  });
  final String name;
  final String filePath;
  final String? bookmark;
}

class ParquetForm extends StatefulWidget {
  const ParquetForm({
    super.key,
    required this.onSubmit,
    required this.onCancel,
    this.initial,
    this.onTest,
  });
  final ValueChanged<ParquetFormResult> onSubmit;
  final VoidCallback onCancel;
  final ParquetFormResult? initial;
  final Future<void> Function(ParquetFormResult)? onTest;
  @override
  State<ParquetForm> createState() => _ParquetFormState();
}

class _ParquetFormState extends State<ParquetForm>
    with ConnectionFormValidation<ParquetForm> {
  late final TextEditingController _name;
  late final TextEditingController _path;
  String? _bookmark;
  List<AstryxFile> _picked = const [];

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(
      text: widget.initial?.name ?? 'My Parquet file',
    );
    _path = TextEditingController(text: widget.initial?.filePath ?? '');
    _bookmark = widget.initial?.bookmark;
  }

  @override
  void dispose() {
    _name.dispose();
    _path.dispose();
    super.dispose();
  }

  Future<List<AstryxFile>> _pick(AstryxFilePickRequest request) async {
    final file = await FilePicker.pickFile(dialogTitle: 'Pick a Parquet file');
    final path = file?.path;
    if (path == null) return const [];
    final lower = path.toLowerCase();
    if (!lower.endsWith('.parquet') && !lower.endsWith('.pq')) {
      fail('file', 'Choose a .parquet or .pq file.');
      return const [];
    }
    clearValidation();
    _path.text = path;
    _bookmark = await FileAccess.instance.bookmark(path);
    return [AstryxFile(name: file!.name, size: file.size, handle: path)];
  }

  ParquetFormResult? _validate() {
    if (_name.text.trim().isEmpty) {
      return fail('name', 'Give this connection a name.');
    }
    final path = _path.text.trim();
    if (path.isEmpty) {
      return fail('file', 'Pick the .parquet or .pq file to open.');
    }
    clearValidation();
    return ParquetFormResult(
      name: _name.text.trim(),
      filePath: path,
      bookmark: _bookmark,
    );
  }

  void _submit() {
    final result = _validate();
    if (result != null) widget.onSubmit(result);
  }

  Future<void>? _test() {
    final result = _validate();
    return result == null ? null : widget.onTest!(result);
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
      AstryxFileInput(
        label: 'Parquet file',
        description: 'Opened in place. The file is not copied.',
        placeholder: 'No file chosen',
        accept: const ['.parquet', '.pq'],
        status: statusFor('file'),
        required: true,
        files: _picked,
        onPick: _pick,
        onChanged: (files) => setState(() {
          _picked = files;
          if (files.isEmpty) {
            _path.clear();
            _bookmark = null;
          }
        }),
      ),
      AstryxTextInput(
        label: 'Path',
        controller: _path,
        readOnly: true,
        labelHidden: true,
        placeholder: 'No file picked yet',
      ),
    ],
  );
}
