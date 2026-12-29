import 'package:flutter_test/flutter_test.dart';
import 'package:inti/features/transactions/domain/category_suggestion.dart';

void main() {
  group('Categoría por el nombre del comercio', () {
    test('un pedazo de palabra no dice nada', () {
      for (final name in [
        'Pepsi', // eps
        'Tubería PVC', // uber
        'Comida para perro', // ara
        'Lavandería Barbara', // ara
        'Cámara de Comercio', // ara
        'Penélope Boutique', // enel
        'D10 Sports', // d1
        'Vértigo Extremo', // tigo
        'Barbería Central', // bar
        'Sibaris', // bar
        'Laws & Co', // aws
        'Descafeinado', // cafe
      ]) {
        expect(categoryByWords(name), isNull, reason: name);
      }
    });

    test('llevar el nombre de otro negocio tampoco', () {
      expect(categoryByWords('MERCADO LIBRE COLOMBIA'), isNull);
      expect(categoryByWords('Mercado Pago*Tienda'), isNull);
    });

    test('los de siempre, como los escriben los bancos', () {
      for (final (name, category) in [
        ('ALMACENES EXITO CHAPINERO', 'mercado'),
        ('Éxito.com', 'mercado'),
        ('TIENDA D1 CALLE 80', 'mercado'),
        ('TIENDAS ARA', 'mercado'),
        ('SUPERMERCADOS LA VAQUITA', 'mercado'),
        ('Minimercado Doña Rosa', 'mercado'),
        ('UBER *TRIP HELP.UBER.COM', 'transporte'),
        ('EDS TERPEL CLL 100', 'transporte'),
        ('PEAJES ANDINOS', 'transporte'),
        ('Juan Valdez Café', 'salidas'),
        ('RAPPI*RAPPI COLOMBIA', 'salidas'),
        ('Restaurantes Archies', 'salidas'),
        ('Bar El Refugio', 'salidas'),
        ('Cafetería La 45', 'salidas'),
        ('FARMATODO NOGAL', 'salud'),
        ('DROGUERIAS CRUZ VERDE', 'salud'),
        ('EPS SURA', 'salud'),
        ('Arriendo octubre', 'hogar'),
        ('ENEL COLOMBIA S.A.', 'hogar'),
        ('GOOGLE *Workspace', 'software'),
        ('AWS EMEA', 'software'),
        ('Netflix.com', 'suscripciones'),
        ('DISNEYPLUS', 'suscripciones'),
        // Dice las dos: gana la más larga.
        ('GOOGLE *YouTubePremium', 'suscripciones'),
        ('Tigo Hogar', 'suscripciones'),
      ]) {
        expect(categoryByWords(name), category, reason: name);
      }
    });

    test('sin letras no se cae', () {
      for (final name in ['', '   ', '***', '12345', '😀']) {
        expect(categoryByWords(name), isNull, reason: '"$name"');
      }
    });
  });
}
