import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nga_material/core/code_utils.dart' as code_utils;
import 'package:nga_material/data/models/user.dart';
import 'package:nga_material/data/repositories/user_repository.dart';
import 'package:sembast/sembast_memory.dart';

void main() {
  group('v2.0.30 login fixes: NGA double-encoded username & auto-heal', () {
    test('decodeNgaUsername decodes single and double GBK URL-encoded names', () {
      expect(
        code_utils.decodeNgaUsername('%D4%F8%BE%AD%CE%B5%C0%B6melody'),
        '曾经蔚蓝melody',
      );
      expect(
        code_utils.decodeNgaUsername('%25D4%25F8%25BE%25AD%25CE%25B5%25C0%25B6melody'),
        '曾经蔚蓝melody',
      );
      expect(
        code_utils.decodeNgaUsername('%E6%9B%BE%E7%BB%8F%E8%94%9A%E8%93%9D'),
        '曾经蔚蓝',
      );
      expect(code_utils.decodeNgaUsername('曾经蔚蓝melody'), '曾经蔚蓝melody');
    });

    test('UserRepository decodes cookies and auto-heals existing garbled nickname in DB', () async {
      final db = await databaseFactoryMemory.openDatabase(
        'v2030_user_heal_${DateTime.now().microsecondsSinceEpoch}.db',
      );
      final repo = UserRepository(db, Dio());

      // 1. 直接写入历史遗留的乱码记录到 Sembast，模拟升级前已损坏的数据
      final store = intMapStoreFactory.store('users');
      await store.add(
        db,
        CacheUser(
          '39729454',
          'token_old',
          '%D4%F8%BE%AD%CE%B5%C0%B6melody',
          true,
        ).toJson(),
      );

      final healedDefault = await repo.getDefaultUser();
      expect(healedDefault?.nickname, '曾经蔚蓝melody');

      final healedAll = await repo.getAllLoginUsers();
      expect(healedAll.single.nickname, '曾经蔚蓝melody');

      // 2. 通过 saveLoginCookies 导入双重编码昵称也能正确解码
      final imported = await repo.saveLoginCookies(
        'ngaPassportUid=39729454; ngaPassportCid=token_new; '
        'ngaPassportUrlencodedUname=%25D4%25F8%25BE%25AD%25CE%25B5%25C0%25B6melody',
      );
      expect(imported.nickname, '曾经蔚蓝melody');
    });
  });
}
