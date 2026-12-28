import 'package:material_ui/material_ui.dart';

import 'platform/db_bootstrap.dart';
import 'platform/secure_secret_store.dart';
import 'screens/home_shell.dart';
import 'state/serene_agenda_controller.dart';
import 'theme/serene_agenda_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const secretStore = OsSecureSecretStore();
  final database = await DbBootstrap.openEncryptedLocalDatabase(
    secretStore: secretStore,
  );
  final controller = SereneAgendaController(
    database: database,
    secretStore: secretStore,
  );
  await controller.initPlatformServices();
  runApp(SereneAgendaApp(controller: controller));
}

class SereneAgendaApp extends StatelessWidget {
  final SereneAgendaController controller;

  const SereneAgendaApp({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (_, _) => MaterialApp(
        title: 'Serene Agenda',
        debugShowCheckedModeBanner: false,
        theme: SereneAgendaTheme.light(),
        darkTheme: SereneAgendaTheme.dark(),
        themeMode: controller.themeMode,
        home: HomeShell(controller: controller),
      ),
    );
  }
}
