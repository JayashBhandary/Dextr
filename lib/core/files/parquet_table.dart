import 'dart:typed_data';

import 'package:dart_duckdb/dart_duckdb.dart';

import 'delimited_table.dart';
import 'parquet_source.dart';
import 'parquet_source_handle.dart';

/// Reads the first 500 rows from Parquet bytes through DuckDB.
Future<DelimitedTable> readParquetTable(Uint8List bytes) async {
  final database = await duckdb.open(':memory:');
  final connection = await duckdb.connect(database);
  ParquetSourceHandle? source;
  ResultSet? result;
  try {
    source = await registerParquetBytes(database, bytes);
    result = await connection.query(
      "SELECT * FROM '${source.path.replaceAll("'", "''")}' LIMIT 501",
    );
    final rows = result.fetchAll();
    final truncated = rows.length > 500;
    return DelimitedTable(
      columns: result.columnNames,
      rows: [
        for (final row in rows.take(500))
          [for (final value in row) value?.toString() ?? ''],
      ],
      delimiter: ',',
      truncated: truncated,
    );
  } finally {
    await result?.dispose();
    await source?.dispose();
    await connection.dispose();
    await database.dispose();
  }
}
