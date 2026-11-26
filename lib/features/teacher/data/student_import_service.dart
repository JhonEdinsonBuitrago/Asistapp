import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart';

/// Estudiante extraído de un archivo Excel o CSV.
class ImportedStudent {
  const ImportedStudent({
    required this.code,
    required this.name,
    required this.email,
  });

  final String code;
  final String name;
  final String email;
}

/// Resultado de la lectura del archivo.
class StudentImportResult {
  const StudentImportResult({
    required this.students,
    required this.totalRows,
    required this.invalidRows,
    required this.duplicateRows,
  });

  final List<ImportedStudent> students;
  final int totalRows;
  final int invalidRows;
  final int duplicateRows;
}

/// Servicio encargado de leer y validar listas de estudiantes.
class StudentImportService {
  const StudentImportService();

  /// Lee un archivo según su extensión.
  StudentImportResult readFile({
    required Uint8List bytes,
    required String extension,
  }) {
    final ext = extension.toLowerCase().replaceAll('.', '');

    switch (ext) {
      case 'xlsx':
        return _readExcel(bytes);

      case 'csv':
        return _readCsv(bytes);

      case 'xls':
        throw const FormatException(
          'El formato XLS antiguo no es compatible. '
          'Guarda el archivo como XLSX e inténtalo nuevamente.',
        );

      default:
        throw const FormatException(
          'Formato no compatible. Selecciona un archivo XLSX o CSV.',
        );
    }
  }

  /// Lee las hojas del documento Excel.
  StudentImportResult _readExcel(Uint8List bytes) {
    final workbook = Excel.decodeBytes(bytes);

    for (final sheet in workbook.tables.values) {
      final rows = sheet.rows
          .map((row) => row.map((cell) => _cleanValue(cell?.value)).toList())
          .toList();

      if (_findHeaderRow(rows) != -1) {
        return _processRows(rows);
      }
    }

    throw const FormatException(
      'No se encontró una hoja con encabezados '
      'válidos de estudiantes.',
    );
  }

  /// Lee archivos CSV separados por coma, punto y coma o tabulación.
  StudentImportResult _readCsv(Uint8List bytes) {
    final String content;

    try {
      content = utf8.decode(bytes);
    } on FormatException {
      throw const FormatException(
        'El archivo CSV debe estar guardado en formato UTF-8.',
      );
    }

    final cleanContent = content.replaceFirst('\uFEFF', '');

    for (final delimiter in [',', ';', '\t']) {
      final rows = _parseCsv(cleanContent, delimiter);

      if (_findHeaderRow(rows) != -1) {
        return _processRows(rows);
      }
    }

    throw const FormatException(
      'No se encontraron encabezados válidos en el CSV.',
    );
  }

