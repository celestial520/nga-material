/// 签到日期去重纯逻辑，便于单元测试。
///
/// 返回 `true` 表示当天（[today]，格式 `YYYY-MM-DD`）该 [uid] 尚未签到。
bool shouldCheckIn(Map<String, String> lastCheckInByUid, String uid, String today) {
  if (uid.isEmpty) return false;
  return lastCheckInByUid[uid] != today;
}

/// 按 uid + 日期写入签到记录，返回新的不可变映射。
Map<String, String> markCheckIn(
  Map<String, String> lastCheckInByUid,
  String uid,
  String today,
) {
  final next = Map<String, String>.from(lastCheckInByUid);
  next[uid] = today;
  return next;
}

/// 把 [date] 格式化为本地日期 `YYYY-MM-DD`。
String formatCheckInDate(DateTime date) {
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

/// 服务端返回文案是否表示「今天已完成签到」（当天首次成功或已签过）。
///
/// NGA 文案形如「签到成功，获得 1 银币」「你今天已经签到了」。
bool isCheckInSuccessMessage(String message) {
  if (message.isEmpty) return false;
  return message.contains('签到成功') ||
      message.contains('已经签到') ||
      message.contains('已签到') ||
      message.contains('签到已完成') ||
      message.contains('今天已');
}
