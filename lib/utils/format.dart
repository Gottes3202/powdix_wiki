/// Size in megabytes, or in kilobytes for tiny files.
///
/// Used by the screens that describe a manual or an archive, so the same number
/// looks the same everywhere in the app.
String formatSize(int bytes) {
  const double kilobytes = 1024;
  const double megabytes = kilobytes * 1024;

  if (bytes >= megabytes) {
    return '${(bytes / megabytes).toStringAsFixed(1).replaceAll('.', ',')} МБ';
  }
  return '${(bytes / kilobytes).round()} КБ';
}

/// `dd.MM.yyyy` in local time.
String formatDate(DateTime date) {
  final DateTime local = date.toLocal();
  final String day = local.day.toString().padLeft(2, '0');
  final String month = local.month.toString().padLeft(2, '0');
  return '$day.$month.${local.year}';
}
