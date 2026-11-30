import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

import 'teacher_course_detail_data.dart';

class CourseReportService {
  const CourseReportService();

  Future<bool> export({
    required CourseDetailVm course,
    required String teacherName,
  }) async {
    final excel = Excel.createExcel();

    const sheetName = 'Asistencia';

    excel.rename('Sheet1', sheetName);

    final sheet = excel[sheetName];

    void addRow(List<CellValue?> values) {
      sheet.appendRow(values);
    }

    final now = DateTime.now();

    final date =
        '${now.day.toString().padLeft(2, '0')}/'
        '${now.month.toString().padLeft(2, '0')}/'
        '${now.year}';

    // Información general del reporte.

    addRow([TextCellValue('ASISTAPP')]);

    addRow([TextCellValue('REPORTE GENERAL DE ASISTENCIA')]);

    addRow([]);

    addRow([TextCellValue('Asignatura'), TextCellValue(course.name)]);

    addRow([TextCellValue('Código del curso'), TextCellValue(course.code)]);

    addRow([TextCellValue('Docente'), TextCellValue(teacherName)]);

    addRow([TextCellValue('Periodo académico'), TextCellValue(course.cycle)]);

    addRow([TextCellValue('Fecha de generación'), TextCellValue(date)]);

    addRow([
      TextCellValue('Estudiantes matriculados'),
      IntCellValue(course.students.length),
    ]);

    addRow([
      TextCellValue('Sesiones finalizadas'),
      IntCellValue(course.heldSessions),
    ]);

    addRow([
      TextCellValue('Total de sesiones de referencia'),
      IntCellValue(course.totalSessions),
    ]);

    addRow([
      TextCellValue('Máximo de faltas permitidas'),
      IntCellValue(course.maxAbsences),
    ]);

    addRow([
      TextCellValue('Asistencia promedio'),
      TextCellValue(
        course.attendance == null
            ? 'Sin registros'
            : '${course.attendance!.toStringAsFixed(1)}%',
      ),
    ]);

    addRow([
      TextCellValue('Estudiantes en riesgo crítico'),
      IntCellValue(course.countOf(RosterGroup.risk)),
    ]);

    addRow([]);

    // Encabezados de la tabla.

    final headers = [
      'N.º',
      'Código estudiantil',
      'Nombre completo',
      'Sesiones computables',
      'Asistencias',
      'Faltas injustificadas',
      'Faltas justificadas',
      'Pendientes',
      'Asistencia (%)',
      'Estado académico',
    ];

    final headerRow = sheet.maxRows;

    addRow(headers.map((h) => TextCellValue(h)).toList());

    // Ordenar alfabéticamente sin modificar la lista original.

    final students = [...course.students]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    for (var i = 0; i < students.length; i++) {
      final student = students[i];

      addRow([
        IntCellValue(i + 1),
        TextCellValue(student.code),
        TextCellValue(student.name),
        IntCellValue(student.heldSessions),
        IntCellValue(student.attendedSessions),
        IntCellValue(student.absences),
        IntCellValue(student.justifiedAbsences),
        IntCellValue(student.pendingRecords),
        student.noData
            ? TextCellValue('Sin registros')
            : DoubleCellValue(
                student.attendedSessions * 100 / student.heldSessions,
              ),
        TextCellValue(_statusLabel(student.status(course.maxAbsences))),
      ]);
    }

    // Estilo de los títulos.

    final titleStyle = CellStyle(
      bold: true,
      fontSize: 15,
      fontColorHex: ExcelColor.fromHexString('#0A2F52'),
    );

    sheet.cell(CellIndex.indexByString('A1')).cellStyle = titleStyle;

    sheet.cell(CellIndex.indexByString('A2')).cellStyle = titleStyle;

    // Estilo de los encabezados.

    final headerStyle = CellStyle(
      bold: true,
      backgroundColorHex: ExcelColor.fromHexString('#0A2F52'),
      fontColorHex: ExcelColor.fromHexString('#FFFFFF'),
      horizontalAlign: HorizontalAlign.Center,
    );

    for (var i = 0; i < headers.length; i++) {
      sheet
              .cell(
                CellIndex.indexByColumnRow(columnIndex: i, rowIndex: headerRow),
              )
              .cellStyle =
          headerStyle;
    }

    // Ancho de las columnas.

    final widths = <double>[8, 23, 36, 24, 16, 24, 23, 16, 22, 24];

    for (var i = 0; i < widths.length; i++) {
      sheet.setColumnWidth(i, widths[i]);
    }

    excel.setDefaultSheet(sheetName);

    // Nombre seguro del archivo.

    final safeCode = course.code.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');

    final fileName =
        'Reporte_${safeCode}_'
        '${now.year}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}.xlsx';

    // En web se inicia la descarga directamente.

    if (kIsWeb) {
      final result = excel.save(fileName: fileName);

      if (result == null) {
        throw StateError('No se pudo generar el reporte.');
      }

      return true;
    }

    // En Android y otras plataformas se selecciona
    // la ubicación donde se guardará el archivo.

    final bytes = excel.encode();

    if (bytes == null) {
      throw StateError('No se pudo generar el reporte.');
    }

    final path = await FilePicker.saveFile(
      dialogTitle: 'Guardar reporte de asistencia',
      fileName: fileName,
      type: FileType.custom,
      allowedExtensions: ['xlsx'],
      bytes: Uint8List.fromList(bytes),
    );

    return path != null;
  }

  String _statusLabel(RosterStatus status) {
    return switch (status) {
      RosterStatus.perfect => 'Perfecta',
      RosterStatus.excellent => 'Excelente',
      RosterStatus.ok => 'Al día',
      RosterStatus.regular => 'Regular',
      RosterStatus.attention => 'Atención',
      RosterStatus.risk => 'En riesgo',
      RosterStatus.lost => 'Límite excedido',
      RosterStatus.none => 'Sin registros',
    };
  }
}
