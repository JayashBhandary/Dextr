import 'package:dart_duckdb/dart_duckdb.dart';
import 'package:path/path.dart' as p;

import '../../core/capabilities.dart';
import '../../core/cell_value.dart';
import '../../core/errors.dart';
import '../../core/page.dart';
import '../../core/query_spec.dart';
import '../../domain/connection_record.dart';
import '../../services/file_access.dart';
import '../data_source.dart';
import '../sql_common/sql_query_builder.dart';

/// Read-only SQL view over one local Parquet file.
class ParquetDataSource extends DataSource with RawQueryable, SchemaReadable {
  ParquetDataSource({required this.record, FileAccess? fileAccess})
    : fileAccess = fileAccess ?? FileAccess.instance;

  final ConnectionRecord record;
  final FileAccess fileAccess;
  Database? _database;
  Connection? _connection;
  String? _openedPath;
  String? _accessToken;
  final Map<String, Object?> _corrected = {};

  @override
  Map<String, Object?> get correctedConfig => Map.unmodifiable(_corrected);
  @override
  String get id => record.id;
  @override
  String get displayName => record.name;
  @override
  DataSourceKind get kind => DataSourceKind.parquet;
  @override
  Set<Capability> get capabilities => const {
    Capability.rawQuery,
    Capability.schemaRead,
  };

  String get _configuredPath {
    final value = record.config[FileAccess.pathKey];
    if (value is! String || value.isEmpty) {
      throw const ConnectError('Parquet file path is missing');
    }
    return value;
  }

  String get _bookmark {
    final value = record.config[FileAccess.bookmarkKey];
    return value is String ? value : '';
  }

  Connection get _open =>
      _connection ?? (throw const ConnectError('Not connected'));

  String _scan([String? path]) {
    final safe = (path ?? _openedPath ?? _configuredPath).replaceAll("'", "''");
    return "read_parquet('$safe')";
  }

  @override
  Future<void> connect() async {
    var path = _configuredPath;
    final bookmark = _bookmark;
    if (bookmark.isNotEmpty && fileAccess.isSupported) {
      final grant = await fileAccess.grant(bookmark);
      if (grant != null) {
        _accessToken = grant.token;
        path = grant.path;
        if (grant.path != _configuredPath) {
          _corrected[FileAccess.pathKey] = grant.path;
        }
        if (grant.bookmark != null) {
          _corrected[FileAccess.bookmarkKey] = grant.bookmark;
        }
      }
    }
    _openedPath = path;
    try {
      _database = await duckdb.open(':memory:');
      _connection = await duckdb.connect(_database!);
      await _open.query('SELECT * FROM ${_scan(path)} LIMIT 0');
    } catch (e, st) {
      await disconnect();
      throw ConnectError(
        'Could not open Parquet file $path',
        cause: e,
        stack: st,
      );
    }
  }

  @override
  Future<void> disconnect() async {
    final connection = _connection;
    _connection = null;
    if (connection != null) await connection.dispose();
    final database = _database;
    _database = null;
    if (database != null) await database.dispose();
    _openedPath = null;
    final token = _accessToken;
    _accessToken = null;
    await fileAccess.revoke(token);
  }

  @override
  Future<void> dispose() => disconnect();
  @override
  Future<void> ping() async {
    await _open.query('SELECT 1');
  }

  ContainerRef get _container => ContainerRef(
    name: p.basename(_configuredPath),
    path: _configuredPath,
    subtype: 'table',
  );

  @override
  Future<List<ContainerRef>> listContainers() async => [_container];

  @override
  Future<ContainerSchema> getSchema(ContainerRef container) async {
    final result = await _open.query('DESCRIBE SELECT * FROM ${_scan()}');
    try {
      return ContainerSchema(
        container: container,
        columns: [
          for (final row in result.fetchAll())
            if (row.isNotEmpty)
              ColumnSchema(
                name: row[0]?.toString() ?? '',
                typeLabel: row.length > 1
                    ? row[1]?.toString() ?? 'unknown'
                    : 'unknown',
                nullable: row.length <= 2 || row[2]?.toString() != 'NO',
              ),
        ],
      );
    } finally {
      await result.dispose();
    }
  }

  @override
  Future<Page<RowData>> listRows(ContainerRef container, QuerySpec spec) async {
    final built = SqlQueryBuilder(
      quote: ansiQuoteIdent,
      paramPlaceholder: (_) => '?',
    ).buildSelect(_scan(), spec);
    var param = 0;
    final sql = built.sql.replaceAllMapped(
      RegExp(r'\?'),
      (_) => _literal(built.params[param++]),
    );
    final result = await _open.query(sql);
    try {
      final columns = result.columnNames;
      final rawRows = result.fetchAll();
      return Page(
        items: [
          for (final row in rawRows)
            {
              for (var i = 0; i < columns.length; i++)
                columns[i]: CellValue.fromDynamic(
                  i < row.length ? row[i] : null,
                ),
            },
        ],
        nextCursor: rawRows.length == spec.limit
            ? (spec.offset + spec.limit).toString()
            : null,
      );
    } finally {
      await result.dispose();
    }
  }

  @override
  Future<RowData?> getRow(ContainerRef container, RowId id) async => null;

  @override
  Future<QueryResult> runRawQuery(
    String text, [
    List<Object?> params = const [],
  ]) async {
    final statement = text.trimLeft();
    if (!RegExp(
      r'^(SELECT|DESCRIBE|SHOW|EXPLAIN)\b',
      caseSensitive: false,
    ).hasMatch(statement)) {
      throw const QueryError(
        'Parquet connections only allow read-only SQL statements.',
      );
    }
    if (params.isNotEmpty) {
      throw const QueryError(
        'This file connector does not accept query parameters.',
      );
    }
    final result = await _open.query(text);
    try {
      final columns = result.columnNames;
      return QueryResult(
        columns: columns,
        rows: [
          for (final row in result.fetchAll())
            {
              for (var i = 0; i < columns.length; i++)
                columns[i]: CellValue.fromDynamic(
                  i < row.length ? row[i] : null,
                ),
            },
        ],
      );
    } finally {
      await result.dispose();
    }
  }

  String _literal(Object? value) {
    if (value == null) return 'NULL';
    if (value is bool) return value ? 'TRUE' : 'FALSE';
    if (value is num) return value.toString();
    return "'${value.toString().replaceAll("'", "''")}'";
  }
}
