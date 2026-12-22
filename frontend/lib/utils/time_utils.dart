String formatRemainingTime(Duration remaining) {
  final totalSeconds = remaining.inSeconds.clamp(0, 359999);
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  if (hours > 0) {
    return '${hours.toString().padLeft(2, '0')}:'
        '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }
  return '${minutes.toString().padLeft(2, '0')}:'
      '${seconds.toString().padLeft(2, '0')}';
}

Duration remainingUntil(DateTime deadline, DateTime now) {
  final difference = deadline.toUtc().difference(now.toUtc());
  return difference.isNegative ? Duration.zero : difference;
}
