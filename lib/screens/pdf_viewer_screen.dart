import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../widgets/wiki_app_bar.dart';

/// How long the file is allowed to take before the screen reports a problem.
///
/// A manual is a few megabytes on the device, so opening it normally takes a
/// fraction of a second. The limit only exists so that a broken file (or a
/// stuck PDFium worker) ends with a readable message instead of a screen that
/// never finishes loading.
const Duration _openTimeout = Duration(seconds: 20);

/// Screen that shows the PDF of a downloaded manual.
///
/// The file comes from the downloaded set (see `ManualsRepository.manualFile`),
/// so the manual is read from the device without a network connection. The PDF
/// is rendered inside the app instead of being handed over to another
/// application: the clients install the APK on laboratory devices where no
/// third-party PDF reader may exist at all.
///
/// The document is opened explicitly, not by the viewer itself: the screen then
/// owns the loading state and can show a spinner, an error with a retry button
/// and a real message instead of an opaque blank page.
class PdfViewerScreen extends StatefulWidget {
  const PdfViewerScreen({super.key, required this.title, required this.file});

  /// Title shown in the app bar, normally the document title.
  final String title;

  /// PDF on the device; the caller makes sure it exists.
  final File file;

  @override
  State<PdfViewerScreen> createState() => _PdfViewerScreenState();
}

class _PdfViewerScreenState extends State<PdfViewerScreen> {
  PdfDocument? _document;
  PdfDocumentRefDirect? _documentRef;
  Object? _error;
  bool _opening = true;

  /// Number of the current attempt; a late result of a previous one is dropped.
  int _attempt = 0;

  @override
  void initState() {
    super.initState();
    // Opening a PDF is native work on the main isolate. Starting it before the
    // route is on screen made the push animation and the first render compete
    // with it, so it starts right after the first frame of this screen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_open());
    });
  }

  @override
  void dispose() {
    // The reference does not own the document (`autoDispose: false`), so the
    // document is released here and never twice.
    final PdfDocument? document = _document;
    if (document != null) unawaited(document.dispose());
    super.dispose();
  }

  /// Opens the file and keeps the result in the state.
  Future<void> _open() async {
    final int attempt = ++_attempt;
    setState(() {
      _opening = true;
      _error = null;
    });

    try {
      final PdfDocument document = await PdfDocument.openFile(
        widget.file.path,
        // The file is local, so progressive loading only adds work: without it
        // the document is ready in one pass and pages do not have to be
        // measured one by one while the user is already scrolling.
        useProgressiveLoading: false,
      ).timeout(_openTimeout);

      if (!mounted || attempt != _attempt) {
        unawaited(document.dispose());
        return;
      }

      setState(() {
        _document = document;
        _documentRef = PdfDocumentRefDirect(document, autoDispose: false);
        _opening = false;
      });
    } catch (error) {
      if (!mounted || attempt != _attempt) return;
      setState(() {
        _error = error;
        _opening = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: WikiAppBar(title: widget.title),
      body: SafeArea(child: _buildBody(context)),
    );
  }

  Widget _buildBody(BuildContext context) {
    final PdfDocumentRefDirect? documentRef = _documentRef;
    if (documentRef != null) {
      final ColorScheme colors = Theme.of(context).colorScheme;

      return PdfViewer(
        documentRef,
        params: PdfViewerParams(
          // Neutral backdrop so that the white pages of the manual stand out
          // and scrolling does not look like one continuous sheet.
          backgroundColor: colors.surfaceContainerHighest,
          loadingBannerBuilder: _buildLoading,
          errorBannerBuilder: _buildPageError,
        ),
      );
    }

    if (_opening) return _buildLoading(context, 0, null);

    return _OpenErrorView(
      error: _error,
      onRetry: () => unawaited(_open()),
    );
  }

  /// Shown while the file is being opened; without it the screen is blank.
  static Widget _buildLoading(
    BuildContext context,
    int bytesDownloaded,
    int? totalBytes,
  ) {
    final ThemeData theme = Theme.of(context);

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const CircularProgressIndicator(),
          const SizedBox(height: 16),
          Text(
            'Открытие руководства…',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  /// Replacement for the English banner of the viewer for a single page.
  static Widget _buildPageError(
    BuildContext context,
    Object error,
    StackTrace? stackTrace,
    PdfDocumentRef documentRef,
  ) => _OpenErrorView(error: error);
}

/// Failure of the reader: either the file could not be opened at all, or one of
/// its pages could not be drawn.
///
/// A PDF that cannot be read means the set on the device is damaged, so the text
/// says what to do instead of showing the raw parser error as the main message.
class _OpenErrorView extends StatelessWidget {
  const _OpenErrorView({required this.error, this.onRetry});

  final Object? error;

  /// Absent for a single failed page: retrying there would reopen the document.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final VoidCallback? onRetry = this.onRetry;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.error_outline, size: 48, color: colors.error),
            const SizedBox(height: 16),
            Text(
              'Не удалось открыть руководство',
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Файл повреждён или неполный. Загрузите руководства заново.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            if (error != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                '$error',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ],
            if (onRetry != null) ...<Widget>[
              const SizedBox(height: 24),
              FilledButton.tonalIcon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('Повторить'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
