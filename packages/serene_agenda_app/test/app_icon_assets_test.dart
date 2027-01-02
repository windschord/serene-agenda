import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:serene_agenda_app/platform/secure_secret_store.dart';
import 'package:serene_agenda_app/state/serene_agenda_controller.dart';
import 'package:serene_agenda_app/widgets/serene_brand_icon.dart';
import 'package:serene_agenda_app/widgets/settings_dialog.dart';
import 'package:serene_agenda_app/widgets/sidebar.dart';
import 'package:serene_agenda_core/serene_agenda_core.dart';

const _pngSignature = <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

const _flutterDefaultIconSha256 = <String>{
  'cc6928b5adfc00dbf526192e2705dd9af641cdf20ab4c6c7ca7cd4936dca59f0', // app_icon_16.png
  'ae8c4458e41f1e28b1e851ed87d3268d4a0351ceea427fa2a84cc94ddfb6d4c5', // app_icon_32.png
  '6ad229623498e5f1277800db3ab7cb11faf85eb2569e1213f7d8e55003c07b42', // app_icon_64.png
  '15591f03f31313af6fd644ed0512106cc04365130b8b73244f1cfa6dddfb4400', // app_icon_128.png
  '416efd77cde932d42ef34168da24dd428a495b1f4f34bbbd125a18d2add186a2', // app_icon_256.png
  '0a91c6c1bf242e54ee179e34629e9ef3e8a6d286c0fce01e302280a8be9277e6', // app_icon_512.png
  '6232e5815af17e25e0268b2fec7aea9e068cc92ec709e9605c2b31df4ff2a313', // app_icon_1024.png
  'c098d3fc85cacff98b8e69811b48e9f0d852fcee278132d794411d978869cbf8', // app_icon.ico
};