  /// Procesa campos CSV, incluyendo textos entre comillas.
  List<List<String>> _parseCsv(String content, String delimiter) {
    final rows = <List<String>>[];
    var row = <String>[];
    var field = StringBuffer();
    var quoted = false;

    for (var i = 0; i < content.length; i++) {
      final char = content[i];

      if (char == '"') {
        if (quoted && i + 1 < content.length && content[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          quoted = !quoted;
        }
      } else if (char == delimiter && !quoted) {
        row.add(field.toString().trim());
        field = StringBuffer();
      } else if ((char == '\n' || char == '\r') && !quoted) {
        row.add(field.toString().trim());
        rows.add(row);

        row = <String>[];
        field = StringBuffer();

        if (char == '\r' && i + 1 < content.length && content[i + 1] == '\n') {
          i++;
        }
      } else {
        field.write(char);
      }
    }

    if (quoted) {
      throw const FormatException(
        'El CSV contiene un campo con comillas sin cerrar.',
      );
    }

    if (field.isNotEmpty || row.isNotEmpty) {
      row.add(field.toString().trim());
      rows.add(row);
    }

    return rows;
  }

  /// Convierte cualquier valor de Excel a texto.
  String _cleanValue(Object? value) {
    if (value == null) return '';

    var text = value.toString().trim();

    // Evita códigos como 123456.0.
    if (RegExp(r'^\d+\.0+$').hasMatch(text)) {
      text = text.split('.').first;
    }

    return text;
  }

  /// Normaliza los encabezados para reconocer diferentes formatos.
  String _normalizeHeader(String value) {
    const from = 'áéíóúüñ';
    const to = 'aeiouun';

    var text = value.toLowerCase().trim();

    for (var i = 0; i < from.length; i++) {
      text = text.replaceAll(from[i], to[i]);
    }

    return text.replaceAll(RegExp(r'[^a-z0-9]'), '');
  }

  static const _codeHeaders = {
    'codigoestudiante',
    'codigoestudiantil',
    'codigo',
    'matricula',
    'studentcode',
    'code',
  };

  static const _nameHeaders = {
    'nombrecompleto',
    'nombreestudiante',
    'nombresyapellidos',
    'apellidosynombres',
    'nombre',
    'estudiante',
    'fullname',
    'name',
  };

  static const _emailHeaders = {
    'mailinst',
    'correoinstitucional',
    'correoelectronico',
    'correo',
    'email',
    'mail',
  };

  /// Encuentra la fila de encabezados.
  int _findHeaderRow(List<List<String>> rows) {
    for (var i = 0; i < rows.length; i++) {
      final headers = rows[i].map(_normalizeHeader).toSet();

      final hasCode = headers.any(_codeHeaders.contains);
      final hasName = headers.any(_nameHeaders.contains);
      final hasEmail = headers.any(_emailHeaders.contains);

      if (hasName && (hasCode || hasEmail)) {
        return i;
      }
    }

    return -1;
  }

  /// Obtiene un valor sin exceder las columnas disponibles.
  String _valueAt(List<String> row, int index) {
    if (index < 0 || index >= row.length) return '';
    return _cleanValue(row[index]);
  }

  /// Valida y transforma las filas en estudiantes.
  StudentImportResult _processRows(List<List<String>> rows) {
    final headerIndex = _findHeaderRow(rows);

    if (headerIndex == -1) {
      throw const FormatException(
        'El archivo no contiene los encabezados requeridos.',
      );
    }

    final headers = rows[headerIndex].map(_normalizeHeader).toList();

    final codeIndex = headers.indexWhere(_codeHeaders.contains);
    final nameIndex = headers.indexWhere(_nameHeaders.contains);
    final emailIndex = headers.indexWhere(_emailHeaders.contains);

    final students = <ImportedStudent>[];

    final seenCodes = <String>{};
    final seenEmails = <String>{};

    var totalRows = 0;
    var invalidRows = 0;
    var duplicateRows = 0;

    for (var i = headerIndex + 1; i < rows.length; i++) {
      final row = rows[i];

      // Ignorar filas completamente vacías.
      if (row.every((cell) => cell.trim().isEmpty)) {
        continue;
      }

      totalRows++;

      final code = _valueAt(row, codeIndex);
      final name = _valueAt(row, nameIndex);
      final email = _valueAt(row, emailIndex).toLowerCase();

      final validEmail =
          email.isEmpty ||
          RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email);

      // Se requiere nombre y al menos un identificador.
      if (name.isEmpty || (code.isEmpty && email.isEmpty) || !validEmail) {
        invalidRows++;
        continue;
      }

      final normalizedCode = code.toLowerCase();

      // Detectar estudiantes repetidos dentro del archivo.
      if ((code.isNotEmpty && seenCodes.contains(normalizedCode)) ||
          (email.isNotEmpty && seenEmails.contains(email))) {
        duplicateRows++;
        continue;
      }

      if (code.isNotEmpty) {
        seenCodes.add(normalizedCode);
      }

      if (email.isNotEmpty) {
        seenEmails.add(email);
      }

      students.add(ImportedStudent(code: code, name: name, email: email));
    }

    if (students.isEmpty) {
      throw const FormatException(
        'El archivo no contiene estudiantes válidos.',
      );
    }

    return StudentImportResult(
      students: students,
      totalRows: totalRows,
      invalidRows: invalidRows,
      duplicateRows: duplicateRows,
    );
  }
}
