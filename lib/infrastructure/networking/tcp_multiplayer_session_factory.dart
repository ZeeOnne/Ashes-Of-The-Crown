import '../../game_engine/game_engine.dart';
import 'lan_client_connection.dart';
import 'lan_host_server.dart';

/// TCP implementation of [MultiplayerSessionFactory] wired at the app root.
class TcpMultiplayerSessionFactory implements MultiplayerSessionFactory {
  const TcpMultiplayerSessionFactory();

  @override
  MultiplayerHostSession createHost({
    required LobbyCreationConfig config,
    int port = defaultLanPort,
  }) => LanHostServer(config: config, requestedPort: port);

  @override
  MultiplayerClientSession createClient() => LanClientConnection();
}
