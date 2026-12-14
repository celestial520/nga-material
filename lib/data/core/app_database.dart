import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sembast/sembast_io.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppStorage {
  AppStorage._({required this.database, required this.prefs});

  /// 仅供单元测试注入内存数据库与 mock 的 SharedPreferences。
  factory AppStorage.forTesting({
    required Database database,
    required SharedPreferences prefs,
  }) => AppStorage._(database: database, prefs: prefs);

  final Database database;
  final SharedPreferences prefs;

  static AppStorage? _instance;

  static Future<AppStorage> ensureInitialized() async {
    if (_instance != null) return _instance!;
    final dir = await getApplicationDocumentsDirectory();
    final dbPath = p.join(dir.path, 'nga_material.db');
    final database = await databaseFactoryIo.openDatabase(dbPath);
    final prefs = await SharedPreferences.getInstance();
    return _instance = AppStorage._(database: database, prefs: prefs);
  }
}
