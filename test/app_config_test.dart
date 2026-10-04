import 'package:domus_mobile/config/app_config.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('chave de sessão deriva do host quando não há override', () {
    dotenv.loadFromString(envString: 'SUPABASE_URL=https://fwztnnpytfenrhrgbhcl.supabase.co');
    expect(AppConfig.supabaseStorageKey, 'sb-fwztnnpytfenrhrgbhcl-auth-token');
  });

  test('com o proxy a chave derivada mudaria (por isso o override existe)', () {
    dotenv.loadFromString(envString: 'SUPABASE_URL=https://api-domus.fwahl.me');
    expect(AppConfig.supabaseStorageKey, 'sb-api-domus-auth-token');
  });

  test('SUPABASE_STORAGE_KEY fixa o nome, independente do host', () {
    dotenv.loadFromString(
      envString: 'SUPABASE_URL=https://api-domus.fwahl.me\n'
          'SUPABASE_STORAGE_KEY=sb-fwztnnpytfenrhrgbhcl-auth-token',
    );
    expect(AppConfig.supabaseStorageKey, 'sb-fwztnnpytfenrhrgbhcl-auth-token');
  });

  test('override vazio ou só espaços é ignorado', () {
    dotenv.loadFromString(
      envString: 'SUPABASE_URL=https://fwztnnpytfenrhrgbhcl.supabase.co\nSUPABASE_STORAGE_KEY=   ',
    );
    expect(AppConfig.supabaseStorageKey, 'sb-fwztnnpytfenrhrgbhcl-auth-token');
  });
}
