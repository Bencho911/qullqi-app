import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:inti/features/statements/domain/statement.dart';
import 'package:inti/features/statements/domain/statement_cells.dart';
import 'package:inti/features/statements/domain/statement_table.dart';

final DateTime _now = DateTime(2026, 10, 24, 14, 45);

StatementReading readBytes(List<int> bytes) => readStatementText(
  decodeStatementText(Uint8List.fromList(bytes)),
  now: _now,
);

StatementReading read(String text) => readBytes(utf8.encode(text));

/// "2026-10-24 | Exito Calle 80 | -85400".
List<String> shown(StatementReading r) => [
  for (final StatementLine(:date, :description, :amount) in r.lines)
    [date.toIso8601String().substring(0, 10), description, amount].join(' | '),
];

/// La compra que traen casi todos los archivos.
const String _purchase = '2026-10-24 | Compra en Exito Calle 80 | -85400';
const String _exito = '2026-10-24 | Exito Calle 80 | -85400';

void main() {
  /// Dieciséis formas en que los bancos arman el mismo archivo.
  group('Los formatos de cada banco', () {
    void format(String name, String text, List<String> expected) =>
        test(name, () => expect(shown(read(text)), expected));

    format(
      'lo básico',
      'Fecha;Descripción;Valor\n'
          '24/10/2026;COMPRA EN EXITO CALLE 80;-85.400,00\n'
          '23/10/2026;PAGO NOMINA;2.500.000,00',
      [_purchase, '2026-10-23 | Pago Nomina | 2500000'],
    );

    format(
      '«Fecha de movimiento» es la fecha, no la descripción',
      'Fecha de movimiento;Descripción;Valor\n'
          '24/10/2026;COMPRA EN EXITO CALLE 80;-85.400,00',
      [_purchase],
    );

    format(
      'la referencia va antes de la descripción',
      'Fecha;Referencia;Descripción;Valor\n'
          '24/10/2026;000123987;COMPRA EN EXITO CALLE 80;-85.400,00',
      [_purchase],
    );

    format(
      'el tipo de movimiento va antes de la descripción',
      'Fecha;Tipo de movimiento;Descripción;Valor\n'
          '24/10/2026;Débito;COMPRA EN EXITO CALLE 80;-85.400,00',
      [_purchase],
    );

    format(
      '«Valor Cheque» en cero y «Valor Total» con el monto',
      [
        'Fecha de Sistema;Documento;Descripción motivo;Transacción',
        'Oficina;Valor Cheque;Valor Total\n24/10/2026;0;Compra POS',
        'EXITO CALLE 80;Bogotá;0,00;-85.400,00',
      ].join(';'),
      [_exito],
    );

    test('una tarjeta: las compras vienen en positivo', () {
      final r = read(
        'Fecha;Descripción;Valor original;Cuotas\n'
        '24/10/2026;EXITO CALLE 80;85.400,00;1/1\n'
        '20/10/2026;ABONO SUCURSAL VIRTUAL;-1.320.000,00;0/0',
      );
      expect(shown(r), [
        '2026-10-24 | Exito Calle 80 | 85400',
        '2026-10-20 | Abono Sucursal Virtual | -1320000',
      ]);
      // Las cuotas delatan que es una tarjeta aunque la cuenta no lo sea.
      expect(r.reversedFor(card: false), isTrue);
      expect(r.reversedFor(card: true), isTrue);
    });

    format(
      'débitos y créditos mandan sobre el «Valor saldo»',
      'Fecha;Concepto;Débitos;Créditos;Valor saldo\n'
          '24/10/2026;EXITO CALLE 80;85.400,00;0;3.200.000,00',
      [_exito],
    );

    format(
      'el mes en letras',
      'Fecha;Descripción;Valor\n24-oct-2026;EXITO CALLE 80;-85.400,00',
      [_exito],
    );

    format(
      'la fecha con hora, como la guardan los sistemas',
      'Fecha;Descripción;Valor\n'
          '2026-10-24T14:32:00;EXITO CALLE 80;-85.400,00',
      [_exito],
    );

    test('el día y el mes, sin año: el más reciente, y se dice', () {
      final r = read(
        'Fecha;Descripción;Valor\n'
        '24/10;EXITO CALLE 80;-85.400,00\n'
        '28/12;ARRIENDO;-1.200.000',
      );
      expect(shown(r), [_exito, '2025-12-28 | Arriendo | -1200000']);
      expect(r.missingYear, isTrue);
    });

    test('sin encabezado (Bancolombia)', () {
      final r = read(
        '0045210000;;20261024;;-85400.00;0000;COMPRA EN EXITO CALLE 80;0\n'
        '0045210000;;20261023;;2500000.00;0000;PAGO NOMINA;0',
      );
      expect(shown(r), [_purchase, '2026-10-23 | Pago Nomina | 2500000']);
      expect(r.sure, isTrue);
      expect(r.table!.names.first, 'Columna 1');
      // El original de la revisión traía un solo renglón.
      expect(
        shown(
          read(
            '0045210000;;20261024;;-85400.00;0000;COMPRA EN EXITO CALLE 80;0',
          ),
        ),
        [_purchase],
      );
    });

    format(
      'el signo aparte, en una columna de naturaleza',
      'Fecha;Descripción;Valor;Naturaleza\n'
          '24/10/2026;EXITO CALLE 80;85.400,00;D\n'
          '23/10/2026;NOMINA;2.500.000,00;C',
      [_exito, '2026-10-23 | Nomina | 2500000'],
    );

    format(
      'el signo menos de la imprenta',
      'Fecha;Descripción;Valor\n24/10/2026;EXITO CALLE 80;−85.400,00',
      [_exito],
    );

    format(
      'comas de miles, con comillas',
      'Fecha,Descripción,Valor\n24/10/2026,EXITO CALLE 80,"-85,400.00"',
      [_exito],
    );

    format(
      'mayúsculas con tildes y siglas',
      'FECHA;DESCRIPCIÓN;VALOR\n'
          '24/10/2026;PAGO PSE CLARO MÓVIL Y ÉXITO S.A.S;-85.400,00',
      ['2026-10-24 | Pago PSE Claro Móvil y Éxito S.A.S | -85400'],
    );

    test('en UTF-16, con marca y sin ella', () {
      const text =
          'Fecha\tDescripción\tValor\n24/10/2026\tEXITO CALLE 80\t-85400';
      List<int> little() => [
        for (final u in text.codeUnits) ...[u & 0xFF, u >> 8],
      ];
      List<int> big() => [
        for (final u in text.codeUnits) ...[u >> 8, u & 0xFF],
      ];
      expect(shown(readBytes([0xFF, 0xFE, ...little()])), [_exito]);
      expect(shown(readBytes([0xFE, 0xFF, ...big()])), [_exito]);
      expect(shown(readBytes(little())), [_exito]);
      expect(shown(readBytes(big())), [_exito]);
    });
  });

  group('Otras formas que también existen', () {
    test('comas de miles sin comillas: no lee 85 donde eran 85.400', () {
      final r = read(
        'Fecha,Descripción,Valor\n'
        '24/10/2026,EXITO CALLE 80,-85,400.00\n'
        '23/10/2026,NOMINA,2,500,000.00\n'
        '22/10/2026,UBER, VIAJE,-9000',
      );
      expect(shown(r), [
        _exito,
        '2026-10-23 | Nomina | 2500000',
        '2026-10-22 | Uber, Viaje | -9000',
      ]);
    });

    test('si no se sabe dónde partir, el renglón se cuenta por fuera', () {
      final r = read(
        'Fecha,Débito,Crédito,Descripción\n'
        '24/10/2026,85,400,0,EXITO\n'
        '23/10/2026,9000,0,UBER',
      );
      expect(shown(r), ['2026-10-23 | Uber | -9000']);
      expect(r.unread, 1);
    });

    test('una columna que el encabezado no nombra', () {
      final r = read(
        'Fecha;Descripción;Valor\n'
        '24/10/2026;EXITO CALLE 80;85.400;D\n'
        '23/10/2026;NOMINA;2.500.000;C',
      );
      expect(shown(r), [_exito, '2026-10-23 | Nomina | 2500000']);
    });

    test('la línea «sep=;» de Excel y los renglones entre comillas', () {
      expect(
        shown(
          read(
            'sep=;\nFecha;Descripción;Valor\n24/10/2026;EXITO CALLE 80;-85400',
          ),
        ),
        [_exito],
      );
      expect(
        shown(
          read(
            '"Fecha;Descripción;Valor"\n"24/10/2026;EXITO CALLE 80;-85.400"',
          ),
        ),
        [_exito],
      );
    });

    test('mes antes que día', () {
      final r = read(
        'Date,Description,Amount\n'
        '10/05/2026,EXITO CALLE 80,-85400\n'
        '10/24/2026,UBER,-9000',
      );
      expect(shown(r), [
        '2026-10-05 | Exito Calle 80 | -85400',
        '2026-10-24 | Uber | -9000',
      ]);
    });

    test('los datos del banco antes del encabezado no confunden', () {
      final r = read(
        'Fecha de generación;24/10/2026;\n'
        'Saldo;3.200.000;\n'
        'Fecha;Descripción;Valor\n'
        '24/10/2026;EXITO CALLE 80;-85.400\n'
        '24/10/2026;SALDO FINAL;3.114.600\n'
        'Total;;-85.400',
      );
      expect(shown(r), [_exito]);
      expect(r.table!.names, ['Fecha', 'Descripción', 'Valor']);
      expect(r.unread, 0);
    });

    test('un saldo con fecha no es plata que entró', () {
      final r = read(
        'Fecha;Descripción;Valor\n'
        '01/10/2026;SALDO ANTERIOR;3.285.400\n'
        '24/10/2026;EXITO CALLE 80;-85.400',
      );
      expect(shown(r), [_exito]);
    });

    test('un comercio que dice «fecha» no se toma por encabezado', () {
      final r = read(
        '20261024;PAGO CONCEPTO FECHA CORTE;-85400\n'
        '20261023;NOMINA;2500000\n'
        '20261022;UBER;-9000',
      );
      expect(r.lines, hasLength(3));
    });

    test('valor y saldo sin nombre: el saldo cambia lo que dice el valor', () {
      final r = read(
        '24/10/2026;EXITO CALLE 80;-85.400;3.114.600\n'
        '23/10/2026;NOMINA;2.500.000;3.200.000\n'
        '22/10/2026;UBER;-9.000;700.000',
      );
      expect(r.lines.map((l) => l.amount), [-85400, 2500000, -9000]);
      expect(r.sure, isTrue);
    });

    test('dos columnas de plata que no se distinguen: hay que preguntar', () {
      final r = read(
        '24/10/2026;EXITO CALLE 80;85.400;12.000\n'
        '23/10/2026;UBER;9.000;47.000',
      );
      expect(r.sure, isFalse);
      expect(r.lines, hasLength(2));
    });

    test('«Compra» en todos no dice nada si al lado va el comercio', () {
      final r = read(
        'Fecha;Descripción;Lugar;Valor\n'
        '24/10/2026;COMPRA;EXITO CALLE 80;-85.400\n'
        '23/10/2026;COMPRA;UBER;-9.000\n'
        '22/10/2026;COMPRA;TERPEL;-75.000\n'
        '21/10/2026;COMPRA;TOSTAO;-7.000',
      );
      expect(r.lines.first.description, 'Exito Calle 80');
    });

    test('todo sin signo ni lado: no se sabe si son gastos', () {
      final r = read(
        'Fecha;Descripción;Valor\n'
        '24/10/2026;EXITO CALLE 80;85.400\n'
        '23/10/2026;UBER;9.000',
      );
      expect((r.oneSided, r.saysSide), (true, false));
      // En una tarjeta sí: son compras.
      expect(r.reversedFor(card: true), isTrue);
      expect(r.reversedFor(card: false), isFalse);
    });

    test('todo salió, y el archivo lo dice', () {
      final r = read(
        'Fecha;Descripción;Valor\n24/10/2026;EXITO CALLE 80;-85.400',
      );
      expect((r.oneSided, r.saysSide), (true, true));
    });

    test('una tarjeta con las compras en negativo se lee como viene', () {
      final r = read(
        'Fecha;Descripción;Valor;Cuotas\n'
        '24/10/2026;EXITO CALLE 80;-85.400;1\n'
        '20/10/2026;PAGO GRACIAS;1.320.000;0',
      );
      expect(r.reversedFor(card: true), isFalse);
    });

    test('leer con otras columnas, y solo los primeros', () {
      final r = read(
        'Fecha;Oficina;Concepto;Valor;Saldo\n'
        '24/10/2026;CHAPINERO;EXITO CALLE 80;-85.400;3.114.600\n'
        '23/10/2026;CENTRO;NOMINA;2.500.000;3.200.000',
      );
      expect(shown(r).first, _exito);
      final other = r.table!.read(
        r.columns.copyWith(description: () => 1, amount: () => 4),
        limit: 1,
      );
      expect(shown(other), ['2026-10-24 | Chapinero | 3114600']);
      expect(r.table!.examples(1), ['CHAPINERO', 'CENTRO']);
      // Sin fecha no hay nada que leer.
      expect(
        r.table!.read(r.columns.copyWith(date: () => null)).lines,
        isEmpty,
      );
    });
  });

  group('Celdas', () {
    test('montos', () {
      final cases = <String, double?>{
        '-85.400': -85400,
        r'$ 1.234.567,89': 1234567.89,
        '1,234.50': 1234.5,
        '85400,5': 85400.5,
        '(3.500)': -3500,
        '3.500-': -3500,
        '−85.400,00': -85400,
        '–85.400': -85400,
        r"$1'234.567": 1234567,
        '85.400,00 CR': 85400,
        '85.400,00 DB': -85400,
        '- 85.400': -85400,
        '85400.000': 85400,
        'COP 85.400': 85400,
        'USD -20.50': -20.5,
        '0,50': 0.5,
        ',50': 0.5,
        '100.000': 100000,
        // No son montos.
        '24.10.2026': null,
        '1.23.456': null,
        '890.900.608-9': null,
        '24/10/2026': null,
        '4111111111111111': null,
        'SALDO': null,
        '': null,
        '-': null,
        r'$': null,
      };
      for (final MapEntry(:key, :value) in cases.entries) {
        expect(exactStatementAmount(key), value, reason: '"$key"');
      }
      expect(looksLikeCode('0045210000'), isTrue);
      expect(looksLikeCode('0,00'), isFalse);
    });

    test('fechas', () {
      final day = DateTime(2026, 10, 24);
      for (final s in [
        '24/10/2026', '24-10-26', '24.10.2026', '2026-10-24', '2026/10/24', //
        '20261024', '20261024143200', '24102026', '24/10/2026 14:32', //
        '2026-10-24T14:32:00-05:00', '24-oct-2026', '24 OCT 2026', //
        '24oct26', '24 de octubre de 2026', 'Sábado, 24 de octubre de 2026', //
        'sáb 24/10/2026', 'Oct 24, 2026', '24/10', '24 oct', 'oct 24', //
      ]) {
        expect(parseStatementDate(s, now: _now), day, reason: '"$s"');
      }
      for (final s in [
        '31/02/2026', '24/13/2026', '00/10/2026', '01/01/0001', //
        '24/10/2099', 'Fecha', '1/2 PVC', '3 mayoristas', '12.50', '', //
      ]) {
        expect(parseStatementDate(s, now: _now), isNull, reason: '"$s"');
      }
      // Sin saber qué día es hoy no se inventa el año.
      expect(parseStatementDate('24/10'), isNull);
      // Lo del lunes ya puede estar anotado; el resto es del año pasado.
      expect(parseStatementDate('26/10', now: _now), DateTime(2026, 10, 26));
      expect(parseStatementDate('30/10', now: _now), DateTime(2025, 10, 30));
      expect(parseStatementDate('29/02', now: _now), DateTime(2024, 2, 29));
      expect(lacksYear('24 oct'), isTrue);
      expect(lacksYear('24 oct 2026'), isFalse);
    });

    test('una comilla suelta no se traga el resto del archivo', () {
      expect(splitStatementRow('24/10;TUBO 1/2" PVC;-9000', ';'), [
        '24/10',
        'TUBO 1/2" PVC',
        '-9000',
      ]);
      expect(splitStatementRow('24/10;"TUBO;-9000', ';'), [
        '24/10',
        '"TUBO',
        '-9000',
      ]);
      expect(splitStatementRow('a;"b ""c""; d";e', ';'), [
        'a',
        'b "c"; d',
        'e',
      ]);
    });

    test('tildes de Windows y un byte dañado', () {
      expect(
        decodeStatementText(
          Uint8List.fromList(latin1.encode('Droguería; débito')),
        ),
        'Droguería; débito',
      );
      // 0x96 es el "–" de Windows: con él escribe los negativos.
      expect(
        exactStatementAmount(
          decodeStatementText(
            Uint8List.fromList([0x96, 0x38, 0x35, 0xE1]).sublist(0, 3),
          ),
        ),
        -85,
      );
      final good = utf8.encode('Éxito, Droguería, Panadería, Peluquería');
      final text = decodeStatementText(
        Uint8List.fromList([...good, 0xFF, ...good]),
      );
      expect(text, contains('Peluquería'));
      expect(text, startsWith('Éxito'));
    });
  });

  /// "Un archivo raro nunca puede tumbar la app ni colgarla."
  group('Archivos raros', () {
    /// Lo lee o dice por qué no; nunca otra falla, y pronto.
    void survives(List<int> bytes, String name) {
      final clock = Stopwatch()..start();
      try {
        for (final l in readBytes(bytes).lines) {
          expect(l.amount, isNot(0), reason: name);
          expect(l.date.year, inInclusiveRange(1990, 2027), reason: name);
          expect(l.description.length, lessThan(130), reason: name);
        }
      } on StatementException {
        // Se le explica a la persona.
      }
      expect(
        clock.elapsed,
        lessThan(const Duration(seconds: 20)),
        reason: name,
      );
    }

    test('basura, celdas enormes y miles de columnas', () {
      final random = math.Random(7);
      survives([for (var i = 0; i < 200000; i++) random.nextInt(256)], 'azar');
      survives([for (var i = 0; i < 100000; i++) 0], 'ceros');
      survives(utf8.encode(';' * 1000000), 'un renglón de separadores');
      survives(utf8.encode('\n' * 1000000), 'solo saltos de línea');
      survives(utf8.encode('"' * 200000), 'solo comillas');
      survives(
        utf8.encode(
          'Fecha;Descripción;Valor\n24/10/2026;${'X' * 500000};-85.400',
        ),
        'una descripción de medio millón de letras',
      );
      survives(
        utf8.encode(
          'Fecha;Descripción;Valor\n'
          '24/10/2026;\u202Eamargorp\u0000;-85.400\n'
          '01/01/0001;VIEJO;-1\n31/12/9999;LEJANO;-1\n'
          '24/10/2026;ENORME;-${'9' * 30}\n'
          '24/10/2026;NADA;0\n24/10/2026;NAN;NaN\n24/10/2026;INF;Infinity',
        ),
        'valores imposibles',
      );
    });

    test('lo que se lee de un archivo raro es solo lo que se entiende', () {
      final r = read(
        'Fecha;Descripción;Valor\n'
        '24/10/2026;\u202EEXITO\u0000 CALLE 80;-85.400\n'
        '24/10/2026;ENORME;-${'9' * 30}\n'
        '24/10/2026;NAN;NaN\n'
        '31/02/2026;NO EXISTE;-5.000',
      );
      expect(shown(r), [_exito]);
      expect(r.unread, 3);
    });

    test('un certificado, un Excel con otro nombre y un archivo vacío', () {
      for (final text in [
        'Certificado bancario\nTitular;Camilo\n',
        'Cuenta;Saldo\nNequi;850.000\n',
        '',
        '   \n  \n',
        '<html><body>Vuelve a entrar</body></html>',
      ]) {
        expect(
          () => read(text),
          throwsA(
            isA<StatementException>().having(
              (e) => e.problem,
              'problema',
              StatementProblem.noMovements,
            ),
          ),
          reason: text,
        );
      }
    });

    test('demasiados movimientos: lo dice en vez de quedarse pensando', () {
      String of(int n) => [
        'Fecha;Descripción;Valor',
        for (var i = 0; i < n; i++)
          '${'${i % 28 + 1}'.padLeft(2, '0')}/09/2026;Compra $i;-${1000 + i}',
      ].join('\n');
      expect(read(of(maxStatementLines)).lines, hasLength(maxStatementLines));
      for (final n in [maxStatementLines + 1, maxStatementRows + 1]) {
        expect(
          () => read(of(n)),
          throwsA(
            isA<StatementException>().having(
              (e) => e.problem,
              'problema',
              StatementProblem.tooMany,
            ),
          ),
        );
      }
    });

    test('con fechas y plata que no calzan, deja elegir las columnas', () {
      // Trae una fecha y un monto, pero nunca en su sitio.
      final r = read(
        'Cuando;Que;Cuanto\n'
        'Vence 24/10/2026;24/10/2026;X\n'
        'Y;9.000;24/10/2026\n',
      );
      expect(r.table, isNotNull);
    });
  });
}
