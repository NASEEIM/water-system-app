// نسخة الويندوز: إشعارات قوقل (Firebase) للجوال بس، فهذا بديل فاضي بنفس الواجهة.
// يحل محل lib/services/push_service.dart وقت بناء الويندوز (من .github/workflows/build_windows.yml).
import 'package:dawadiya_core/api_client.dart';

class PushService {
  static bool active = false;
  static void Function()? onForeground;
  static Future<void> register(DawadiyaApiClient api, String account) async {}
  static Future<void> unregister(DawadiyaApiClient api) async {}
}
