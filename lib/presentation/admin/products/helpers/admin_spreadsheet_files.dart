import 'package:babli_fashion/domain/admin/bulk/product_import.dart';
import 'package:babli_fashion/domain/admin/bulk/product_spreadsheet_codec.dart';
import 'package:dartz/dartz.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

/// Choosing and saving the files of the bulk product upload. The import page
/// uses [FilePickerSpreadsheetFiles]; tests pass a fake.
abstract class AdminSpreadsheetFiles {
  const AdminSpreadsheetFiles();

  /// Lets the admin choose a file. Returns null when the admin cancels and a
  /// Left message when the picker fails or the file cannot be read. The
  /// extension is not checked here: ReadProductSpreadsheetUseCase does that
  /// with a message that says which files work. [onOpening] is called when a
  /// file was chosen but the device still has to copy it into the app, which
  /// can take a while (e.g. a file stored in Google Drive).
  Future<Either<String, SpreadsheetFile>?> pickSpreadsheet({void Function() ? onOpening});

  /// Asks where to save [bytes] as [fileName]. Right(true) when the file was
  /// saved, Right(false) when the admin cancelled, Left when saving failed.
  Future<Either<String, bool>> saveFile({
    required String fileName,
    required Uint8List bytes,
  });
}

/// [AdminSpreadsheetFiles] with the platform file dialogs of `file_picker`.
class FilePickerSpreadsheetFiles extends AdminSpreadsheetFiles {
  const FilePickerSpreadsheetFiles();

  static const _xlsxMimeType = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

  @override
  Future<Either<String, SpreadsheetFile>?> pickSpreadsheet({void Function() ? onOpening}) async {
    // Set once a file was chosen and the plugin copies it into the app
    // (Android, iOS), so later failures are about the file, not the window.
    var chosen = false;
    try {
      // Any file type: a custom extension filter greys out .csv files on
      // some Android devices.
      var file = await FilePicker.pickFile(
        type: FileType.any,
        dialogTitle: 'Choose your products file',
        // The web reports "picking" as soon as its file window opens.
        onFileLoading: kIsWeb ? null : (status) {
          if (status != FilePickerStatus.picking || chosen) return;
          chosen = true;
          onOpening?.call();
        },
      );
      if (file == null) return null;
      // Refuse very large files before loading them into memory.
      var size = file.lengthSync();
      if (size != null && size > ProductSpreadsheetCodec.maxFileBytes) {
        return const Left('The file is larger than 5 MB. Split it into smaller files.');
      }
      var bytes = await file.readAsBytes();
      var name = file.name.trim().isEmpty ? 'products' : file.name.trim();
      return Right(SpreadsheetFile(fileName: name, bytes: bytes));
    } on PlatformException catch (e) {
      return Left(_pickerMessage(e, chosen ? 'Could not open the selected file.' : 'Could not open the file picker.'));
    } catch (e) {
      return Left('Could not read the selected file: $e');
    } finally {
      await _deleteCopies();
    }
  }

  @override
  Future<Either<String, bool>> saveFile({
    required String fileName,
    required Uint8List bytes,
  }) async {
    try {
      var location = await FilePicker.saveFile(
        fileName: fileName,
        bytes: bytes,
        mimeType: fileName.toLowerCase().endsWith('.xlsx') ? _xlsxMimeType : 'application/octet-stream',
        dialogTitle: 'Save the template',
      );
      return Right(location != null);
    } on PlatformException catch (e) {
      return Left(_pickerMessage(e, 'Could not save the file.'));
    } catch (e) {
      return Left('Could not save the file: $e');
    }
  }

  String _pickerMessage(PlatformException e, String fallback) {
    var code = e.code.toLowerCase();
    if (code.contains('denied') || code.contains('permission')) {
      return 'The app is not allowed to open your files. Allow file access in the device settings, then try again.';
    }
    if (code.contains('already_active')) {
      return 'A file window is already open. Finish or close it, then try again.';
    }
    // Raised by Android after a file was chosen, while it is copied into the app.
    if (code == 'out_of_memory') {
      return 'The selected file is too large to open. Use a file of at most 5 MB, or split it into smaller files.';
    }
    if (code == 'unknown_path' || code == 'file_picker_error') {
      return 'Could not open the selected file. If it is in Google Drive or another cloud app, download it to '
        'your phone first, then try again.';
    }
    var detail = (e.message ?? '').trim();
    return detail.isEmpty ? '$fallback Try again.' : '$fallback $detail';
  }

  /// The plugin keeps a copy of every chosen file in the app's cache (Android,
  /// iOS); the bytes are read by now. Best effort.
  static Future<void> _deleteCopies() async {
    try {
      await FilePicker.clearTemporaryFiles();
    } catch (_) {}
  }
}
