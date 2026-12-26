import 'dart:async';
import 'dart:io';

import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/http_multiplayer_session_factory.dart';

import 'acceptance_common.dart';
import 'host_process.dart'
    show summarizeGame, summarizeLobby, lobbyKey, gameKey;

Future<void> main(List<String> args) async {
  final rendezvousHost = Platform.environment['RENDEZVOUS_HOST'] ?? '127.0.0.1';
  final rendezvousPort = int.parse(
    Platform.environment['RENDEZVOUS_PORT'] ?? '8080',
  );
  final invitationCode = Platform.environment['INVITE_CODE'] ?? '';
  final displayName = Platform.environment['DISPLAY_NAME'] ?? 'Guest';

  final factory = HttpOnlineMultiplayerSessionFactory(
    rendezvousBaseUrl: 'http://$rendezvousHost:$rendezvousPort',
  );
  final client = factory.createClient(
    OnlineClientConfig(
      rendezvous: ServiceEndpoint(rendezvousHost, rendezvousPort),
    ),
  );

  client.onlineUpdates.listen((status) {
    emit(<String, Object?>{
      'event': 'client_status',
      'at': stamp(),
      'stage': status.stage.name,
      'message': status.message,
      'route': status.route?.name,
      'fingerprint': status.hostIdentityFingerprint,
    });
  });

  client.events.listen((event) {
    final map = <String, Object?>{
      'event': 'guest_event',
      'at': stamp(),
      'type': event.runtimeType.toString(),
    };
    switch (event) {
      case LobbyUpdatedEvent(lobbyState: final lobby):
        map['lobby'] = summarizeLobby(lobby);
      case GameStartedEvent(lobbyState: final lobby, gameState: final game):
        map['lobby'] = summarizeLobby(lobby);
        map['game'] = summarizeGame(game);
      case GameUpdatedEvent(gameState: final game):
        map['game'] = summarizeGame(game);
      case MultiplayerErrorEvent(error: final error):
        map['code'] = error.code.name;
        map['message'] = error.message;
      case SessionEndedEvent(
        message: final message,
        byHost: final byHost,
        connectionLost: final connectionLost,
      ):
        map['message'] = message;
        map['byHost'] = byHost;
        map['connectionLost'] = connectionLost;
      default:
        break;
    }
    emit(map);
  });

  emit(<String, Object?>{
    'event': 'guest_process_started',
    'at': stamp(),
    'pid': pid,
    'displayName': displayName,
  });

  Future<void> attemptJoin() async {
    final result = await client.joinWithInvitation(
      invitationCode: invitationCode,
      displayName: displayName,
    );
    emit(<String, Object?>{
      'event': 'join_result',
      'at': stamp(),
      'accepted': result.accepted,
      'message': result.message,
      'error': result.error?.code.name,
      'errorMessage': result.error?.message,
      'onlineStatus': <String, Object?>{
        'stage': client.onlineStatus.stage.name,
        'message': client.onlineStatus.message,
        'route': client.onlineStatus.route?.name,
      },
      'route': client.route?.name,
      'isConnected': client.isConnected,
      'localPlayerId': client.localPlayerId,
      'lobby': summarizeLobby(client.lobbyState),
      'game': summarizeGame(client.gameState),
    });
  }

  // Kick off the initial join in the background so the command loop starts
  // immediately; results are reported as join_result events.
  unawaited(attemptJoin());

  var lastLobbyKey = lobbyKey(client.lobbyState);
  var lastGameKey = gameKey(client.gameState);
  final poll = Timer.periodic(const Duration(milliseconds: 100), (_) {
    final keyL = lobbyKey(client.lobbyState);
    if (keyL != lastLobbyKey) {
      lastLobbyKey = keyL;
      emit(<String, Object?>{
        'event': 'guest_state',
        'at': stamp(),
        'lobby': summarizeLobby(client.lobbyState),
        'game': summarizeGame(client.gameState),
      });
    }
    final keyG = gameKey(client.gameState);
    if (keyG != lastGameKey) {
      lastGameKey = keyG;
      emit(<String, Object?>{
        'event': 'guest_state',
        'at': stamp(),
        'lobby': summarizeLobby(client.lobbyState),
        'game': summarizeGame(client.gameState),
      });
    }
  });

  await readCommands((line) async {
    final parts = line.split(' ');
    final command = parts.first;
    switch (command) {
      case 'assign':
        final faction = FactionId.values.firstWhere((f) => f.name == parts[1]);
        final result = await client.assignFaction(faction);
        emit(<String, Object?>{
          'event': 'guest_command_result',
          'at': stamp(),
          'command': 'assign',
          'accepted': result.accepted,
          'message': result.message,
          'error': result.error?.code.name,
        });
      case 'ready':
        final result = await client.setReady(true);
        emit(<String, Object?>{
          'event': 'guest_command_result',
          'at': stamp(),
          'command': 'ready',
          'accepted': result.accepted,
          'message': result.message,
          'error': result.error?.code.name,
        });
      case 'build':
        final buildingType = BuildingType.values.firstWhere(
          (b) => b.name == parts[1],
        );
        final playerId = client.localPlayerId;
        final game = client.gameState;
        if (playerId == null || game == null) {
          emit(<String, Object?>{
            'event': 'guest_command_result',
            'at': stamp(),
            'command': 'build',
            'accepted': false,
            'message': 'No game state or local player id.',
          });
          return;
        }
        final settlementId = game.domainOf(playerId).settlements.first.id;
        final result = await client.submitGameCommand(
          GameCommandRequest.constructBuilding(
            settlementId: settlementId,
            buildingType: buildingType,
          ),
        );
        emit(<String, Object?>{
          'event': 'guest_command_result',
          'at': stamp(),
          'command': 'build',
          'settlementId': settlementId,
          'building': buildingType.name,
          'accepted': result.accepted,
          'message': result.message,
          'error': result.error?.code.name,
        });
      case 'build_raw':
        // Sends a command for a foreign or missing settlement to test
        // authoritative validation.
        final result = await client.submitGameCommand(
          GameCommandRequest.constructBuilding(
            settlementId: parts[1],
            buildingType: BuildingType.lumberCamp,
          ),
        );
        emit(<String, Object?>{
          'event': 'guest_command_result',
          'at': stamp(),
          'command': 'build_raw',
          'accepted': result.accepted,
          'message': result.message,
          'error': result.error?.code.name,
        });
      case 'end_turn':
        final result = await client.submitGameCommand(
          const GameCommandRequest.endTurn(),
        );
        emit(<String, Object?>{
          'event': 'guest_command_result',
          'at': stamp(),
          'command': 'end_turn',
          'accepted': result.accepted,
          'message': result.message,
          'error': result.error?.code.name,
        });
      case 'state':
        emit(<String, Object?>{
          'event': 'guest_state_snapshot',
          'at': stamp(),
          'isConnected': client.isConnected,
          'localPlayerId': client.localPlayerId,
          'onlineStatus': <String, Object?>{
            'stage': client.onlineStatus.stage.name,
            'message': client.onlineStatus.message,
            'route': client.onlineStatus.route?.name,
          },
          'lobby': summarizeLobby(client.lobbyState),
          'game': summarizeGame(client.gameState),
        });
      case 'disconnect':
        await client.disconnect();
        emit(<String, Object?>{
          'event': 'guest_disconnected',
          'at': stamp(),
          'isConnected': client.isConnected,
          'onlineStatus': client.onlineStatus.stage.name,
        });
      case 'rejoin':
        if (client.isConnected) {
          emit(<String, Object?>{
            'event': 'guest_rejoin_result',
            'at': stamp(),
            'accepted': false,
            'message': 'Already connected.',
          });
          return;
        }
        // A fresh HttpOnlineMultiplayerClientSession is required after a
        // permanent disconnect: the existing channel/link is closed.
        final fresh = factory.createClient(
          OnlineClientConfig(
            rendezvous: ServiceEndpoint(rendezvousHost, rendezvousPort),
          ),
        );
        final result = await fresh.joinWithInvitation(
          invitationCode: invitationCode,
          displayName: displayName,
        );
        emit(<String, Object?>{
          'event': 'guest_rejoin_result',
          'at': stamp(),
          'accepted': result.accepted,
          'message': result.message,
          'error': result.error?.code.name,
          'localPlayerId': fresh.localPlayerId,
          'lobby': summarizeLobby(fresh.lobbyState),
          'game': summarizeGame(fresh.gameState),
        });
        await fresh.dispose();
      case 'dispose':
        poll.cancel();
        await client.dispose();
        emit(<String, Object?>{'event': 'guest_disposed', 'at': stamp()});
      default:
        emit(<String, Object?>{
          'event': 'unknown_command',
          'command': line,
          'at': stamp(),
        });
    }
  });

  poll.cancel();
  await client.dispose();
}
