import 'dart:io';
import 'dart:typed_data';

import 'package:dart_duckdb/dart_duckdb.dart';

import 'parquet_source_handle.dart';

Future<ParquetSourceHandle> registerParquetBytes(
  Database database,
  Uint8List bytes,
) async {
  final directory = await Directory.systemTemp.createTemp('dextr_parquet_');
  final file = File(
    '${directory.path}${Platform.pathSeparator}preview.parquet',
  );
  await file.writeAsBytes(bytes, flush: true);
  return ParquetSourceHandle(
    file.path,
    () => directory.delete(recursive: true),
  );
}
