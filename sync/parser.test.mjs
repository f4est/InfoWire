import test from 'node:test';
import assert from 'node:assert/strict';
import {
  normalizeText,
  extractModelAndYear,
  buildDocKeyAndId,
  parseFieldWithRaw,
  parseSheetRows,
  extractStarlineConnections,
} from './parser.mjs';

test('normalizeText handles ё, dashes, spaces, and case', () => {
  assert.equal(normalizeText('  Ёжик —  Тест–123  '), 'ежик - тест-123');
});

test('extractModelAndYear extracts ranges, open ranges, and single years', () => {
  assert.deepEqual(extractModelAndYear('Camry 2010-2017'), {
    model: 'Camry',
    year: '2010-2017',
  });
  assert.deepEqual(extractModelAndYear('Corolla от 2019 -'), {
    model: 'Corolla',
    year: 'от 2019-',
  });
  assert.deepEqual(extractModelAndYear('RAV4 2025'), {
    model: 'RAV4',
    year: '2025',
  });
  assert.deepEqual(extractModelAndYear('Prius'), {
    model: 'Prius',
    year: '',
  });
});

test('buildDocKeyAndId produces deterministic id regardless of case/spaces/ё', () => {
  const a = buildDocKeyAndId('Toyota', 'Camry', '2010-2017');
  const b = buildDocKeyAndId('  toyota ', 'camry ', '2010–2017');
  assert.equal(a.key, 'toyota|camry|2010-2017');
  assert.equal(a.docId, b.docId);
});

test('parseFieldWithRaw preserves raw and splits variants', () => {
  const res = parseFieldWithRaw('Синий, красный/белый или Жёлтый');
  assert.equal(res.raw, 'Синий, красный/белый или Жёлтый');
  assert.deepEqual(res.variants, ['синий', 'красный', 'белый', 'желтый']);
});

test('parseSheetRows performs fill-down on brand and skips empty model rows', () => {
  const rows = [
    ['Машина', 'модель', 'провод стартера', 'провод бензонасоса', 'провод плюс', 'провод минус', 'Сторона'],
    ['Toyota', 'Camry 2010-2017', 'черный', 'синий/белый', 'красный', 'коричневый', 'левый порог'],
    ['', 'Corolla от 2019 -', 'зеленый или желтый', '', 'красный', 'масса', 'за блоком предохранителей'],
    ['', '', '', '', '', '', ''],
    ['Hyundai', 'Elantra 2025', 'серый', 'розовый', 'белый', 'черный', 'правый порог'],
  ];

  const parsed = parseSheetRows(rows);
  assert.equal(parsed.length, 3);
  assert.equal(parsed[0].brand, 'Toyota');
  assert.equal(parsed[1].brand, 'Toyota');
  assert.equal(parsed[1].model, 'Corolla');
  assert.equal(parsed[1].year, 'от 2019-');
  assert.equal(parsed[2].brand, 'Hyundai');
  assert.equal(parsed[2].side.raw, 'правый порог');
});

test('extractStarlineConnections parses CAN-H, CAN-L, and full starlineSections', () => {
  const sample = {
    included: [
      {
        type: 'car_interfaces',
        attributes: {
          name: 'CAN-A',
          connection_points: [
            {
              description: 'Разъем приборной панели.',
              wires: [
                { name: 'CAN-H', description: 'Пин №25 (розовый)' },
                { name: 'CAN-L', description: 'Пин №26 (синий)' },
              ],
            },
          ],
        },
      },
    ],
  };

  const out = extractStarlineConnections(sample);
  assert.equal(out.canH, 'Пин №25 (розовый)');
  assert.equal(out.canL, 'Пин №26 (синий)');
  assert.equal(out.starlineSections.length, 1);
  assert.equal(out.starlineSections[0].title, 'CAN-A');
  assert.equal(out.starlineSections[0].points[0].description, 'Разъем приборной панели.');
});
