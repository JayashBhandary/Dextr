import 'dart:typed_data';

import 'package:dart_duckdb/dart_duckdb.dart';

import 'parquet_source_handle.dart';

Future<ParquetSourceHandle> registerParquetBytes(
  Database database,
  Uint8List bytes,
) async {
  const name = 'dextr_preview.parquet';
  await database.registerFileBuffer(name, bytes);
  return const ParquetSourceHandle(name, _nothing);
}

Future<void> _nothing() async {}
