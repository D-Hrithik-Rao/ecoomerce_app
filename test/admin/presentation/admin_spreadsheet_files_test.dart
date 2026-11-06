import 'package:babli_fashion/domain/admin/bulk/product_import.dart';
import 'package:babli_fashion/presentation/admin/products/helpers/admin_spreadsheet_files.dart';
import 'package:dartz/dartz.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// A picked file kept in memory.
final class _MemoryFile extends PlatformFile {
  @override
  final String name;
  final Uint8List bytes;
  int reads = 0;

  _MemoryFile(this.name, this.bytes);

  @override
  Uri get uri => Uri.file('/cache/file_picker/$name');

  @override
  get xFile => throw UnimplementedError();

  @override
  int? lengthSync() => bytes.length;

  @override
  Future<int?> length() async => bytes.length;

  @override
  Future<Uint8List> readAsBytes() async {
    reads++;
    return bytes;
  }

  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(bytes);
}

/// The platform side of `file_picker`: [pick] gets the status callback, like
/// the Android plugin that reports "picking" while it copies the chosen file.
class _FakeFilePicker extends FilePickerPlatform {
  Future<PlatformFile?> Function(Function(FilePickerStatus)? onFileLoading) pick;
  int clears = 0;

  _FakeFilePicker(this.pick);

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) => pick(onFileLoading);

  @override
  Future<void> clearTemporaryFiles() async => clears++;
}

void main() {
  late FilePickerPlatform original;
  const files = FilePickerSpreadsheetFiles();
  var openings = 0;

  setUp(() {
    original = FilePickerPlatform.instance;
    openings = 0;
  });

  tearDown(() => FilePickerPlatform.instance = original);

  _FakeFilePicker usePicker(Future<PlatformFile?> Function(Function(FilePickerStatus)? onFileLoading) pick) {
    var picker = _FakeFilePicker(pick);
    FilePickerPlatform.instance = picker;
    return picker;
  }

  Future<Either<String, SpreadsheetFile>?> pickSpreadsheet() => files.pickSpreadsheet(onOpening: () => openings++);

  String ? message(Either<String, SpreadsheetFile>? result) => result?.fold((error) => error, (_) => null);

  test('a chosen file being copied into the app is reported once, then read, and the copy deleted', () async {
    var file = _MemoryFile('products.csv', Uint8List.fromList(const [1, 2, 3]));
    var picker = usePicker((onFileLoading) async {
      onFileLoading?.call(FilePickerStatus.picking);
      onFileLoading?.call(FilePickerStatus.picking);
      onFileLoading?.call(FilePickerStatus.done);
      return file;
    });

    var result = await pickSpreadsheet();
    var picked = result!.getOrElse(() => throw StateError('no file'));
    expect(picked.fileName, 'products.csv');
    expect(picked.bytes, [1, 2, 3]);
    expect(openings, 1);
    expect(picker.clears, 1);
  });

  test('a cancelled pick reports nothing', () async {
    var picker = usePicker((onFileLoading) async => null);

    expect(await pickSpreadsheet(), isNull);
    expect(openings, 0);
    expect(picker.clears, 1);
  });

  test('a chosen file that cannot be copied is explained with what to do, not as a picker failure', () async {
    var picker = usePicker((onFileLoading) async {
      onFileLoading?.call(FilePickerStatus.picking);
      throw PlatformException(code: 'unknown_path', message: 'Failed to retrieve path.');
    });

    expect(message(await pickSpreadsheet()), 'Could not open the selected file. If it is in Google Drive or another '
      'cloud app, download it to your phone first, then try again.');
    expect(openings, 1);
    expect(picker.clears, 1);
  });

  test('other errors after a file was chosen are about the file', () async {
    usePicker((onFileLoading) async {
      onFileLoading?.call(FilePickerStatus.picking);
      throw PlatformException(code: 'unknown_activity', message: 'Unknown activity error, please fill an issue.');
    });
    expect(message(await pickSpreadsheet()),
      'Could not open the selected file. Unknown activity error, please fill an issue.');

    usePicker((onFileLoading) async {
      onFileLoading?.call(FilePickerStatus.picking);
      throw PlatformException(code: 'out_of_memory', message: 'Selected files are too large to process.');
    });
    expect(message(await pickSpreadsheet()),
      'The selected file is too large to open. Use a file of at most 5 MB, or split it into smaller files.');
  });

  test('errors before a file was chosen are about the file window', () async {
    usePicker((onFileLoading) async =>
      throw PlatformException(code: 'no_activity', message: 'file picker plugin requires a foreground activity'));
    expect(message(await pickSpreadsheet()),
      'Could not open the file picker. file picker plugin requires a foreground activity');

    usePicker((onFileLoading) async => throw PlatformException(code: 'already_active'));
    expect(message(await pickSpreadsheet()), 'A file window is already open. Finish or close it, then try again.');
    expect(openings, 0);
  });

  test('a file over 5 MB is refused without reading it, and its copy is deleted', () async {
    var file = _MemoryFile('photos.zip', Uint8List(5 * 1024 * 1024 + 1));
    var picker = usePicker((onFileLoading) async {
      onFileLoading?.call(FilePickerStatus.picking);
      return file;
    });

    expect(message(await pickSpreadsheet()), 'The file is larger than 5 MB. Split it into smaller files.');
    expect(file.reads, 0);
    expect(picker.clears, 1);
  });
}
