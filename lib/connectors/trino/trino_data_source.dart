import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import '../../core/capabilities.dart';
import '../../core/cell_value.dart';
import '../../core/errors.dart';
import '../../core/page.dart';
import '../../core/query_spec.dart';
import '../../domain/connection_record.dart';
import '../../domain/connection_secrets.dart';
import '../data_source.dart';
import '../sql_common/sql_query_builder.dart';

/// Read-only SQL connector for the Trino HTTP statement protocol.
class TrinoDataSource extends DataSource with RawQueryable, SchemaReadable {
  TrinoDataSource({required this.record, required this.secrets});

  final ConnectionRecord record;
  final ConnectionSecrets? secrets;
  Dio? _dio;
  String get _catalog => (record.config['catalog'] as String?) ?? 'system';
  String get _schema => (record.config['schema'] as String?) ?? 'runtime';

  @override
  String get id => record.id;
  @override
  String get displayName => record.name;
  @override
  DataSourceKind get kind => DataSourceKind.trino;
  @override
  Set<Capability> get capabilities => const {
    Capability.rawQuery,
    Capability.schemaRead,
  };

  @override
  Future<void> connect() async {
    final base = (record.config['url'] as String? ?? '').trim().replaceFirst(
      RegExp(r'/$'),
      '',
    );
    if (base.isEmpty) throw const ConnectError('Trino server URL is required');
    final user = (record.config['username'] as String? ?? '').trim();
    final headers = <String, Object?>{
      'X-Trino-User': user.isEmpty ? 'dextr' : user,
      'X-Trino-Catalog': _catalog,
      'X-Trino-Schema': _schema,
      'Accept': 'application/json',
      'Content-Type': 'text/plain',
    };
    final password = secrets?.password;
    _dio = Dio(
      BaseOptions(
        baseUrl: base,
        headers: headers,
        connectTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(seconds: 90),
        validateStatus: (_) => true,
      ),
    );
    if (password != null && password.isNotEmpty) {
      // Trino deployments commonly use Basic auth; retain the username header
      // required by the protocol as well.
      _dio!.options.headers['Authorization'] =
          'Basic ${base64Encode(utf8.encode('$user:$password'))}';
    }
    await ping();
  }

  @override
  Future<void> disconnect() async {
    _dio?.close(force: true);
    _dio = null;
  }

  @override
  Future<void> dispose() => disconnect();
  @override
  Future<void> ping() async {
    await runRawQuery('SELECT 1');
  }

  Dio get _client => _dio ?? (throw const ConnectError('Not connected'));

  @override
  Future<QueryResult> runRawQuery(
    String sql, [
    List<Object?> params = const [],
  ]) async {
    if (params.isNotEmpty) {
      throw const QueryError(
        'Trino does not support positional parameters in this editor.',
      );
    }
    try {
      var response = await _client.post<Object?>('/v1/statement', data: sql);
      final columns = <String>[];
      final rows = <RowData>[];
      var iterations = 0;
      while (true) {
        final body = response.data;
        if (response.statusCode == 401 || response.statusCode == 403) {
          throw ConnectError(
            'Trino authentication failed (${response.statusCode}).',
          );
        }
        if ((response.statusCode ?? 500) >= 400) {
          throw QueryError(
            'Trino request failed (${response.statusCode}): ${body is Map ? body['error'] ?? body : body}',
          );
        }
        if (body is! Map) {
          throw const QueryError('Trino returned an invalid response.');
        }
        final error = body['error'];
        if (error is Map) {
          throw QueryError('${error['message'] ?? 'Trino query failed'}');
        }
        final rawColumns = body['columns'];
        if (columns.isEmpty && rawColumns is List) {
          columns.addAll(rawColumns.map((c) => (c as Map)['name'].toString()));
        }
        final data = body['data'];
        if (data is List) {
          for (final raw in data) {
            if (raw is List) {
              rows.add({
                for (var i = 0; i < columns.length; i++)
                  columns[i]: CellValue.fromDynamic(
                    i < raw.length ? raw[i] : null,
                  ),
              });
            }
          }
        }
        final next = body['nextUri'] as String?;
        if (next == null) {
          return QueryResult(columns: columns, rows: rows);
        }
        if (++iterations > 1000) {
          throw const QueryError(
            'Trino query exceeded the result polling limit.',
          );
        }
        final nextUri = Uri.parse(next);
        final baseUri = Uri.parse(_client.options.baseUrl);
        if (nextUri.origin != baseUri.origin) {
          throw const QueryError(
            'Trino returned a result URL on a different server.',
          );
        }
        response = await _client.getUri<Object?>(nextUri);
      }
    } on DioException catch (e) {
      throw ConnectError('Trino request failed: ${e.message}', cause: e);
    }
  }

  @override
  Future<List<ContainerRef>> listContainers() async {
    final schemas = await runRawQuery(
      'SHOW SCHEMAS FROM ${ansiQuoteIdent(_catalog)}',
    );
    final out = <ContainerRef>[];
    for (final row in schemas.rows) {
      final schema = row.values.first.display();
      final tables = await runRawQuery(
        'SHOW TABLES FROM ${ansiQuoteIdent(_catalog)}.${ansiQuoteIdent(schema)}',
      );
      out.addAll(
        tables.rows.map(
          (r) => ContainerRef(
            name: r.values.first.display(),
            namespace: schema,
            path: _catalog,
          ),
        ),
      );
    }
    return out;
  }

  @override
  Future<ContainerSchema> getSchema(ContainerRef container) async {
    final qualified =
        '${ansiQuoteIdent(container.path ?? _catalog)}.${ansiQuoteIdent(container.namespace ?? _schema)}.${ansiQuoteIdent(container.name)}';
    final result = await runRawQuery('DESCRIBE $qualified');
    return ContainerSchema(
      container: container,
      columns: [
        for (final row in result.rows)
          if (row.values.length >= 2 && row.values.first.display().isNotEmpty)
            ColumnSchema(
              name: row.values.first.display(),
              typeLabel: row.values.elementAt(1).display(),
            ),
      ],
    );
  }

  @override
  Future<Page<RowData>> listRows(ContainerRef container, QuerySpec spec) async {
    final table =
        '${ansiQuoteIdent(container.path ?? _catalog)}.${ansiQuoteIdent(container.namespace ?? _schema)}.${ansiQuoteIdent(container.name)}';
    final built = SqlQueryBuilder(
      quote: ansiQuoteIdent,
      paramPlaceholder: (_) => '?',
    ).buildSelect(table, spec);
    var index = 0;
    final sql = built.sql.replaceAllMapped(
      RegExp(r'\?'),
      (_) => _literal(built.params[index++]),
    );
    final result = await runRawQuery(sql);
    return Page(items: result.rows, nextCursor: null);
  }

  @override
  Future<RowData?> getRow(ContainerRef container, RowId id) async => null;

  String _literal(Object? value) {
    if (value == null) return 'NULL';
    if (value is bool) return value ? 'TRUE' : 'FALSE';
    if (value is num) return value.toString();
    if (value is DateTime) {
      return "TIMESTAMP '${value.toIso8601String().replaceAll("'", "''")}'";
    }
    return "'${value.toString().replaceAll("'", "''")}'";
  }
}