Future<void> _expectValidRgbaPng(
  Uint8List bytes,
  int expectedSize, {
  required String label,
}) async {
  expect(bytes.length, greaterThan(45), reason: '$label is too small');
  expect(bytes.sublist(0, 8), _pngSignature, reason: '$label invalid PNG signature');
  final bd = ByteData.sublistView(bytes);
  final ihdrLength = bd.getUint32(8, Endian.big);
  expect(ihdrLength, 13, reason: '$label invalid IHDR length');
  expect(ascii.decode(bytes.sublist(12, 16)), 'IHDR', reason: '$label missing IHDR chunk');
  final width = bd.getUint32(16, Endian.big);
  final height = bd.getUint32(20, Endian.big);
  final bitDepth = bytes[24];
  final colorType = bytes[25];
  expect(width, expectedSize, reason: '$label width mismatch');
  expect(height, expectedSize, reason: '$label height mismatch');
  expect(bitDepth, 8, reason: '$label bitDepth must be 8');
  expect(colorType, 6, reason: '$label colorType must be RGBA (6)');

  // Fully decode PNG pixels so truncated or corrupt image payloads fail.
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    final frame = await codec.getNextFrame();
    try {
      expect(frame.image.width, expectedSize, reason: '$label decoded width mismatch');
      expect(frame.image.height, expectedSize, reason: '$label decoded height mismatch');
    } finally {
      frame.image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // REQ-0036
  test('REQ-0036 macOS AppIcon.appiconset PNGs match Contents.json dimensions and replace Flutter default hashes', () async {
    const iconDir = 'macos/Runner/Assets.xcassets/AppIcon.appiconset';
    final contentsFile = File('$iconDir/Contents.json');
    expect(contentsFile.existsSync(), isTrue);

    final contents = jsonDecode(contentsFile.readAsStringSync()) as Map<String, dynamic>;
    final images = (contents['images'] as List<dynamic>).cast<Map<String, dynamic>>();
    final expectedByFile = <String, int>{};
    for (final entry in images) {
      final filename = entry['filename'] as String;
      final sizeStr = (entry['size'] as String).split('x').first;
      final scaleStr = (entry['scale'] as String).replaceAll('x', '');
      final px = int.parse(sizeStr) * int.parse(scaleStr);
      if (expectedByFile.containsKey(filename)) {
        expect(expectedByFile[filename], px);
      } else {
        expectedByFile[filename] = px;
      }
    }

    expect(expectedByFile.values.toSet(), {16, 32, 64, 128, 256, 512, 1024});

    for (final entry in expectedByFile.entries) {
      final file = File('$iconDir/${entry.key}');
      expect(file.existsSync(), isTrue, reason: 'Missing ${entry.key}');
      final bytes = file.readAsBytesSync();
      await _expectValidRgbaPng(bytes, entry.value, label: entry.key);
      final digest = sha256.convert(bytes).toString();
      expect(
        _flutterDefaultIconSha256.contains(digest),
        isFalse,
        reason: '${entry.key} still matches Flutter default icon SHA-256',
      );
    }

    final brandingFile = File('assets/branding/serene_agenda_icon.png');
    expect(brandingFile.existsSync(), isTrue, reason: 'Missing branding master PNG');
    final brandingBytes = brandingFile.readAsBytesSync();
    await _expectValidRgbaPng(brandingBytes, 256, label: 'serene_agenda_icon.png');
    expect(_flutterDefaultIconSha256.contains(sha256.convert(brandingBytes).toString()), isFalse);
  });

  // REQ-0036
  test('REQ-0036 Windows app_icon.ico contains valid multi-resolution 16..256 entries and replaces Flutter default hash', () async {
    final icoFile = File('windows/runner/resources/app_icon.ico');
    expect(icoFile.existsSync(), isTrue);
    final bytes = icoFile.readAsBytesSync();
    final digest = sha256.convert(bytes).toString();
    expect(
      _flutterDefaultIconSha256.contains(digest),
      isFalse,
      reason: 'app_icon.ico still matches Flutter default icon SHA-256',
    );

    final bd = ByteData.sublistView(bytes);
    expect(bd.getUint16(0, Endian.little), 0, reason: 'ICO reserved must be 0');
    expect(bd.getUint16(2, Endian.little), 1, reason: 'ICO type must be 1 (icon)');
    final count = bd.getUint16(4, Endian.little);
    expect(count, 6, reason: 'Expected 6 resolutions: 16, 32, 48, 64, 128, 256');

    final dims = <int>{};
    for (var i = 0; i < count; i++) {
      final entryOffset = 6 + i * 16;
      final wByte = bytes[entryOffset];
      final hByte = bytes[entryOffset + 1];
      final dimW = wByte == 0 ? 256 : wByte;
      final dimH = hByte == 0 ? 256 : hByte;
      expect(dimW, dimH, reason: 'ICO frame $i must be square');
      final planes = bd.getUint16(entryOffset + 4, Endian.little);
      final bpp = bd.getUint16(entryOffset + 6, Endian.little);
      final size = bd.getUint32(entryOffset + 8, Endian.little);
      final offset = bd.getUint32(entryOffset + 12, Endian.little);
      expect(planes, 1);
      expect(bpp, 32);
      expect(offset + size, lessThanOrEqualTo(bytes.length));
      dims.add(dimW);

      final payload = bytes.sublist(offset, offset + size);
      if (dimW == 256) {
        await _expectValidRgbaPng(payload, 256, label: 'ICO 256x256 PNG frame');
      } else {
        final pbd = ByteData.sublistView(payload);
        expect(pbd.getUint32(0, Endian.little), 40, reason: 'DIB biSize must be 40');
        expect(pbd.getInt32(4, Endian.little), dimW, reason: 'DIB biWidth mismatch');
        expect(pbd.getInt32(8, Endian.little), dimW * 2, reason: 'DIB biHeight must be 2*dim');
        expect(pbd.getUint16(12, Endian.little), 1, reason: 'DIB biPlanes must be 1');
        expect(pbd.getUint16(14, Endian.little), 32, reason: 'DIB biBitCount must be 32');
        final xorBytes = dimW * dimW * 4;
        final andRowStride = ((dimW + 31) ~/ 32) * 4;
        final andBytes = andRowStride * dimW;
        expect(payload.length, 40 + xorBytes + andBytes, reason: 'DIB payload byte size mismatch');
      }
    }

    expect(dims, {16, 32, 48, 64, 128, 256});
  });

  // REQ-0036
  testWidgets('REQ-0036 SereneBrandIcon renders custom branding asset in SereneAgendaSidebar header', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final db = SereneAgendaDatabase.inMemory();
    final controller = SereneAgendaController(
      database: db,
      secretStore: InMemorySecretStore(),
      todayOverride: const LocalDate(2027, 1, 2),
    );
    addTearDown(() {
      controller.dispose();
      db.close();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SereneAgendaSidebar(
            controller: controller,
            onOpenSettings: () {},
            onOpenQuickFind: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final sidebarBrand = find.descendant(
      of: find.byType(SereneAgendaSidebar),
      matching: find.byType(SereneBrandIcon),
    );
    expect(sidebarBrand, findsOneWidget);
    final sidebarImg = find.descendant(of: sidebarBrand, matching: find.byType(Image));
    expect(sidebarImg, findsOneWidget);
    expect(
      (tester.widget<Image>(sidebarImg).image as AssetImage).assetName,
      'assets/branding/serene_agenda_icon.png',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SettingsDialog(controller: controller),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final settingsBrand = find.descendant(
      of: find.byType(SettingsDialog),
      matching: find.byType(SereneBrandIcon),
    );
    expect(settingsBrand, findsOneWidget);
    final settingsImg = find.descendant(of: settingsBrand, matching: find.byType(Image));
    expect(settingsImg, findsOneWidget);
    expect(
      (tester.widget<Image>(settingsImg).image as AssetImage).assetName,
      'assets/branding/serene_agenda_icon.png',
    );
  });
}
