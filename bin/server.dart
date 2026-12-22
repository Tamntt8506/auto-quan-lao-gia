import 'dart:io';
import 'package:tlqlg_cloud/cloud_server.dart';
import 'package:tlqlg_cloud/storage.dart';

Future<void> main(List<String> args) async {
  var host = Platform.environment['TLQLG_HOST'] ?? '0.0.0.0';
  var port = int.tryParse(Platform.environment['TLQLG_PORT'] ?? '') ?? 8787;
  var dataPath = Platform.environment['TLQLG_DATA'] ?? 'data/tlqlg_cloud.json';
  var webRoot = Platform.environment['TLQLG_WEB'] ?? 'web';

  for (final arg in args) {
    if (arg.startsWith('--host=')) host = arg.substring(7);
    if (arg.startsWith('--port=')) {
      port = int.tryParse(arg.substring(7)) ?? port;
    }
    if (arg.startsWith('--data=')) dataPath = arg.substring(7);
    if (arg.startsWith('--web=')) webRoot = arg.substring(6);
  }

  final storage = CloudStorage(dataPath);
  final server = TlqlgCloudServer(storage: storage, webRoot: webRoot);
  await server.start(host: host, port: port);

  stdout.writeln('=======================================================');
  stdout.writeln(' TLQLG Cloud Server đang chạy tại: http://localhost:${server.port}');
  stdout.writeln(' Tài khoản Quản trị mặc định: admin@tlqlg.local / admin123456');
  stdout.writeln(' Dữ liệu lưu tại: $dataPath');
  stdout.writeln('=======================================================');

  ProcessSignal.sigint.watch().listen((_) async {
    await server.stop();
    exit(0);
  });
}
