import 'dart:typed_data';

import 'package:dart_duckdb/dart_duckdb.dart';

import 'parquet_source_native.dart'
    if (dart.library.js_interop) 'parquet_source_web.dart'
    as platform;
import 'parquet_source_handle.dart';

Future<ParquetSourceHandle> registerParquetBytes(
  Database database,
  Uint8List bytes,
) => platform.registerParquetBytes(database, bytes);
