import 'package:http/http.dart' as http;

/// Old features can still be constructed by background jobs after an upgrade.
/// Do not create a transport, even if old preferences contain an account.
class DisabledCampusClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    throw http.ClientException('该校园服务已停用');
  }
}
